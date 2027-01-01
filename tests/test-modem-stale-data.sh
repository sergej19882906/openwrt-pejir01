#!/bin/sh
# Тест: данные на вкладке «Статус» страницы «Модем» не пропадают.
#
# ЧТО ЛОВИТ.
#   Демон pejir-modem-cache опрашивает модем раз в минуту. Иногда модем
#   не отвечает (AT-порт держит smsd, или модем молчит) - тогда modeminfo
#   отдаёт секцию, где все поля "--". Такой снимок демон клал в файл
#   состояния, а страница LuCI перерисовывается каждые 10 секунд: на
#   экране вместо данных на минуту появлялись прочерки - данные
#   "пропадали", потом возвращались, потом снова пропадали.
#
#   Теперь: снимок без настоящих значений не публикуется (прежние
#   данные остаются), а страница не перерисовывается, если модема в
#   файле нет.
#
# На старом дереве тест падает: функции snapshot_has_data нет, демон
#   пишет любой снимок, страница зовёт paintState() без проверки.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

MODEM="$TREE/package/modeminfo"
LUCI="$TREE/package/luci-app-perenio"

INIT="$MODEM/root/etc/init.d/pejir-modem-cache"
PAGE="$LUCI/htdocs/luci-static/resources/view/perenio/modem.js"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

for f in "$INIT" "$PAGE"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 1) демон умеет отличать пустой снимок от настоящего -----------------
if grep -q 'snapshot_has_data' "$INIT"; then
	ok "демон проверяет, что в снимке есть настоящие значения"
else
	fail "демон публикует любой снимок - пустые значения затирают данные на странице"
fi

TMP="$(mktemp -d 2>/dev/null || echo /tmp/stale.$$)"
trap 'rm -rf "$TMP"' EXIT INT TERM

sed -n '/^snapshot_has_data() {/,/^}/p' "$INIT" > "$TMP/fn.sh" 2>/dev/null
if [ -s "$TMP/fn.sh" ]; then
	ok "функция snapshot_has_data найдена в демоне"

	good='{ "modem" : [ { "cops" : "A1 BY,LTE", "csq_per" : "58" } ] }'
	empty='{ "modem" : [ { "cops" : "--", "csq_per" : "--", "rssi" : "--" } ] }'
	only_signal='{ "modem" : [ { "cops" : "--", "csq_per" : "42" } ] }'

	if sh -c '. "$1"; snapshot_has_data "$2"' _ "$TMP/fn.sh" "$good"; then
		ok "настоящий снимок (оператор и сигнал) принимается"
	else
		fail "настоящий снимок отвергнут"
	fi

	if sh -c '. "$1"; snapshot_has_data "$2"' _ "$TMP/fn.sh" "$empty"; then
		fail "пустой снимок (все поля --) принят - данные на странице пропадут"
	else
		ok "пустой снимок (все поля --) отвергнут"
	fi

	if sh -c '. "$1"; snapshot_has_data "$2"' _ "$TMP/fn.sh" "$only_signal"; then
		ok "снимок с уровнем сигнала принимается"
	else
		fail "снимок с уровнем сигнала отвергнут"
	fi
else
	fail "функция snapshot_has_data не найдена в демоне"
fi

# --- 2) страница не затирает данные прочерками ---------------------------
if grep -q 'if (m)' "$PAGE"; then
	ok "страница проверяет, что модем в файле есть, перед перерисовкой"
else
	fail "страница перерисовывает блок состояния даже без данных - вместо значений прочерки"
fi

# paintState() должен вызываться только под проверкой "if (m)".
if awk '/paintState\(\);/ { print NR }' "$PAGE" | while read -r n; do
	awk -v n="$n" 'NR <= n && /if \(m\)/ { found = 1 } END { exit found ? 0 : 1 }' "$PAGE" || exit 1
done; then
	ok "каждый вызов paintState() защищён проверкой данных"
else
	fail "paintState() вызывается без проверки данных"
fi

if [ "$FAILED" = "0" ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi

echo "ИТОГ: провалено проверок: $FAILED"
exit 1