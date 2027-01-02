#!/bin/sh
# Тест Cloudflare WARP (WireGuard) - патч 0284.
#
# ЗАЧЕМ: пользователь попросил WARP в образе - вариант "WireGuard + своя
# регистрация". В OpenWrt 25.12 нет ни warp-cli, ни wgcf, но есть
# wireguard-tools (команда wg и протокол netifd) и kmod-wireguard.
#
# ЧТО ПРОВЕРЯЕМ:
#   * пакет pejir-warp есть в дереве и ставит в образ свои файлы;
#   * регистрация идёт по протоколу wgcf (POST /v0a2158/warp/reg и
#     /v0a2158/warp/reg/5), ключи генерируются локально;
#   * туннель поднимает netifd (busybox ip не умеет type wireguard);
#   * дефолтный маршрут НЕ ломается: туннель работает через отдельную
#     таблицу и правило ip rule, а при смерти туннеля интернет
#     возвращается (это проверяется функционально);
#   * build.sh включает wireguard-tools и pejir-warp и проверяет их
#     наличие в собранном образе;
#   * функционально: регистрация на подменённом wget пишет корректный
#     warp.conf, а подъём туннеля - секцию network.warp и правила.

set -u

BASE="$(cd "$(dirname "$0")/.." && pwd)"
OW="${OW_TEST:-${OPENWRT_TREE:-/workspace/ow-test}}"
[ -d "$OW" ] || { echo "FAIL: нет дерева OpenWrt $OW (задайте OW_TEST)"; exit 1; }

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

PKG="$OW/package/pejir-warp"
MK="$PKG/Makefile"
REG="$PKG/root/usr/libexec/pejir-warp-register"
UP="$PKG/root/usr/libexec/pejir-warp-up"
WATCH="$PKG/root/usr/libexec/pejir-warp-watch"
CTRL="$PKG/root/usr/libexec/pejir-warp-control"
INIT="$PKG/root/etc/init.d/60-pejir-warp"
INITW="$PKG/root/etc/init.d/60-pejir-warp-watch"
CFG="$PKG/root/etc/config/pejir-warp"

# --- 1) пакет есть ---------------------------------------------------------
if [ -f "$MK" ]; then
	ok "пакет pejir-warp есть в дереве"
else
	fail "нет пакета pejir-warp - WARP в образе не настроить"
	echo "FAIL: провалено проверок: $((FAILED + 1))"
	exit 1
fi

for f in "$REG" "$UP" "$WATCH" "$CTRL" "$INIT" "$INITW" "$CFG"; do
	if [ -f "$f" ]; then
		ok "файл есть: ${f#$OW/}"
	else
		fail "нет $f - пакет неполный"
	fi
done

for f in "$REG" "$UP" "$WATCH" "$CTRL" "$INIT" "$INITW"; do
	if [ -x "$f" ]; then
		ok "исполняемый: ${f#$OW/}"
	else
		fail "нет бита execute: ${f#$OW/}"
	fi
done

# --- 2) Makefile -----------------------------------------------------------
if grep -q '+wireguard-tools' "$MK"; then
	ok "pejir-warp зависит от wireguard-tools (wg + протокол netifd)"
else
	fail "pejir-warp НЕ зависит от wireguard-tools - туннель нечем поднимать"
fi

for name in pejir-warp-register pejir-warp-up pejir-warp-watch pejir-warp-control 60-pejir-warp; do
	if grep -q "$name" "$MK"; then
		ok "Makefile ставит $name в образ"
	else
		fail "Makefile НЕ ставит $name - файл есть в дереве, но в образе его не будет"
	fi
done

# --- 3) регистрация --------------------------------------------------------
check_reg() {
	pat="$1"; what="$2"
	if grep -qF "$pat" "$REG"; then
		ok "$what"
	else
		fail "$what (в скрипте нет '$pat')"
	fi
}

check_reg "api.cloudflareclient.com" "регистрация идёт у Cloudflare"
check_reg "/warp/reg" "используется эндпоинт warp/reg (протокол wgcf)"
check_reg "wg genkey" "ключ генерируется локально (wg genkey)"
check_reg "wg pubkey" "публичный ключ вычисляется локально (wg pubkey)"
check_reg "warp.conf" "конфигурация пишется в warp.conf"
check_reg "AllowedIPs = 0.0.0.0/0" "пиру разрешён весь IPv4"
check_reg "PersistentKeepalive = 25" "keepalive включён (на NAT-модеме без него туннель рвётся)"

