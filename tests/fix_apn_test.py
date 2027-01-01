#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Патч 0277: обновляем ожидания test-lte-apn.sh под двухстековый PDP.

Раньше helper по умолчанию просил только IPv4 и не передавал тип PDP в
AT+ZECMCALL. Теперь умолчание - IPv4v6 (pdp_num=3), и тип PDP всегда
идёт вторым параметром AT+ZECMCALL (так же, как в стоке Perenio).
"""
P = '/workspace/openwrt-pejir01/tests/test-lte-apn.sh'
src = open(P, encoding='utf-8').read()

# 1) шапка комментария
old_h = """#   * печатать первую строку AT+CGDCONT=1,"<PDP>","<APN>";
#   * печатать вторую строку AT+ZECMCALL=1,... с логином/паролем/auth"""
new_h = """#   * печатать первую строку AT+CGDCONT=1,"<PDP>","<APN>";
#   * печатать вторую строку AT+ZECMCALL=1,... с типом PDP, логином,
#     паролем и auth.
#
# ИЗМЕНЕНИЕ (патч 0277): умолчание теперь IPv4v6, а не IPv4, и тип PDP
# передаётся в AT+ZECMCALL всегда (pdp_num: 1 - IPv4, 2 - IPv6,
# 3 - IPv4v6). Раньше просили только IPv4, из-за чего оператор не выдавал
# модему IPv6, а интерфейс lte6 с dhcpv6 мутил журнал."""
assert old_h in src
src = src.replace(old_h, new_h, 1)

# 2) умолчание: тип PDP и ZECMCALL
old1 = """if [ "$LINE1" = 'AT+CGDCONT=1,"IP","internet"' ]; then
	ok "CGDCONT с одним APN: $LINE1"
else
	fail "CGDCONT с одним APN неверный: '$LINE1'"
fi

if [ "$LINE2" = 'AT+ZECMCALL=1,internet' ]; then
	ok "ZECMCALL без логина не изменён: $LINE2"
else
	fail "ZECMCALL без логина изменился: '$LINE2' (должен остаться AT+ZECMCALL=1,internet)"
fi"""
new1 = """if [ "$LINE1" = 'AT+CGDCONT=1,"IPV4V6","internet"' ]; then
	ok "CGDCONT по умолчанию двухстековый (IPv4v6): $LINE1"
else
	fail "CGDCONT по умолчанию неверный: '$LINE1' (ожидается IPv4v6)"
fi

if [ "$LINE2" = 'AT+ZECMCALL=1,internet,3' ]; then
	ok "ZECMCALL без логина содержит тип PDP (3 = IPv4v6): $LINE2"
else
	fail "ZECMCALL без логина неверный: '$LINE2' (ожидается AT+ZECMCALL=1,internet,3)"
fi"""
assert old1 in src
src = src.replace(old1, new1, 1)

# 3) пароль без логина / логин без пароля: тип PDP остаётся на месте
old2 = """OUT="$(run_helper "internet" "ip" "" "pass1" "pap")"
LINE2="$(printf '%s\\n' "$OUT" | sed -n '2p')"
if [ "$LINE2" = 'AT+ZECMCALL=1,internet' ]; then
	ok "пароль без логина не отправлен - позиции не сдвинуты: $LINE2"
else
	fail "пароль без логина отправлен - модем примет пароль за логин: '$LINE2'"
fi

OUT="$(run_helper "internet" "ip" "user1" "" "pap")"
LINE2="$(printf '%s\\n' "$OUT" | sed -n '2p')"
if [ "$LINE2" = 'AT+ZECMCALL=1,internet' ]; then
	ok "логин без пароля не отправлен - позиции не сдвинуты: $LINE2"
else
	fail "логин без пароля отправлен - позиции сдвинуты: '$LINE2'"
fi"""
new2 = """OUT="$(run_helper "internet" "ip" "" "pass1" "pap")"
LINE2="$(printf '%s\\n' "$OUT" | sed -n '2p')"
if [ "$LINE2" = 'AT+ZECMCALL=1,internet,1' ]; then
	ok "пароль без логина не отправлен - позиции не сдвинуты: $LINE2"
else
	fail "пароль без логина отправлен - модем примет пароль за логин: '$LINE2'"
fi

OUT="$(run_helper "internet" "ip" "user1" "" "pap")"
LINE2="$(printf '%s\\n' "$OUT" | sed -n '2p')"
if [ "$LINE2" = 'AT+ZECMCALL=1,internet,1' ]; then
	ok "логин без пароля не отправлен - позиции не сдвинуты: $LINE2"
else
	fail "логин без пароля отправлен - позиции сдвинуты: '$LINE2'"
fi"""
assert old2 in src
src = src.replace(old2, new2, 1)

open(P, 'w', encoding='utf-8').write(src)
print('test-lte-apn.sh: ожидания обновлены под IPv4v6')