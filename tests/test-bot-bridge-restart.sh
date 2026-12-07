#!/bin/sh
# Тест: перезапуск моста Telegram не оставляет мост мёртвым (релиз .101).
#
# Что проверяем:
#
#  129) фоновый sleep цикла запускается с закрытым fd 8 - он не должен
#       наследовать замок экземпляра (/tmp/pejir-tg-watch.lock);
#  130) ловушка SIGTERM убивает и фоновый sleep, чтобы он не остался
#       сиротой и не держал замок после остановки моста;
#  131) ПОВЕДЕНЧЕСКАЯ проверка: берём РЕАЛЬНУЮ строку запуска sleep из
#       кода моста, выполняем её в песочнице, где fd 8 держит flock, и
#       проверяем, что после выхода родителя замок свободен.
#
# Дефект (релиз .100): sleep наследовал fd 8. После restart старый мост
# уходил, но осиротевший sleep держал flock ещё до минуты, новый
# экземпляр выходил с "другой экземпляр моста уже работает", и мост
# пропадал совсем (procd уходил в crash loop).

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

# --- 129) фоновый sleep не наследует замок экземпляра ---------------------

if grep -q 'sleep "\$_interval" 8>&- &' "$TG" 2>/dev/null; then
	ok "фоновый sleep запускается с закрытым fd 8 (замок не наследуется)"
else
	fail "фоновый sleep наследует fd 8 - после restart мост не поднимется"
fi

# --- 130) ловушка убивает фоновый sleep -----------------------------------

if grep -q '_kill_sleep()' "$TG" 2>/dev/null; then
	ok "есть _kill_sleep (осиротевший sleep не остаётся)"
else
	fail "нет _kill_sleep - sleep остаётся сиротой и держит замок"
fi

if grep -q "trap '_kill_step; _kill_sleep" "$TG" 2>/dev/null; then
	ok "ловушка SIGTERM убивает и фоновый sleep"
else
	fail "ловушка не убивает фоновый sleep"
fi

# --- 131) поведенческая проверка -----------------------------------------

if ! command -v flock >/dev/null 2>&1; then
	echo "SKIP: в системе нет flock - поведенческая проверка пропущена"
else
	# Реальная строка запуска sleep из кода моста.
	_line="$(grep -n 'sleep "\$_interval"' "$TG" 2>/dev/null | head -1 | cut -d: -f2-)"
	if [ -z "$_line" ]; then
		fail "не нашли строку запуска sleep в коде моста"
	else
		_lock="$(mktemp)"
		# Родитель берёт замок на fd 8 и запускает sleep в фоне
		# (ровно как это делает мост), после чего выходит.
		sh -c '
			exec 8>"$1" || exit 1
			flock -n 8 || exit 1
			_interval=5
			eval "$2"
			exit 0
		' _ "$_lock" "$_line" >/dev/null 2>&1
		sleep 2
		if flock -n "$_lock" -c true 2>/dev/null; then
			ok "после выхода родителя замок экземпляра свободен (sleep не держит fd 8)"
		else
			fail "замок экземпляра удерживает осиротевший sleep - мост после restart не поднимется"
		fi
		rm -f "$_lock"
	fi
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0