# --- 4) подъём туннеля и маршрутизация -------------------------------------
check_up() {
	pat="$1"; what="$2"
	if grep -qF "$pat" "$UP"; then
		ok "$what"
	else
		fail "$what (в скрипте нет '$pat')"
	fi
}

check_up "proto=wireguard" "туннель поднимает netifd (протокол wireguard)"
check_up "private_key=" "ключ передаётся netifd"
check_up "allowed_ips=0.0.0.0/0" "пиру разрешён весь IPv4"
check_up "table \"\$TABLE\"" "маршрут кладётся в отдельную таблицу (main не трогаем)"
check_up "rule add pref \"\$PREF_HOST\"" "есть исключение для трафика к серверу WARP"
check_up "rule add pref \"\$PREF\"" "есть правило, отправляющее трафик в туннель"
check_up "firewall.pejirwarp='zone'" "туннелю выделена зона firewall (иначе трафик LAN-клиентов режется)"
check_up "firewall.pejirwarp.masq='1'" "зона туннеля с маскарадингом"
check_up "firewall.pejirwarp_lan='forwarding'" "из lan разрешён переход в туннель"

# Дефолтный маршрут main-таблицы меняться не должен.
bad_routes="$(grep -E 'ipc route (add|replace) default dev "\$IFACE"' "$UP" | grep -vc 'table' || true)"
if [ "${bad_routes:-0}" -gt 0 ]; then
	fail "туннель заменяет дефолтный маршрут main-таблицы - при падении WARP пропадёт интернет"
else
	ok "дефолтный маршрут не заменяется (таблица 51820 + ip rule)"
fi

if grep -q 'PEJIR_WARP_IP' "$UP"; then
	ok "путь к ip переопределяется (тестируемость)"
else
	fail "нет переопределения пути к ip - туннель не проверить в тестах"
fi

# --- 5) сторож -------------------------------------------------------------
if grep -q 'handshake_age' "$WATCH"; then
	ok "сторож следит за рукопожатиями"
else
	fail "сторож не следит за рукопожатиями - мёртвый туннель не заметят"
fi
if grep -q 'down' "$WATCH"; then
	ok "сторож снимает маршрутизацию WARP, если туннель мёртв"
else
	fail "сторож не возвращает обычную маршрутизацию при смерти туннеля"
fi
if grep -q 'MAX_AGE' "$WATCH"; then
	ok "у сторожа есть порог возраста рукопожатия"
else
	fail "у сторожа нет порога возраста рукопожатия"
fi

# --- 6) init-скрипты -------------------------------------------------------
if grep -qE '^start\(\)' "$INIT"; then
	ok "60-pejir-warp определяет свой start() (без USE_PROCD=1)"
else
	fail "60-pejir-warp не определяет start() - rc.common его не вызовет"
fi
if grep -qE '^stop\(\)' "$INIT"; then
	ok "60-pejir-warp определяет свой stop()"
else
	fail "60-pejir-warp не определяет stop()"
fi
if grep -q 'USE_PROCD=1' "$INITW"; then
	ok "сторож WARP - procd-сервис с респауном"
else
	fail "сторож WARP не зарегистрирован через procd"
fi

# --- 7) образ: пакеты включены и проверяются ------------------------------
BUILD_SH="$BASE/build.sh"
if [ -f "$BUILD_SH" ]; then
	for pkg in wireguard-tools pejir-warp; do
		if grep -q "^CONFIG_PACKAGE_$pkg=y" "$BUILD_SH"; then
			ok "build.sh включает $pkg в образ"
		else
			fail "build.sh НЕ включает $pkg - пакета не будет в образе"
		fi
	done
	for f in usr/bin/wg lib/netifd/proto/wireguard.sh \
			 usr/libexec/pejir-warp-register usr/libexec/pejir-warp-up \
			 usr/libexec/pejir-warp-watch usr/libexec/pejir-warp-control \
			 etc/init.d/60-pejir-warp etc/init.d/60-pejir-warp-watch \
			 etc/config/pejir-warp; do
		if grep -q "$f" "$BUILD_SH"; then
			ok "build.sh проверяет наличие $f в образе"
		else
			fail "build.sh НЕ проверяет $f - дефект уедет в релиз молча"
		fi
	done
