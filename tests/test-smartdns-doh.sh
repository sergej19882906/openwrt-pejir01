#!/bin/sh
# Тест зашифрованного DNS (DoT/DoH) через SmartDNS - патч 0279.
#
# ЗАЧЕМ: пользователь попросил DoT и DoH в образе, включённые сразу.
# В OpenWrt 25.12 в фиде packages есть net/smartdns (48.5), он умеет
# DNS-over-TLS и DNS-over-HTTPS и умеет переводить dnsmasq на себя
# (init-скрипт smartdns ставит dnsmasq server 127.0.0.1#6053 и
# noresolv=1). Но в образе его не было, а умолчания /etc/config/smartdns
# в пакете - "enabled 0", то есть выключено.
#
# ЧТО ПРОВЕРЯЕМ:
#   * пакет pejir-dns есть в дереве и ставит в образ свои файлы;
#   * умолчания SmartDNS: DoT+DoH к Cloudflare, Яндекс - резерв;
#   * dnsmasq перенаправляется на SmartDNS (127.0.0.1#6053);
#   * SmartDNS не берёт открытые DNS-серверы оператора (иначе DoT/DoH
#     не работает: открытые серверы отвечают быстрее);
#   * сторож возвращает обычный DNS, если SmartDNS не поднялся;
#   * build.sh включает smartdns и luci-app-smartdns в образ и проверяет
#     их наличие в собранном образе;
#   * функционально: скрипт настройки на подменённом uci выставляет
#     ровно те значения, которые нужны.

set -u

BASE="$(cd "$(dirname "$0")/.." && pwd)"
OW="${OW_TEST:-${OPENWRT_TREE:-/workspace/ow-test}}"
[ -d "$OW" ] || { echo "FAIL: нет дерева OpenWrt $OW (задайте OW_TEST)"; exit 1; }

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

PKG="$OW/package/pejir-dns"
MK="$PKG/Makefile"
SETUP="$PKG/root/usr/libexec/pejir-dns-setup"
WATCH="$PKG/root/usr/libexec/pejir-dns-watch"
INIT="$PKG/root/etc/init.d/50-pejir-dns"
INITW="$PKG/root/etc/init.d/50-pejir-dns-watch"
RESOLV="$PKG/root/etc/pejir-dns/resolv.conf"

# --- 1) пакет есть ---------------------------------------------------------
if [ -f "$MK" ]; then
	ok "пакет pejir-dns есть в дереве"
else
	fail "нет пакета pejir-dns - зашифрованного DNS в образе не будет"
	echo "FAIL: провалено проверок: $((FAILED + 1))"
	exit 1
fi

for f in "$SETUP" "$WATCH" "$INIT" "$INITW" "$RESOLV"; do
	if [ -f "$f" ]; then
		ok "файл есть: ${f#$OW/}"
	else
		fail "нет $f - пакет неполный, в образе ничего не будет работать"
	fi
done

for f in "$SETUP" "$WATCH" "$INIT" "$INITW"; do
	if [ -x "$f" ]; then
		ok "исполняемый: ${f#$OW/}"
	else
		fail "нет бита execute: ${f#$OW/}"
	fi
done

# --- 2) Makefile ------------------------------------------------------------
if grep -q '+smartdns' "$MK"; then
	ok "Makefile pejir-dns зависит от smartdns"
else
	fail "Makefile pejir-dns НЕ зависит от smartdns - резолвера в образе не будет"
fi

for name in pejir-dns-setup pejir-dns-watch 50-pejir-dns 50-pejir-dns-watch; do
	if grep -q "$name" "$MK"; then
		ok "Makefile ставит $name в образ"
	else
		fail "Makefile НЕ ставит $name - файл есть в дереве, но в образе его не будет"
	fi
done

# --- 3) умолчания DoT/DoH ---------------------------------------------------
check_setup() {
	pat="$1"; what="$2"
	if grep -qF "$pat" "$SETUP"; then
		ok "$what"
	else
		fail "$what (в скрипте нет '$pat')"
	fi
}

check_setup "smartdns.pejir_cf_dot" "есть сервер Cloudflare DoT"
check_setup "smartdns.pejir_cf_dot.type='tls'" "Cloudflare DoT - тип tls"
check_setup "smartdns.pejir_cf_dot.ip='1.1.1.1'" "Cloudflare DoT - адрес 1.1.1.1"
check_setup "smartdns.pejir_cf_dot.port='853'" "Cloudflare DoT - порт 853"
if grep -qF "smartdns.pejir_cf_dot.host_name='cloudflare-dns.com'" "$SETUP"; then
	ok "Cloudflare DoT - SNI cloudflare-dns.com"
