#!/bin/sh
# Тест: интерфейс IPv6 над LTE (network.lte6).
#
# ЧТО ЛОВИТ (релиз .127).
#   В .125/.126 helper pejir-lte-ipv6 определял наличие IPv6 у оператора
#   по полю ext_ipv6 в данных модема. Так нельзя: не все операторы отдают
#   IPv6 в AT-ответах. У A1 BY модем по AT отдаёт только IPv4
#   (AT+CGPADDR / AT+CGCONTRDP), а глобальный адрес приходит по DHCPv6
#   прямо на интерфейс LTE (префикс 2a00:1760::/64). Helper видел
#   ext_ipv6 = "--", удалял network.lte6 - и LTE оставался без IPv6,
#   хотя оператор его выдаёт (в журнале: odhcp6c получил
#   2a00:1760:1:ec17::/64, а через секунду секция была удалена).
#
#   Теперь IPv6 определяется по трём источникам: глобальный адрес на
#   устройстве LTE, адрес, известный netifd, и ext_ipv6 из AT-отчёта.
#   Секция lte6 создаётся при подъёме LTE (иначе DHCPv6 некуда слать),
#   живёт, пока IPv6 есть, и удаляется, если адрес не пришёл за окно
#   проверки или LTE упал.
#
# На старом дереве тест падает: helper'а с новой логикой нет.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

LTE="$TREE/package/pejir-lte-base"
MODEM="$TREE/package/modeminfo"

HELPER="$LTE/root/usr/libexec/pejir-lte-ipv6"
INIT="$LTE/root/etc/init.d/47-pejir-lte"
DEFAULTS="$LTE/root/etc/uci-defaults/40-pejir-lte"
CACHE="$MODEM/root/etc/init.d/pejir-modem-cache"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

for f in "$HELPER" "$INIT" "$DEFAULTS" "$CACHE"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 1) helper есть и исполняемый -----------------------------------------
if [ -x "$HELPER" ]; then
	ok "helper pejir-lte-ipv6 на месте и исполняемый"
else
	fail "helper pejir-lte-ipv6 отсутствует или не исполняемый"
fi

# --- 2) init-скрипт и uci-defaults не создают lte6 сами --------------------
if grep -q 'uci set network\.lte6=' "$INIT"; then
	fail "init-скрипт всё ещё создаёт network.lte6 - секцией владеет helper"
else
	ok "init-скрипт не создаёт network.lte6 (секцией владеет helper)"
fi

if grep -q "uci set network\.lte6=interface" "$DEFAULTS"; then
	fail "uci-defaults всё ещё создают network.lte6 с протоколом dhcpv6"
else
	ok "uci-defaults не создают network.lte6"
fi

# --- 3) демон вызывает helper после сбора данных ---------------------------
if grep -q 'pejir-lte-ipv6' "$CACHE"; then
	ok "демон pejir-modem-cache вызывает helper pejir-lte-ipv6"
else
	fail "демон pejir-modem-cache не вызывает helper - состояние lte6 не обновляется"
fi

# --- 4) helper смотрит не только в отчёт модема ----------------------------
for pat in 'ip -6 -o addr show' 'network.interface.$IFACE' 'ext_ipv6'; do
	if grep -qF "$pat" "$HELPER"; then
		ok "helper использует источник IPv6: $pat"
	else
		fail "helper не использует источник IPv6: $pat"
	fi
done

# --- 5) поведение helper'а (заглушки uci/ubus/ip) --------------------------
TMP="$(mktemp -d 2>/dev/null || echo /tmp/lte6test.$$)"
mkdir -p "$TMP/bin"
trap 'rm -rf "$TMP"' EXIT INT TERM

cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
# Заглушка uci: конфиг лежит в файле "key=value" (STUB_CFG).
LOG="$STUB_LOG"
CFG="$STUB_CFG"
echo "uci $*" >> "$LOG"
set -- $(for a in "$@"; do [ "$a" = "-q" ] || printf '%s ' "$a"; done)
cmd="$1"
shift
case "$cmd" in
get)
	key="$1"
	line="$(grep -m1 "^$key=" "$CFG" 2>/dev/null)"
	[ -n "$line" ] || exit 1
	echo "${line#*=}"
	;;
set)
	arg="$1"
	key="${arg%%=*}"
	val="${arg#*=}"
	if grep -q "^$key=" "$CFG" 2>/dev/null; then
		sed -i "s|^$key=.*|$key=$val|" "$CFG"
	else
		echo "$key=$val" >> "$CFG"
	fi
	;;
