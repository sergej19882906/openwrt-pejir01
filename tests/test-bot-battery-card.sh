#!/bin/sh
# Тест: в карточке /device батарея - это батарея, а не процент сигнала (релиз .93).
#
# Что проверяем:
#
#  92) уровень батареи в карточке берётся из файла состояния STM32
#      (/tmp/pejir-battery, поле BatLev), а не из поля pct файла
#      /tmp/pejir-signal - там pct считается как rssi*100/31, то есть
#      это процент СИГНАЛА LTE, а не заряд батареи;
#  93) процент сигнала не подписан как "батарея" (в чате показывалось
#      "батарея: 55 %" при реальном заряде около 100 %).
#
# Тест обязан падать на старом коде (.92): там батарея в карточке -
# это процент сигнала, и функции battery_pct в мосте нет.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

PKG="$TREE/package/pejir-telegram"
TG="$PKG/root/usr/libexec/pejir-tg"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

WORK="${PEJIR_TEST_WORK:-/tmp/pejir-test-battery}"
rm -rf "$WORK"; mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT INT TERM

[ -f "$TG" ] || { echo "FAIL: нет файла $TG"; exit 1; }

sed -n '/^battery_pct()/,/^}/p' "$TG" > "$WORK/bat.sh"

if grep -q '^battery_pct()' "$WORK/bat.sh"; then
	ok "функция battery_pct есть в мосте"
else
	fail "в мосте нет функции battery_pct - батарея в карточке не читается из файла STM32"
fi

# --- 92) заряд из файла STM32 -------------------------------------------
printf 'OK ChrgConn=1 ChrgType=3 ChrgStat=0 BatLev=95%% VBat=4164 VBus=12200 VSys=4224\n' > "$WORK/bat"
_b="$(sh -c '. "$1"; battery_pct "$2"' _ "$WORK/bat.sh" "$WORK/bat" 2>/dev/null)"
if [ "$_b" = "95" ]; then
	ok "уровень батареи читается верно: $_b"
else
	fail "уровень батареи читается неверно ('$_b' вместо '95')"
fi

printf 'OK ChrgConn=0 ChrgType=0 ChrgStat=0 BatLev=42%% VBat=3700\n' > "$WORK/bat2"
_b2="$(sh -c '. "$1"; battery_pct "$2"' _ "$WORK/bat.sh" "$WORK/bat2" 2>/dev/null)"
if [ "$_b2" = "42" ]; then
	ok "уровень батареи читается верно и без заряда: $_b2"
else
	fail "уровень батареи читается неверно ('$_b2' вместо '42')"
fi

printf 'ошибка обмена\n' > "$WORK/bad"
_b3="$(sh -c '. "$1"; battery_pct "$2"' _ "$WORK/bat.sh" "$WORK/bad" 2>/dev/null)"
if [ -z "$_b3" ]; then
	ok "при ответе STM32 без OK уровень не выдумывается"
else
	fail "при ответе STM32 без OK выдуман уровень '$_b3'"
fi

if grep -q 'pejir-battery' "$TG" 2>/dev/null; then
	ok "мост читает файл состояния батареи"
else
	fail "мост не читает файл состояния батареи (/tmp/pejir-battery)"
fi

# --- 93) процент сигнала не выдан за батарею -----------------------------
if grep -q "printf 'батарея|%s%%'" "$TG" 2>/dev/null && grep -q '\$_pct' "$TG" 2>/dev/null; then
	fail "в карточке батарея по-прежнему берётся из pct файла сигнала"
else
	ok "батарея в карточке не берётся из pct файла сигнала"
fi

if grep -q 'battery_pct' "$TG" 2>/dev/null; then
	ok "карточка берёт батарею через battery_pct"
else
	fail "карточка не берёт батарею через battery_pct"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0