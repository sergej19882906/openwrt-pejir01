#!/bin/sh
# Тест: страница SMS подключается штатным механизмом LuCI 25.12.
#
# ЧТО ЛОВИТ:
#   В LuCI 25.12 глобальной функции require() НЕТ. Старая страница
#   «Модем» вызывала require(SMS_VIEW) - на устройстве вкладка
#   «Переписка» падала с
#       Failed to load the messages page: require is not defined
#
#   Правильный способ - заголовок 'require view.perenio.sms as SmsView':
#   LuCI сам грузит модуль и отдаёт готовый экземпляр. Экземпляр view
#   подменяет содержимое контейнера LuCI, поэтому модуль SMS должен
#   быть обычным классом (baseclass), а не view.
#
# На старом дереве тест падает: в modem.js нет заголовка
#   'require view.perenio.sms as SmsView', страница зовёт глобальный
#   require(), а sms.js - это view (его экземпляр подменяет #view).

set -u

OW_TEST="${OW_TEST:-}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

BASE="$OW_TEST/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio"
PAGE="$BASE/modem.js"
SMS="$BASE/sms.js"
HARNESS="$REPO/tests/helpers/luci-require-harness.js"

if [ ! -f "$PAGE" ] || [ ! -f "$SMS" ]; then
	fail "нет страниц modem.js/sms.js"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

# --- 1) штатное подключение модуля ----------------------------------------
grep -q "'require view.perenio.sms as SmsView'" "$PAGE" \
	&& ok "modem.js подключает модуль SMS заголовком require ... as SmsView" \
	|| fail "в modem.js нет заголовка 'require view.perenio.sms as SmsView'"

if grep -n 'require(' "$PAGE" | grep -v "require()" >/dev/null 2>&1; then
	fail "modem.js вызывает глобальную require() - в LuCI 25.12 её нет"
	grep -n 'require(' "$PAGE" | grep -v "require()" | sed 's/^/       /' | head -5
else
	ok "modem.js не вызывает глобальную require()"
fi

# --- 2) модуль SMS - обычный класс, а не view -----------------------------
if grep -q "^'require view';" "$SMS"; then
	fail "sms.js требует view - экземпляр view подменит контейнер LuCI"
else
	ok "sms.js не требует view"
fi

if grep -q 'view\.extend(' "$SMS"; then
	fail "sms.js собирает view (view.extend) - модулем он быть не может"
else
	ok "sms.js не собирает view"
fi

grep -q "baseclass\.extend(" "$SMS" \
	&& ok "sms.js - обычный класс (baseclass.extend)" \
	|| fail "sms.js не использует baseclass.extend"

# --- 3) синтаксис ----------------------------------------------------------
if command -v node >/dev/null 2>&1; then
	node --check "$PAGE" >/dev/null 2>&1 \
		&& ok "синтаксис modem.js в порядке" \
		|| fail "синтаксис modem.js сломан"

	node --check "$SMS" >/dev/null 2>&1 \
		&& ok "синтаксис sms.js в порядке" \
		|| fail "синтаксис sms.js сломан"
fi

# --- 4) разбор по-настоящему: заголовки require и вкладка «Переписка» -----
if [ -f "$HARNESS" ] && command -v node >/dev/null 2>&1; then
	OUT="$(node "$HARNESS" "$PAGE" "$SMS" 2>&1)"
	if printf '%s' "$OUT" | grep -q '^SMS_OK$'; then
		ok "модуль SMS подключается, вкладка «Переписка» открывается"
	else
		fail "модуль SMS не подключается:"
		printf '%s\n' "$OUT" | sed 's/^/       /' | head -5
	fi
else
	fail "нет харнесса $HARNESS или node не установлен"
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1
