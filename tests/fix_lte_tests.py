#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Патч 0277: секцией network.lte6 теперь владеет helper pejir-lte-ipv6.

Старые тесты ждали, что init-скрипт сам создаёт и правит lte6. Теперь
он этого не делает: интерфейс создаётся только когда оператор реально
выдал модему IPv6, и удаляется, когда IPv6 нет.
"""
# --- test-lte-ifname.sh ---------------------------------------------------
P1 = '/workspace/openwrt-pejir01/tests/test-lte-ifname.sh'
s = open(P1, encoding='utf-8').read()

old = """got6="$(uci -q get network.lte6.device)"
if [ "$got6" != "eth1" ]; then
	echo "FAIL: network.lte6.device не обновлён: '$got6' (ожидалось eth1)"
	exit 1
fi
echo "OK: устаревшее usb0 заменено на eth1\""""
new = """# Секцией network.lte6 больше не владеет init-скрипт: её создаёт и
# удаляет helper pejir-lte-ipv6 (только когда оператор выдал IPv6).
# Поэтому init-скрипт не должен трогать lte6 - иначе он снова создаст
# интерфейс с dhcpv6, и odhcp6c начнёт мутить журнал.
got6="$(uci -q get network.lte6.device)"
if [ "$got6" != "usb0" ]; then
	echo "FAIL: init-скрипт изменил network.lte6.device на '$got6' - секцией должен владеть helper pejir-lte-ipv6"
	exit 1
fi
echo "OK: устаревшее usb0 заменено на eth1 (в network.lte)\""""
assert old in s
s = s.replace(old, new, 1)

old2 = """INIT="$OW/package/pejir-lte-base/root/etc/init.d/47-pejir-lte\""""
new2 = """INIT="$OW/package/pejir-lte-base/root/etc/init.d/47-pejir-lte"
HELPER="$OW/package/pejir-lte-base/root/usr/libexec/pejir-lte-ipv6\""""
assert old2 in s
s = s.replace(old2, new2, 1)

old3 = """echo "OK: устаревшее usb0 заменено на eth1 (в network.lte)\""""
new3 = """echo "OK: устаревшее usb0 заменено на eth1 (в network.lte)"

if [ -x "$HELPER" ]; then
	echo "OK: helper pejir-lte-ipv6 на месте (секцией lte6 владеет он)"
else
	echo "FAIL: нет helper pejir-lte-ipv6 - секцией lte6 некому управлять"
	exit 1
fi"""
assert old3 in s
s = s.replace(old3, new3, 1)
open(P1, 'w', encoding='utf-8').write(s)
print('test-lte-ifname.sh обновлён')

# --- test-lte-wan-zone.sh ------------------------------------------------
P2 = '/workspace/openwrt-pejir01/tests/test-lte-wan-zone.sh'
t = open(P2, encoding='utf-8').read()

old4 = """LTE_INIT="$DEFAULT_TREE/package/pejir-lte-base/root/etc/init.d/47-pejir-lte\""""
new4 = """LTE_INIT="$DEFAULT_TREE/package/pejir-lte-base/root/etc/init.d/47-pejir-lte"
LTE_HELPER="$DEFAULT_TREE/package/pejir-lte-base/root/usr/libexec/pejir-lte-ipv6\""""
assert old4 in t
t = t.replace(old4, new4, 1)

old5 = """grep -q 'proto=dhcpv6' "$LTE_INIT" && ok "в скрипте есть выставление proto=dhcpv6 для lte6" \\
	|| fail "нет выставления proto=dhcpv6 для lte6\""""
new5 = """[ -f "$LTE_HELPER" ] && grep -q 'dhcpv6' "$LTE_HELPER" \\
	&& ok "helper pejir-lte-ipv6 включает lte6 с протоколом dhcpv6" \\
	|| fail "нет helper pejir-lte-ipv6 с протоколом dhcpv6 для lte6\""""
assert old5 in t
t = t.replace(old5, new5, 1)

open(P2, 'w', encoding='utf-8').write(t)
print('test-lte-wan-zone.sh обновлён')