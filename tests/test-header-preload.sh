#!/bin/sh
# Тест: preload-обёртки значков в шапке LuCI.
#
# Дефект, который закрывает тест. LuCI подключает файлы из
# resources/preload/ на каждой странице сам. Каждый такой файл -
# отдельный модуль LuCI, и если в нём не объявлен 'require baseclass',
# то в момент загрузки страницы в консоли браузера появляется
# "ReferenceError: baseclass is not defined", а модуль не поднимается.
#
# Проверяется:
#   1) все preload-обёртки на месте;
#   2) в каждой есть 'require baseclass' и 'require <модуль>';
#   3) синтаксис JS корректен.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_PKG="$OW_TEST/package/luci-app-perenio"
	[ -d "$DEFAULT_PKG" ] || { echo "FAIL: нет $DEFAULT_PKG"; exit 1; }
else
	DEFAULT_PKG="/workspace/ow-test/package/luci-app-perenio"
	[ -d "$DEFAULT_PKG" ] || { echo "FAIL: нет $DEFAULT_PKG (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi
LUCI_PKG="${PEJIR_LUCI_PKG:-$DEFAULT_PKG}"
RES="$LUCI_PKG/htdocs/luci-static/resources"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

PRELOAD="$RES/preload"

if [ ! -d "$PRELOAD" ]; then
	fail "нет каталога $PRELOAD"
	echo "Провалено тестов: $FAILED"
	exit 1
fi

# Ожидаемые пары: preload-обёртка -> модуль, который она тянет.
PAIRS="battery-indicator battery-indicator
lte-indicator lte-indicator
language-indicator language-indicator
sms-indicator sms-indicator"

echo "$PAIRS" | while read -r wrapper module; do
	[ -n "$wrapper" ] || continue
	f="$PRELOAD/$wrapper.js"

	if [ ! -f "$f" ]; then
		echo "FAIL: нет файла: $f"
		exit 1
	fi

	if ! grep -q "^'require baseclass';" "$f"; then
		echo "FAIL: в $wrapper.js нет 'require baseclass' - в консоли будет ReferenceError: baseclass is not defined"
		exit 1
	fi

	if ! grep -q "^'require $module';" "$f"; then
		echo "FAIL: в $wrapper.js нет 'require $module'"
		exit 1
	fi

	echo "OK: $wrapper.js объявляет baseclass и $module"
done > /tmp/pejir-preload.out 2>&1

rc=$?
cat /tmp/pejir-preload.out
rm -f /tmp/pejir-preload.out

if [ "$rc" -ne 0 ]; then
	FAILED=$((FAILED + 1))
fi

if command -v node >/dev/null 2>&1; then
	for f in "$PRELOAD"/*.js; do
		if node --check "$f" >/dev/null 2>&1; then
			ok "синтаксис OK: $(basename "$f")"
		else
			fail "синтаксис сломан: $(basename "$f")"
		fi
	done
else
	echo "ПРОПУСК: нет node - синтаксис JS не проверен"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты preload-обёрток пройдены"
