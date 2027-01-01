#!/bin/sh
# Тест: страница «Модем» открывается сразу, а данные обновляются в фоне.
#
# ЧТО ЛОВИТ:
#   В .124 страница «Модем» при открытии ВИСЛА: load() ждал фоновую
#   сборку данных модема, а та могла не отвечать минуту и дольше (порт
#   занят, модем не отвечает). Пользователь видел «загрузку» и думал,
#   что данные «грузятся с задержкой».
#
#   Теперь load() только запускает фоновую сборку и возвращается, а
#   страница следит за файлом состояния (watchFresh) и перерисовывается,
#   как только сборка запишет новые данные. Свежесть определяется по
#   времени изменения файла (mtime), а не по содержимому: значения модема
#   могут не измениться, а файл обновлён.
#
# На старом дереве тест падает: страница ждёт обновления при открытии.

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

# --- 1) load() не ждёт фоновую сборку --------------------------------------
if printf '%s' "$LOAD_FN" | grep -q 'watchFresh('; then
	fail "load(): ждёт обновления - страница виснет на «загрузке»"
else
	ok "load(): не ждёт обновления - страница открывается сразу"
fi

if printf '%s' "$LOAD_FN" | grep -q 'execRefresh()'; then
	ok "load(): фоновое обновление запускается"
else
	fail "load(): фоновое обновление не запускается"
fi

# --- 2) свежесть - по времени изменения файла -------------------------------
if grep -q 'function stateMtime' "$PAGE"; then
	ok "страница: есть stateMtime - свежесть по времени изменения файла"
else
	fail "страница: нет stateMtime"
fi

if grep -q 'fs.stat(STATE_FILE)' "$PAGE"; then
	ok "страница: читает время изменения файла состояния"
else
	fail "страница: не читает время изменения файла состояния"
fi

# --- 3) обновление подхватывается в фоне ------------------------------------
if grep -q 'function watchFresh' "$PAGE"; then
	ok "страница: есть watchFresh - следит за файлом в фоне"
else
	fail "страница: нет watchFresh"
fi

if grep -q 'watchFresh(MTIME)' "$PAGE"; then
	ok "страница: наблюдение запускается после отрисовки страницы"
else
	fail "страница: наблюдение не запускается"
fi

if grep -q 'MTIME = mtime' "$PAGE"; then
	ok "страница: время изменения файла запоминается при открытии"
else
	fail "страница: время изменения файла не запоминается"
fi

# --- 4) кнопка «Обновить» дожидается данных ---------------------------------
if grep -q 'watchFresh(mtime)' "$PAGE"; then
	ok "кнопка «Обновить» дожидается свежих данных"
else
	fail "кнопка «Обновить» не дожидается свежих данных"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты неблокирующего обновления пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
