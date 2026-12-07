#!/bin/sh
# Тест: порт туннеля в чате всегда настоящий порт (релиз .101).
#
# Что проверяем:
#
#  132) помощник отдаёт порт отдельной командой `port`, и там лежит
#       ТОЛЬКО число - разбирать строки вывода status больше не нужно;
#  133) бот берёт порт именно этой командой и проверяет, что это число
#       в диапазоне 1024..65535 (иначе в чат уезжал pid вместо порта -
#       пользователю приходило "ssh -p <pid>");
#  134) при смене порта бот пишет в чат, что туннель переподключился и
#       прежний порт больше не работает;
#  135) ФУНКЦИОНАЛЬНО: команда `port` отдаёт число из файла порта,
#       берёт порт из состояния, если файла нет, и отказывается
#       отдавать не-число.
#
# Тест обязан падать на старом коде (.100): там порт разбирался из
# вывода status, бот ничего не проверял и молчал при смене порта.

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

TUN="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tunnel"
TG="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tg"
[ -f "$TUN" ] || { echo "FAIL: нет помощника туннеля"; exit 1; }
[ -f "$TG" ] || { echo "FAIL: нет моста pejir-tg"; exit 1; }

# --- 132) отдельный файл с портом и команда port --------------------------

if grep -q 'PORT_FILE=' "$TUN" 2>/dev/null; then
	ok "у помощника есть отдельный файл с портом (PORT_FILE)"
else
	fail "нет PORT_FILE - порт по-прежнему разбирается из общего состояния"
fi

if grep -q '^port)' "$TUN" 2>/dev/null; then
	ok "у помощника есть подкоманда port (только число)"
else
	fail "нет подкоманды port"
fi

# --- 133) бот берёт порт командой port и проверяет его ---------------------

if grep -q '"\$TUNNEL_BIN" port' "$TG" 2>/dev/null; then
	ok "бот берёт порт командой helper'а port"
else
	fail "бот не берёт порт командой port - возможен pid вместо порта"
fi

if grep -q '_rawp' "$TG" 2>/dev/null; then
	ok "бот проверяет, что порт - число"
else
	fail "бот не проверяет, что порт - число"
fi

if grep -q '_port" -lt 1024' "$TG" 2>/dev/null && grep -q '_port" -gt 65535' "$TG" 2>/dev/null; then
	ok "бот отбрасывает неправдоподобный порт (вне 1024..65535)"
else
	fail "бот не отбрасывает неправдоподобный порт"
fi

# --- 134) сообщение о переподключении -------------------------------------

if grep -q 'Туннель переподключился' "$TG" 2>/dev/null; then
	ok "бот сообщает о переподключении туннеля"
else
	fail "бот молчит при смене порта - в чате остаётся мёртвый порт"
fi

# --- 135) функциональная проверка команды port -----------------------------

if command -v mktemp >/dev/null 2>&1; then
	_tmp="$(mktemp -d 2>/dev/null)"
	if [ -n "$_tmp" ] && [ -d "$_tmp" ]; then
		mkdir -p "$_tmp/tun" 2>/dev/null
		# 1) порт из отдельного файла.
		printf '33205\n' > "$_tmp/tun/port" 2>/dev/null
		_out="$(PEJIR_TUN_DIR="$_tmp/tun" PEJIR_TUN_STATE="$_tmp/tun/state" \
			sh "$TUN" port 2>/dev/null | head -1)"
		if [ "$_out" = "33205" ]; then
			ok "команда port отдаёт число из файла порта"
		else
			fail "команда port вернула '$_out' вместо 33205"
		fi

		# 2) порт из состояния, если файла нет.
		rm -f "$_tmp/tun/port" 2>/dev/null
		printf 'service=pinggy.io\nhost=h\nport=4242\nsince=1\npid=2\n' > "$_tmp/tun/state" 2>/dev/null
		_out="$(PEJIR_TUN_DIR="$_tmp/tun" PEJIR_TUN_STATE="$_tmp/tun/state" \
			sh "$TUN" port 2>/dev/null | head -1)"
		if [ "$_out" = "4242" ]; then
			ok "команда port берёт порт из состояния, если файла нет"
		else
			fail "команда port вернула '$_out' вместо 4242"
		fi

		# 3) мусор вместо порта и нет состояния - команда обязана
		# промолчать (иначе в чат уедут чужие числа).
		rm -f "$_tmp/tun/state" 2>/dev/null
		printf 'pid=29596\n' > "$_tmp/tun/port" 2>/dev/null
		_out="$(PEJIR_TUN_DIR="$_tmp/tun" PEJIR_TUN_STATE="$_tmp/tun/state" \
			sh "$TUN" port 2>/dev/null | head -1)"
		case "$_out" in
		''|*[!0-9]*) ok "команда port не отдаёт не-число" ;;
		*) fail "команда port отдала мусор: $_out" ;;
		esac
		rm -rf "$_tmp" 2>/dev/null
	else
		echo "SKIP: не удалось создать временный каталог"
	fi
else
	echo "SKIP: нет mktemp - функциональная проверка пропущена"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0