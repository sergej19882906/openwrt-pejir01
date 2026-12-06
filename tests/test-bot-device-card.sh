#!/bin/sh
# Тест: карточка /device показывает настоящие значения (релиз .93).
#
# Что проверяем:
#
#  89) аптайм в карточке не нулевой: /proc/uptime отдаёт "12345.67",
#      старая функция fmt_dur резала всё значение до нуля из-за
#      дробной части (в чате было "аптайм: 0 мин");
#  90) overlay в карточке показан правильно: флешка (extroot), а не
#      "встроенный overlay" - старая регулярка искала в /proc/mounts
#      два пробела перед /overlay, которых там никогда нет;
#  91) своп в карточке показан правильно: раздел подкачки /dev/sda2
#      с размером, а не "нет" - старая проверка искала подстроку
#      '/swap' в /proc/swaps, которой там нет.
#
# Тест обязан падать на старом коде (.92): карточка показывала
# "аптайм: 0 мин", "встроенный overlay" и "своп: нет".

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

WORK="${PEJIR_TEST_WORK:-/tmp/pejir-test-device}"
rm -rf "$WORK"; mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT INT TERM

[ -f "$TG" ] || { echo "FAIL: нет файла $TG"; exit 1; }

# Вытаскиваем нужные функции из моста.
: > "$WORK/funcs.sh"
for fn in fmt_dur overlay_src swap_desc; do
	sed -n "/^${fn}()/,/^}/p" "$TG" >> "$WORK/funcs.sh"
done

if grep -q '^fmt_dur()' "$WORK/funcs.sh" && grep -q '^overlay_src()' "$WORK/funcs.sh" && grep -q '^swap_desc()' "$WORK/funcs.sh"; then
	ok "функции карточки на месте (fmt_dur, overlay_src, swap_desc)"
else
	fail "в мосте нет функций overlay_src/swap_desc - карточка /device показывает неверные значения"
fi

# --- 89) аптайм -----------------------------------------------------------
_up="$(sh -c '. "$1"; fmt_dur 12345.67' _ "$WORK/funcs.sh" 2>/dev/null)"
case "$_up" in
*"3 ч"*) ok "аптайм считается верно: $_up" ;;
*) fail "аптайм посчитан неверно ('$_up' вместо '3 ч 25 мин') - дробная часть сбивала значение в ноль" ;;
esac

_up2="$(sh -c '. "$1"; fmt_dur 90061' _ "$WORK/funcs.sh" 2>/dev/null)"
case "$_up2" in
*"1 д"*) ok "аптайм больше суток считается верно: $_up2" ;;
*) fail "аптайм больше суток посчитан неверно ('$_up2')" ;;
esac

# --- 90) overlay ---------------------------------------------------------
printf '/dev/rootfs / squashfs ro 0 0\n/dev/sda1 /overlay ext4 rw,relatime 0 0\n' > "$WORK/mounts"
_ov="$(sh -c '. "$1"; overlay_src "$2"' _ "$WORK/funcs.sh" "$WORK/mounts" 2>/dev/null)"
if [ "$_ov" = "/dev/sda1" ]; then
	ok "overlay определяется верно: $_ov"
else
	fail "overlay определяется неверно ('$_ov' вместо '/dev/sda1')"
fi

if grep -q "s|^\\^\\(\\[^ ]*\\) .* /overlay" "$TG" 2>/dev/null; then
	fail "в мосте осталась старая регулярка поиска /overlay - она никогда не срабатывала"
else
	ok "старая регулярка поиска /overlay убрана"
fi

# --- 91) своп ------------------------------------------------------------
printf 'Filename\t\tType\t\tSize\tUsed\tPriority\n/dev/sda2\t\tpartition\t2097148\t0\t-2\n' > "$WORK/swaps"
_sw="$(sh -c '. "$1"; swap_desc "$2"' _ "$WORK/funcs.sh" "$WORK/swaps" 2>/dev/null)"
case "$_sw" in
*sda2*) ok "раздел подкачки определяется верно: $_sw" ;;
*) fail "раздел подкачки не определяется ('$_sw') - карточка показывает 'своп: нет'" ;;
esac

if grep -q "grep -q '/swap'" "$TG" 2>/dev/null; then
	fail "в мосте осталась проверка подстроки '/swap' в /proc/swaps - она всегда ложна"
else
	ok "старая проверка '/swap' убрана"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0