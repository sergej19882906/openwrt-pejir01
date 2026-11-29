#!/bin/sh
# Тест: пункты меню порта переводятся (русский, белорусский, английский).
#
# Что было не так. Названия пунктов меню лежат в
# /usr/share/luci/menu.d/<пакет>.json в поле "title". Раньше там были
# зашиты русские строки ("Батарея (Perenio)", "Заводские данные
# (Perenio)" и так далее), поэтому в белорусском и английском
# интерфейсе эти подразделы оставались на русском - пользователь видел
# русские подписи в нерусском меню.
#
# Как это работает в LuCI 25.12. Тема Argon грузит с сервера словарь
# переводов текущего языка (window.TR, контроллер admin/translations),
# и клиент переводит по нему подписи меню. Значит, чтобы пункт меню
# переводился, его "title" должен совпадать с msgid в каталоге
# (/usr/lib/lua/luci/i18n/*.lmo).
#
# Поэтому:
#   - title в JSON задаётся по-английски (это msgid);
#   - в po/ru лежит русский перевод - русский интерфейс не меняется;
#   - в po/be лежит белорусский перевод;
#   - английский интерфейс показывает сам msgid, без перевода.
#
# Что проверяется:
#   1) в title нет кириллицы (это msgid, а не перевод);
#   2) для каждого title есть непустой msgstr в po/ru и po/be;
#   3) то же самое для пункта меню страницы прошивки (pejir-ota).

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

PERENIO="$DEFAULT_TREE/package/luci-app-perenio"
OTA="$DEFAULT_TREE/package/pejir-ota"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

# msgstr для msgid из .po (пустая строка, если перевода нет)
po_translation() {
	pofile="$1"
	msgid="$2"

	awk -v want="$msgid" '
		/^msgid / { id = substr($0, 7); gsub(/^"|"$/, "", id); next }
		/^msgstr / { str = substr($0, 8); gsub(/^"|"$/, "", str);
			if (id == want && str != "") { print str; exit } }
	' "$pofile"
}

# --- 1) пункты меню порта ----------------------------------------------------
WORK_TITLES="$(mktemp)"
trap 'rm -f "$WORK_TITLES"' EXIT INT TERM

MENU="$PERENIO/root/usr/share/luci/menu.d/luci-app-perenio.json"
PO_RU="$PERENIO/po/ru/luci-app-perenio.po"
PO_BE="$PERENIO/po/be/luci-app-perenio.po"

if [ ! -f "$MENU" ]; then
	fail "нет файла меню: $MENU"
	echo "Провалено тестов: $FAILED"
	exit 1
fi

if [ ! -f "$PO_RU" ] || [ ! -f "$PO_BE" ]; then
	fail "нет каталогов переводов luci-app-perenio (ru/be)"
fi

count=0
python3 -c "
import json
d = json.load(open('$MENU', encoding='utf-8'))
for v in d.values():
    print(v.get('title', ''))
" | while IFS= read -r t; do
	[ -n "$t" ] || continue

	# Название должно быть английским: это msgid, по которому ищется
	# перевод. Кириллица означала бы, что пункт останется русским.
	if printf '%s' "$t" | LC_ALL=C grep -q '[^ -~]'; then
		echo "FAIL: название пункта меню не английское (останется русским): $t"
		continue
	fi

	ru="$(po_translation "$PO_RU" "$t")"
	be="$(po_translation "$PO_BE" "$t")"

	if [ -z "$ru" ]; then
		echo "FAIL: нет русского перевода для пункта меню: $t"
	else
		echo "OK: русский перевод есть: $t -> $ru"
	fi

	if [ -z "$be" ]; then
		echo "FAIL: нет белорусского перевода для пункта меню: $t"
	else
		echo "OK: белорусский перевод есть: $t -> $be"
	fi
done > "$WORK_TITLES" 2>&1

while IFS= read -r line; do
	case "$line" in
	OK:*)   ok "${line#OK: }" ;;
	FAIL:*) fail "${line#FAIL: }" ;;
	esac
done < "$WORK_TITLES"

count="$(grep -c '^OK: русский перевод есть' "$WORK_TITLES" 2>/dev/null)" || count=0

if [ "$count" -ge 8 ]; then
	ok "проверено пунктов меню: $count"
else
	fail "пунктов меню слишком мало: $count (ожидалось не меньше 8)"
fi

# --- 2) пункт меню страницы прошивки -----------------------------------------
MENU_OTA="$OTA/root/usr/share/luci/menu.d/luci-app-pejir-ota.json"

if [ -f "$MENU_OTA" ]; then
	title="$(python3 -c "
import json
d = json.load(open('$MENU_OTA', encoding='utf-8'))
print(list(d.values())[0].get('title', ''))
")"

	for pair in "$OTA/po/ru/luci-app-pejir-ota.po:ru" "$OTA/po/be/luci-app-pejir-ota.po:be"; do
		pofile="${pair%%:*}"
		lang="${pair##*:}"

		tr="$(po_translation "$pofile" "$title")"
		if [ -n "$tr" ]; then
			ok "перевод пункта меню прошивки ($lang): $title -> $tr"
		else
			fail "нет перевода ($lang) для пункта меню прошивки: $title"
		fi
	done
else
	fail "нет файла меню страницы прошивки: $MENU_OTA"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты многоязычного меню пройдены"