else
	fail "Cloudflare DoT - нет SNI cloudflare-dns.com (сертификат не проверить)"
fi
check_setup "smartdns.pejir_cf_doh" "есть сервер Cloudflare DoH"
check_setup "smartdns.pejir_cf_doh.type='https'" "Cloudflare DoH - тип https"
check_setup "smartdns.pejir_cf_doh.ip='https://1.1.1.1/dns-query'" "Cloudflare DoH - адрес с путём /dns-query"
check_setup "smartdns.pejir_cf_doh.tls_host_verify='cloudflare-dns.com'" "Cloudflare DoH - проверка сертификата"
check_setup "smartdns.pejir_cf_doh.http_host='cloudflare-dns.com'" "Cloudflare DoH - заголовок Host"
check_setup "smartdns.pejir_ya_dot" "есть сервер Яндекс DoT (резерв)"
check_setup "smartdns.pejir_ya_dot.ip='77.88.8.8'" "Яндекс DoT - адрес 77.88.8.8"
check_setup "smartdns.pejir_ya_dot.host_name='common.dot.dns.yandex.net'" "Яндекс DoT - SNI common.dot.dns.yandex.net"
check_setup "smartdns.pejir_ya_doh" "есть сервер Яндекс DoH (резерв)"
check_setup "smartdns.pejir_ya_doh.ip='https://77.88.8.8/dns-query'" "Яндекс DoH - адрес с путём /dns-query"
check_setup "smartdns.pejir_ya_doh.fallback='1'" "Яндекс - в резерве (fallback)"

check_setup "enabled='1'" "SmartDNS включён по умолчанию"
check_setup "port=\"\$SMARTDNS_PORT\"" "SmartDNS слушает нестандартный порт (6053)"
check_setup "auto_set_dnsmasq='1'" "SmartDNS сам переводит dnsmasq на себя"

# --- 4) dnsmasq -> SmartDNS и без открытых серверов -------------------------
if grep -qF '127.0.0.1#$SMARTDNS_PORT' "$SETUP"; then
	ok "dnsmasq перенаправляется на 127.0.0.1:6053"
else
	fail "dnsmasq не перенаправляется на SmartDNS"
fi
if grep -qF "noresolv='1'" "$SETUP"; then
	ok "dnsmasq не берёт DNS из resolv-файла"
else
	fail "dnsmasq продолжает брать DNS оператора мимо SmartDNS"
fi
if grep -qF 'resolvfile="$EMPTY_RESOLV"' "$SETUP"; then
	ok "SmartDNS не получает открытые серверы оператора (отдельный пустой resolv-файл)"
else
	fail "SmartDNS получает открытые серверы оператора - DoT/DoH отвечают быстрее и не используются"
fi
if [ -f "$RESOLV" ]; then
	ok "пустой resolv-файл для SmartDNS есть в пакете"
else
	fail "нет пустого resolv-файла для SmartDNS"
fi

# --- 5) сторож --------------------------------------------------------------
if grep -q 'restore_dnsmasq_plain' "$WATCH"; then
	ok "сторож умеет возвращать обычные DNS-серверы"
else
	fail "сторож не возвращает обычные DNS - при падении SmartDNS пропадёт DNS"
fi
if grep -q '/etc/init.d/dnsmasq restart' "$WATCH"; then
	ok "сторож перезапускает dnsmasq после смены серверов"
else
	fail "сторож меняет настройки dnsmasq, но не перезапускает его"
fi
if grep -q 'pidof smartdns' "$WATCH"; then
	ok "сторож проверяет, что SmartDNS жив"
else
	fail "сторож не проверяет состояние SmartDNS"
fi

# --- 6) порядок запуска -----------------------------------------------------
if grep -qE '^START=1[0-9]' "$INIT"; then
	ok "init-скрипт pejir-dns стартует раньше dnsmasq/smartdns (START<19)"
else
	fail "init-скрипт pejir-dns стартует слишком поздно - конфиг не успеет"
fi
if grep -q 'pejir-dns-setup' "$INIT"; then
	ok "init-скрипт вызывает pejir-dns-setup"
