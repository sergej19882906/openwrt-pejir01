#!/bin/sh
# Тест: единая страница модема (PEJIR01).
#
# Задача: всё, что связано с модемом, должно быть на одной странице
# LuCI - состояние сети, диапазоны 3G/4G, параметры подключения, SIM,
# SMS, USSD и диагностика - и оформлено в стиле luci-app-5gmodem
# (шапка с вкладками-чипами, плитки параметров, свои переменные темы).
#
# Финальный вид страницы (релиз .110):
#   * вкладка «SMS» - страница сообщений встроена как модуль;
#   * вкладка «USSD» - USSD убран со страницы SMS;
#   * вкладка «eSIM» - условная, только если в образе есть lpac;
#   * переключатель модемов в шапке (для одного модема не показывается);
#   * переводы ru/be на все новые строки.
#
# Тест падает на дереве без патчей 0240 и 0243: страницы modem.js/modem.css
# там нет, в меню нет пункта, а страницы LTE и modeminfo всё ещё
# показываются отдельными пунктами.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE"; exit 1; }
else
	TREE="/workspace/ow-test"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

BASE="$TREE/package/luci-app-perenio"
PAGE="$BASE/htdocs/luci-static/resources/view/perenio/modem.js"
CSS="$BASE/htdocs/luci-static/resources/view/perenio/modem.css"
SMS="$BASE/htdocs/luci-static/resources/view/perenio/sms.js"
MENU="$BASE/root/usr/share/luci/menu.d/luci-app-perenio.json"
ACL="$BASE/root/usr/share/rpcd/acl.d/luci-app-perenio.json"
PO_RU="$BASE/po/ru/luci-app-perenio.po"
PO_BE="$BASE/po/be/luci-app-perenio.po"
MODEM_MENU="$TREE/package/luci-app-modeminfo/root/usr/share/luci/menu.d/luci-app-modeminfo.json"

# --- 1) файлы страницы -----------------------------------------------------
if [ -f "$PAGE" ]; then
	ok "страница модема есть (modem.js)"
else
	fail "нет страницы modem.js"
fi

if [ -f "$CSS" ]; then
	ok "файл стилей модема есть (modem.css)"
else
	fail "нет файла modem.css"
fi

# --- 2) содержимое страницы ------------------------------------------------
if [ -f "$PAGE" ]; then
	for id in pm-state pm-bands pm-conn pm-sim pm-sms pm-ussd pm-diag pm-esim; do
		grep -q "'$id'" "$PAGE" && ok "вкладка $id есть" || fail "нет вкладки $id"
	done

	grep -q '/tmp/pejir-modem.json' "$PAGE" \
		&& ok "страница читает файл состояния модема" \
		|| fail "страница не читает /tmp/pejir-modem.json"

	for h in pejir-band pejir-modem-ctl pejir-ussd perenio-diag 47-pejir-lte; do
		grep -q "$h" "$PAGE" && ok "страница зовёт $h" || fail "страница не зовёт $h"
	done

	grep -q 'mask(' "$PAGE" \
		&& ok "идентификаторы модема маскируются" \
		|| fail "идентификаторы модема не маскируются"

	grep -q "uci.set('network', 'lte', 'perenio_band'" "$PAGE" \
		&& ok "список диапазонов сохраняется в network.lte" \
		|| fail "список диапазонов не сохраняется в network.lte"

	# SMS встроена как модуль
	grep -q 'view.perenio.sms' "$PAGE" \
		&& ok "страница SMS подключается как модуль (view.perenio.sms)" \
		|| fail "страница SMS не подключается как модуль"

	grep -q 'loadSms' "$PAGE" \
		&& ok "есть функция подключения страницы SMS" \
		|| fail "нет функции подключения страницы SMS"

	# eSIM
	grep -q '/usr/libexec/pejir-lpac' "$PAGE" \
		&& ok "страница зовёт helper pejir-lpac" \
		|| fail "страница не зовёт helper pejir-lpac"

	grep -q "esimCall('present')" "$PAGE" \
		&& ok "страница проверяет наличие lpac через helper" \
		|| fail "страница не проверяет наличие lpac в образе"

	# В LuCI 25.12 у модуля fs нет метода access: звов его страница падала бы
	# с TypeError при открытии - вкладка eSIM не показывалась бы никогда.
	if grep -q 'fs\.access' "$PAGE"; then
		fail "страница зовёт fs.access - в LuCI 25.12 такого метода нет, страница упадёт"
	else
		ok "страница не зовёт fs.access (в LuCI 25.12 такого метода нет)"
	fi

	# переключатель модемов
	grep -q 'pm-modems' "$PAGE" \
		&& ok "в шапке есть переключатель модемов" \
		|| fail "в шапке нет переключателя модемов"

	grep -q 'MODEMS' "$PAGE" \
		&& ok "страница работает со списком модемов" \
		|| fail "страница не работает со списком модемов"