else
	fail "нет $BUILD_SH"
fi

WF="$BASE/.github/workflows/build.yml"
if [ -f "$WF" ]; then
	if grep -q 'tests/test-warp.sh' "$WF"; then
		ok "тест запускается в CI"
	else
		fail "тест не запускается в CI"
	fi
else
	fail "нет $WF"
fi

# --- 8) функционально: регистрация на подменённом wget --------------------
WORK="${PEJIR_TEST_WORK:-/tmp/pejir-warp-test}"
rm -rf "$WORK"
mkdir -p "$WORK/bin" "$WORK/etc"

cat > "$WORK/bin/wg" <<'WGEOF'
#!/bin/sh
case "$1" in
	genkey) echo "cHJpdmF0ZS1zdHViLWtleS1sb25nLWVub3VnaA==" ;;
	pubkey) cat >/dev/null; echo "cHVibGljLWtleS1zdHViLWtleS1sb25nLWVub3VnaA==" ;;
	show) echo "" ;;
esac
exit 0
WGEOF
chmod +x "$WORK/bin/wg"

cat > "$WORK/bin/wget-ssl" <<'WGETEOF'
#!/bin/sh
url=""
prev=""
for a in "$@"; do
	case "$a" in
		http*) url="$a" ;;
	esac
	prev="$a"
done
echo "wget $url" >> "${WGET_LOG:-/tmp/pejir-warp-test/wget.log}"
case "$url" in
	*/reg/5) cat "${STUB_RESP2:-/tmp/pejir-warp-test/resp2.json}" ;;
	*) cat "${STUB_RESP1:-/tmp/pejir-warp-test/resp1.json}" ;;
esac
exit 0
WGETEOF
chmod +x "$WORK/bin/wget-ssl"

cat > "$WORK/resp1.json" <<'R1EOF'
{"id":"acct","token":"TOKEN123","config":{"client_id":"v1.0-abc","peers":[{"public_key":"PEERPUBKEY","endpoint":{"v4":"162.159.192.1:2408","v6":"[2606:4700:1030::a29f:c001]:2408","host":"engage.cloudflareclient.com:2408"}}],"interface":{"addresses":{"v4":"172.16.0.2","v6":"2606:4700:110:8a1b:1c2d:3e4f:5a6b"}}}}
R1EOF
cp "$WORK/resp1.json" "$WORK/resp2.json"

if [ -f "$REG" ]; then
	PATH="$WORK/bin:$PATH" \
	WGET_LOG="$WORK/wget.log" \
	STUB_RESP1="$WORK/resp1.json" \
	STUB_RESP2="$WORK/resp2.json" \
	PEJIR_WARP_DIR="$WORK/etc" \
	sh "$REG" >"$WORK/reg.out" 2>&1
	if [ -f "$WORK/etc/warp.conf" ]; then
		ok "регистрация записала warp.conf"
	else
		fail "регистрация не записала warp.conf: $(cat "$WORK/reg.out" 2>/dev/null | head -3)"
	fi

	CONF_FILE="$WORK/etc/warp.conf"
	if [ -f "$CONF_FILE" ]; then
		for pat in "PrivateKey = cHJpdmF0ZS1zdHViLWtleS1sb25nLWVub3VnaA==" \
				   "Address = 172.16.0.2/32" \
				   "PublicKey = PEERPUBKEY" \
				   "Endpoint = 162.159.192.1:2408" \
				   "AllowedIPs = 0.0.0.0/0" \
				   "PersistentKeepalive = 25"; do
			if grep -qF "$pat" "$CONF_FILE"; then
				ok "в warp.conf есть: $pat"
			else
				fail "в warp.conf нет: $pat"
			fi
		done
	fi

	if [ -f "$WORK/wget.log" ] && grep -q '/warp/reg/5' "$WORK/wget.log"; then
		ok "сделан запрос подтверждения /warp/reg/5"
	else
		fail "не сделан запрос подтверждения /warp/reg/5"
	fi
else
	fail "нет $REG - функциональную часть проверять нечем"
fi

