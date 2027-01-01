#!/bin/sh
# Тест: интерфейс IPv6 над LTE (network.lte6) живёт только когда оператор
# реально выдал модему IPv6.
#
# ЧТО ЛОВИТ.
#   Интерфейс network.lte6 с протоколом dhcpv6 без IPv6 у оператора даёт
#   постоянный мусор в журнале:
#       daemon.notice netifd: lte6 (3976): cat: write error: Broken pipe
#   netifd запускает odhcp6c, тот не получает адреса и через 120 секунд
#   завершается; при завершении закрывается канал netifd, а в
#   /lib/netifd/dhcpv6.script есть "cat /proc/.../hop_limit" - cat пишет
#   в закрытый канал. Сообщение повторяется раз в несколько минут весь
#   день, хотя LTE полностью рабочий.
#
# На старом дереве тест падает: helper'а pejir-lte-ipv6 нет, init-скрипт
# и uci-defaults сами создают network.lte6 с протоколом dhcpv6, а демон
# pejir-modem-cache никто не дёргает после сбора данных.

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
	fail "helper pejir-lte-ipv6 отсутствует или не исполняемый - интерфейс lte6 будет мутить журнал"
fi

# --- 2) init-скрипт и uci-defaults больше не создают lte6 ----------------
if grep -q 'uci set network\.lte6=' "$INIT"; then
	fail "init-скрипт всё ещё создаёт network.lte6 - odhcp6c будет перезапускаться впустую"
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

# --- 4) поведение helper'а (заглушки uci/ubus) ----------------------------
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
echo "ubus $*" >> "$STUB_LOG"
exit 0
STUB

chmod +x "$TMP/bin/uci" "$TMP/bin/ubus"

# Запуск helper'а с заглушками.
run_helper() {
	PATH="$TMP/bin:$PATH" \
	STUB_LOG="$TMP/log" \
	STUB_CFG="$TMP/cfg" \
	PEJIR_MODEM_JSON="$TMP/modem.json" \
	"$HELPER" >/dev/null 2>&1
}

reloads() {
	c="$(grep -c 'ubus call network reload' "$TMP/log" 2>/dev/null || true)"
	[ -n "$c" ] || c=0
	echo "$c"
}

# Случай A: данных модема нет - ничего не меняем.
: > "$TMP/cfg"
: > "$TMP/log"
echo 'network.lte6=interface' >> "$TMP/cfg"
echo 'network.lte6.proto=dhcpv6' >> "$TMP/cfg"
echo 'network.lte.device=eth1' >> "$TMP/cfg"
rm -f "$TMP/modem.json"
run_helper
if grep -q '^network\.lte6' "$TMP/cfg" && [ "$(reloads)" = "0" ]; then
	ok "без данных модема helper ничего не меняет"
else
	fail "без данных модема helper полез менять конфигурацию"
fi

# Случай B: оператор IPv6 не выдал - секция lte6 удаляется.
: > "$TMP/log"
printf '{ "modem" : [ { "ext_ipv6" : "--" } ] }\n' > "$TMP/modem.json"
run_helper
if ! grep -q '^network\.lte6' "$TMP/cfg"; then
	ok "IPv6 у оператора нет - секция network.lte6 удалена"
else
	fail "IPv6 у оператора нет, а секция network.lte6 осталась - odhcp6c продолжит мутить журнал"
fi

if [ "$(reloads)" -ge 1 ]; then
	ok "после правки конфигурации netifd перечитал её (ubus call network reload)"
else
	fail "после правки конфигурации netifd не перечитал её - интерфейс не переключится"
fi

# Случай C: оператор выдал IPv6 - секция lte6 создаётся с dhcpv6.
: > "$TMP/cfg"
: > "$TMP/log"
echo 'network.lte.device=eth1' >> "$TMP/cfg"
printf '{ "modem" : [ { "ext_ipv6" : "2a00:1450:4001:80f::200e" } ] }\n' > "$TMP/modem.json"
run_helper
if grep -q '^network\.lte6=interface$' "$TMP/cfg" &&
   grep -q '^network\.lte6\.proto=dhcpv6$' "$TMP/cfg" &&
   grep -q '^network\.lte6\.device=eth1$' "$TMP/cfg"; then
	ok "IPv6 у оператора есть - network.lte6 создан с протоколом dhcpv6"
else
	fail "IPv6 у оператора есть, а network.lte6 не создан как надо"
fi

# Случай D: повторный запуск ничего не меняет (нет второй перезагрузки).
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