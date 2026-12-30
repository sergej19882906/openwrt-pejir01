#!/bin/sh
# Тест: самопроверка AmneziaWG (патч 0263).
#
# Проверяется:
#   1) helper pejir-awg-selftest есть в дереве, ставится в образ и
#      проходит проверку синтаксиса;
#   2) в helper'е нет сломанного экранирования переменных;
#   3) на моках он проходит все проверки и печатает итог;
#   4) на моке, где пакеты обрываются после 4-го, он это ловит и
#      возвращает ненулевой код (это тот самый баг с junk-тегом);
#   5) после прогона не остаётся интерфейсов и uci-секций.
#
# Тест падает на дереве без патча 0263: helper'а там нет.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE"; exit 1; }
else
	TREE="/workspace/ow-test"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

PKG="$TREE/package/pejir-awg"
HELPER="$PKG/root/usr/libexec/pejir-awg-selftest"
MAKEFILE="$PKG/Makefile"

# --- 1) helper в дереве ----------------------------------------------------
if [ ! -f "$HELPER" ]; then
	echo "FAIL: нет helper'а самопроверки ($HELPER)"
	exit 1
fi
ok "helper самопроверки есть в дереве"

if grep -q "pejir-awg-selftest" "$MAKEFILE"; then
	ok "helper ставится в образ"
else
	fail "в Makefile нет установки pejir-awg-selftest"
fi

if sh -n "$HELPER" 2>/dev/null; then
	ok "синтаксис helper'а в порядке (sh)"
else
	fail "синтаксис helper'а сломан (sh)"
fi

if dash -n "$HELPER" 2>/dev/null; then
	ok "синтаксис helper'а в порядке (dash)"
else
	fail "синтаксис helper'а сломан (dash)"
fi

# --- 2) экранирование переменных --------------------------------------------
BADPAT="$(printf '%b%s%s' '\134' '$' '{')"
if grep -Fq "$BADPAT" "$HELPER" 2>/dev/null; then
	fail "в helper'е есть сломанное экранирование переменных"
else
	ok "экранирование переменных в порядке"
fi

# --- моки -------------------------------------------------------------------
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

mkdir -p "$WORK/bin" "$WORK/mod/amneziawg" "$WORK/state"
echo "3.1.20261113.02" > "$WORK/mod/amneziawg/version"

cat > "$WORK/bin/awg" <<'MOCK'
#!/bin/sh
# Мок awg: genkey/pubkey отдают фиксированные ключи, show - хендшейк.
case "$1" in
genkey)
	echo "cGxlY3Rlc3Rwcml2YXRla2V5MDAwMDAwMDAwMDAwMDAwMDAwMDE="
	;;
pubkey)
	echo "cHVibGlja2V5MDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMD0="
	;;
set)
	exit 0
	;;
show)
	if [ "$3" = "latest-handshakes" ]; then
		echo "$2: $(date +%s)"
		exit 0
	fi
	echo "interface: $2"
	;;
*)
	exit 0
	;;
esac
MOCK

cat > "$WORK/bin/ip" <<'MOCK'
#!/bin/sh
# Мок ip: на "-s link show dev ИМЯ" отдаёт счётчики пакетов, остальное
# просто пишет в журнал вызовов.
if [ "$1" = "-s" ] && [ "$2" = "link" ] && [ "$3" = "show" ]; then
	DEV=""
	shift 3
	while [ $# -gt 0 ]; do
		if [ "$1" = "dev" ] && [ -n "$2" ]; then
			DEV="$2"
			break
		fi
		shift
	done
	RX="$(cat "$MOCK_STATE/$DEV.rx" 2>/dev/null || echo 0)"
	TX="$(cat "$MOCK_STATE/$DEV.tx" 2>/dev/null || echo 0)"
	echo "2: $DEV: <POINTOPOINT,NOARP,UP,LOWER_UP> mtu 1420 qdisc noqueue state UNKNOWN mode DEFAULT group default qlen 1000"
	echo "    RX packets:$RX errors:0 dropped:0 overruns:0 frame:0"
	echo "    TX packets:$TX errors:0 dropped:0 overruns:0 carrier:0"
	exit 0
fi

echo "ip $*" >> "$MOCK_LOG"
exit 0
MOCK

cat > "$WORK/bin/ping" <<'MOCK'
#!/bin/sh
# Мок ping: пакеты уходят в туннель и приходят на дальнюю сторону.
# MOCK_STALL ограничивает число доставленных пакетов (баг с junk-тегом).
IFACE=""
CNT=1
while [ $# -gt 0 ]; do
	case "$1" in
	-I)
		IFACE="$2"
		shift 2
		;;
	-c)
		CNT="$2"
		shift 2
		;;
	*)
		shift
		;;
	esac
