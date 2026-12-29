#!/bin/sh
# Тест: белорусский интерфейс LuCI (переводы .be.lmo).
#
# В LuCI 25.12 штатного белорусского каталога нет: пакеты luci-i18n-*-*
# собираются только для языков из списка в luci.mk, и "be" там отсутствует.
# Но dispatcher грузит каталоги по маске "*.<lang>.lmo" из
# /usr/lib/lua/luci/i18n (load_catalog в dispatcher.uc) - поэтому
# достаточно положить .be.lmo рядом с .ru.lmo, и весь штатный интерфейс
# переводится на белорусский.
#
# Проверяется:
#   1) есть пакет luci-i18n-pejir-be с каталогами po/be;
#   2) набор доменов совпадает с русскими каталогами образа;
#   3) в каждом .po msgid английские, msgstr непустые (переведены);
#   4) переведены строки штатных страниц LuCI (интерфейс, сеть, Wi-Fi);
#   5) страницы порта (luci-app-perenio, luci-app-pejir-ota) тоже имеют
#      каталог be и собираются в .be.lmo;
#   6) язык be зарегистрирован в luci.languages (иначе его нет в штатном
#      списке языков LuCI и не работает автоопределение по браузеру);
#   7) переключатель языка в шапке предлагает be.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TESTROOT="$OW_TEST"
else
	TESTROOT="$(cd "$(dirname "$0")/.." && pwd)"
fi

BEPKG="$TESTROOT/package/luci-i18n-pejir-be"
PERENIO="$TESTROOT/package/luci-app-perenio"
OTA="$TESTROOT/package/pejir-ota"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "ПРОВАЛ: $1"; FAILED=$((FAILED + 1)); }

# --- 1) пакет с белорусскими каталогами ------------------------------------
if [ -d "$BEPKG/po/be" ]; then
	ok "каталог po/be пакета luci-i18n-pejir-be на месте"
else
	fail "нет каталога $BEPKG/po/be"
fi

if [ -f "$BEPKG/Makefile" ]; then
	ok "Makefile пакета luci-i18n-pejir-be на месте"
else
	fail "нет Makefile пакета luci-i18n-pejir-be"
fi

# --- 2) набор доменов ------------------------------------------------------
# Домены должны совпадать с русскими каталогами в образе, иначе часть
# интерфейса останется на русском или английском.
# Каталогов banip, nlbwmon и statistics нет: сами пакеты убраны из
# образа, поэтому нет и русских каталогов этих доменов.
DOMAINS="base firewall package-manager ddns sqm
vnstat2 status atinout modeminfo argon-config amneziawg"

for d in $DOMAINS; do
	if [ -f "$BEPKG/po/be/$d.po" ]; then
		ok "каталог be для домена $d"
	else
		fail "нет каталога be для домена $d"
	fi
done

# --- 3) содержимое каталогов ------------------------------------------------
for f in "$BEPKG"/po/be/*.po; do
	[ -f "$f" ] || continue
	name="$(basename "$f")"

	# msgid - английские исходные строки LuCI, msgstr - перевод.
	# Проверяем, что переведены почти все строки: пустых msgstr (кроме
	# заголовка каталога) быть не должно.
	empty="$(grep -c '^msgstr ""$' "$f" || true)"
	# одна пустая строка - это заголовок каталога (msgid "")
	if [ "${empty:-0}" -gt 1 ]; then
		fail "$name: есть непустые непереведённые строки (пустых msgstr: $empty)"
	else
		ok "$name: все строки переведены"
	fi

	# Заголовок каталога: язык должен быть be, иначе LuCI не примет файл
	grep -q '"Language: be' "$f" || fail "$name: в заголовке нет Language: be"
	grep -q '"Plural-Forms:' "$f" || fail "$name: в заголовке нет Plural-Forms"
done

# --- 4) ключевые строки штатного интерфейса переведены ----------------------
# Если эти строки не переведены, белорусский точно не работает.
#
# Важно: домен "base" в LuCI 25.12 покрывает не только luci-base, но и
# все luci-mod-* (network, system, status) - их строки попадают в
# base.pot. Домены firewall и package-manager содержат только свои
# собственные надписи, поэтому общие строки ищем в base.
for s in "Save & Apply" "Interface" "Network" "Wireless" "Hostname" "Gateway" "Password" "Status" "System" "Settings"; do
	if grep -A1 -F "msgid \"$s\"" "$BEPKG/po/be/base.po" | grep -q 'msgstr "[^"]'; then
		ok "base: переведено \"$s\""
	else
		fail "base: не переведено \"$s\""
	fi
done

# Свои надписи каждого домена (берём те строки, которые в этом домене
# действительно есть).
for pair in "firewall:Firewall" "firewall:-- add IP --" \
            "package-manager:Installed" "package-manager:Available" \
            "ddns:Domain" \
            "sqm:Advanced Configuration" \
            "vnstat2:Interface" \
            "modeminfo:Modem" "atinout:AT Commands" \
            "argon-config:Action" "amneziawg:AmneziaWG Settings" \
            "status:Never"; do
	d="${pair%%:*}"
	s="${pair#*:}"
	f="$BEPKG/po/be/$d.po"
	[ -f "$f" ] || continue
	if grep -A1 -F "msgid \"$s\"" "$f" | grep -q 'msgstr "[^"]'; then
		ok "$d: переведено \"$s\""
	else
		fail "$d: не переведено \"$s\""
	fi
done

# --- 5) страницы порта -----------------------------------------------------
for p in "$PERENIO:luci-app-perenio" "$OTA:luci-app-pejir-ota"; do
	dir="${p%%:*}"
	dom="${p##*:}"
	if [ -f "$dir/po/be/$dom.po" ]; then
		ok "белорусский каталог страниц порта: $dom"
	else
		fail "нет белорусского каталога страниц порта: $dom"
	fi
	if grep -q "po/be/$dom.po" "$dir/Makefile"; then
		ok "$dom: .be.lmo собирается в Makefile"
	else
		fail "$dom: в Makefile нет сборки .be.lmo из po/be"
	fi
done

# --- 6) язык be в списке языков LuCI ---------------------------------------
# Без записи luci.languages.be белорусского нет в штатном выпадающем
# списке LuCI (Система -> Настройки -> Язык) и не работает определение
# языка по Accept-Language браузера.
if grep -q "luci.languages.be=" "$BEPKG/Makefile"; then
	ok "язык be регистрируется в luci.languages"
else
	fail "в Makefile нет записи luci.languages.be"
fi

# --- 7) переключатель языка в шапке ----------------------------------------
IND="$PERENIO/htdocs/luci-static/resources/language-indicator.js"
if [ -f "$IND" ]; then
	if grep -q "code: 'be'" "$IND"; then
		ok "в переключателе языка есть белорусский"
	else
		fail "в переключателе языка нет белорусского"
	fi
else
	fail "нет $IND"
fi

# --- итого ------------------------------------------------------------------
if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты белорусского интерфейса пройдены"
exit 0
