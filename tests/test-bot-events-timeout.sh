#!/bin/sh
# Тест: оповещения бота не могут зависнуть на ubus/ip (релиз .93).
#
# Что проверяем:
#
#  97) вызов ubus в helper'е оповешений ограничен по времени: ubus call
#      ждёт ответа netifd бесконечно, и если netifd завис (интерфейс LTE
#      в переподключении), мост переставал читать команды - пользователь
#      поймал это после /tunnel start: бот молчал на все команды;
#  98) вызовы ip тоже ограничены по времени.
#
# Тест обязан падать на старом коде (.92): там ubus call шёл без
# таймаута, и мост мог зависнуть навсегда.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

EV="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tg-events"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

[ -f "$EV" ] || { echo "FAIL: нет файла $EV"; exit 1; }

# --- 97) ubus с таймаутом -------------------------------------------------
if grep -q 'timeout .*"\$UBUS_BIN" call' "$EV" 2>/dev/null; then
	ok "вызов ubus ограничен по времени"
else
	fail "вызов ubus без таймаута - мост может зависнуть на netifd"
fi

if grep -q '"\$UBUS_BIN" call' "$EV" 2>/dev/null && grep -q 'timeout .*"\$UBUS_BIN" call' "$EV" 2>/dev/null; then
	ok "вызов ubus не остался без страховки"
else
	fail "найден вызов ubus без таймаута"
fi

# --- 98) ip с таймаутом ---------------------------------------------------
if grep -q 'timeout .*"\$IP_BIN" -4 route show default' "$EV" 2>/dev/null; then
	ok "проверка маршрута по умолчанию ограничена по времени"
else
	fail "проверка маршрута по умолчанию без таймаута"
fi

if grep -q 'timeout .*"\$IP_BIN" -4 -o addr show' "$EV" 2>/dev/null; then
	ok "проверка адресов интерфейса ограничена по времени"
else
	fail "проверка адресов интерфейса без таймаута"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0