else
	fail "init-скрипт не вызывает pejir-dns-setup"
fi

# --- 7) образ: пакеты включены и проверяются --------------------------------
BUILD_SH="$BASE/build.sh"
if [ -f "$BUILD_SH" ]; then
	for pkg in smartdns luci-app-smartdns pejir-dns; do
		if grep -q "^CONFIG_PACKAGE_$pkg=y" "$BUILD_SH"; then
			ok "build.sh включает $pkg в образ"
		else
			fail "build.sh НЕ включает $pkg - пакета не будет в образе"
		fi
	done
	for f in usr/sbin/smartdns etc/config/smartdns etc/init.d/50-pejir-dns usr/libexec/pejir-dns-setup; do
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
	if grep -q 'tests/test-smartdns-doh.sh' "$WF"; then
		ok "тест запускается в CI"
	else
		fail "тест не запускается в CI"
	fi
else
	fail "нет $WF"
fi

# --- 8) функционально: подменённый uci --------------------------------------
WORK="${PEJIR_TEST_WORK:-/tmp/pejir-smartdns-test}"
rm -rf "$WORK"
mkdir -p "$WORK/bin" "$WORK/etc"

cat > "$WORK/bin/uci" <<'UCIEOF'
#!/bin/sh
# Подмена uci: show/get отдают пустоту, set/delete/add_list/commit пишутся в лог.
LOG="${UCI_LOG:-/tmp/pejir-smartdns-test/uci.log}"
[ "$1" = "-q" ] && shift
cmd="$1"; shift
case "$cmd" in
	show) printf 'smartdns.smartdns=smartdns\n' ;;
	get)  : ;;
	set|delete|add_list) echo "$cmd $*" >> "$LOG" ;;
	commit) echo "commit $*" >> "$LOG" ;;
esac
exit 0
UCIEOF
chmod +x "$WORK/bin/uci"

if [ -f "$SETUP" ]; then
	PATH="$WORK/bin:$PATH" UCI_LOG="$WORK/uci.log" \
	PEJIR_DNS_DIR="$WORK/etc" sh "$SETUP" >/dev/null 2>&1
	LOG="$WORK/uci.log"
	if [ -f "$LOG" ]; then
		ok "скрипт настройки отработал и записал изменения в uci"
	else
		fail "скрипт настройки не записал изменения в uci"
	fi

	check_log() {
		pat="$1"; what="$2"
		if [ -f "$LOG" ] && grep -qF "$pat" "$LOG"; then
			ok "$what"
		else
			fail "$what (в логе uci нет '$pat')"
		fi
	}

	check_log "set smartdns.smartdns.enabled=1" "SmartDNS включён"
	check_log "set smartdns.smartdns.port=6053" "порт SmartDNS 6053"
	check_log "set smartdns.smartdns.auto_set_dnsmasq=1" "auto_set_dnsmasq включён"
	check_log "set smartdns.pejir_cf_dot.type=tls" "Cloudflare DoT создан"
	check_log "set smartdns.pejir_cf_dot.ip=1.1.1.1" "Cloudflare DoT - адрес"
	check_log "set smartdns.pejir_cf_doh.type=https" "Cloudflare DoH создан"
	check_log "set smartdns.pejir_cf_doh.ip=https://1.1.1.1/dns-query" "Cloudflare DoH - адрес с путём"
	check_log "set smartdns.pejir_ya_dot.ip=77.88.8.8" "Яндекс DoT создан"
	check_log "set smartdns.pejir_ya_doh.fallback=1" "Яндекс DoH - резерв"
	check_log "add_list dhcp.@dnsmasq[0].server=127.0.0.1#6053" "dnsmasq смотрит в SmartDNS"
	check_log "set dhcp.@dnsmasq[0].noresolv=1" "dnsmasq без resolv-файла"
	check_log "set dhcp.@dnsmasq[0].resolvfile=$WORK/etc/resolv.conf" "SmartDNS без открытых серверов оператора"
	check_log "commit smartdns" "конфигурация SmartDNS сохранена"
	check_log "commit dhcp" "конфигурация dnsmasq сохранена"
else
	fail "нет $SETUP - функциональную часть проверять нечем"
fi

rm -rf "$WORK"

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: DoT/DoH настроены (Cloudflare + резерв Яндекс), dnsmasq перенаправлен на SmartDNS"
	exit 0
fi

echo "FAIL: провалено проверок: $FAILED"
exit 1
