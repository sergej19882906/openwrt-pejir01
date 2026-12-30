#!/bin/sh
# Тест: стили страницы «Модем» встроены в саму страницу.
#
# ЧТО ЛОВИТ:
#   В LuCI 25.12 отдельный css-файл страницы НЕ подключается сам:
#   ни через <link>, ни автоматически. На устройстве вкладки страницы
#   «Модем» поэтому шли вертикальным списком, а не горизонтальным
#   рядом (то же было со страницами SMS и Telegram).
#
#   Исправление: страница содержит копию modem.css (массив PM_CSS) и
#   вставляет её как <style id="pejir-modem-css"> в <head>.
#
# На старом дереве тест падает: в modem.js нет ни PM_CSS, ни loadCss(),
#   и правила раскладки вкладок (.pm-tabs) в странице нет.

set -u

OW_TEST="${OW_TEST:-}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

BASE="$OW_TEST/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio"
PAGE="$BASE/modem.js"
CSS="$BASE/modem.css"

if [ ! -f "$PAGE" ]; then
	fail "нет страницы modem.js"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

# --- 1) стили лежат в коде страницы --------------------------------------
grep -q 'var PM_CSS = \[' "$PAGE" \
	&& ok "в modem.js есть массив PM_CSS со стилями" \
	|| fail "в modem.js нет массива PM_CSS - стили не встроены в страницу"

grep -q 'pejir-modem-css' "$PAGE" \
	&& ok "стили вставляются как <style id=pejir-modem-css>" \
	|| fail "в modem.js нет вставки <style id=pejir-modem-css>"

grep -q 'function loadCss()' "$PAGE" \
	&& ok "есть функция loadCss()" \
	|| fail "в modem.js нет функции loadCss()"

grep -q 'loadCss();' "$PAGE" \
	&& ok "loadCss() вызывается при отрисовке страницы" \
	|| fail "loadCss() не вызывается - стили не применятся"

# --- 2) вкладки в ряд, а не списком ---------------------------------------
# Правило .pm-tabs должно задавать display: flex - это и есть ряд
# вкладок. Проверяем прямо в коде страницы.
if grep -A3 '\.pm-tabs {' "$PAGE" | grep -q 'display: flex'; then
	ok "вкладки выстроены в ряд (display: flex у .pm-tabs)"
else
	fail "в modem.js нет правила .pm-tabs с display: flex - вкладки пойдут списком"
fi

if grep -A6 '\.pm-tab {' "$PAGE" | grep -q 'display: inline-flex'; then
	ok "сама вкладка - inline-flex"
else
	fail "в modem.js нет правила .pm-tab с display: inline-flex"
fi

# --- 3) страница не надеется на внешний css --------------------------------
if grep -q 'stylesheet' "$PAGE" || grep -q "createElement('link'" "$PAGE"; then
	fail "страница подключает внешний css-файл - в LuCI 25.12 он не применится"
else
	ok "страница не подключает внешний css-файл"
fi

# --- 4) css-файл в образе остался и совпадает с кодом ---------------------
if [ ! -f "$CSS" ]; then
	fail "нет файла modem.css - он должен остаться в образе"
else
	ok "файл modem.css остался в образе"

	for sel in '--pm-accent' '--pm-mono' '.pm-tab.active' '.pm-tiles' '.pm-esim' '.pm-modems'; do
		grep -q -- "$sel" "$CSS" || fail "в modem.css нет $sel"
		grep -q -- "$sel" "$PAGE" || fail "в modem.js нет $sel (стили должны совпадать с modem.css)"
	done

	ok "стили в modem.css и в modem.js совпадают по составу"
fi

# --- 5) синтаксис ----------------------------------------------------------
if command -v node >/dev/null 2>&1; then
	if node --check "$PAGE" >/dev/null 2>&1; then
		ok "синтаксис modem.js в порядке"
	else
		fail "синтаксис modem.js сломан"
	fi
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1
