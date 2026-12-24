#!/bin/sh
# Тест: веб-терминал открывается в новой вкладке, а не внутри страницы.
#
# Дефект, который закрывает тест: ttyd 1.7.7 отдаёт заголовки
# x-frame-options: deny и content-security-policy: ... frame-ancestors 'none'.
# Браузер поэтому не рисует ttyd внутри iframe нашей страницы LuCI:
# в окне терминала остаётся пустое место со значком сломанной картинки.
# Терминал надо открывать отдельной вкладкой (target=_blank).
#
# Проверяем:
#  1) на странице нет iframe, в который вставляется ссылка на терминал;
#  2) есть ссылка с target="_blank", href берётся из файла со ссылкой;
#  3) новые строки есть в переводах ru и be.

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
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

PAGE="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/term.js"

[ -f "$PAGE" ] || { echo "FAIL: нет страницы терминала $PAGE"; exit 1; }

# --- 1) iframe больше нет ---------------------------------------------------
if grep -q "E('iframe'" "$PAGE"; then
	fail "страница встраивает терминал в iframe - ttyd 1.7.7 его не отдаст (x-frame-options: deny)"
else
	ok "страница не встраивает терминал в iframe"
fi

# --- 2) ссылка открывается в новой вкладке ---------------------------------
grep -q "'target': '_blank'" "$PAGE" \
	&& ok "ссылка на терминал открывается в новой вкладке" \
	|| fail "нет ссылки с target=_blank"
grep -q "id': 'term-link'" "$PAGE" \
	&& ok "есть элемент term-link" \
	|| fail "нет элемента term-link"
grep -q "/tmp/pejir-term-url" "$PAGE" \
	&& ok "страница читает ссылку из файла туннеля" \
	|| fail "страница не читает ссылку из файла туннеля"
grep -q "link.setAttribute('href', url)" "$PAGE" \
	&& ok "href ссылки подставляется из файла туннеля" \
	|| fail "href ссылки не подставляется из файла туннеля"

# --- 3) переводы новых строк ----------------------------------------------
for lang in ru be; do
	_po="$DEFAULT_TREE/package/luci-app-perenio/po/$lang/luci-app-perenio.po"
	[ -f "$_po" ] || { fail "нет файла $_po"; continue; }
	grep -q 'msgid "Open the terminal in a new tab"' "$_po" \
		&& ok "есть перевод строки про новую вкладку ($lang)" \
		|| fail "нет перевода строки про новую вкладку ($lang)"
	grep -q 'msgid "The terminal opens in a new tab' "$_po" \
		&& ok "есть перевод пояснения про новую вкладку ($lang)" \
		|| fail "нет перевода пояснения про новую вкладку ($lang)"
done

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: терминал открывается в новой вкладке"
	exit 0
fi
echo "FAILED: провалов $FAILED"
exit 1
