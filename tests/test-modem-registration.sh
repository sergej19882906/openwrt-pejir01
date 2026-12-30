#!/bin/sh
# Тест: состояние регистрации модема разбирается правильно.
#
# ЧТО ЛОВИТ:
#   Модем отвечает на AT+CREG/+CGREG/+CEREG строкой вида
#       +CEREG: 1,2A6F
#   где 1 - состояние регистрации, а 2A6F - LAC. Скрипт модема брал
#   ВТОРОЕ поле по запятой, то есть LAC (или пусто, если запятой нет):
#       awk -F',' '/+CREG|+CGREG|+CEREG/ {print $2; exit}'
#   Дальше значение подменялось на "--", и страница LuCI показывала
#   «Не зарегистрирован» даже при нормальной регистрации в сети.
#
#   Вторая ошибка была в самой странице: /registered|home/i попадало и под
#   строку "Not registered" (то есть выключенный модем считался "в сети"),
#   а состояния 2, 3, 4 (ищем сеть, отказ, неизвестно) считались онлайном.
#
# На старом дереве тест падает: парсер отдаёт LAC, функции regState()
#   на странице нет, переводов новых строк тоже нет.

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

PAGE="$OW_TEST/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/modem.js"
INFO="$OW_TEST/package/modeminfo/root/usr/share/modeminfo/scripts/modeminfo"
PO_RU="$OW_TEST/package/luci-app-perenio/po/ru/luci-app-perenio.po"
PO_BE="$OW_TEST/package/luci-app-perenio/po/be/luci-app-perenio.po"
HARNESS="$REPO/tests/helpers/regstate-check.js"

if [ ! -f "$PAGE" ]; then
	fail "нет страницы modem.js"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

if [ ! -f "$INFO" ]; then
	fail "нет скрипта modeminfo"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

# --- 1) разбор ответа модема ------------------------------------------------
# Скрипт модема написан с bash-синтаксисом "function name() {", а тест
# идёт под /bin/sh - приводим объявление к POSIX-виду, иначе не разберётся.
FUNC="$(awk '/^function get_reg_data\(\)/,/^}/' "$INFO" | sed 's/^function get_reg_data()/get_reg_data()/')"

if [ -z "$FUNC" ]; then
	fail "в modeminfo нет функции get_reg_data"
else
	ok "функция get_reg_data есть"

	# shellcheck disable=SC1090
	. /dev/stdin <<EOF
$FUNC
EOF

	reg_of() {
		O="$1"
		REGST=""
		get_reg_data
		printf '%s' "$REGST"
	}

	got="$(reg_of '+CEREG: 1,2A6F')"
	if [ "$got" = "1" ]; then
		ok "состояние из '+CEREG: 1,2A6F' - это 1, а не LAC"
	else
		fail "из '+CEREG: 1,2A6F' получено '$got' (ожидалось 1)"
	fi

	got="$(reg_of '+CREG: 1
+CGREG: 1
+CEREG: 5')"
	if [ "$got" = "5" ]; then
		ok "LTE-регистрация (CEREG) важнее GSM (CREG)"
	else
		fail "из '+CREG: 1 / +CEREG: 5' получено '$got' (ожидалось 5)"
	fi

	got="$(reg_of '+CREG: 0
+CGREG: 0
+CEREG: 2')"
	if [ "$got" = "2" ]; then
		ok "состояние 'ищет сеть' распознано"
	else
		fail "из '+CEREG: 2' получено '$got' (ожидалось 2)"
	fi

	got="$(reg_of '+CREG: 1')"
	if [ "$got" = "1" ]; then
		ok "ответ без LAC ('+CREG: 1') разобран верно"
	else
		fail "из '+CREG: 1' получено '$got' (ожидалось 1)"
	fi

	# Комментарии с примером прежнего разбора не считаем: в файле есть
	# пояснение, как выглядел старый awk.
	if printf '%s' "$FUNC" | grep -v '^[[:space:]]*#' | grep -q 'print \$2; exit'; then
		fail "в get_reg_data остался разбор по запятой (print \$2) - это LAC, а не состояние"
	else
		ok "старый разбор по запятой убран"
	fi
fi

# --- 2) страница правильно определяет «в сети» ----------------------------
if grep -q 'function regState(' "$PAGE"; then
	ok "на странице есть функция regState()"
else
	fail "на странице нет функции regState()"
fi

if grep -q "/registered|home/i.test(" "$PAGE"; then
	fail "на странице осталась старая проверка /registered|home/i - 'Not registered' считалось сетью"
else
	ok "старая проверка регистрации убрана"
fi

if [ -f "$HARNESS" ] && command -v node >/dev/null 2>&1; then
	OUT="$(node "$HARNESS" "$PAGE" 2>&1)"
	if printf '%s' "$OUT" | grep -q '^REGSTATE_OK$'; then
		ok "regState() различает состояния регистрации"
	else
		fail "regState() работает неверно:"
		printf '%s\n' "$OUT" | sed 's/^/       /' | head -6
	fi
else
	fail "нет харнесса $HARNESS или node не установлен"
fi

# --- 3) синтаксис страницы --------------------------------------------------
if command -v node >/dev/null 2>&1; then
	node --check "$PAGE" >/dev/null 2>&1 \
		&& ok "синтаксис modem.js в порядке" \
		|| fail "синтаксис modem.js сломан"
fi

# --- 4) переводы -------------------------------------------------------------
for PO in "$PO_RU" "$PO_BE"; do
	if [ ! -f "$PO" ]; then
		fail "нет файла переводов $PO"
		continue
	fi

	for s in "Registered (home)" "Registered (roaming)" "Registered (LTE)" "Searching" "Registration denied"; do
		grep -q "^msgid \"$s\"" "$PO" \
			&& ok "перевод есть: $s ($(basename "$(dirname "$PO")"))" \
			|| fail "нет перевода: $s ($(basename "$(dirname "$PO")"))"
	done
done

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1
