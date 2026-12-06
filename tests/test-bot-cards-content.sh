#!/bin/sh
# Тест: мост отправляет карточки СОДЕРЖАТИЕМ, а не мусором (релиз .92).
#
# Что проверяем:
#
#  86) /help уходит двумя карточками, и в них видны сами команды
#      (строки вида <code>/device</code>: ...). В релиз .91 здесь был
#      дефект: при склейке строк в shell-переменной получилось
#      '$_line' вместо текста, и в чат уходило слово $_line вместо
#      списка команд;
#  87) мост не склеивает многострочные значения в переменных: части
#      разметки пишутся в отдельные файлы (иначе снова вылезет
#      многострочный текст);
#  88) устаревшая опция autostart убирается из конфига туннеля
#      (conffile переживает обновление прошивки - остаётся мусор).
#
# Тест обязан падать на старом коде (.91): там в чат уходит '$_line'
# вместо команд.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

PKG="$TREE/package/pejir-telegram"
TG="$PKG/root/usr/libexec/pejir-tg"
TUN="$PKG/root/usr/libexec/pejir-tunnel"
FMT="$PKG/root/usr/libexec/pejir-tg-fmt"
SEND="$PKG/root/usr/libexec/pejir-tg-send"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

WORK="${PEJIR_TEST_WORK:-/tmp/pejir-test-cards}"
rm -rf "$WORK"; mkdir -p "$WORK/bin" "$WORK/state"
trap 'rm -rf "$WORK"' EXIT INT TERM

for f in "$TG" "$TUN" "$FMT" "$SEND"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 86) содержимое карточек /help ----------------------------------------
sed -n '/^help_text()/,/^}/p' "$TG" > "$WORK/help.sh"
_h="$(sh -c 'FMT_BIN="$1" PEJIR_TG_FMT_TMP="$2" . "$3"; help_text' _ "$FMT" "$WORK" "$WORK/help.sh" 2>/dev/null)"

if [ -n "$_h" ]; then
	ok "справка собирается"
else
	fail "справка не собралась"
fi

printf '%s\n' "$_h" > "$WORK/help.out"

if grep -q 'SPLIT' "$WORK/help.out"; then
	ok "справка разделена на карточки"
else
	fail "справка не разделена"
fi

# В справке должны быть сами команды, а не служебные слова.
if grep -q '/device' "$WORK/help.out"; then
	ok "в справке есть команда /device"
else
	fail "в справке нет /device - вместо команд, похоже, мусор"
fi

if grep -q '/tunnel' "$WORK/help.out"; then
	ok "в справке есть команда /tunnel"
else
	fail "в справке нет /tunnel"
fi

if grep -q 'line' "$WORK/help.out"; then
	fail "в справке осталось служебное слово line - это тот самый дефект .91"
else
	ok "служебного слова line в справке нет"
fi

# --- 87) нет многострочных переменных -------------------------------------
if grep -q '_chunk=' "$TG"; then
	fail "мост склеивает строки в переменной _chunk - многострочный текст снова вылезет"
else
	ok "мост не склеивает строки в переменных"
fi

# --- 88) чистка устаревшей опции autostart --------------------------------
if grep -q 'pejir_tunnel.main.autostart' "$PKG/root/etc/uci-defaults/50-pejir-tunnel-clean" 2>/dev/null; then
	ok "есть чистка устаревшей опции autostart"
else
	fail "нет чистки устаревшей опции autostart (конфиг - conffile, он переживает обновление)"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0