done

DIR=c2s
PEER=awgtest-srv
if [ "$IFACE" = "awgtest-srv" ]; then
	DIR=s2c
	PEER=awgtest-cli
fi

STALL="${MOCK_STALL:-0}"
i=0
while [ "$i" -lt "$CNT" ]; do
	i=$((i + 1))

	N="$(cat "$MOCK_STATE/$DIR.count" 2>/dev/null || echo 0)"
	N=$((N + 1))
	echo "$N" > "$MOCK_STATE/$DIR.count"

	TF="$MOCK_STATE/$IFACE.tx"
	T="$(cat "$TF" 2>/dev/null || echo 0)"
	echo "$((T + 1))" > "$TF"

	if [ "$STALL" -eq 0 ] || [ "$N" -le "$STALL" ]; then
		RF="$MOCK_STATE/$PEER.rx"
		R="$(cat "$RF" 2>/dev/null || echo 0)"
		echo "$((R + 1))" > "$RF"
	fi
done

exit 0
MOCK

cat > "$WORK/bin/uci" <<'MOCK'
#!/bin/sh
echo "uci $*" >> "$MOCK_LOG"
case "$*" in
"-q show firewall")
	exit 0
	;;
esac
exit 0
MOCK

cat > "$WORK/bin/ubus" <<'MOCK'
#!/bin/sh
echo '{"up":true,"l3_device":"awgtest-uci"}'
MOCK

cat > "$WORK/bin/ifup" <<'MOCK'
#!/bin/sh
echo "ifup $*" >> "$MOCK_LOG"
exit 0
MOCK

cat > "$WORK/bin/ifdown" <<'MOCK'
#!/bin/sh
echo "ifdown $*" >> "$MOCK_LOG"
exit 0
MOCK

chmod 755 "$WORK/bin"/*

export PATH="$WORK/bin:$PATH"
export MOCK_LOG="$WORK/calls.log"
export MOCK_STATE="$WORK/state"

# --- 3) успешный прогон ----------------------------------------------------
: > "$MOCK_LOG"
out="$(PEJIR_AWG_SYS_MODULE="$WORK/mod" sh "$HELPER" 2>&1)"
rc=$?

if [ "$rc" -eq 0 ]; then
	ok "helper отработал без ошибок"
else
	fail "helper вернул код $rc"
	printf '%s\n' "$out" | sed 's/^/     /'
fi

if printf '%s' "$out" | grep -q "ИТОГ: 11 из 11 проверок пройдено"; then
	ok "все одиннадцать проверок пройдены"
else
	fail "итог не как ожидается"
	printf '%s\n' "$out" | sed 's/^/     /'
fi

for step in "модуль ядра amneziawg" "ключи сгенерированы" "хендшейк состоялся" "в сторону сервера" "в сторону клиента" "netifd поднял интерфейс из UCI"; do
	if printf '%s' "$out" | grep -q "$step"; then
		ok "проверка выполнена: $step"
	else
		fail "проверка не выполнена: $step"
	fi
done

# --- 5) уборка за собой ----------------------------------------------------
if grep -q "ip link del awgtest-srv" "$MOCK_LOG" 2>/dev/null; then
	ok "интерфейс awgtest-srv удалён"
else
	fail "интерфейс awgtest-srv не удалён"
fi

if grep -q "ip link del awgtest-cli" "$MOCK_LOG" 2>/dev/null; then
	ok "интерфейс awgtest-cli удалён"
else
	fail "интерфейс awgtest-cli не удалён"
fi

if grep -q "uci -q delete network.awgtest-uci" "$MOCK_LOG" 2>/dev/null; then
	ok "uci-секция тестового интерфейса удалена"
else
	fail "uci-секция тестового интерфейса не удалена"
fi

if grep -q "ip rule del priority 100" "$MOCK_LOG" 2>/dev/null; then
	ok "правило маршрутизации пробы удалено"
else
	fail "правило маршрутизации пробы не удалено"
fi

# --- 4) обрыв пакетов (баг с junk-тегом) -----------------------------------
: > "$MOCK_LOG"
out="$(PEJIR_AWG_SYS_MODULE="$WORK/mod" MOCK_STALL=4 sh "$HELPER" 2>&1)"
rc=$?

if [ "$rc" -ne 0 ]; then
	ok "обрыв пакетов после 4-го замечен (код возврата $rc)"
else
	fail "обрыв пакетов не замечен - helper вернул 0"
fi

if printf '%s' "$out" | grep -q "junk"; then
	ok "в выводе есть упоминание junk-тега"
else
	fail "в выводе нет упоминания junk-тега"
	printf '%s\n' "$out" | sed 's/^/     /'
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты самопроверки AmneziaWG пройдены"
exit 0
