#!/bin/sh
# Проверка меню LuCI: Telegram-бот и диагностика модема.
#
# ЧТО ПРОВЕРЯЕМ:
#   1. У Telegram-бота отдельная страница (perenio/tg) и отдельный пункт
#      меню в разделе «Службы» (admin/services/perenio-tg) - настройки
#      бота больше не лежат на странице SMS.
#   2. На странице SMS блока настроек бота больше нет, и упоминаний
#      бота тоже (патч 0262): бот живёт на отдельной странице.
#   3. Диагностика (perenio/diag) лежит в меню «Система»
#      (admin/system/perenio-diag) - патч 0266 перенёс её из «Модема».
#   4. JSON файла меню валиден.
#
# На старом дереве тест падает: нет пункта admin/services/perenio-tg,
# нет страницы perenio/tg, а диагностика лежит в admin/status/perenio-diag.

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
PAGES="$OW_TEST/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio"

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

# --- 1) пункт бота в разделе «Службы» ---------------------------------------
if grep -q '"admin/services/perenio-tg"' "$MENU"; then
	ok "пункт бота в разделе «Службы» (admin/services/perenio-tg)"
else
	fail "нет пункта admin/services/perenio-tg в меню"
fi

if grep -q '"path": "perenio/tg"' "$MENU"; then
	ok "пункт бота ведёт на perenio/tg"
else
	fail "пункт бота не ведёт на perenio/tg"
fi

if [ -f "$PAGES/tg.js" ]; then
	ok "страница бота на месте (perenio/tg.js)"
else
	fail "нет страницы perenio/tg.js"
fi

# --- 2) на странице SMS настроек бота больше нет ---------------------------
if grep -q "tg-token" "$PAGES/sms.js"; then
	fail "на странице SMS остались поля настроек бота"
else
	ok "на странице SMS полей настроек бота нет"
fi

# Со страницы SMS убраны и ссылка на страницу бота, и любое
# упоминание Telegram: бот живёт на отдельной странице «Службы ->
# Telegram-бот» (патч 0262).
if grep -qi "telegram" "$PAGES/sms.js"; then
	fail "на странице SMS остались упоминания Telegram-бота"
else
	ok "на странице SMS упоминаний Telegram-бота нет"
fi

if grep -q '"admin/services/perenio-tg"' "$MENU"; then
	ok "в меню есть пункт бота (admin/services/perenio-tg)"
else
	fail "в меню нет пункта admin/services/perenio-tg"
fi

if grep -q "handleTgSave" "$PAGES/sms.js"; then
	fail "на странице SMS остались обработчики настроек бота"
else
	ok "обработчики настроек бота убраны со страницы SMS"
fi

# --- 3) диагностика в меню «Система» ------------------------------------------
if grep -q '"admin/system/perenio-diag"' "$MENU"; then
	ok "диагностика в меню «Система» (admin/system/perenio-diag)"
else
	fail "нет пункта admin/system/perenio-diag в меню"
fi

if grep -q '"admin/modem/diag"' "$MENU"; then
	fail "диагностика всё ещё в меню «Модем»"
else
	ok "в меню «Модем» диагностики больше нет"
fi

if grep -q '"admin/status/perenio-diag"' "$MENU"; then
	fail "диагностика всё ещё в меню «Состояние»"
else
	ok "в меню «Состояние» диагностики больше нет"
fi

if grep -q '"path": "perenio/diag"' "$MENU"; then
	ok "пункт диагностики ведёт на perenio/diag"
else
	fail "пункт диагностики не ведёт на perenio/diag"
fi

# --- 4) страница бота сама работает ------------------------------------------
if [ -f "$PAGES/tg.js" ]; then
	if grep -q "uci.load('pejir_telegram')" "$PAGES/tg.js"; then
		ok "страница бота загружает конфиг моста перед сохранением"
	else
		fail "страница бота не загружает конфиг моста - сохранение не сработает"
	fi

	if grep -q "uci.save()" "$PAGES/tg.js" && grep -q "uci.apply()" "$PAGES/tg.js"; then
		ok "страница бота сохраняет и применяет настройки"
	else
		fail "страница бота не применяет настройки"
	fi

	if grep -q "pejir-tg" "$PAGES/tg.js"; then
		ok "страница бота зовёт helper pejir-tg"
	else
		fail "страница бота не зовёт helper pejir-tg"
	fi
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1
