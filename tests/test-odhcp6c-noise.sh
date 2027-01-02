#!/bin/sh
# Тест: в журнале не должно быть "cat: write error: Broken pipe" от odhcp6c
# (релиз .127, патч 0281).
#
# ЧТО ЛОВИТ.
#   /lib/netifd/dhcpv6.script читает hop_limit командой cat, и её вывод
#   уходит в канал netifd. Когда odhcp6c завершается (интерфейс LTE
#   переподключился, сеть пропала), netifd закрывает канал, и cat пишет в
#   закрытый канал:
#       daemon.notice netifd: lte6 (4825): cat: write error: Broken pipe
#   Сообщение повторялось при каждом переподключении LTE весь день, хотя
#   LTE был полностью рабочий - это известный шум odhcp6c/netifd в
#   OpenWrt 25.12.
#
#   Правка: stderr этой команды закрыт. Значение hop_limit при этом не
#   теряется - когда канал закрыт, вывод всё равно никому не нужен.
#
# На старом дереве тест падает: в dhcpv6.script cat идёт без 2>/dev/null.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

SCRIPT="$TREE/package/network/ipv6/odhcp6c/files/dhcpv6.script"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

if [ ! -f "$SCRIPT" ]; then
	echo "FAIL: нет $SCRIPT"
	exit 1
fi
ok "dhcpv6.script на месте"

# --- 1) скрипт разбирается -------------------------------------------------
if sh -n "$SCRIPT" 2>/dev/null; then
	ok "dhcpv6.script разбирается оболочкой"
else
	fail "dhcpv6.script не разбирается - правка сломала скрипт"
fi

# --- 2) cat hop_limit не пишет в stderr ------------------------------------
CATLINE="$(grep -n 'hop_limit' "$SCRIPT" | grep 'cat /proc/sys/net/ipv6' | head -1)"
if [ -n "$CATLINE" ]; then
	ok "cat hop_limit найден: ${CATLINE#*:}"
else
	fail "в dhcpv6.script нет cat hop_limit - нечего было чинить"
fi

if printf '%s' "$CATLINE" | grep -q '2>/dev/null'; then
	ok "stderr у cat закрыт - сообщения \"cat: write error\" в журнале не будет"
else
	fail "cat hop_limit пишет в stderr - в журнале снова будет \"cat: write error: Broken pipe\""
fi

# --- 3) значение hop_limit по-прежнему читается ----------------------------
if printf '%s' "$CATLINE" | grep -q 'HOPLIMIT=\$(cat /proc/sys/net/ipv6/conf/\$device/hop_limit'; then
	ok "hop_limit по-прежнему читается в переменную HOPLIMIT"
else
	fail " hop_limit больше не читается - значение для RA_HOPLIMIT потеряно"
fi

# --- 4) прочие команды скрипта не пострадали -------------------------------
for pat in 'proto_send_update' 'proto_add_ipv6_address' 'RA_HOPLIMIT'; do
	if grep -qF "$pat" "$SCRIPT"; then
		ok "в скрипте осталось: $pat"
	else
		fail "в dhcpv6.script пропало: $pat"
	fi
done

if [ "$FAILED" = "0" ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi

echo "ИТОГ: провалено проверок: $FAILED"
exit 1