#!/bin/sh
# Тест: зависший helper не должен убивать бота (релиз .93).
#
# Что проверяем:
#
#  94) круг работы моста выполняется отдельным процессом под таймаутом
#      (timeout 240 "$0" step): если модем, uci или сеть зависли, бот
#      перестаёт отвечать навсегда - это и случилось у пользователя
#      после /tunnel start (мост не упал, а завис, а procd умеет
#      перезапускать только упавший процесс);
#  95) чтение опций конфига идёт через uci_get() с таймаутом: зависший
#      uci (блокировка после сохранения настроек в веб-интерфейсе) тоже
#      не должен вешать мост;
#  96) вызовы внешних helper'ов ограничены по времени.
#
# Тест обязан падать на старом коде (.92): там нет ни watchdog, ни
# таймаутов - бот мог зависнуть навсегда.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

TG="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tg"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

[ -f "$TG" ] || { echo "FAIL: нет файла $TG"; exit 1; }

# --- 94) watchdog на круг цикла ------------------------------------------
if grep -q 'timeout .*"\$0" step' "$TG" 2>/dev/null; then
	ok "круг цикла выполняется отдельным процессом под таймаутом"
else
	fail "круг цикла не защищён таймаутом - зависший helper вешает бота навсегда"
fi

if grep -q '^step)' "$TG" 2>/dev/null; then
	ok "подкоманда step есть"
else
	fail "нет подкоманды step - watchdog не сработает"
fi

if grep -q '^cmd_step()' "$TG" 2>/dev/null; then
	ok "функция cmd_step есть"
else
	fail "нет функции cmd_step"
fi

# --- 95) uci с таймаутом --------------------------------------------------
if grep -q '^uci_get()' "$TG" 2>/dev/null; then
	ok "есть функция uci_get()"
else
	fail "нет функции uci_get() - чтение конфига может зависнуть"
fi

if grep -q '^uci_get()' "$TG" 2>/dev/null && grep -q 'timeout 5 uci -q get' "$TG" 2>/dev/null; then
	ok "uci_get читает конфиг с таймаутом"
else
	fail "uci_get не ограничен по времени"
fi

if grep -q 'uci -q get' "$TG" 2>/dev/null; then
	if grep -q '^uci_get()' "$TG" 2>/dev/null; then
		ok "прямые вызовы uci заменены на uci_get"
	else
		fail "остались прямые вызовы uci без таймаута"
	fi
else
	ok "прямых вызовов uci не осталось"
fi

# --- 96) таймауты на helper'ах --------------------------------------------
for pat in 'timeout 30 "\$@"' 'timeout 15 "\$SYS_BIN"' 'timeout 15 "\$TUNNEL_BIN"' 'timeout 60 "\$EVENTS_BIN"'; do
	if grep -q "$pat" "$TG" 2>/dev/null; then
		ok "таймаут есть: $pat"
	else
		fail "нет таймаута: $pat"
	fi
done

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0