#!/bin/sh
# Тест: в образе нет белорусских каталогов убранных пакетов.
#
# ЧТО ЛОВИТ:
#   Из образа убраны luci-app-statistics (счётчики трафика), banip и
#   nlbwmon. Русские каталоги этих пакетов ушли вместе с ними, а
#   белорусские остались: пакет luci-i18n-pejir-be собирает .be.lmo из
#   ВСЕХ po/be/*.po, и каталоги banip, nlbwmon и statistics ещё были
#   в его исходниках.
#
#   На устройстве это выглядело так: страница «Статистика» и «Bandwidth
#   Monitor» убраны из меню, а в /usr/lib/lua/luci/i18n лежали
#   statistics.be.lmo, banip.be.lmo и nlbwmon.be.lmo - каталоги страниц,
#   которых в системе нет.
#
# На старом дереве тест падает: po/be/{banip,nlbwmon,statistics}.po есть.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TESTROOT="$OW_TEST"
else
	TESTROOT="$(cd "$(dirname "$0")/.." && pwd)"
fi

BEPKG="$TESTROOT/package/luci-i18n-pejir-be"

FAILED=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAILED=$((FAILED + 1)); }

if [ ! -d "$BEPKG" ]; then
	echo "  FAIL нет пакета $BEPKG"
	echo "ПРОВАЛЕНО: $((FAILED + 1))"
	exit 1
fi

for d in banip nlbwmon statistics; do
	if [ -f "$BEPKG/po/be/$d.po" ]; then
		fail "в пакете остался каталог be/$d.po - в образе будет $d.be.lmo"
	else
		ok "каталога be/$d.po нет (пакет убран из образа)"
	fi
done

# Набор доменов в тесте белорусского интерфейса должен совпадать с
# набором исходников пакета - иначе тест сам требует лишнего.
TEST_BE="$TESTROOT/tests/test-be-i18n.sh"
if [ -f "$TEST_BE" ]; then
	for d in banip nlbwmon statistics; do
		if grep -q "^[^#]*\b$d\b" "$TEST_BE"; then
			fail "tests/test-be-i18n.sh всё ещё требует домен $d"
		else
			ok "tests/test-be-i18n.sh не требует домен $d"
		fi
	done
fi

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAILED"
exit 1
