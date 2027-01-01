#!/bin/sh
# Тест: самопроверка AmneziaWG передаёт ключ инструменту awg правильно.
#
# ЧТО ЛОВИТ:
#   Инструмент awg (как и wg из wireguard-tools) ждёт private-key ФАЙЛОМ:
#       awg set <интерфейс> private-key <файл>
#   Если передать сам ключ, инструмент пытается открыть строку-ключ как
#   файл и падает с «fopen: No such file or directory». На устройстве так
#   и было: «не удалось создать интерфейс awgtest-srv: awg set: fopen:
#   No such file or directory».
#
# На старом дереве тест падает: ключ передаётся строкой, а не файлом.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

HELPER="$TREE/package/pejir-awg/root/usr/libexec/pejir-awg-selftest"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

[ -f "$HELPER" ] || { echo "FAIL: нет файла $HELPER"; exit 1; }

# --- 1) ключ идёт через /dev/stdin ----------------------------------------
if grep -q 'private-key /dev/stdin' "$HELPER"; then
	ok "helper: приватный ключ передаётся через /dev/stdin (файлом, а не строкой)"
else
	fail "helper: приватный ключ не передаётся через /dev/stdin"
fi

if grep -q 'printf .*\$2.* | awg set' "$HELPER"; then
	ok "helper: ключ подставляется в awg через конвейер"
else
	fail "helper: ключ не подставляется в awg через конвейер"
fi

# --- 2) старый, неверный вызов удалён --------------------------------------
if grep -q 'awg set "$1" private-key "$2"' "$HELPER"; then
	fail "helper: ключ всё ещё передаётся строкой - будет fopen: No such file"
else
	ok "helper: ключ больше не передаётся строкой"
fi

# --- 3) запасной вариант с временным файлом --------------------------------
if grep -q 'pejir-awg-selftest.key' "$HELPER" && grep -q 'umask 077' "$HELPER"; then
	ok "helper: есть запасной вариант - временный файл с правами 600"
else
	fail "helper: нет запасного варианта с временным файлом"
fi

if grep -q 'rm -f "$KEYFILE"' "$HELPER"; then
	ok "helper: временный файл с ключом удаляется"
else
	fail "helper: временный файл с ключом не удаляется"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты передачи ключа пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
