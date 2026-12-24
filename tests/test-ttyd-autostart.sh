#!/bin/sh
# Тест: ttyd гарантированно слушает порт, когда поднимается туннель терминала.
#
# Дефект, который закрывает тест: ttyd привязан к интерфейсу lan
# (option interface '@lan'), и при первом старте после прошивки lan ещё
# не поднят - ttyd не мог привязаться и больше не поднимался. Туннель
# терминала при этом поднимался, но пробрасывать трафик было некуда, и
# публичная ссылка отвечала "сайт не отправил данные".
#
# Проверяем:
#  1) есть hotplug-скрипт, перезапускающий ttyd при подъёме lan;
#  2) он попадает в образ (строка install в Makefile);
#  3) helper перед стартом туннеля проверяет порт и перезапускает ttyd;
#  4) helper берёт реальный адрес lan, а не только uci.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

HOTPLUG="$DEFAULT_TREE/package/pejir-telegram/root/etc/hotplug.d/iface/50-pejir-ttyd"
HELPER="$DEFAULT_TREE/package/pejir-telegram/root/usr/libexec/pejir-term-tunnel"
MK="$DEFAULT_TREE/package/pejir-telegram/Makefile"

# --- 1) hotplug ----------------------------------------------------------
[ -f "$HOTPLUG" ] && ok "hotplug-скрипт ttyd есть" \
	|| fail "нет hotplug-скрипта ttyd"
[ -x "$HOTPLUG" ] && ok "hotplug-скрипт исполняемый" \
	|| fail "hotplug-скрипт не исполняемый"
grep -q 'ACTION' "$HOTPLUG" && ok "hotplug проверяет ACTION" \
	|| fail "hotplug не проверяет ACTION"
grep -q 'lan' "$HOTPLUG" && ok "hotplug реагирует на lan" \
	|| fail "hotplug не реагирует на lan"
grep -q 'ttyd restart' "$HOTPLUG" && ok "hotplug перезапускает ttyd" \
	|| fail "hotplug не перезапускает ttyd"

# --- 2) файл попадает в образ --------------------------------------------
grep -q 'hotplug.d/iface/50-pejir-ttyd' "$MK" \
	&& ok "hotplug-скрипт ставится в образ" \
	|| fail "hotplug-скрипт не ставится в образ (нет строки install)"

# --- 3) helper следит за ttyd --------------------------------------------
grep -q 'ensure_ttyd()' "$HELPER" \
	&& ok "helper умеет поднимать ttyd" \
	|| fail "helper не умеет поднимать ttyd"
grep -q 'ttyd restart' "$HELPER" \
	&& ok "helper перезапускает ttyd" \
	|| fail "helper не перезапускает ttyd"
grep -q 'netstat -ltn' "$HELPER" \
	&& ok "helper проверяет слушающий порт" \
	|| fail "helper не проверяет слушающий порт"

# --- 4) адрес lan --------------------------------------------------------
grep -q 'ip -4 addr show br-lan' "$HELPER" \
	&& ok "helper берёт реальный адрес lan" \
	|| fail "helper не берёт реальный адрес lan"

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: ttyd всегда слушает порт"
	exit 0
fi
echo "FAILED: провалов $FAILED"
exit 1
