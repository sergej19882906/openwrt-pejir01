#!/bin/sh
# Тест: счётчики пакетов в multi-WAN показывают настоящие числа.
#
# Что было не так. В странице multi-WAN рядом с состоянием каналов
# показываются "Пакетов через WAN" и "Пакетов через LTE", но они всегда
# были нулевыми.
#
# Причина. Счётчики брались из цепочек nft (to_wan/to_lte) таблицы
# pejir_mwan, а эти цепочки создаются только в режиме balance и
# считают не пакеты, а новые соединения. В режиме failover (и pbr) их
# не было вовсе, поэтому на странице стояли нули, хотя трафик через
# каналы шёл.
#
# Теперь пакеты считаются по интерфейсам канала из /proc/net/dev
# (принятые + отправленные), а счётчики nft (новые соединения) идут
# отдельно.
#
# Что проверяется:
#   1) в модуле есть функции pick_iface и iface_packets;
#   2) пакеты считаются по /proc/net/dev (rx+tx), а не по nft;
#   3) в файле состояния пишутся интерфейсы, по которым считали;
#   4) функция iface_packets правильно считает на макете /proc/net/dev.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

MWAN="$DEFAULT_TREE/package/pejir-mwan/root/usr/libexec/pejir-mwan"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

if [ ! -f "$MWAN" ]; then
	fail "нет модуля multi-WAN: $MWAN"
	echo "Провалено тестов: $FAILED"
	exit 1
fi

# --- 1) функции на месте ------------------------------------------------------
for fn in pick_iface iface_packets; do
	if grep -q "^${fn}()" "$MWAN"; then
		ok "функция есть: $fn"
	else
		fail "нет функции $fn"
	fi
done

# --- 2) пакеты считаются по интерфейсам, а не по nft -------------------------
if grep -q 'print "wan_packets=' "$MWAN"; then
	fail "счётчики пакетов всё ещё берутся из цепочек nft - в режиме failover их нет"
else
	ok "счётчики пакетов больше не берутся из nft"
fi

if grep -q "PEJIR_PROC_NET_DEV" "$MWAN"; then
	ok "чтение /proc/net/dev предусмотрено"
else
	fail "в модуле нет чтения /proc/net/dev"
fi

# --- 3) в состоянии видно, по каким интерфейсам считали ----------------------
if grep -q 'echo "wan_if=\$wan_if"' "$MWAN" && grep -q 'echo "lte_if=\$lte_if"' "$MWAN"; then
	ok "в состоянии пишутся интерфейсы, по которым считали пакеты"
else
	fail "в состоянии нет интерфейсов, по которым считали пакеты"
fi

# --- 4) счёт на макете /proc/net/dev -----------------------------------------
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

cat > "$WORK/netdev" <<'EOF'
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo:   10000      10    0    0    0     0          0         0    10000      10    0    0    0     0       0          0
  eth0: 1000000    1111    0    0    0     0          0         0  2000000    2222    0    0    0     0       0          0
  eth1: 3000000    3333    0    0    0     0          0         0  4000000    4444    0    0    0     0       0          0
EOF

sed -n '/^iface_packets()/,/^}/p' "$MWAN" > "$WORK/fn.sh"

if [ ! -s "$WORK/fn.sh" ]; then
	fail "не удалось выделить функцию iface_packets"
else
	# shellcheck disable=SC1090
	. "$WORK/fn.sh"

	got="$(PEJIR_PROC_NET_DEV="$WORK/netdev" iface_packets eth0)"
	if [ "$got" = "3333" ]; then
		ok "пакеты eth0 считаются верно (1111 + 2222 = 3333)"
	else
		fail "пакеты eth0 посчитаны неверно: '$got' (ожидалось 3333)"
	fi

	got="$(PEJIR_PROC_NET_DEV="$WORK/netdev" iface_packets eth1)"
	if [ "$got" = "7777" ]; then
		ok "пакеты eth1 считаются верно (3333 + 4444 = 7777)"
	else
		fail "пакеты eth1 посчитаны неверно: '$got' (ожидалось 7777)"
	fi

	got="$(PEJIR_PROC_NET_DEV="$WORK/netdev" iface_packets eth9)"
	if [ -z "$got" ]; then
		ok "несуществующий интерфейс даёт пустой результат"
	else
		fail "несуществующий интерфейс дал: '$got'"
	fi
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты счётчиков multi-WAN пройдены"
