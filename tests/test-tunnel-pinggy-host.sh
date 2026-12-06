#!/bin/sh
# Тест: команды без ведущего слэша и рабочий хост pinggy (релиз .97).
#
# Что проверяем:
#
# 118) Telegram в группах присылает иногда две копии сообщения - одну со
#      слэшем, одну без. Копия без слэша раньше попадала в ветку "не
#      понимаю команду", и в чат приходило лишнее сообщение;
# 119) рабочий SSH-эндпоинт pinggy - a.pinggy.io. Собственно pinggy.io
#      - это сайт (HTTPS): соединение устанавливается, но SSH-баннера
#      нет, поэтому туннель через pinggy не поднимался, а в журнале
#      не было ни слова об ошибке.
#
# Тест обязан падать на старом коде (.96).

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

# --- 118) команда без ведущего слэша --------------------------------------

if [ -f "$TG" ]; then
	if grep -q '_cmd="/$_cmd"' "$TG" 2>/dev/null; then
		ok "бот приводит команду без слэша к обычному виду"
	else
		fail "бот не понимает команду без ведущего слэша"
	fi
else
	fail "нет /usr/libexec/pejir-tg"
fi

# --- 119) рабочий хост pinggy ----------------------------------------------

if [ -f "$TUN" ]; then
	if grep -q '_e="$_e a.pinggy.io:443:tcp"' "$TUN" 2>/dev/null; then
		ok "SSH-точка pinggy ведёт на a.pinggy.io (а не на сайт pinggy.io)"
	else
		fail "точка pinggy ведёт не на a.pinggy.io"
	fi

	# В списке сервисов рабочий хост должен идти первым.
	_first="$(PEJIR_TUN_CONF=/nonexistent sh "$TUN" services 2>/dev/null | awk '{print $1}')"
	if [ "$_first" = "a.pinggy.io" ]; then
		ok "первым в списке сервисов идёт a.pinggy.io"
	else
		fail "первым идёт '${_first:-пусто}', а не a.pinggy.io"
	fi

	# В веб-режиме - тоже рабочий хост.
	_web="$(PEJIR_TUN_CONF=/nonexistent sh "$TUN" endpoints 2>/dev/null | grep -c 'pinggy.io')"
	if [ "${_web:-0}" -ge 1 ]; then
		ok "точки подключения содержат pinggy"
	else
		fail "точки подключения не содержат pinggy"
	fi
else
	fail "нет /usr/libexec/pejir-tunnel"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
