#!/bin/sh
# Тест: модем просит у оператора двухстековый PDP-контекст (IPv4+IPv6).
#
# ЧТО ЛОВИТ.
#   Порт всегда просил у модема контекст только IPv4:
#       AT+CGDCONT=1,"IP","internet"
#       AT+ZECMCALL=1,internet
#   Оператор IPv6 выдаёт, но модем IPv6 не получала (в JSON состояния
#   модема поле ext_ipv6 было "--"). Интерфейс network.lte6 с протоколом
#   dhcpv6 каждые две минуты перезапускал odhcp6c, и в журнал падало
#       netifd: lte6 (3976): cat: write error: Broken pipe
#   Сток Perenio тип PDP выбирал как IPv4v6 (get_pdp_type: 1 - IPv4,
#   2 - IPv6, 3 - IPv4v6), то есть модем умеет и IPv4, и IPv6 сразу.
#
#   Отдельная проверка: если оператор двухстековый контекст не даёт,
#   PDP-контекст не поднимается вовсе - тогда init-скрипт обязан
#   откатиться на IPv4, иначе интернета не будет.
#
# На старом дереве тест падает: умолчание - IP, в AT+ZECMCALL нет типа
#   PDP, отката на IPv4 в init-скрипте нет.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

LTE="$TREE/package/pejir-lte-base"
APN="$LTE/root/usr/libexec/pejir-lte-apn"
INIT="$LTE/root/etc/init.d/47-pejir-lte"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

for f in "$APN" "$INIT"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- заглушка uci ---------------------------------------------------------
TMP="$(mktemp -d 2>/dev/null || echo /tmp/ltepdptype.$$)"
mkdir -p "$TMP/bin"
trap 'rm -rf "$TMP"' EXIT INT TERM

cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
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
	key="$1"
	val="$2"
	if grep -q "^$key=" "$CFG" 2>/dev/null; then
		sed -i "s|^$key=.*|$key=$val|" "$CFG"
	else
		echo "$key=$val" >> "$CFG"
	fi
	;;
esac
exit 0
STUB

chmod +x "$TMP/bin/uci"

run_apn() {
	PATH="$TMP/bin:$PATH" \
	STUB_LOG="$TMP/log" \
	STUB_CFG="$TMP/cfg" \
	"$APN" 2>/dev/null
}

# --- 1) умолчание - двухстековый контекст ---------------------------------
: > "$TMP/cfg"
: > "$TMP/log"
echo 'network.lte.apn=internet' >> "$TMP/cfg"
out="$(run_apn)"

case "$out" in
*'AT+CGDCONT=1,"IPV4V6","internet"'*) ok "по умолчанию просим PDP-тип IPV4V6" ;;
*) fail "по умолчанию PDP-тип не IPV4V6 (получено: $(echo "$out" | tr '\n' ' '))" ;;
esac

case "$out" in
*'AT+ZECMCALL=1,internet,3'*) ok "в AT+ZECMCALL передан тип PDP (3 = IPv4v6)" ;;
*) fail "в AT+ZECMCALL нет типа PDP (получено: $(echo "$out" | tr '\n' ' '))" ;;
esac

# --- 2) тип можно переопределить настройкой ------------------------------
: > "$TMP/cfg"
echo 'network.lte.apn=internet' >> "$TMP/cfg"
echo 'network.lte.pdptype=ip' >> "$TMP/cfg"
out="$(run_apn)"

case "$out" in
*'AT+CGDCONT=1,"IP","internet"'*) ok "network.lte.pdptype=ip даёт PDP-тип IP" ;;
*) fail "network.lte.pdptype=ip не дал PDP-тип IP (получено: $(echo "$out" | tr '\n' ' '))" ;;
esac

# --- 3) откат на IPv4 через переменную окружения -------------------------
: > "$TMP/cfg"
echo 'network.lte.apn=internet' >> "$TMP/cfg"
out="$(PATH="$TMP/bin:$PATH" STUB_LOG="$TMP/log" STUB_CFG="$TMP/cfg" \
	PEJIR_LTE_PDPTYPE=ip "$APN" 2>/dev/null)"

case "$out" in
*'AT+CGDCONT=1,"IP","internet"'*'AT+ZECMCALL=1,internet,1'*)
	ok "PEJIR_LTE_PDPTYPE=ip даёт IPv4-контекст" ;;
*)
	fail "PEJIR_LTE_PDPTYPE=ip не дал IPv4-контекст (получено: $(echo "$out" | tr '\n' ' '))" ;;
esac

# --- 4) логин и пароль не теряются ---------------------------------------
: > "$TMP/cfg"
echo 'network.lte.apn=internet' >> "$TMP/cfg"
echo 'network.lte.username=user' >> "$TMP/cfg"
echo 'network.lte.password=pass' >> "$TMP/cfg"
echo 'network.lte.auth=chap' >> "$TMP/cfg"
out="$(run_apn)"

case "$out" in
*'AT+ZECMCALL=1,internet,3,user,pass,2'*)
	ok "логин, пароль и тип аутентификации передаются вместе с типом PDP" ;;
*)
	fail "AT+ZECMCALL собран неверно (получено: $(echo "$out" | tr '\n' ' '))" ;;
esac

# --- 5) init-скрипт умеет откатиться на IPv4 ------------------------------
if grep -q 'bring_up_lte' "$INIT"; then
	ok "init-скрипт поднимает LTE через bring_up_lte"
else
	fail "в init-скрипте нет bring_up_lte"
fi

if grep -q 'PEJIR_LTE_PDPTYPE=ip' "$INIT"; then
	ok "init-скрипт откатывается на IPv4, если двухстековый контекст не поднялся"
else
	fail "init-скрипт не откатывается на IPv4 - у оператора без IPv4v6 пропадёт интернет"
fi

if grep -q 'wait_lte_ipv4' "$INIT"; then
	ok "init-скрипт ждёт IPv4-адрес, прежде чем считать контекст неудачным"
else
	fail "init-скрипт не проверяет IPv4-адрес перед откатом"
fi

if [ "$FAILED" = "0" ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi

echo "ИТОГ: провалено проверок: $FAILED"
exit 1