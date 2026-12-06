#!/bin/sh
# Тест: веб-режим туннеля действительно работает (релиз .97).
#
# Что проверяем:
#
# 115) команда "start web" записывает режим в файл ДО старта надзирателя.
#      Раньше режим писал только сам надзиратель - уже выбрав свой,
#      старый, - поэтому /tunnel web всегда работал как обычный
#      SSH-туннель, а веб-ссылка не появлялась никогда;
# 116) надзиратель перечитывает режим каждый круг (а не только при старте);
# 117) в состоянии появляется mode=web и сама ссылка.
#
# Тест поведенческий: поднимаем настоящий надзиратель, но вместо
# dbclient - подделку, которая печатает ссылку сервиса. Сеть не нужна.
#
# Тест обязан падать на старом коде (.96): там режим не пишется.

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

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-webfile-$$)"
mkdir -p "$TMP"
cleanup() {
	[ -f "$TMP/init" ] && sh "$TMP/init" stop >/dev/null 2>&1
	rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

# Подделка dbclient: печатает ссылку веб-сервиса и держит соединение.
cat > "$TMP/dbclient" <<'DB_EOF'
#!/bin/sh
echo "Welcome to pinggy!"
echo "https://aaaa-bbb-1-2-3.free.pinggy.net"
sleep 30
DB_EOF
chmod 0755 "$TMP/dbclient"

# Подделка init-скрипта: запускает и останавливает надзирателя.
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
webport=80
CONF_EOF

: > "$TMP/key"

# --- 115) режим записывается ДО старта надзирателя -------------------------

_out="$(PEJIR_TUN_DIR="$TMP" \
	PEJIR_TUN_INIT="$TMP/init" \
	PEJIR_TUN_DBCLIENT="$TMP/dbclient" \
	PEJIR_TUN_KEY="$TMP/key" \
	PEJIR_TUN_KEYGEN=/bin/true \
	PEJIR_TUN_CONF="$TMP/conf" \
	PEJIR_TUN_WAIT=2 \
	PEJIR_TUN_START_WAIT=20 \
	sh "$TMP/tunnel" start web 2>&1)"

if [ -f "$TMP/mode" ] && [ "$(cat "$TMP/mode" 2>/dev/null)" = "web" ]; then
	ok "команда start web записала режим web в файл режима"
else
	fail "режим web не записан (в файле: $(cat "$TMP/mode" 2>/dev/null))"
fi

# --- 116/117) надзиратель поднялся в веб-режиме ---------------------------

if [ -f "$TMP/state" ] && grep -q '^mode=web' "$TMP/state" 2>/dev/null; then
	ok "в состоянии появился mode=web"
else
	fail "в состоянии нет mode=web (state: $(cat "$TMP/state" 2>/dev/null | tr '\n' ' '))"
fi

if [ -f "$TMP/state" ] && grep -q 'free.pinggy.net' "$TMP/state" 2>/dev/null; then
	ok "в состоянии есть веб-ссылка"
else
	fail "в состоянии нет веб-ссылки"
fi

case "$_out" in
*port=*)
	ok "start web отработал успешно: $(printf '%s' "$_out" | tr '\n' ' ')"
	;;
*)
	fail "start web не отработал: $(printf '%s' "$_out" | tr '\n' ' ')"
	;;
esac

# --- надзиратель перечитывает режим каждый круг ---------------------------

if grep -q '_mode="$(cat "$MODE_FILE"' "$TMP/tunnel" 2>/dev/null \
	&& [ "$(grep -c '_mode="$(cat "$MODE_FILE"' "$TMP/tunnel" 2>/dev/null)" -ge 1 ]; then
	ok "надзиратель читает файл режима"
else
	fail "надзиратель не читает файл режима"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
