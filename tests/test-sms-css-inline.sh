#!/bin/sh
# Тест: оформление страницы SMS встроено в код (релиз .79).
#
# Дефект, который закрывает тест: на телефоне страница показывала
# переписку обычными строками, без пузырей и аватаров. Файл sms.css в
# образе был, но страница подключала его через <link>, и стили не
# применялись (жёсткая перезагрузка не помогала). Теперь стили лежат
# прямо в sms.js и вставляются как <style> - без отдельного запроса.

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

PAGE="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/sms.js"
CSS="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/sms.css"

[ -f "$PAGE" ] || { echo "FAIL: нет файла $PAGE"; exit 1; }
[ -f "$CSS" ] || { echo "FAIL: нет файла $CSS"; exit 1; }

grep -q "var SMS_CSS = \[" "$PAGE" \
	&& ok "в странице есть встроенные стили (SMS_CSS)" \
	|| fail "в странице нет встроенных стилей"

grep -q "E('style'" "$PAGE" \
	&& ok "стили вставляются как <style>" \
	|| fail "стили не вставляются как <style> - оформление снова пропадёт"

# Ключевые правила мессенджера должны быть внутри страницы.
for rule in "pejir-sms-bubble" "pejir-sms-row" "pejir-sms-av" "pejir-sms-day"; do
	grep -q "$rule" "$PAGE" \
		&& ok "правило $rule встроено в страницу" \
		|| fail "правило $rule не встроено в страницу"
done

# Встроенная копия должна совпадать с файлом sms.css (по числу строк).
n="$(awk '/^var SMS_CSS = \[/{f=1;next} /^\]\.join/{f=0} f&&/^\t"/{c++} END{print c+0}' "$PAGE")"
m="$(wc -l < "$CSS")"
if [ "$n" -eq $((m + 1)) ]; then
	ok "встроенные стили совпадают с sms.css (строк: $m)"
else
	fail "встроенных строк $n, а в sms.css $m - копии разошлись"
fi

# Страница не должна больше зависеть от загрузки css-файла.
if grep -q "rel': 'stylesheet'" "$PAGE"; then
	fail "страница ещё подключает стили отдельным файлом"
else
	ok "страница не зависит от отдельного css-файла"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