delete)
	key="$1"
	grep -v "^$key\(\.\|=\)" "$CFG" > "$CFG.new" 2>/dev/null
	mv -f "$CFG.new" "$CFG"
	;;
commit)
	;;
esac
exit 0
STUB

cat > "$TMP/bin/ubus" <<'STUB'
#!/bin/sh
# Заглушка ubus: lte поднят (STUB_LTE_UP), у lte6 есть адрес (STUB_LTE6_IPV6).
echo "ubus $*" >> "$STUB_LOG"
case "$*" in
	*"network.interface.lte status"*)
		if [ -f "$STUB_LTE_UP" ]; then
			echo '{"up":true,"uptime":10,"ipv4-address":[]}'
		else
			echo '{"up":false}'
		fi
		;;
	*"network.interface.lte6 status"*)
		[ -f "$STUB_LTE6_IPV6" ] && echo '{"up":true,"ipv6-address":[{"address":"2a00:1760:1:ec17::1","mask":64}]}'
		;;
esac
exit 0
STUB

cat > "$TMP/bin/ip" <<'STUB'
#!/bin/sh
# Заглушка ip: глобальный IPv6 на устройстве LTE (STUB_DEV_IPV6),
# IPv4 на устройстве LTE (STUB_DEV_IPV4).
case "$*" in
	*-6*scope*global*)
		[ -f "$STUB_DEV_IPV6" ] && echo "2: eth1    inet6 2a00:1760:1:ec17::20c:29ff:fea3:9b6d/64 scope global"
		;;
	*-4*)
		[ -f "$STUB_DEV_IPV4" ] && echo "2: eth1    inet 192.168.0.100/24 brd 192.168.0.255 scope global eth1"
		;;
esac
exit 0
STUB

chmod +x "$TMP/bin/uci" "$TMP/bin/ubus" "$TMP/bin/ip"

run_helper() {
	PATH="$TMP/bin:$PATH" \
	STUB_LOG="$TMP/log" \
	STUB_CFG="$TMP/cfg" \
	STUB_LTE_UP="$TMP/lte_up" \
	STUB_LTE6_IPV6="$TMP/lte6_ipv6" \
	STUB_DEV_IPV6="$TMP/dev_ipv6" \
	STUB_DEV_IPV4="$TMP/dev_ipv4" \
	PEJIR_MODEM_JSON="$TMP/modem.json" \
	PEJIR_LTE6_STATE="$TMP/state" \
	PEJIR_LTE6_PROBE_WINDOW=180 \
	PEJIR_LTE6_RETRY=1800 \
	"$HELPER" >/dev/null 2>&1
}

reloads() {
	c="$(grep -c 'ubus call network reload' "$TMP/log" 2>/dev/null || true)"
	[ -n "$c" ] || c=0
	echo "$c"
}

reset_env() {
	: > "$TMP/cfg"
	: > "$TMP/log"
	rm -f "$TMP/lte_up" "$TMP/lte6_ipv6" "$TMP/dev_ipv6" "$TMP/dev_ipv4" "$TMP/state"
}

# --- Сценарий A: IPv6 есть на интерфейсе - секция создаётся ----------------
reset_env
echo 'network.lte.device=eth1' >> "$TMP/cfg"
touch "$TMP/lte_up" "$TMP/dev_ipv6" "$TMP/dev_ipv4"
printf '{ "modem" : [ { "ext_ipv6" : "--" } ] }\n' > "$TMP/modem.json"
run_helper
if grep -q '^network\.lte6=interface$' "$TMP/cfg" &&
   grep -q '^network\.lte6\.proto=dhcpv6$' "$TMP/cfg" &&
   grep -q '^network\.lte6\.device=eth1$' "$TMP/cfg"; then
	ok "IPv6 на интерфейсе LTE - network.lte6 создан с протоколом dhcpv6"
else
	fail "IPv6 на интерфейсе LTE, а network.lte6 не создан как надо"
fi

# --- Сценарий B: AT-отчёт модема без IPv6, но есть глобальный адрес -------
# Ровно случай A1 BY: ext_ipv6 = "--", адрес пришёл по DHCPv6.
reset_env
echo 'network.lte.device=eth1' >> "$TMP/cfg"
touch "$TMP/lte_up" "$TMP/dev_ipv4"
printf '{ "modem" : [ { "ext_ipv6" : "--" } ] }\n' > "$TMP/modem.json"
run_helper
if grep -q '^network\.lte6=interface$' "$TMP/cfg"; then
	ok "ext_ipv6 = \"--\", но LTE поднят: секция lte6 запрошена (IPv6 могут дать по DHCPv6)"
