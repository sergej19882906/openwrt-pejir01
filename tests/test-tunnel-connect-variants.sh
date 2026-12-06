#!/bin/sh
# Тест: SSH-туннель - варианты подключения к сервису (релиз .95).
#
# Что проверяем:
#
#  95) надзиратель пробует к каждой точке три варианта подключения.
#      На устройстве все сервисы отвечали "Remote closed the connection":
#      localhost.run печатает адрес туннеля В СЕССИИ, а клиент с ключом
#      -N сессию не открывает вовсе - сервис закрывает соединение, и
#      порт не появится никогда;
#  96) второй и третий варианты идут БЕЗ -N (со сессией) и получают
#      stdin из FIFO: через /dev/null удалённая оболочка сразу получает
#      EOF, выходит, и туннель умирает вместе с ней;
#  97) третий вариант просит явный удалённый порт: некоторые сервисы
#      не понимают "порт 0" (смысл - попросить случайный);
#  98) бот ждёт поднятия туннеля дольше: свип точек и вариантов
#      занимает больше времени.
#
# Тест обязан падать на старом коде (.94): там один вариант (-N) и
# один порт.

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
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

PKG="$TREE/package/pejir-telegram"
TUN="$PKG/root/usr/libexec/pejir-tunnel"
TG="$PKG/root/usr/libexec/pejir-tg"

if [ ! -f "$TUN" ]; then
	echo "FAIL: нет helper'а pejir-tunnel"
	exit 1
fi

# --- 95) три варианта подключения ------------------------------------------

if grep -q 'for _v in 1 2 3' "$TUN" 2>/dev/null; then
	ok "надзиратель пробует три варианта подключения"
else
	fail "нет цикла вариантов подключения"
fi

if grep -q 'не дал порт' "$TUN" 2>/dev/null; then
	ok "неудачный вариант отмечается в журнале"
else
	fail "неудачный вариант не отмечается"
fi

# --- 96) варианты со сессией и stdin из FIFO -------------------------------

if grep -q -- '-T -p "\$_eport"' "$TUN" 2>/dev/null; then
	ok "есть вариант подключения со сессией (без -N)"
else
	fail "нет варианта подключения со сессией"
fi

if grep -q 'mkfifo' "$TUN" 2>/dev/null; then
	ok "создаётся FIFO для stdin клиента"
else
	fail "нет FIFO для stdin клиента"
fi

if grep -q '<&8' "$TUN" 2>/dev/null; then
	ok "клиент получает stdin из FIFO"
else
	fail "клиент не получает stdin из FIFO"
fi

# --- 97) явный удалённый порт ----------------------------------------------

if grep -q '_rport=' "$TUN" 2>/dev/null; then
	ok "есть вариант с явным удалённым портом"
else
	fail "нет варианта с явным удалённым портом"
fi

# --- 98) бот ждёт дольше ---------------------------------------------------

if [ -f "$TG" ]; then
	_to="$(grep -o 'timeout [0-9]* "\$TUNNEL_BIN" start' "$TG" 2>/dev/null | head -1 | cut -d' ' -f2)"
	case "$_to" in
	''|*[!0-9]*) fail "не найдено время ожидания поднятия туннеля" ;;
	*)
		if [ "$_to" -ge 300 ]; then
			ok "бот ждёт поднятия туннеля $_to с"
		else
			fail "бот ждёт поднятия туннеля всего $_to с"
		fi
		;;
	esac
else
	fail "нет helper'а pejir-tg"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
