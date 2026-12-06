#!/bin/sh
# Тест: SSH-туннель - точки подключения и один сигнал об ошибке (релиз .95).
#
# Что проверяем:
#
#  86) helper знает точки подключения ("хост:порт:пользователь"):
#      у localhost.run анонимный вход только под логином "nokey"
#      (с логином root сервер отвечает "No auth methods could be used"),
#      а порт 22 у внешних сервисов часто закрыт - нужен запасной 443;
#  87) список сервисов дополнен рабочим pinggy (a.pinggy.io, порт 443);
#  88) dbclient вызывается с портом (-p) и с логином точки;
#  89) надзиратель пишет ОДНУ сводную ошибку, а не по одной на сервис:
#      раньше бот слал в чат сообщение по кругу, каждые несколько минут;
#  90) бот дедуплицирует сообщение об ошибке (ключ по списку точек)
#      и забывает прежнюю ошибку, когда туннель поднялся.
#
# Тест обязан падать на старом коде (.94): там нет подкоманды endpoints,
# нет pinggy.io, нет сводной ошибки и нет дедупликации в боте.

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

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-tunnelep-$$)"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

if [ ! -f "$TUN" ]; then
	echo "FAIL: нет helper'а pejir-tunnel"
	exit 1
fi

# --- 86) точки подключения -------------------------------------------------

_ep="$(PEJIR_TUN_CONF="$TMP/none" sh "$TUN" endpoints 2>/dev/null)"
if [ -z "$_ep" ]; then
	fail "helper не умеет отдавать точки подключения (endpoints)"
else
	ok "helper отдаёт точки подключения: $_ep"
fi

case " $_ep " in
*" localhost.run:443:nokey "*)
	fail "точка localhost.run:443 осталась: на 443 сервис не слушает вовсе" ;;
*)
	ok "localhost.run только на порту 22 (на 443 сервиса нет)" ;;
esac

case " $_ep " in
*" localhost.run:22:nokey "*)
	ok "есть основная точка localhost.run:22 с логином nokey" ;;
*)
	fail "нет точки localhost.run:22 с логином nokey" ;;
esac

# --- 87) запасной сервис ---------------------------------------------------

_svc="$(PEJIR_TUN_CONF="$TMP/none" sh "$TUN" services 2>/dev/null)"
case " $_svc " in
*" a.pinggy.io "*)
	ok "в списке сервисов есть рабочий pinggy (a.pinggy.io): $_svc" ;;
*)
	fail "в списке сервисов нет рабочего pinggy (a.pinggy.io): $_svc" ;;
esac

case " $_ep " in
*" a.pinggy.io:443:tcp "*)
	ok "pinggy подключается через 443 в TCP-режиме (логин tcp, хост a.pinggy.io)" ;;
*)
	fail "нет точки a.pinggy.io:443:tcp" ;;
esac

# --- 88) вызов dbclient с портом и логином --------------------------------

if grep -q -- '-p "$_eport"' "$TUN" 2>/dev/null; then
	ok "dbclient вызывается с портом точки (-p)"
else
	fail "dbclient вызывается без порта точки"
fi

if grep -q '$_euser@$_ehost' "$TUN" 2>/dev/null; then
	ok "dbclient вызывается с логином точки"
else
	fail "dbclient вызывается без логина точки"
fi

# --- 89) одна сводная ошибка вместо карусели --------------------------------

# Считаем вызовы ВНУТРИ надзирателя: с .97 ошибку в состояние пишет ещё
# и команда start (чтобы бот сразу увидел причину), но сам надзиратель
# по-прежнему пишет ОДНУ сводную ошибку, а не по одной на сервис.
_n="$(sed -n '/^cmd_daemon()/,/^}/p' "$TUN" 2>/dev/null | grep -c 'state_error ')"
if [ "${_n:-0}" -le 1 ]; then
	ok "надзиратель пишет ошибку в состояние один раз (строк: $_n)"
else
	fail "надзиратель пишет ошибку в состояние несколько раз (строк: $_n)"
fi

if grep -q 'не дал порт:' "$TUN" 2>/dev/null; then
	ok "ошибка сводная: перечислены все точки"
else
	fail "нет сводной ошибки 'не дал порт:'"
fi

if grep -q 'RETRY_WAIT' "$TUN" 2>/dev/null; then
	ok "есть пауза между кругами (RETRY_WAIT)"
else
	fail "нет паузы между кругами (RETRY_WAIT)"
fi

# --- 90) дедупликация сообщения в боте -------------------------------------

if [ -f "$TG" ]; then
	if grep -q 'tg-tunnel-errkey' "$TG" 2>/dev/null; then
		ok "бот помнит ключ последней ошибки (tg-tunnel-errkey)"
	else
		fail "бот не дедуплицирует сообщения об ошибке"
	fi

	if grep -q 'rm -f "$STATE_DIR/tg-tunnel-errkey"' "$TG" 2>/dev/null; then
		ok "бот забывает прежнюю ошибку, когда туннель поднялся"
	else
		fail "бот не забывает прежнюю ошибку после успеха"
	fi
else
	fail "нет helper'а pejir-tg"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
