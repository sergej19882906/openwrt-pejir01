#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Правка заглушки uci в тестах: uci set передаёт key=value ОДНИМ аргументом."""
import re

P = '/workspace/openwrt-pejir01/tests/test-lte6-ipv6.sh'
src = open(P, encoding='utf-8').read()

old = """set)
	key="$1"
	val="$2"
	if grep -q "^$key=" "$CFG" 2>/dev/null; then"""
new = """set)
	arg="$1"
	key="${arg%%=*}"
	val="${arg#*=}"
	if grep -q "^$key=" "$CFG" 2>/dev/null; then"""
assert old in src
src = src.replace(old, new, 1)

old_r = """reloads() {
	grep -c 'ubus call network reload' "$TMP/log" 2>/dev/null || echo 0
}"""
new_r = """reloads() {
	c="$(grep -c 'ubus call network reload' "$TMP/log" 2>/dev/null || true)"
	[ -n "$c" ] || c=0
	echo "$c"
}"""
assert old_r in src
src = src.replace(old_r, new_r, 1)

open(P, 'w', encoding='utf-8').write(src)
print('заглушка uci в test-lte6-ipv6.sh исправлена')