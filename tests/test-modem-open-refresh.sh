#!/bin/sh
# Тест: страница «Модем» обновляет данные модема при открытии.
#
# ЧТО ЛОВИТ:
#   Раньше страница только запускала фоновый опрос модема, но не ждала
#   его: значения на вкладке «Статус» оставались старыми до следующего
#   тика общего опроса (до 10 секунд), а при открытии страницы - до минуты
#   (столько длится цикл демона pejir-modem-cache). Теперь load() ждёт
#   свежих данных: пока страница открывается, LuCI показывает «загрузку»,
#   и к моменту отрисовки значения уже актуальные.
#
# На старом дереве тест падает: load() не ждёт обновления.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

PAGE="$TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/modem.js"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

[ -f "$PAGE" ] || { echo "FAIL: нет файла $PAGE"; exit 1; }

# Тело функции load() - проверяем именно её, а не всю страницу.
LOAD_FN="$(sed -n '/^\tload: function() {/,/^\t},/p' "$PAGE")"

if [ -z "$LOAD_FN" ]; then
	echo "FAIL: не нашли функцию load() в странице"
	exit 1
fi

# --- 1) load() запускает обновление и ждёт его -----------------------------
if printf '%s' "$LOAD_FN" | grep -q 'execRefresh().then(function() {'; then
	ok "load(): обновление запускается и его результат ожидается"
else
	fail "load(): обновление запускается, но результат не ожидается"
fi

if printf '%s' "$LOAD_FN" | grep -q 'waitFresh(text, 6)'; then
	ok "load(): ждёт свежих данных (waitFresh)"
else
	fail "load(): не ждёт свежих данных - значения останутся старыми"
fi

if printf '%s' "$LOAD_FN" | grep -q 'readStateFile().then(function(text)'; then
	ok "load(): текст состояния читается заранее - по нему видно, что данные обновились"
else
	fail "load(): нет заранее прочитанного состояния"
fi

# --- 2) при неудаче страница всё равно открывается -------------------------
if printf '%s' "$LOAD_FN" | grep -q '}).catch(function() {'; then
	ok "load(): неудача обновления не мешает открыть страницу"
else
	fail "load(): неудача обновления может помешать открыть страницу"
fi

# --- 3) кнопка «Обновить» продолжает работать ------------------------------
if grep -q 'L.bind(self.doCollect, self)' "$PAGE"; then
	ok "кнопка «Обновить» по-прежнему запускает опрос модема"
else
	fail "кнопка «Обновить» сломана"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты обновления при открытии страницы пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
