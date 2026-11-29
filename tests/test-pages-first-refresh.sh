#!/bin/sh
# Тест: страницы показывают данные сразу, а не через десятки секунд.
#
# Дефект, который закрывает тест. В LuCI общий опрос (poll.add) выполняет
# новую запись только на ближайшем общем тике - тики идут раз в секунду,
# а запись с интервалом 20-30 секунд срабатывает, когда tick кратен
# интервалу. То есть свежая запись может ждать до своего интервала
# (до 20-30 секунд, а на практике - около минуты).
#
# Страницы «Батарея и питание», «SMS» и «Заводские данные» читали данные
# ТОЛЬКО из этого опроса, поэтому после открытия страницы долго стояли
# пустые поля («…», «Loading…»), хотя файлы с данными уже давно лежали
# на диске.
#
# Проверяется:
#   1) страница запускает первое чтение сразу после открытия;
#   2) чтение вынесено в отдельную функцию, которую можно вызвать сразу;
#   3) обновление по расписанию осталось;
#   4) страница батареи не запускает процессы сама (это тормозит интерфейс).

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

BASE="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources"
BATT="$BASE/view/perenio/battery.js"
SMS="$BASE/view/perenio/sms.js"
IDATA="$BASE/view/perenio/idata.js"
IND="$BASE/battery-indicator.js"
ACL="$DEFAULT_TREE/package/luci-app-perenio/root/usr/share/rpcd/acl.d/luci-app-perenio.json"

for f in "$BATT" "$SMS" "$IDATA" "$IND" "$ACL"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 1) страница батареи ----------------------------------------------------
if grep -q "window.setTimeout(startUpdate" "$BATT" 2>/dev/null; then
	ok "страница батареи запускает первое чтение сразу"
else
	fail "страница батареи ждёт тик опроса - данные появляются через минуту"
fi

if grep -q "^function update()" "$BATT" 2>/dev/null; then
	ok "чтение данных батареи вынесено в функцию update()"
else
	fail "нет отдельной функции update() на странице батареи"
fi

if grep -q "poll.add(update, 30)" "$BATT" 2>/dev/null; then
	ok "страница батареи обновляет данные по расписанию (раз в 30 секунд)"
else
	fail "страница батареи больше не обновляет данные по расписанию"
fi

# --- 2) страница SMS --------------------------------------------------------
if grep -q "window.setTimeout(startRefresh" "$SMS" 2>/dev/null; then
	ok "страница SMS запускает первое чтение сразу"
else
	fail "страница SMS ждёт тик опроса - переписка появляется с задержкой"
fi

if grep -q "^function refreshAll()" "$SMS" 2>/dev/null; then
	ok "чтение очереди SMS вынесено в функцию refreshAll()"
else
	fail "нет отдельной функции refreshAll() на странице SMS"
fi

if grep -q "poll.add(refreshAll, 20)" "$SMS" 2>/dev/null; then
	ok "страница SMS обновляет переписку по расписанию (раз в 20 секунд)"
else
	fail "страница SMS больше не обновляет переписку по расписанию"
fi

# --- 3) страница заводских данных -------------------------------------------
if grep -q "window.setTimeout(startRefresh" "$IDATA" 2>/dev/null; then
	ok "страница заводских данных запускает первое чтение сразу"
else
	fail "страница заводских данных ждёт тик опроса"
fi

# --- 4) страница не запускает процессы --------------------------------------
# STM32 опрашивает фоновый демон. Если страница сама запускает "mcu getsys",
# то каждый её опрос поднимает процесс на стороне роутера - интерфейс
# тормозит (это правило проверяет ещё и tests/test-battery.sh).
if grep -q "fs.exec('/usr/bin/mcu'" "$BATT" 2>/dev/null; then
	fail "страница батареи сама запускает mcu - весь интерфейс будет тормозить"
else
	ok "страница батареи не запускает процессы (данные берёт у демона)"
fi

# --- 5) значок в шапке -------------------------------------------------------
if grep -q "^update();" "$IND" 2>/dev/null; then
	ok "значок батареи в шапке тоже читает данные сразу"
else
	fail "значок батареи ждёт тик опроса"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
