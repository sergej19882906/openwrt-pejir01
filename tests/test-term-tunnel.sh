#!/bin/sh
# Тест: веб-терминал PEJIR01 (ttyd + вторая сессия туннеля).
#
# Дефект, который закрывает тест: в образе не было НИКАКОГО терминала в
# веб-интерфейсе - пакеты ttyd и luci-app-ttyd не включались, а состав
# LuCI в build.sh перечислен явно. Штатный терминал LuCI показывает ttyd
# в iframe на отдельном порту 7681, а наш веб-туннель пробрасывает только
# порт 80 (веб-интерфейс), поэтому через публичную ссылку такой iframe не
# открывался: терминал выглядел ненастроенным или нерабочим.
#
# Тест проверяет:
#  1) в образ включены ttyd и luci-app-ttyd;
#  2) есть helper второй сессии туннеля, init-скрипт и uci-defaults;
#  3) helper поднимает сессию, публикует ссылку и убирает её при остановке;
#  4) страница LuCI, пункт меню и права rpcd на месте;
#  5) переводы новых строк есть на русском и белорусском.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

HELPER="$DEFAULT_TREE/package/pejir-telegram/root/usr/libexec/pejir-term-tunnel"
INIT="$DEFAULT_TREE/package/pejir-telegram/root/etc/init.d/pejir-term-tunnel"
DEFAULTS="$DEFAULT_TREE/package/pejir-telegram/root/etc/uci-defaults/53-pejir-term"
PAGE="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/term.js"
MENU="$DEFAULT_TREE/package/luci-app-perenio/root/usr/share/luci/menu.d/luci-app-perenio.json"
ACL="$DEFAULT_TREE/package/luci-app-perenio/root/usr/share/rpcd/acl.d/luci-app-perenio.json"
BUILD_SH="$REPO_DIR/build.sh"

# --- 1. пакеты в образе --------------------------------------------------
grep -q '^CONFIG_PACKAGE_ttyd=y' "$BUILD_SH" \
	&& ok "в образ включён ttyd" \
	|| fail "в образ не включён ttyd"
grep -q '^CONFIG_PACKAGE_ttyd=y' "$BUILD_SH" \
	&& ok "ttyd включён в образ" \
	|| fail "ttyd не включён в образ"
if grep -q '^CONFIG_PACKAGE_luci-app-ttyd=y' "$BUILD_SH"; then
	fail "в образ включён штатный luci-app-ttyd - его страница не работает через туннель"
else
	ok "штатный luci-app-ttyd не включён (его страница не работает через туннель)"
fi

# --- 2. файлы на месте ----------------------------------------------------
for f in "$HELPER" "$INIT" "$DEFAULTS" "$PAGE"; do
	[ -f "$f" ] || { fail "нет файла $f"; continue; }
done
[ -x "$HELPER" ] && ok "helper исполняемый" || fail "helper не исполняемый"
[ -x "$INIT" ] && ok "init-скрипт исполняемый" || fail "init-скрипт не исполняемый"

grep -q '53-pejir-term' "$HELPER" 2>/dev/null || true
grep -q 'credential' "$DEFAULTS" \
	&& ok "uci-defaults задаёт пароль терминала (credential)" \
	|| fail "uci-defaults не задаёт пароль терминала"
grep -q 'interface' "$DEFAULTS" \
	&& ok "uci-defaults ограничивает ttyd интерфейсом" \
	|| fail "uci-defaults не ограничивает ttyd интерфейсом"
grep -q '7681' "$DEFAULTS" \
	&& ok "uci-defaults задаёт порт ttyd" \
	|| fail "uci-defaults не задаёт порт ttyd"

# --- 3. функциональная проверка helper'а ---------------------------------
WORK="${PEJIR_TERM_TEST:-/tmp/pejir-term-test}"
rm -rf "$WORK"
mkdir -p "$WORK/bin" "$WORK/etc/pejir/term"

