#!/bin/sh
# Тест: мост должен останавливаться по SIGTERM и не терять команды (релиз .101).
#
# Что проверяем:
#
#  125) цикл моста спит в фоне и ждёт его: при обычном sleep оболочка
#       откладывает ловушку SIGTERM до конца команды, procd не дожидался
#       5 с и бил мост SIGKILL, а новый экземпляр не мог взять замок
#       (/tmp/pejir-tg-watch.lock) и выходил - мост пропадал совсем;
#  126) есть run_locked_may_retry: если замок занят, команда не
#       выполняется и возвращает код 75;
#  127) команда, которая не выполнилась (код 75), не помечается как
#       выполненная - её повторит следующий круг;
#  128) ветка /tunnel stop использует именно run_locked_may_retry.
#
# Тест обязан падать на старом коде (.100): там ловушка откладывалась,
# а занятый замок приводил к потере команды и ложному «туннель остановлен».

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

TG="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tg"
[ -f "$TG" ] || { echo "FAIL: нет моста pejir-tg"; exit 1; }

# --- 125) sleep в фоне + wait ---------------------------------------------

if grep -q 'sleep "\$_interval".*&' "$TG" 2>/dev/null; then
	ok "мост спит в фоне (ловушка SIGTERM срабатывает сразу)"
else
	fail "мост спит на переднем плане - ловушка SIGTERM откладывается, procd бьёт SIGKILL"
fi

if grep -q 'wait "\$_sp" 2>/dev/null' "$TG" 2>/dev/null; then
	ok "мост ждёт фоновый sleep через wait"
else
	fail "нет wait для фонового sleep - ловушка не сработает вовремя"
fi

# --- 126) повторяемая операция под замком -----------------------------------

if grep -q 'run_locked_may_retry()' "$TG" 2>/dev/null; then
	ok "есть run_locked_may_retry (команду можно повторить)"
else
	fail "нет run_locked_may_retry - занятый замок приводит к потере команды"
fi

if grep -q 'return 75' "$TG" 2>/dev/null; then
	ok "занятый замок возвращает код 75 (команда не выполнена)"
else
	fail "нет кода 75 - невыполненная команда считается выполненной"
fi

# --- 127) невыполненная команда не помечается выполненной -------------------

if grep -q '\[ "\$_rc" -eq 75 \] || cmd_seen_add' "$TG" 2>/dev/null; then
	ok "невыполненная команда не помечается выполненной (будет повторена)"
else
	fail "метка ставится всегда - команда теряется навсегда"
fi

# --- 128) ветка stop использует повторяемую операцию ------------------------

if grep -q 'run_locked_may_retry timeout 60 "\$TUNNEL_BIN" stop' "$TG" 2>/dev/null; then
	ok "/tunnel stop использует run_locked_may_retry"
else
	fail "/tunnel stop использует обычный run_locked - команда может потеряться"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