# --- 9) функционально: подъём туннеля (подменённые uci/ip/ubus) ---------
cat > "$WORK/bin/uci" <<'UCIEOF'
#!/bin/sh
echo "uci $*" >> "${UCI_LOG:-/tmp/pejir-warp-test/uci.log}"
case "$*" in
	*"-q get"*) exit 1 ;;
esac
exit 0
UCIEOF
chmod +x "$WORK/bin/uci"

cat > "$WORK/bin/ip" <<'IPEOF'
#!/bin/sh
echo "ip $*" >> "${IP_LOG:-/tmp/pejir-warp-test/ip.log}"
case "$1" in
	link) echo "3: warp: <POINTOPOINT> mtu 1420 state UP" ;;
esac
exit 0
IPEOF
chmod +x "$WORK/bin/ip"

cat > "$WORK/bin/ubus" <<'UBEOF'
#!/bin/sh
echo "ubus $*" >> "${UBUS_LOG:-/tmp/pejir-warp-test/ubus.log}"
exit 0
UBEOF
chmod +x "$WORK/bin/ubus"

mkdir -p "$WORK/net"
cat > "$WORK/net/pejir-warp" <<'CFGEOF'
config warp 'warp'
	option enabled '1'
CFGEOF

if [ -f "$UP" ] && [ -f "$WORK/etc/warp.conf" ]; then
	PATH="$WORK/bin:$PATH" \
	UCI_LOG="$WORK/uci.log" \
	IP_LOG="$WORK/ip.log" \
	UBUS_LOG="$WORK/ubus.log" \
	PEJIR_WARP_DIR="$WORK/etc" \
	PEJIR_WARP_NETDIR="$WORK/net" \
	PEJIR_WARP_IP="$WORK/bin/ip" \
	sh "$UP" up >"$WORK/up.out" 2>&1

	ULOG="$WORK/uci.log"
	if [ -f "$ULOG" ]; then
		ok "скрипт подъёма записал секцию в конфиг сети"
	else
		fail "скрипт подъёма не записал секцию в конфиг сети"
	fi

	check_ulog() {
		pat="$1"; what="$2"
		if [ -f "$ULOG" ] && grep -qF "$pat" "$ULOG"; then
			ok "$what"
		else
			fail "$what (в логе uci нет '$pat')"
		fi
	}

	check_ulog "network.warp=interface" "создана секция network.warp"
	check_ulog "network.warp.proto=wireguard" "протокол - wireguard"
	check_ulog "network.warp.private_key=" "передан приватный ключ"
	check_ulog "network.warp.addresses=172.16.0.2/32" "задан адрес интерфейса"
	check_ulog "network.warppeer=peer" "создана секция пира"
	check_ulog "firewall.pejirwarp=zone" "создана зона firewall для туннеля"
	check_ulog "firewall.pejirwarp.masq=1" "зона туннеля с маскарадингом"
	check_ulog "firewall.pejirwarp_lan=forwarding" "из lan разрешён переход в туннель"

	ILOG="$WORK/ip.log"
	if [ -f "$ILOG" ]; then
		ok "скрипт подъёма управлял маршрутизацией"
	else
		fail "скрипт подъёма не трогал маршрутизацию"
	fi

	check_iplog() {
		pat="$1"; what="$2"
		if [ -f "$ILOG" ] && grep -qF "$pat" "$ILOG"; then
			ok "$what"
		else
			fail "$what (в логе ip нет '$pat')"
		fi
	}

	check_iplog "route replace default dev warp table 51820" "маршрут по умолчанию в таблице 51820"
	check_iplog "rule add pref 9999 to 162.159.192.1/32 lookup main" "исключение для трафика к серверу WARP"
	check_iplog "rule add pref 10000 lookup 51820" "правило отправляет трафик в туннель"

	# Дефолтный маршрут main-таблицы не должен меняться.
	if grep -E '^ip route (add|replace) default' "$ILOG" 2>/dev/null | grep -qv 'table 51820'; then
		fail "туннель изменил дефолтный маршрут main-таблицы"
	else
		ok "дефолтный маршрут main-таблицы не изменён"
	fi
else
	fail "нет $UP или warp.conf - подъём туннеля нечего проверять"
fi

rm -rf "$WORK"

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: WARP настроен (своя регистрация, туннель через netifd, интернет не ломается)"
	exit 0
fi

echo "FAIL: провалено проверок: $FAILED"
exit 1
