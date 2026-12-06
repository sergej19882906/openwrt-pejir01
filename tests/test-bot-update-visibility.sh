#!/bin/sh
# Тест: бот показывает в журнале, что именно пришло от Telegram (релиз .95).
#
# Что проверяем:
#
# 101) сырой ответ Telegram пишется в журнал (обрезанным). На устройстве
#      бот получал обновления, смещение уходило вперёд, а в журнале не
#      было НИЧЕГО - и понять, почему команда из чата не выполнилась,
#      было невозможно;
# 102) каждое «тихое» место пишет в журнал причину: не распознан chat id,
#      нет текста, чат не совпадает с настроенным.
#
# Тест обязан падать на старом коде (.94): там нет ни одного из этих
# сообщений в журнале.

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

if [ ! -f "$TG" ]; then
	echo "FAIL: нет helper'а pejir-tg"
	exit 1
fi

if grep -q 'Telegram ответил:' "$TG" 2>/dev/null; then
	ok "сырой ответ Telegram пишется в журнал"
else
	fail "сырой ответ Telegram не пишется в журнал"
fi

if grep -q 'не распознан chat id' "$TG" 2>/dev/null; then
	ok "причина пропуска (chat id) видна в журнале"
else
	fail "пропуск по chat id не виден в журнале"
fi

if grep -q 'нет текста' "$TG" 2>/dev/null; then
	ok "причина пропуска (нет текста) видна в журнале"
else
	fail "пропуск из-за отсутствия текста не виден в журнале"
fi

if grep -q 'не совпадает с настроенным' "$TG" 2>/dev/null; then
	ok "причина пропуска (чужой чат) видна в журнале"
else
	fail "пропуск из-за чужого чата не виден в журнале"
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