else
	fail "секция lte6 не создана - операторский IPv6 по DHCPv6 достанется только если его попросить"
fi

# --- Сценарий C: IPv6 нет нигде - секция НЕ удаляется сразу -----------------
reset_env
echo 'network.lte.device=eth1' >> "$TMP/cfg"
echo 'network.lte6=interface' >> "$TMP/cfg"
echo 'network.lte6.proto=dhcpv6' >> "$TMP/cfg"
touch "$TMP/lte_up" "$TMP/dev_ipv4"
printf '{ "modem" : [ { "ext_ipv6" : "--" } ] }\n' > "$TMP/modem.json"
run_helper
if grep -q '^network\.lte6' "$TMP/cfg"; then
	ok "IPv6 пока не видно - секция lte6 не удаляется мгновенно (ждём окно проверки)"
else
	fail "секция lte6 удалена сразу - IPv6 от оператора ещё может прийти по DHCPv6"
fi

# --- Сценарий D: окно проверки истекло - секция удаляется -------------------
reset_env
echo 'network.lte.device=eth1' >> "$TMP/cfg"
echo 'network.lte6=interface' >> "$TMP/cfg"
echo 'network.lte6.proto=dhcpv6' >> "$TMP/cfg"
touch "$TMP/lte_up" "$TMP/dev_ipv4"
printf '{ "modem" : [ { "ext_ipv6" : "--" } ] }\n' > "$TMP/modem.json"
printf 'lte_up=1\nprobe_since=%s\n' "$(( $(date +%s) - 1000 ))" > "$TMP/state"
run_helper
if ! grep -q '^network\.lte6' "$TMP/cfg"; then
	ok "IPv6 не пришёл за окно проверки - секция lte6 удалена (odhcp6c не мутит журнал)"
else
	fail "IPv6 не пришёл, а секция lte6 осталась - odhcp6c продолжит мутить журнал"
fi

if [ "$(reloads)" -ge 1 ]; then
	ok "после правки конфигурации netifd перечитал её (ubus call network reload)"
else
	fail "после правки конфигурации netifd не перечитал её - интерфейс не переключится"
fi

# --- Сценарий E: LTE упал - секция убирается --------------------------------
reset_env
echo 'network.lte.device=eth1' >> "$TMP/cfg"
echo 'network.lte6=interface' >> "$TMP/cfg"
echo 'network.lte6.proto=dhcpv6' >> "$TMP/cfg"
touch "$TMP/dev_ipv4"
printf 'lte_up=1\nprobe_since=0\n' > "$TMP/state"
run_helper
if ! grep -q '^network\.lte6' "$TMP/cfg"; then
	ok "LTE упал - секция lte6 удалена (odhcp6c не должен работать без интерфейса)"
else
	fail "LTE упал, а секция lte6 осталась - odhcp6c будет мутить журнал"
fi

# --- Сценарий F: IPv6 в отчёте модема (оператор отдаёт в AT) ---------------
reset_env
echo 'network.lte.device=eth1' >> "$TMP/cfg"
touch "$TMP/lte_up" "$TMP/dev_ipv4"
printf '{ "modem" : [ { "ext_ipv6" : "2a00:1450:4001:80f::200e" } ] }\n' > "$TMP/modem.json"
run_helper
if grep -q '^network\.lte6=interface$' "$TMP/cfg" &&
   grep -q '^network\.lte6\.proto=dhcpv6$' "$TMP/cfg"; then
	ok "IPv6 в отчёте модема - network.lte6 создан с протоколом dhcpv6"
else
	fail "IPv6 в отчёте модема, а network.lte6 не создан как надо"
fi

# --- Сценарий G: повторный запуск ничего не меняет -------------------------
before="$(reloads)"
run_helper
after="$(reloads)"
if [ "$before" = "$after" ]; then
	ok "повторный запуск helper ничего не меняет (лишних перезагрузок нет)"
else
	fail "helper перезагружает netifd при каждом запуске ($before -> $after)"
fi

if [ "$FAILED" = "0" ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi

echo "ИТОГ: провалено проверок: $FAILED"
exit 1