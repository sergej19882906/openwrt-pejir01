#!/bin/sh
# Тест: данные модема на странице «Модем» обновляются без долгого ожидания.
#
# ЧТО ЛОВИТ:
#   1) Данные на вкладке «Статус» отставали: их собирает фоновый демон
#      pejir-modem-cache раз в PEJIR_MODEM_CACHE_INTERVAL секунд (было
#      180 - три минуты), а страница только перечитывала файл
#      /tmp/pejir-modem.json. Кнопка «Обновить» тоже лишь перечитывала
#      файл - модем не опрашивался.
#   2) Нет способа обновить данные по требованию: демон не умеет
#      запускаться из браузера (в ACL не было гранта).
#
# На старом дереве тест падает: интервал 180, в ACL нет гранта на
# pejir-modem-cache refresh, на странице нет doCollect/execRefresh.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

LUCI="$TREE/package/luci-app-perenio"
MODEM="$TREE/package/modeminfo"

PAGE="$LUCI/htdocs/luci-static/resources/view/perenio/modem.js"
ACL="$LUCI/root/usr/share/rpcd/acl.d/luci-app-perenio.json"
INIT="$MODEM/root/etc/init.d/pejir-modem-cache"
COLLECT="$MODEM/root/usr/share/modeminfo/modeminfo"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

for f in "$PAGE" "$ACL" "$INIT" "$COLLECT"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 1) демон опрашивает модем чаще, чем раз в три минуты -----------------
if grep -q 'PEJIR_MODEM_CACHE_INTERVAL:-60' "$INIT"; then
	ok "демон: интервал опроса модема 60 с"
else
	iv="$(sed -n 's/.*PEJIR_MODEM_CACHE_INTERVAL:-\([0-9]*\).*/\1/p' "$INIT" | head -1)"
	fail "демон: интервал опроса модема ${iv:-?} с - данные отстают до трёх минут"
fi

if grep -q 'PEJIR_MODEM_CACHE_INTERVAL:-180' "$INIT"; then
	fail "демон: остался прежний интервал 180 с"
fi

# --- 2) ACL разрешает запустить фоновое обновление ------------------------
if grep -q '"/etc/init.d/pejir-modem-cache refresh"' "$ACL"; then
	ok "ACL: есть грант на запуск pejir-modem-cache refresh"
else
	fail "ACL: нет гранта на запуск pejir-modem-cache refresh - обновить данные из браузера нельзя"
fi

# --- 3) страница умеет обновлять данные по требованию ---------------------
if grep -q "var REFRESH_CMD = '/etc/init.d/pejir-modem-cache'" "$PAGE"; then
	ok "страница: знает команду фонового обновления"
else
	fail "страница: нет команды фонового обновления"
fi

if grep -q "REFRESH_ARGS = \[ 'refresh' \]" "$PAGE"; then
	ok "страница: запускает обновление с аргументом refresh"
else
	fail "страница: не запускает обновление с аргументом refresh"
fi

if grep -q 'function execRefresh' "$PAGE" && grep -q 'fs.exec(REFRESH_CMD, REFRESH_ARGS)' "$PAGE"; then
	ok "страница: есть execRefresh() - опрос модема запускается из страницы"
else
	fail "страница: нет execRefresh() - модем не опрашивается по требованию"
fi

# Функция ожидания обновления переименована: watchFresh() следит за
# временем изменения файла состояния (данные модема могут не измениться,
# а файл обновлён) - сравнивать содержимое бесполезно.
if grep -q 'function watchFresh' "$PAGE"; then
	ok "страница: ждёт свежих данных после запуска опроса"
else
	fail "страница: нет watchFresh() - данные не дождутся обновления"
fi

if grep -q 'doCollect: function' "$PAGE"; then
	ok "страница: есть действие doCollect"
else
	fail "страница: нет действия doCollect"
fi

if grep -q "L.bind(self.doCollect, self)" "$PAGE"; then
	ok "страница: кнопка «Обновить» запускает опрос модема"
else
	fail "страница: кнопка «Обновить» лишь перечитывает файл"
fi

# Обновление при открытии страницы живёт в load() - ищем его там,
# а не во всём файле: форма вызова менялась (execRefresh().then(...)).
LOAD_FN="$(sed -n '/^\tload: function() {/,/^\t},/p' "$PAGE")"

if printf '%s' "$LOAD_FN" | grep -q 'execRefresh()'; then
	ok "страница: при открытии страницы данные обновляются"
else
	fail "страница: при открытии страницы данные не обновляются"
fi

# --- 4) в JSON есть время обновления -------------------------------------
if grep -q '"ts": "$(date +%s)"' "$COLLECT"; then
	ok "сборщик: в JSON есть время обновления (ts)"
else
	fail "сборщик: в JSON нет времени обновления - свежесть данных не видна"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты обновления данных модема пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
