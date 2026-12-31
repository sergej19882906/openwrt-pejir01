#!/bin/sh
# Тест: значки в шапке ведут на существующие страницы LuCI.
#
# ЧТО ЛОВИТ:
#   1) Значок непрочитанных SMS в шапке вёл на admin/status/perenio-sms,
#      а такой страницы в меню LuCI нет: переписка живёт вкладкой «SMS»
#      на странице «Модем». Пользователь получал 404 «No page is
#      registered at '/admin/status/perenio-sms'».
#   2) То же со значком сети: admin/status/perenio-lte тоже никогда не
#      был зарегистрирован - настройки LTE живут вкладкой «Настройки LTE»
#      на странице «Модем».
#   3) Общая проверка: любая ссылка, которую значок в шапке показывает
#      пользователю, обязана быть зарегистрированной страницей.
#
# На старом дереве тест падает: обе ссылки ведут на несуществующие
# страницы, а страница «Модем» не умеет открываться по якорю.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

RES="$TREE/package/luci-app-perenio/htdocs/luci-static/resources"
SMS="$RES/sms-indicator.js"
LTE="$RES/lte-indicator.js"
PAGE="$RES/view/perenio/modem.js"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

for f in "$SMS" "$LTE" "$PAGE"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# --- 1) все страницы, зарегистрированные в меню LuCI ---------------------
MENU="$T/menu_pages"

for j in $(find "$TREE/package" -path '*menu.d/*.json' -type f 2>/dev/null | sort); do
	sed -n 's/^[[:space:]]*"\(admin\/[A-Za-z0-9_\/-]*\)"[[:space:]]*:.*/\1/p' "$j" >> "$MENU"
done

if [ ! -s "$MENU" ]; then
	echo "FAIL: не нашлось ни одной зарегистрированной страницы меню"
	exit 1
fi

ok "зарегистрированных страниц меню: $(wc -l < "$MENU" | tr -d ' ')"

registered() {
	grep -qx "$1" "$MENU"
}

# --- 2) общая проверка ссылок всех значков в шапке ------------------------
# Ссылка значка - это переменная вида "var XXX_LINK = 'admin/...'".
for f in $(find "$TREE/package" -path '*luci-static/resources/*indicator*.js' -type f 2>/dev/null | sort); do
	grep -o "LINK = 'admin/[^']*'" "$f" 2>/dev/null \
		| sed "s/.*'\(admin\/[^']*\)'/\1/" > "$T/links"

	while read -r target; do
		[ -n "$target" ] || continue

		if registered "$target"; then
			ok "значок $(basename "$f"): ссылка $target зарегистрирована"
		else
			fail "значок $(basename "$f") ведёт на $target - такой страницы в меню LuCI нет (404)"
		fi
	done < "$T/links"
done

# --- 3) значок SMS --------------------------------------------------------
if grep -q "admin/status/perenio-sms" "$SMS"; then
	fail "значок SMS ведёт на admin/status/perenio-sms - страницы нет (404)"
else
	ok "значок SMS больше не ведёт на несуществующую страницу"
fi

if grep -q "admin/modem/pejir" "$SMS" && grep -q "pm-sms" "$SMS"; then
	ok "значок SMS ведёт на страницу «Модем» с вкладкой SMS"
else
	fail "значок SMS не ведёт на страницу «Модем» с вкладкой SMS"
fi

if grep -q "L.url(SMS_LINK) + '#' + SMS_TAB" "$SMS"; then
	ok "значок SMS: в ссылке есть якорь вкладки"
else
	fail "значок SMS: в ссылке нет якоря вкладки"
fi

# --- 4) значок сети -------------------------------------------------------
if grep -q "admin/status/perenio-lte" "$LTE"; then
	fail "значок сети ведёт на admin/status/perenio-lte - страницы нет (404)"
else
	ok "значок сети больше не ведёт на несуществующую страницу"
fi

if grep -q "admin/modem/pejir" "$LTE" && grep -q "pm-conn" "$LTE"; then
	ok "значок сети ведёт на страницу «Модем» с вкладкой «Настройки LTE»"
else
	fail "значок сети не ведёт на страницу «Модем» с вкладкой «Настройки LTE»"
fi

if grep -q "L.url(LTE_LINK) + '#' + LTE_TAB" "$LTE"; then
	ok "значок сети: в ссылке есть якорь вкладки"
else
	fail "значок сети: в ссылке нет якоря вкладки"
fi

# --- 5) страница «Модем» умеет открываться по якорю -----------------------
if grep -q "function tabFromUrl" "$PAGE"; then
	ok "страница: есть разбор якоря (tabFromUrl)"
else
	fail "страница: нет разбора якоря - ссылка с якорем откроет обычную вкладку"
fi

if grep -q "location.hash" "$PAGE"; then
	ok "страница: читает location.hash"
else
	fail "страница: не читает location.hash"
fi

for t in pm-sms pm-conn; do
	if grep -q "'$t'" "$PAGE"; then
		ok "страница: есть вкладка $t"
	else
		fail "страница: нет вкладки $t"
	fi
done

if grep -q "self.showTab(ACTIVE)" "$PAGE"; then
	ok "страница: вкладка из ссылки показывается после вставки дерева в DOM"
else
	fail "страница: вкладка из ссылки не показывается"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты ссылок значков пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
