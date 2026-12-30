#!/bin/sh
# Тест: в серии патчей есть тема LuCI Aurora со светлым и тёмным режимом,
# она включена в образ в build.sh и проверяется при сборке.
#
# Тема добавляется патчем 0266 (пакет package/luci-theme-aurora). Проверяем:
#   1) патч 0266 существует и содержит все нужные файлы темы (CSS, JS
#      toggl'а, ucode-шаблоны, uci-defaults);
#   2) в CSS есть светлая и тёмная палитры и режим auto через
#      prefers-color-scheme;
#   3) uci-defaults регистрирует тему и ставит её активной;
#   4) build.sh включает пакет в образ и проверяет его файлы в rootfs.
#
# Если задана OW_TEST (дерево OpenWrt с применённой серией, как в CI),
# дополнительно проверяем файлы в самом дереве.

set -u

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

REPO="$(cd "$(dirname "$0")/.." && pwd)"
PATCH="$REPO/patches/0266-luci-theme-aurora-light-dark-default.patch"
BUILD_SH="$REPO/build.sh"

[ -f "$PATCH" ] || { echo "FAIL: нет $PATCH"; exit 1; }
[ -f "$BUILD_SH" ] || { echo "FAIL: нет $BUILD_SH"; exit 1; }

# --- 1. Состав патча -------------------------------------------------------
for f in \
	"package/luci-theme-aurora/Makefile" \
	"package/luci-theme-aurora/htdocs/luci-static/aurora/css/cascade.css" \
	"package/luci-theme-aurora/htdocs/luci-static/resources/menu-aurora.js" \
	"package/luci-theme-aurora/htdocs/luci-static/resources/aurora-theme.js" \
	"package/luci-theme-aurora/ucode/template/themes/aurora/header.ut" \
	"package/luci-theme-aurora/ucode/template/themes/aurora/footer.ut" \
	"package/luci-theme-aurora/ucode/template/themes/aurora/sysauth.ut" \
	"package/luci-theme-aurora/ucode/template/themes/aurora/header_login.ut" \
	"package/luci-theme-aurora/ucode/template/themes/aurora/footer_login.ut" \
	"package/luci-theme-aurora/root/etc/uci-defaults/37-pejir-theme-aurora"; do
	grep -q "^diff --git a/$f " "$PATCH" && ok "в патче есть $f" \
		|| fail "в патче нет $f"
done

# --- 2. Светлая/тёмная палитра в CSS ---------------------------------------
CSS_HUNK="$(sed -n '/luci-static\/aurora\/css\/cascade.css/,/^diff --git/p' "$PATCH")"
echo "$CSS_HUNK" | grep -q 'html\[data-theme="dark"\]' \
	&& ok "в CSS есть тёмная палитра (html[data-theme=\"dark\"])" \
	|| fail "в CSS нет тёмной палитры"
echo "$CSS_HUNK" | grep -q 'prefers-color-scheme: dark' \
	&& ok "в CSS есть авто-режим по prefers-color-scheme" \
	|| fail "в CSS нет авто-режима по prefers-color-scheme"
echo "$CSS_HUNK" | grep -q ':root' \
	&& ok "в CSS есть светлая палитра (:root)" \
	|| fail "в CSS нет светлой палитры (:root)"

# --- 3. Переключатель темы в JS --------------------------------------------
JS_HUNK="$(sed -n '/resources\/aurora-theme.js/,/^diff --git/p' "$PATCH")"
echo "$JS_HUNK" | grep -q 'aurora-color-scheme' \
	&& ok "aurora-theme.js хранит выбор режима (aurora-color-scheme)" \
	|| fail "aurora-theme.js не хранит выбор режима"
echo "$JS_HUNK" | grep -q "data-theme" \
	&& ok "aurora-theme.js применяет режим через data-theme" \
	|| fail "aurora-theme.js не применяет data-theme"

# --- 4. uci-defaults: регистрация и активная тема ---------------------------
DEF_HUNK="$(sed -n '/uci-defaults\/37-pejir-theme-aurora/,/^diff --git/p' "$PATCH")"
echo "$DEF_HUNK" | grep -q 'luci.themes.Aurora=/luci-static/aurora' \
	&& ok "37-pejir-theme-aurora регистрирует тему в списке выбора" \
	|| fail "37-pejir-theme-aurora не регистрирует тему в списке"
echo "$DEF_HUNK" | grep -q 'luci.main.mediaurlbase=/luci-static/aurora' \
	&& ok "37-pejir-theme-aurora ставит Aurora активной темой" \
	|| fail "37-pejir-theme-aurora не ставит Aurora активной темой"

# --- 5. build.sh ------------------------------------------------------------
grep -q "^CONFIG_PACKAGE_luci-theme-aurora=y" "$BUILD_SH" \
	&& ok "build.sh включает luci-theme-aurora в образ" \
	|| fail "build.sh не включает luci-theme-aurora"
grep -q "www/luci-static/aurora/css/cascade.css" "$BUILD_SH" \
	&& ok "build.sh проверяет cascade.css темы в образе" \
	|| fail "build.sh не проверяет файлы темы Aurora в образе"
grep -q "etc/uci-defaults/37-pejir-theme-aurora" "$BUILD_SH" \
	&& ok "build.sh проверяет uci-defaults темы в образе" \
	|| fail "build.sh не проверяет uci-defaults темы в образе"

# --- 6. Дерево OpenWrt (если доступно, как в CI) -----------------------------
if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE"; exit 1; }
	PKG="$TREE/package/luci-theme-aurora"
	for f in htdocs/luci-static/aurora/css/cascade.css \
	         htdocs/luci-static/resources/menu-aurora.js \
	         htdocs/luci-static/resources/aurora-theme.js \
	         ucode/template/themes/aurora/header.ut \
	         ucode/template/themes/aurora/footer.ut \
	         ucode/template/themes/aurora/sysauth.ut \
	         root/etc/uci-defaults/37-pejir-theme-aurora; do
		[ -f "$PKG/$f" ] && ok "в дереве есть $f" || fail "в дереве нет $f"
	done
fi

echo
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1
