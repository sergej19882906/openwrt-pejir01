#!/bin/sh
# Тест: kmod-amneziawg собирается из версии с фиксами размеров junk-пакетов.
#
# Дефект, который закрывает тест: в kmod 3.1.20260906 (и раньше) не было
# проверок размера junk-тега и суммарного размера junk-спецификации.
# Из-за этого входящий трафик вставал примерно через четыре пакета:
# соединение устанавливалось, но данные не передавались (апстрим
# amneziawg-linux-kernel-module, issue #10). Фиксы вошли в 3.1.20261113-02:
#   - fix: reject negative junk tag sizes
#   - fix: bound aggregate junk spec size (JP_MAX_PACKET_SIZE 65535)
#   - compat: cover ubuntu backport of setup_udp_tunnel_sock
#
# Тест проверяет, что в дереве для сборки взят именно тот релиз модуля.
# Без этого в образ попадёт старый kmod, и туннель будет молча принимать
# соединение, не передавая данные.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

KMOD_MK="$DEFAULT_TREE/package/kmod-amneziawg/Makefile"
TOOLS_MK="$DEFAULT_TREE/package/amneziawg-tools/Makefile"

[ -f "$KMOD_MK" ] || { echo "FAIL: нет файла $KMOD_MK"; exit 1; }

# --- 1. версия kmod не ниже 3.1.20261113 ---------------------------------
PKG_VERSION="$(sed -n 's/^PKG_VERSION:=\{1,2\}\([^ ]*\)$/\1/p' "$KMOD_MK" | head -1)"
[ -n "$PKG_VERSION" ] || { fail "в $KMOD_MK нет PKG_VERSION"; PKG_VERSION=""; }

REQUIRED="3.1.20261113"

if [ -n "$PKG_VERSION" ]; then
	base_ver="${PKG_VERSION%%-*}"
	base_req="${REQUIRED%%-*}"
	cmp="$(printf '%s %s\n' "$base_ver" "$base_req" | awk '
		{
			split($1, a, "."); split($2, b, ".");
			for (i = 1; i <= 3; i++) {
				if (a[i] + 0 > b[i] + 0) { print "newer"; exit }
				if (a[i] + 0 < b[i] + 0) { print "older"; exit }
			}
			print "same"
		}')"

	case "$cmp" in
	newer) ok "kmod-amneziawg $PKG_VERSION (нужна $REQUIRED или новее)" ;;
	same)
		ok "kmod-amneziawg $PKG_VERSION (нужна $REQUIRED или новее)"
		;;
	older)
		fail "kmod-amneziawg $PKG_VERSION — а нужна $REQUIRED или новее (в старой версии входящий трафик вставал после ~4 пакетов)"
		;;
	*)
		fail "не удалось сравнить версию kmod '$PKG_VERSION' с '$REQUIRED'"
		;;
	esac
fi

# --- 2. исходники берутся из того же тега --------------------------------
SRC_VER="$(sed -n 's/^PKG_SOURCE_VERSION:=\{1,2\}\([^ ]*\)$/\1/p' "$KMOD_MK" | head -1)"
[ -n "$SRC_VER" ] || fail "в $KMOD_MK нет PKG_SOURCE_VERSION"

if [ -n "$SRC_VER" ] && [ -n "$PKG_VERSION" ]; then
	case "$SRC_VER" in
	"v\$(PKG_VERSION)") ok "исходники kmod берутся по тегу версии ($SRC_VER)" ;;
	"v$PKG_VERSION")   ok "исходники kmod берутся по тегу $SRC_VER" ;;
	*)
		fail "PKG_SOURCE_VERSION='$SRC_VER' не соответствует версии $PKG_VERSION - соберётся не тот модуль"
		;;
	esac
fi

# --- 3. версия модуля попадает в .info -------------------------------------
grep -q 'WIREGUARD_VERSION="\$(PKG_VERSION)"' "$KMOD_MK" \
	&& ok "версия модуля подставляется из PKG_VERSION" \
	|| fail "в $KMOD_MK нет WIREGUARD_VERSION=\"\$(PKG_VERSION)\" - в .info будет старая версия"

# --- 4. пользовательские инструменты не старше нужного -------------------
if [ -f "$TOOLS_MK" ]; then
	TOOLS_VERSION="$(sed -n 's/^PKG_VERSION:=\{1,2\}\([^ ]*\)$/\1/p' "$TOOLS_MK" | head -1)"
	case "$TOOLS_VERSION" in
	3.1.*|3.2.*) ok "amneziawg-tools $TOOLS_VERSION совместим с kmod $PKG_VERSION" ;;
	*) fail "amneziawg-tools $TOOLS_VERSION — несовместимая ветка для kmod $PKG_VERSION" ;;
	esac
else
	fail "нет файла $TOOLS_MK"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: kmod AmneziaWG с фиксами junk-размеров"
	exit 0
fi
echo "FAILED: провалов $FAILED"
exit 1