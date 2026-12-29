#!/bin/sh
# Тест: страницы LuCI действительно рисуются (а не только парсятся).
#
# ЧТО ПРОВЕРЯЕМ:
#   node --check ловит только синтаксис. Ошибка времени выполнения
#   (например, локальная переменная затенила функцию) проходит мимо:
#   в .110 страница «Модем» падала с "TypeError: tabs is not a function"
#   и не открывалась вообще.
#
#   Поэтому страницы запускаются в node с заглушками LuCI (E, L, fs,
#   uci, ui, poll, dom, document) и вызывается render(). Ошибка - это
#   ненулевой код возврата и текст на stderr.
#
# На старом дереве тест падает: render() страницы «Модем» падает с
# "tabs is not a function".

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

HARNESS="$REPO/tests/helpers/modem-render-harness.js"
if [ ! -f "$HARNESS" ]; then
	fail "нет харнесса $HARNESS"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

if ! command -v node >/dev/null 2>&1; then
	echo "  ПРОПУСК: node не установлен"
	exit 0
fi

if ! node --check "$HARNESS" >/dev/null 2>&1; then
	fail "харнесс не проходит node --check"
else
	ok "харнесс синтаксически корректен"
fi

for page in modem sms tg; do
	JS="$OW_TEST/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/$page.js"
	if [ ! -f "$JS" ]; then
		fail "нет страницы $page.js"
		continue
	fi
	OUT="$(node "$HARNESS" "$JS" 2>&1)"
	if printf '%s' "$OUT" | grep -q '^RENDER_OK$'; then
		ok "страница $page.js отрисовалась без ошибок"
	else
		fail "страница $page.js не отрисовалась:"
		printf '%s\n' "$OUT" | sed 's/^/       /' | head -5
	fi
done

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1