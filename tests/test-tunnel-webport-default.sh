#!/bin/sh
# Тест: конфиг туннеля приводится к виду текущей прошивки (релиз .97).
#
# Что проверяем:
#
# 114) пакет ставит uci-defaults, который добавляет в сохранённый конфиг
#      туннеля опцию webport (она появилась в .96, но у обновлённых с
#      прежней версии её в конфиге нет);
# 115) этот же скрипт переключает устаревший выбор сервиса
#      localhost.run на pinggy.io (тот, что пробуется первым);
# 116) в поставляемом конфиге сервис по умолчанию - pinggy.io.
#
# Тест обязан падать на старом коде (.96): там такого скрипта нет.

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
DEF="$PKG/root/etc/uci-defaults/51-pejir-tunnel-webport"
CFG="$PKG/root/etc/config/pejir_tunnel"

# --- 114) скрипт uci-defaults есть и ставится -----------------------------

if [ -f "$DEF" ]; then
	ok "есть uci-defaults 51-pejir-tunnel-webport"
else
	fail "нет uci-defaults 51-pejir-tunnel-webport"
	echo "провалено проверок: $FAILED"
	exit 1
fi

if grep -q '51-pejir-tunnel-webport' "$PKG/Makefile" 2>/dev/null; then
	ok "пакет устанавливает скрипт в /etc/uci-defaults"
else
	fail "пакет не устанавливает скрипт в /etc/uci-defaults"
fi

# --- поведение: скрипт добавляет webport ----------------------------------

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-webport-$$)"
mkdir -p "$TMP/bin" "$TMP/state"
trap 'rm -rf "$TMP"' EXIT INT TERM

cat > "$TMP/bin/uci" <<'UCI_EOF'
#!/bin/sh
# Подделка uci: хранит значения в файлах по имени опции.
_s="${FAKE_UCI_STATE:?}"
case "$1" in
	-q) shift ;;
esac
_cmd="$1"
shift
case "$_cmd" in
	get)
		if [ -f "$_s/$1" ]; then
			cat "$_s/$1"
			exit 0
		fi
		exit 1
		;;
	set)
		_k="${1%%=*}"
		_v="${1#*=}"
		mkdir -p "$_s"
		printf '%s' "$_v" > "$_s/$_k"
		exit 0
		;;
	commit)
		exit 0
		;;
esac
exit 0
UCI_EOF
chmod 0755 "$TMP/bin/uci"

# Сценарий 1: в конфиге нет ни webport, ни service.
FAKE_UCI_STATE="$TMP/state" PATH="$TMP/bin:$PATH" sh "$DEF" >/dev/null 2>&1

if [ -f "$TMP/state/pejir_tunnel.main.webport" ]; then
	_v="$(cat "$TMP/state/pejir_tunnel.main.webport")"
	if [ "$_v" = "80" ]; then
		ok "скрипт добавляет webport '80', если опции нет"
	else
		fail "скрипт добавил webport='$_v' вместо '80'"
	fi
else
	fail "скрипт не добавил опцию webport"
fi

if [ ! -f "$TMP/state/pejir_tunnel.main.service" ]; then
	ok "скрипт не трогает service, если его нет в конфиге"
else
	fail "скрипт добавил service, которого не было"
fi

# Сценарий 2: в конфиге остался старый сервис localhost.run.
rm -rf "$TMP/state"
mkdir -p "$TMP/state"
printf '%s' "localhost.run" > "$TMP/state/pejir_tunnel.main.service"

FAKE_UCI_STATE="$TMP/state" PATH="$TMP/bin:$PATH" sh "$DEF" >/dev/null 2>&1

# --- 115) старый сервис меняется на pinggy.io -------------------------------

if [ -f "$TMP/state/pejir_tunnel.main.service" ]; then
	_v="$(cat "$TMP/state/pejir_tunnel.main.service")"
	if [ "$_v" = "pinggy.io" ]; then
		ok "устаревший сервис localhost.run меняется на pinggy.io"
	else
		fail "сервис остался '$_v' вместо pinggy.io"
	fi
else
	fail "скрипт не поменял сервис"
fi

# --- 116) поставляемый конфиг: сервис по умолчанию pinggy.io ---------------

if [ -f "$CFG" ] && grep -q "option service 'pinggy.io'" "$CFG" 2>/dev/null; then
	ok "в поставляемом конфиге сервис по умолчанию - pinggy.io"
else
	fail "в поставляемом конфиге сервис по умолчанию не pinggy.io"
fi

if [ -f "$CFG" ] && grep -q "option webport '80'" "$CFG" 2>/dev/null; then
	ok "в поставляемом конфиге есть webport '80'"
else
	fail "в поставляемом конфиге нет webport '80'"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