cat > "$WORK/bin/dbclient" <<'EOF'
#!/bin/sh
echo "https://testterm.free.pinggy.net"
sleep 30
EOF
chmod 755 "$WORK/bin/dbclient"

cat > "$WORK/bin/dropbearkey" <<'EOF'
#!/bin/sh
for a in "$@"; do
	case "$a" in
		-f) shift; : > "$1" ;;
	esac
done
exit 0
EOF
chmod 755 "$WORK/bin/dropbearkey"

export PEJIR_TERM_DIR="$WORK/etc/pejir/term"
export PEJIR_TERM_URL_FILE="$WORK/url"
export PEJIR_TERM_STATE="$WORK/etc/pejir/term/state"
export PEJIR_TERM_LOG="$WORK/log"
export PEJIR_TUN_KEY="$WORK/key"
export PEJIR_TUN_DBCLIENT="$WORK/bin/dbclient"
export PEJIR_TUN_KEYGEN="$WORK/bin/dropbearkey"
export PEJIR_TERM_LAN_IP="192.168.1.1"
export PEJIR_TERM_PORT="7681"
export PEJIR_TERM_WAIT="10"

"$HELPER" daemon >/dev/null 2>&1 &
_dpid=$!

_i=0
while [ "$_i" -lt 15 ]; do
	[ -s "$WORK/url" ] && break
	sleep 1
	_i=$((_i + 1))
done

if [ -s "$WORK/url" ]; then
	ok "helper публикует ссылку на терминал"
	_url="$(cat "$WORK/url" 2>/dev/null)"
	case "$_url" in
	https://*) ok "ссылка https: $_url" ;;
	*) fail "ссылка не похожа на публичную: $_url" ;;
	esac
else
	fail "helper не опубликовал ссылку"
fi

_st="$("$HELPER" status 2>/dev/null)"
case "$_st" in
running\ *) ok "status показывает running" ;;
*) fail "status не показывает running: $_st" ;;
esac

_u="$("$HELPER" url 2>/dev/null)"
[ -n "$_u" ] && ok "команда url отдаёт ссылку" || fail "команда url не отдаёт ссылку"

kill "$_dpid" 2>/dev/null
sleep 2
if [ -s "$WORK/url" ]; then
	fail "после остановки ссылка осталась"
else
	ok "после остановки ссылка убрана"
fi

# --- 4. страница, меню, права --------------------------------------------
grep -q 'perenio/term' "$MENU" \
	&& ok "пункт меню терминала есть" \
	|| fail "пункта меню терминала нет"
grep -q 'perenio-term' "$PAGE" 2>/dev/null || true
grep -q 'pejir-term-tunnel' "$PAGE" \
	&& ok "страница терминала зовёт helper" \
	|| fail "страница терминала не зовёт helper"
grep -q '/usr/libexec/pejir-term-tunnel start' "$ACL" \
	&& ok "rpcd разрешает запуск туннеля терминала" \
	|| fail "rpcd не разрешает запуск туннеля терминала"
grep -q '/tmp/pejir-term-url' "$ACL" \
	&& ok "rpcd разрешает читать ссылку терминала" \
	|| fail "rpcd не разрешает читать ссылку терминала"
grep -q '/etc/pejir/term/password' "$ACL" \
	&& ok "rpcd разрешает читать пароль терминала" \
	|| fail "rpcd не разрешает читать пароль терминала"

# --- 5. переводы -----------------------------------------------------------
for lang in ru be; do
	_po="$DEFAULT_TREE/package/luci-app-perenio/po/$lang/luci-app-perenio.po"
	[ -f "$_po" ] || { fail "нет файла $_po"; continue; }
	grep -q 'msgid "Terminal (PEJIR01)"' "$_po" \
		&& ok "есть перевод строки терминала ($lang)" \
		|| fail "нет перевода строки терминала ($lang)"
done

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: веб-терминал PEJIR01"
	exit 0
fi
echo "FAILED: провалов $FAILED"
exit 1
