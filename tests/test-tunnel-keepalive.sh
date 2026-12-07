#!/bin/sh
# Тест: туннель не должен "зависать" наполовину (релиз .100).
#
# Что проверяем:
#
#  122) у SSH-клиента туннеля включён keepalive (ServerAliveInterval):
#       без него «мёртвый» канал (LTE переподключился, NAT почистил
#       соединение) остаётся открытым - порт в состоянии есть, а данные
#       не идут, и туннель больше никогда не поднимается заново;
#  123) все три варианта подключения используют общие параметры
#       (DBOPTS), а не только первый;
#  124) надзиратель пишет в журнал "туннель жив" - видно, что канал
#       не завис (раньше в журнале было тихо).
#
# Тест обязан падать на старом коде (.99): там keepalive не было.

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
[ -f "$TUN" ] || { echo "FAIL: нет helper'а pejir-tunnel"; exit 1; }

# --- 122) keepalive --------------------------------------------------------

if grep -q 'ServerAliveInterval=' "$TUN" 2>/dev/null; then
	ok "у SSH-клиента туннеля включён keepalive (ServerAliveInterval)"
else
	fail "нет keepalive у клиента туннеля - зависший канал не отвалится"
fi

if grep -q 'ServerAliveCountMax=' "$TUN" 2>/dev/null; then
	ok "задано число попыток keepalive (ServerAliveCountMax)"
else
	fail "нет ServerAliveCountMax - клиент может висеть бесконечно"
fi

if grep -q 'ConnectTimeout=' "$TUN" 2>/dev/null; then
	ok "у клиента туннеля есть ConnectTimeout"
else
	fail "нет ConnectTimeout - подключение к мёртвому сервису будет долгим"
fi

# --- 123) все варианты подключения используют DBOPTS ------------------------

_n_old="$(grep -c 'DBCLIENT" -y -o BatchMode=yes' "$TUN" 2>/dev/null)"
_n_new="$(grep -c 'DBCLIENT" -y \$DBOPTS' "$TUN" 2>/dev/null)"
case "$_n_old" in ''|*[!0-9]*) _n_old=0 ;; esac
case "$_n_new" in ''|*[!0-9]*) _n_new=0 ;; esac

if [ "$_n_old" -eq 0 ] && [ "$_n_new" -ge 3 ]; then
	ok "все варианты подключения используют общие параметры (${_n_new})"
else
	fail "параметры клиента применены не везде (старых вызовов: ${_n_old}, новых: ${_n_new})"
fi

# --- 124) пульс туннеля в журнале ------------------------------------------

if grep -q 'туннель жив (порт' "$TUN" 2>/dev/null; then
	ok "надзиратель пишет в журнал \"туннель жив\""
else
	fail "нет пульса туннеля в журнале - зависший канал не отличить от живого"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
