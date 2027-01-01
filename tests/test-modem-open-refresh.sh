#!/bin/sh
# Тест: страница «Модем» обновляет данные модема при открытии - и не висит.
#
# ЧТО ЛОВИТ:
#   1) Страница запускала фоновую сборку, но не ждала её - значения на
#      вкладке «Статус» отставали до следующего тика общего опроса.
#   2) Починка (патч 0274) сделала хуже: load() стал ЖДАТЬ обновления, и
#      страница висела на «загрузке» до полутора минут - выглядело как
#      «тупит с задержкой». Теперь load() только запускает фоновую
#      сборку, а страница следит за файлом состояния (watchFresh) и
#      перерисовывается, как только данные обновились.
#
# На старом дереве тест падает: либо обновления при открытии нет, либо
# load() ждёт его и страница виснет.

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

LOAD_FN="$(sed -n '/^\tload: function() {/,/^\t},/p' "$PAGE")"

if [ -z "$LOAD_FN" ]; then
	echo "FAIL: не нашли функцию load() в странице"
	exit 1
fi

# --- 1) при открытии обновление запускается --------------------------------
if printf '%s' "$LOAD_FN" | grep -q 'execRefresh()'; then
	ok "load(): при открытии страницы запускается фоновое обновление"
else
	fail "load(): при открытии страницы обновление не запускается"
fi

# --- 2) страница не должна ждать обновления --------------------------------
if printf '%s' "$LOAD_FN" | grep -q 'watchFresh('; then
	fail "load(): ждёт обновления - страница виснет на «загрузке»"
else
	ok "load(): не ждёт обновления - страница открывается сразу"
fi

if grep -q 'function waitFresh(' "$PAGE"; then
	fail "в странице осталась функция waitFresh - страница может висеть"
else
	ok "в странице нет функции waitFresh"
fi

# --- 3) свежие данные подставляются в фоне ----------------------------------
if grep -q 'function watchFresh' "$PAGE"; then
	ok "страница: есть watchFresh - следит за обновлением файла"
else
	fail "страница: нет watchFresh - данные не обновятся в фоне"
fi

if grep -q 'function stateMtime' "$PAGE"; then
	ok "страница: свежесть файла определяется по времени изменения (mtime)"
else
	fail "страница: нет stateMtime"
fi

if grep -q 'watchFresh(MTIME)' "$PAGE"; then
	ok "страница: наблюдение за файлом запускается после отрисовки"
else
	fail "страница: наблюдение за файлом не запускается"
fi

# --- 4) кнопка «Обновить» по-прежнему работает ------------------------------
if grep -q 'L.bind(self.doCollect, self)' "$PAGE"; then
	ok "кнопка «Обновить» запускает опрос модема"
else
	fail "кнопка «Обновить» сломана"
fi

if grep -q 'watchFresh(mtime)' "$PAGE"; then
	ok "кнопка «Обновить» дожидается свежих данных"
else
	fail "кнопка «Обновить» не дожидается свежих данных"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты обновления при открытии страницы пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
