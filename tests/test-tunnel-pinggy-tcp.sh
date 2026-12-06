#!/bin/sh
# Тест: SSH-туннель - pinggy.io в TCP-режиме (релиз .95).
#
# Что проверяем:
#
# 105) первым идёт a.pinggy.io в TCP-режиме (логин "tcp"): сервис
#      печатает "tcp://host:port" - это ровно то, что нужно для входа
#      по SSH снаружи, и аккаунт для этого не нужен;
# 106) localhost.run остаётся только на порту 22: на 443 он не
#      слушает вовсе, соединение закрывается сразу ("Remote closed
#      the connection" на устройстве);
# 107) логин "free" (HTTP-режим pinggy) не используется для SSH:
#      он даёт только веб-ссылку, а не порт.
#
# Тест обязан падать на старом коде (.94): там pinggy был с логином
# "free", а localhost.run ещё и на 443.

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

TUN="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tunnel"

if [ ! -f "$TUN" ]; then
	echo "FAIL: нет helper'а pejir-tunnel"
	exit 1
fi

_ep="$(PEJIR_TUN_CONF="$TREE/none" sh "$TUN" endpoints 2>/dev/null)"

# --- 105) pinggy.io в TCP-режиме первым ------------------------------------

case " $_ep " in
*" a.pinggy.io:443:tcp "*)
	ok "есть точка a.pinggy.io:443:tcp" ;;
*)
	fail "нет точки a.pinggy.io:443:tcp: $_ep" ;;
esac

_first="$(printf '%s\n' "$_ep" | awk '{print $1}')"
if [ "$_first" = "a.pinggy.io:443:tcp" ]; then
	ok "первой точкой идёт a.pinggy.io:443:tcp"
else
	fail "первая точка '$_first' (ожидался a.pinggy.io:443:tcp)"
fi

# --- 106) localhost.run только на 22 ----------------------------------------

case " $_ep " in
*" localhost.run:443:"*)
	fail "localhost.run остался на порту 443 - там сервиса нет" ;;
*)
	ok "localhost.run только на порту 22" ;;
esac

case " $_ep " in
*" localhost.run:22:nokey "*)
	ok "есть точка localhost.run:22:nokey" ;;
*)
	fail "нет точки localhost.run:22:nokey: $_ep" ;;
esac

# --- 107) логин "free" для SSH не используется -----------------------------

case " $_ep " in
*" pinggy.io:443:free "*)
	fail "для SSH используется логин free - он даёт только веб-ссылку" ;;
*)
	ok "логин free для SSH-туннеля не используется" ;;
esac

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
