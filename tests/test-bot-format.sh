#!/bin/sh
# Тест: оформление сообщений бота (HTML) и значок оператора (релиз .90).
#
# Что проверяем:
#
#  82) helper оформления pejir-tg-fmt стоит пакетом, экранирует & < >
#      и собирает карточку "ключ|значение" в <code>ключ</code>: значение;
#  83) отправка умеет HTML (parse_mode=HTML) - без неё разметка не
#      отрисуется, а "<" в тексте модема сломал бы сообщение;
#  84) мост шлёт карточки (tg_send_html) и экранирует обычный текст;
#  85) в шапке LuCI рядом со значком LTE/3G есть значок оператора.
#
# Тест обязан падать на старом коде (.89): там нет helper'а оформления,
# нет HTML-отправки и нет значка оператора.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE"; exit 1; }
else
	TREE="/workspace/ow-test"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

PKG="$TREE/package/pejir-telegram"
FMT="$PKG/root/usr/libexec/pejir-tg-fmt"
SEND="$PKG/root/usr/libexec/pejir-tg-send"
TG="$PKG/root/usr/libexec/pejir-tg"
MK="$PKG/Makefile"
IND="$TREE/package/luci-app-perenio/htdocs/luci-static/resources/lte-indicator.js"

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-fmt-$$)"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

# --- 82) helper оформления ------------------------------------------------

if [ -f "$FMT" ]; then
	ok "helper оформления pejir-tg-fmt на месте"
	if [ -x "$FMT" ]; then
		ok "helper pejir-tg-fmt исполняемый"
	else
		fail "helper pejir-tg-fmt не исполняемый"
	fi
	if grep -q 'pejir-tg-fmt' "$MK"; then
		ok "пакет ставит helper оформления"
	else
		fail "пакет не ставит helper оформления"
	fi

	# Экранирование: без него "<" в тексте модема ломает сообщение.
	_out="$(sh "$FMT" esc 'a & b < c > d' 2>/dev/null)"
	case "$_out" in
	*'&amp;'*) ok "спецсимвол & экранируется" ;;
	*) fail "& не экранируется: '$_out'" ;;
	esac
	case "$_out" in
	*'&lt;'*) ok "< экранируется" ;;
	*) fail "< не экранируется: '$_out'" ;;
	esac

	# Карточка: строки "ключ|значение" -> <code>ключ</code>: значение.
	_out="$(printf 'версия|25.12.6-pejir01.89\n' | sh "$FMT" card 'Статус' 2>/dev/null)"
	case "$_out" in
	*'<code>версия</code>: 25.12.6-pejir01.89'*) ok "карточка собирается в HTML" ;;
	*) fail "карточка не собралась: '$_out'" ;;
	esac
	case "$_out" in
	*'<b>'*) ok "у карточки есть заголовок" ;;
	*) fail "у карточки нет заголовка" ;;
	esac
else
	fail "нет helper'а оформления pejir-tg-fmt"
fi

# --- 83) HTML-отправка ----------------------------------------------------

if [ -f "$SEND" ]; then
	if grep -q 'parse_mode=HTML' "$SEND"; then
		ok "отправка умеет HTML (parse_mode=HTML)"
	else
		fail "отправка не умеет HTML"
	fi
	if grep -q 'html)' "$SEND"; then
		ok "у отправки есть подкоманда html"
	else
		fail "у отправки нет подкоманды html"
	fi
else
	fail "нет helper'а отправки"
fi

# --- 84) мост -------------------------------------------------------------

if [ -f "$TG" ]; then
	if grep -q 'tg_send_html' "$TG"; then
		ok "мост умеет слать карточки (tg_send_html)"
	else
		fail "мост не умеет слать карточки"
	fi
	if grep -q 'fmt_esc' "$TG"; then
		ok "мост экранирует обычный текст перед отправкой"
	else
		fail "мост не экранирует текст"
	fi
	if grep -q 'FMT_BIN' "$TG"; then
		ok "мост знает путь к helper'у оформления"
	else
		fail "мост не знает путь к helper'у оформления"
	fi
	if grep -q 'device_card' "$TG"; then
		ok "мост умеет собирать карточку состояния роутера"
	else
		fail "мост не умеет собирать карточку состояния"
	fi
else
	fail "нет моста"
fi

# --- 85) значок оператора -------------------------------------------------

if [ -f "$IND" ]; then
	if grep -q 'OPERATORS' "$IND"; then
		ok "в индикаторе есть список операторов"
	else
		fail "в индикаторе нет списка операторов"
	fi
	if grep -q 'operatorBadge' "$IND"; then
		ok "в индикаторе есть функция значка оператора"
	else
		fail "в индикаторе нет функции значка оператора"
	fi
	if grep -q 'operatorBadge(op)' "$IND"; then
		ok "значок оператора рисуется рядом со значком сети"
	else
		fail "значок оператора не выводится рядом со значком сети"
	fi
else
	fail "нет индикатора LTE"
fi

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1