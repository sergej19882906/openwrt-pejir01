#!/bin/sh
# Проверка меню страницы «Модем».
#
# ЧТО ПРОВЕРЯЕМ:
#   1. Пункт меню модема называется «Modem device» - именно этот msgid в
#      базовом каталоге LuCI переводится как «Модем». Прежний
#      «Modem 5G (PEJIR01)» в русском интерфейсе выглядел как имя
#      другого устройства.
#   2. Отдельной страницы «SMS (Perenio)» в меню нет: SMS теперь вкладка
#      внутри страницы «Модем».
#   3. Сам пункт «Модем» и его путь perenio/modem на месте.
#   4. JSON файла меню валиден.
#
# На старом дереве тест падает: пункт называется «Modem 5G (PEJIR01)», а
# «SMS (Perenio)» есть в меню.

set -u

OW_TEST="${OW_TEST:-}"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

MENU="$OW_TEST/package/luci-app-perenio/root/usr/share/luci/menu.d/luci-app-perenio.json"

if [ ! -f "$MENU" ]; then
	fail "нет файла меню $MENU"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi
ok "файл меню на месте"

if python3 -m json.tool "$MENU" >/dev/null 2>&1; then
	ok "JSON меню валиден"
else
	fail "JSON меню невалиден"
fi

if grep -q '"Modem device"' "$MENU"; then
	ok "пункт модема назван «Modem device» (в ru - «Модем»)"
else
	fail "пункт модема назван не как «Modem device»"
fi

if grep -q 'Modem 5G (PEJIR01)' "$MENU"; then
	fail "в меню осталось название «Modem 5G (PEJIR01)»"
else
	ok "названия «Modem 5G (PEJIR01)» в меню нет"
fi

if grep -q 'perenio-sms' "$MENU"; then
	fail "в меню осталась отдельная страница SMS (Perenio)"
else
	ok "отдельной страницы SMS (Perenio) в меню нет"
fi

if grep -q '"path": "perenio/modem"' "$MENU"; then
	ok "пункт модема ведёт на perenio/modem"
else
	fail "пункт модема не ведёт на perenio/modem"
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1