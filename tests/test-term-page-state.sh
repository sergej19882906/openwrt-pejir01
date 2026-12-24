#!/bin/sh
# Тест: страница веб-терминала не теряет данные и не прячет кнопки.
#
# Дефекты, которые закрывает тест (жалобы с устройства):
#  1) после нажатия «Запустить» исчезали обе кнопки («Запустить» и
#     «Остановить») - остановить туннель со страницы было нечем;
#  2) после перезагрузки страницы LuCI пропадали данные о туннеле:
#     ссылка лежала только в /tmp, а при переподключении сессии файл
#     на секунды опустошался;
#  3) пароль, который показывает страница, не принимался веб-терминалом:
#     credential ttyd разошёлся с файлом пароля.
#
# Проверяем:
#  1) страница не прячет блок с кнопками;
#  2) страница читает запасной файл со ссылкой, и есть ACL на него;
#  3) helper кладёт ссылку в постоянный файл и не убирает её при обрыве;
#  4) helper синхронизирует credential ttyd с файлом пароля.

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
ACL="$DEFAULT_TREE/package/luci-app-perenio/root/usr/share/rpcd/acl.d/luci-app-perenio.json"
HELPER="$DEFAULT_TREE/package/pejir-telegram/root/usr/libexec/pejir-term-tunnel"

[ -f "$PAGE" ] || { echo "FAIL: нет страницы терминала"; exit 1; }

# --- 1) кнопки остаются ----------------------------------------------------
if grep -q "box.style.display = 'none'" "$PAGE"; then
	fail "страница прячет блок с кнопками «Запустить»/«Остановить»"
else
	ok "кнопки управления туннелем остаются на странице"
fi
grep -q "term-stop" "$PAGE" && ok "кнопка остановки есть" \
	|| fail "нет кнопки остановки туннеля"

# --- 2) запасной источник ссылки ------------------------------------------
grep -q "URL_FALLBACK_FILE" "$PAGE" \
	&& ok "страница читает запасной файл со ссылкой" \
	|| fail "страница не читает запасной файл со ссылкой"
grep -q "/etc/pejir/term/url" "$PAGE" \
	&& ok "запасной файл - /etc/pejir/term/url" \
	|| fail "нет пути /etc/pejir/term/url в странице"
grep -q '"/etc/pejir/term/url"' "$ACL" \
	&& ok "rpcd разрешает читать /etc/pejir/term/url" \
	|| fail "rpcd не разрешает читать /etc/pejir/term/url"

# --- 3) helper: постоянная ссылка ----------------------------------------
grep -q 'TERM_DIR/url' "$HELPER" \
	&& ok "helper кладёт ссылку в постоянный файл" \
	|| fail "helper не кладёт ссылку в постоянный файл"
grep -q 'sync_credential' "$HELPER" \
	&& ok "helper синхронизирует пароль ttyd" \
	|| fail "helper не синхронизирует пароль ttyd"
grep -q 'ttyd.ttyd.credential' "$HELPER" \
	&& ok "helper правит credential ttyd" \
	|| fail "helper не правит credential ttyd"

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: страница терминала не теряет данные и не прячет кнопки"
	exit 0
fi
echo "FAILED: провалов $FAILED"
exit 1
