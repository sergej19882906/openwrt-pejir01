#!/bin/sh
# Тест: SSH-туннель - веб-режим (ссылка прямо на LuCI) (релиз .96).
#
# Что проверяем:
#
# 108) helper умеет веб-режим: отдельные точки подключения
#      (pinggy.io с логином "free" - это HTTP-режим сервиса) и порт
#      веб-интерфейса 80;
# 109) из ответа сервиса выбирается именно ссылка на туннель
#      ("https://имя.free.pinggy.net"), а не ссылка на панель и не
#      документация;
# 110) режим запоминается в файле и переживает запуск надзирателя;
# 111) состояние в веб-режиме содержит mode=web и ссылку;
# 112) бот умеет команду /tunnel web и присылает ссылку в чат;
# 113) ссылка публичная - бот прямо говорит об этом в чате.
#
# Тест обязан падать на старом коде (.95): там веб-режима нет.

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

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-web-$$)"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

# --- 108) точки и порт веб-режима ------------------------------------------

if grep -q 'endpoints_list_web()' "$TUN" 2>/dev/null; then
	ok "helper знает точки подключения для веб-режима"
else
	fail "нет точек подключения для веб-режима"
fi

if grep -q 'webport' "$TUN" 2>/dev/null && grep -q '_port=80' "$TUN" 2>/dev/null; then
	ok "в веб-режиме пробрасывается порт 80 (веб-интерфейс)"
else
	fail "в веб-режиме нет порта 80"
fi

if grep -q 'pinggy.io' "$TUN" 2>/dev/null && grep -q ':443:free' "$TUN" 2>/dev/null; then
	ok "веб-режим использует pinggy.io с логином free (HTTP-режим)"
else
	fail "веб-режим не использует pinggy.io/free"
fi

# --- 109) разбор ссылки ----------------------------------------------------

if grep -q 'parse_web_banner()' "$TUN" 2>/dev/null; then
	ok "helper умеет разбирать ссылку из ответа сервиса"
else
	fail "helper не умеет разбирать ссылку"
fi

cat > "$TMP/banner" <<'BANNER_EOF'
Welcome to pinggy!
Upgrade to Pinggy Pro to get unrestricted tunnels. https://dashboard.pinggy.io
https://qlexj-47-253-4-207.run.pinggy-free.link
https://neett-47-253-152-120.free.pinggy.net
BANNER_EOF

_out="$(PEJIR_TUN_CONF="$TREE/none" sh "$TUN" parseweb "$TMP/banner" 2>/dev/null)"
if [ "$_out" = "https://neett-47-253-152-120.free.pinggy.net" ]; then
	ok "из ответа выбрана именно ссылка на туннель: $_out"
else
	fail "выбрана не та ссылка: '$_out'"
fi

# --- 110) режим запоминается ----------------------------------------------

if grep -q 'MODE_FILE=' "$TUN" 2>/dev/null; then
	ok "режим хранится в отдельном файле"
else
	fail "нет файла с режимом"
fi

# --- 111) состояние веб-режима ---------------------------------------------

if grep -q 'state_write_web()' "$TUN" 2>/dev/null && grep -q 'mode=web' "$TUN" 2>/dev/null; then
	ok "состояние веб-режима содержит mode=web и ссылку"
else
	fail "состояние веб-режима не содержит mode=web"
fi

# --- 112) команда в боте ---------------------------------------------------

if [ -f "$TG" ]; then
	if grep -q 'start web' "$TG" 2>/dev/null; then
		ok "бот умеет поднимать веб-туннель (start web)"
	else
		fail "бот не умеет поднимать веб-туннель"
	fi

	if grep -q 'tg-tunnel-url' "$TG" 2>/dev/null; then
		ok "бот запоминает присланную ссылку"
	else
		fail "бот не запоминает ссылку"
	fi

	# --- 113) предупреждение о публичной ссылке ---
	if grep -q 'Ссылка публичная' "$TG" 2>/dev/null; then
		ok "бот предупреждает, что ссылка публичная"
	else
		fail "бот не предупреждает, что ссылка публичная"
	fi
else
	fail "нет helper'а pejir-tg"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
