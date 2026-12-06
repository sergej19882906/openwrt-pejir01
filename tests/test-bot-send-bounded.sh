#!/bin/sh
# Тест: недоступный Telegram не должен глушить бота (релиз .94).
#
# Что проверяем:
#
#  99) wget во всех местах ограничен числом попыток: без --tries wget
#      повторяет 20 раз по 20 секунд (почти 7 минут молчания), и весь
#      цикл моста в это время стоял - бот не отвечал ни на что;
# 100) отправка в Telegram ограничена таймаутом (timeout 45), чтобы
#      зависший Telegram не держал мост;
# 101) команды из чата обрабатываются ПЕРВЫМИ в цикле, пересылка SMS -
#      последней: раньше пересылка шла первой и занимала очередь
#      команд (пользователь поймал это на .93: /tunnel start не
#      выполнялся вообще, лог молчал);
# 102) каждый шаг цикла - отдельный процесс под таймаутом.
#
# Тест обязан падать на старом коде (.93): там wget повторял попытки
# без ограничения, а пересылка SMS шла перед командами.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

TG="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tg"
SEND="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tg-send"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

[ -f "$TG" ] || { echo "FAIL: нет файла $TG"; exit 1; }
[ -f "$SEND" ] || { echo "FAIL: нет файла $SEND"; exit 1; }

# --- 99) wget с ограниченным числом попыток -------------------------------
if grep -q -- '--tries=2' "$TG" 2>/dev/null; then
	ok "в мосте wget ограничен числом попыток"
else
	fail "в мосте wget без --tries - недоступный Telegram глушит бота на 7 минут"
fi

if grep -q -- '--tries=2' "$SEND" 2>/dev/null; then
	ok "в helper'е отправки wget ограничен числом попыток"
else
	fail "в helper'е отправки wget без --tries"
fi

# --- 100) отправка под таймаутом -----------------------------------------
if grep -q 'timeout 45 "\$SEND_BIN"' "$TG" 2>/dev/null; then
	ok "отправка в Telegram ограничена таймаутом"
else
	fail "отправка в Telegram без таймаута"
fi

# --- 101) команды первыми ------------------------------------------------
_step="$(sed -n '/^cmd_step()/,/^}/p' "$TG")"
if [ -z "$_step" ]; then
	fail "не нашли cmd_step"
else
	_c="$(printf '%s' "$_step" | grep -n 'commands' | head -1 | cut -d: -f1)"
	_f="$(printf '%s' "$_step" | grep -n 'forward' | head -1 | cut -d: -f1)"
	if [ -n "$_c" ] && [ -n "$_f" ] && [ "$_c" -lt "$_f" ]; then
		ok "команды из чата обрабатываются раньше пересылки SMS"
	else
		fail "пересылка SMS идёт раньше команд - она занимает очередь команд"
	fi
fi

# --- 102) каждый шаг - отдельный процесс ---------------------------------
if grep -q 'timeout .*"\$0" commands' "$TG" 2>/dev/null && grep -q 'timeout .*"\$0" forward' "$TG" 2>/dev/null; then
	ok "шаги цикла выполняются отдельными процессами под таймаутом"
else
	fail "шаги цикла не изолированы таймаутом"
fi

if grep -q '^events)' "$TG" 2>/dev/null && grep -q '^tunnel-report)' "$TG" 2>/dev/null && grep -q '^ota-report)' "$TG" 2>/dev/null; then
	ok "у шагов цикла есть свои подкоманды"
else
	fail "нет подкоманд events/tunnel-report/ota-report"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0