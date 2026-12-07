#!/bin/sh
# Тест: команда "остановить туннель" реально останавливает туннель (релиз .98).
#
# Что проверяем:
#
#  118) надзиратель завершается по SIGTERM. Раньше ловушка только удаляла
#       pid-файл и не вызывала exit - надзиратель переживал kill и снова
#       поднимал туннель;
#  119) helper добивает оставшиеся процессы, даже если pid-файл уже удалён
#       init-скриптом (иначе туннель продолжал жить после /tunnel stop);
#  120) helper честно пишет "туннель остановлен" - и только если он правда
#       остановлен.
#
# Тест поведенческий: поднимаем настоящий надзиратель, а вместо dbclient -
# подделку, которая печатает ответ сервиса. Сеть не нужна.
#
# Тест обязан падать на старом коде (.97): там надзиратель переживал SIGTERM,
# pid-файл удалял init-скрипт, и после stop туннель оставался жить.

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

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-tstop-$$)"
mkdir -p "$TMP"
cleanup() {
	for _d in /proc/[0-9]*; do
		[ -r "$_d/cmdline" ] || continue
		_c="$(tr '\0' ' ' < "$_d/cmdline" 2>/dev/null)"
		case "$_c" in
		*"$TMP/tunnel"*) kill "${_d#/proc/}" 2>/dev/null ;;
		esac
	done
	rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

# Подделка dbclient: печатает ответ сервиса (порт) и держит соединение.
cat > "$TMP/dbclient" <<'DB_EOF'
#!/bin/sh
echo "tcp://test.host:42273"
sleep 300
DB_EOF
chmod 0755 "$TMP/dbclient"

# Подделка init-скрипта: так же, как настоящий, - убивает надзирателя и
# сносит pid-файл. Из-за этого helper обязан искать процесс сам.
cat > "$TMP/init" <<'INIT_EOF'
#!/bin/sh
case "${1:-}" in
stop)
	[ -f "$PEJIR_TUN_DIR/daemon.pid" ] && kill "$(cat "$PEJIR_TUN_DIR/daemon.pid")" 2>/dev/null
	rm -f "$PEJIR_TUN_DIR/daemon.pid"
	;;
start)
	sh "$PEJIR_TUN_DIR/tunnel" daemon >/dev/null 2>&1 &
	echo $! > "$PEJIR_TUN_DIR/daemon.pid"
	;;
esac
INIT_EOF
chmod 0755 "$TMP/init"

cp "$TUN" "$TMP/tunnel"
chmod 0755 "$TMP/tunnel"

cat > "$TMP/conf" <<'CONF_EOF'
service=pinggy.io
port=22
CONF_EOF

: > "$TMP/key"

export PEJIR_TUN_DIR="$TMP"
export PEJIR_TUN_INIT="$TMP/init"
export PEJIR_TUN_DBCLIENT="$TMP/dbclient"
export PEJIR_TUN_KEY="$TMP/key"
export PEJIR_TUN_KEYGEN=/bin/true
export PEJIR_TUN_CONF="$TMP/conf"
export PEJIR_TUN_WAIT=2
export PEJIR_TUN_START_WAIT=20
export PEJIR_TUN_RETRY_WAIT=5

# Жив ли процесс (зомби не считаем: у него нет командной строки).
pid_running() {
	_p="${1:-}"
	[ -n "$_p" ] || return 1
	[ -d "/proc/$_p" ] || return 1
	_c="$(tr '\0' ' ' < "/proc/$_p/cmdline" 2>/dev/null)"
	[ -n "$_c" ] || return 1
	return 0
}
# Живой ли надзиратель (по командной строке).
daemon_alive() {
	for _d in /proc/[0-9]*; do
		[ -r "$_d/cmdline" ] || continue
		_c="$(tr '\0' ' ' < "$_d/cmdline" 2>/dev/null)"
		case "$_c" in
		*"$TMP/tunnel"*" daemon"*) return 0 ;;
		esac
	done
	return 1
}

# --- 118) надзиратель завершается по SIGTERM -------------------------------

: > "$TMP/wanted"
sh "$TMP/tunnel" daemon >/dev/null 2>&1 &
_dp=$!
sleep 2

if [ -d "/proc/$_dp" ]; then
	ok "надзиратель запустился"
else
	fail "надзиратель не запустился"
fi

kill "$_dp" 2>/dev/null
_s=0
while [ "$_s" -lt 5 ] && pid_running "$_dp"; do
	sleep 1
	_s=$((_s + 1))
done

if [ -d "/proc/$_dp" ]; then
	fail "надзиратель пережил SIGTERM (pid $_dp жив) - туннель снова поднимется"
	kill -9 "$_dp" 2>/dev/null
else
	ok "надзиратель завершился по SIGTERM"
fi

rm -f "$TMP/daemon.pid"

# --- 119/120) команда stop реально останавливает туннель -------------------

: > "$TMP/wanted"
_start="$(sh "$TMP/tunnel" start 2>&1)"
sleep 1
_dpid="$(cat "$TMP/daemon.pid" 2>/dev/null)"

case "$_start" in
*port=*) ok "туннель поднялся: $(printf '%s' "$_start" | tr '\n' ' ')" ;;
*) fail "туннель не поднялся: $(printf '%s' "$_start" | tr '\n' ' ')" ;;
esac

if [ -n "$_dpid" ] && pid_running "$_dpid"; then
	ok "надзиратель жив (pid $_dpid)"
else
	fail "надзиратель не найден по pid-файлу"
fi

_stop="$(sh "$TMP/tunnel" stop 2>&1)"

if [ -n "$_dpid" ] && pid_running "$_dpid"; then
	fail "после stop надзиратель всё ещё жив (pid $_dpid) - туннель не остановлен"
	kill -9 "$_dpid" 2>/dev/null
else
	ok "после stop надзиратель мёртв"
fi

case "$_stop" in
*"туннель остановлен"*) ok "helper отчитался об остановке: $(printf '%s' "$_stop" | tr '\n' ' ')" ;;
*) fail "helper не отчитался об остановке: $(printf '%s' "$_stop" | tr '\n' ' ')" ;;
esac

case "$_stop" in
*"НЕ остановлен"*) fail "helper честно сказал, что туннель не остановлен" ;;
*) ok "helper не выдал ложное сообщение об остановке" ;;
esac

if [ -f "$TMP/state" ]; then
	fail "файл состояния не убран после stop"
else
	ok "файл состояния убран после stop"
fi

# Туннель не должен подняться снова.
sleep 5
if daemon_alive; then
	fail "надзиратель поднялся снова после stop"
else
	ok "после stop туннель не поднимается заново"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