fi

# --- 3) USSD убран со страницы SMS -----------------------------------------
if [ -f "$SMS" ]; then
	if grep -q 'ussd-code' "$SMS"; then
		fail "USSD всё ещё на странице SMS - он должен быть на странице «Модем»"
	else
		ok "USSD со страницы SMS убран"
	fi

	# Упоминаний USSD на странице SMS больше нет: USSD живёт на
	# отдельной вкладке страницы «Модем» (патч 0262).
	if grep -q "USSD" "$SMS"; then
		fail "на странице SMS остались упоминания USSD"
		grep -n "USSD" "$SMS" | sed 's/^/     /'
	else
		ok "на странице SMS упоминаний USSD нет"
	fi
fi

# --- 4) стили в духе 5gmodem -----------------------------------------------
if [ -f "$CSS" ]; then
	grep -q -- '--pm-accent' "$CSS" \
		&& ok "своя переменная акцента (--pm-accent)" \
		|| fail "нет переменной --pm-accent"

	grep -q -- '--pm-mono' "$CSS" \
		&& ok "моноширинный шрифт для чисел" \
		|| fail "нет моноширинного шрифта"

	grep -q '\.pm-tab\.active' "$CSS" \
		&& ok "активная вкладка выделена" \
		|| fail "активная вкладка не выделена"

	grep -q '\.pm-tiles' "$CSS" \
		&& ok "плитки параметров оформлены" \
		|| fail "нет оформления плиток"

	grep -q '\.pm-esim' "$CSS" \
		&& ok "оформление вкладки eSIM есть" \
		|| fail "нет оформления вкладки eSIM"

	grep -q '\.pm-modems' "$CSS" \
		&& ok "оформление переключателя модемов есть" \
		|| fail "нет оформления переключателя модемов"
fi

# --- 5) меню: одна страница модема -----------------------------------------
if [ -f "$MENU" ]; then
	grep -q 'perenio/modem' "$MENU" \
		&& ok "в меню есть единая страница модема" \
		|| fail "в меню нет единой страницы модема"

	grep -q '"admin/modem"' "$MENU" \
		&& ok "в меню есть верхний пункт «Модем»" \
		|| fail "в меню нет верхнего пункта «Модем»"

	grep -q 'admin/status/perenio-lte' "$MENU" \
		&& fail "отдельный пункт настроек LTE всё ещё в меню" \
		|| ok "отдельного пункта настроек LTE в меню больше нет"
fi

if [ -f "$MODEM_MENU" ]; then
	if grep -q 'modem/main' "$MODEM_MENU"; then
		fail "страницы modeminfo всё ещё в меню - модем продублирован"
	else
		ok "страницы modeminfo из меню убраны - модем один"
	fi
fi

# --- 6) права на файл состояния --------------------------------------------
if [ -f "$ACL" ]; then
	grep -q '/tmp/pejir-modem.json' "$ACL" \
		&& ok "rpcd разрешает читать /tmp/pejir-modem.json" \
		|| fail "rpcd не разрешает читать /tmp/pejir-modem.json"
fi

# --- 7) переводы ------------------------------------------------------------
for PO in "$PO_RU" "$PO_BE"; do
	if [ ! -f "$PO" ]; then
		fail "нет файла переводов $PO"
		continue
	fi

	for s in "Activation code" "Profiles" "eUICC" "No profiles on the eUICC" "The state of the SMS service (smsd): the AT ports, the port from smsd.conf, the queue, the journal and the memory of the modem."; do
		grep -q "^msgid \"$s\"" "$PO" \
			&& ok "перевод есть: $s ($(basename "$(dirname "$PO")"))" \
			|| fail "нет перевода: $s ($(basename "$(dirname "$PO")"))"
	done
done

# --- 8) синтаксис страницы --------------------------------------------------
if [ -f "$PAGE" ] && command -v node >/dev/null 2>&1; then
	if node --check "$PAGE" >/dev/null 2>&1; then
		ok "синтаксис страницы модема в порядке"
	else
		fail "синтаксис страницы модема сломан"
	fi
fi

if [ -f "$SMS" ] && command -v node >/dev/null 2>&1; then
	if node --check "$SMS" >/dev/null 2>&1; then
		ok "синтаксис страницы SMS в порядке"
	else
		fail "синтаксис страницы SMS сломан"
	fi
fi

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: модем собран на одной странице и оформлен в стиле 5gmodem"
	exit 0
fi

echo "FAILED: провалов $FAILED"
exit 1
