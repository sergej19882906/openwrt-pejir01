#!/bin/sh
# Тест: имя секции UCI в самопроверке AmneziaWG без дефиса.
#
# ЧТО ЛОВИТ:
#   Имя секции UCI может содержать только буквы, цифры и подчёркивание.
#   С дефисом (awgtest-uci) любая команда «uci set» отвечает
#   «Invalid argument» - на устройстве это выглядело так:
#       uci: Invalid argument
#       FAIL  netifd не поднял интерфейс из UCI (awgtest-uci)
#   то есть последний шаг самопроверки (проверка, что netifd умеет
#   поднимать интерфейс AWG из UCI) не проходил.
#
# На старом дереве тест падает: имя секции содержит дефис.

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

# --- 1) имя секции UCI по умолчанию без дефиса ------------------------------
if grep -q 'PEJIR_AWG_TEST_UCI:-awgtest_uci' "$HELPER"; then
	ok "helper: имя секции UCI без дефиса (awgtest_uci)"
else
	fail "helper: имя секции UCI не исправлено"
fi

if grep -q 'awgtest-uci' "$HELPER"; then
	fail "helper: осталось имя секции с дефисом - uci set вернёт Invalid argument"
else
	ok "helper: имени секции с дефисом не осталось"
fi

# --- 2) все обращения к network.<секция> должны быть без дефиса --------------
BAD="$(grep -o 'network\.[A-Za-z0-9_-]*' "$HELPER" | sort -u | grep -- '-' || true)"

if [ -z "$BAD" ]; then
	ok "helper: во всех обращениях к network.<секция> нет дефисов"
else
	fail "helper: обращения к секциям UCI с дефисом: $BAD"
fi

# --- 3) имя секции проверяется как допустимое ------------------------------
NAME="$(sed -n 's/^UCI_IFACE="${PEJIR_AWG_TEST_UCI:-\([^}]*\)}".*/\1/p' "$HELPER" | head -1)"

case "$NAME" in
''|*[!A-Za-z0-9_]*)
	fail "helper: имя секции '$NAME' недопустимо для uci"
	;;
*)
	ok "helper: имя секции '$NAME' допустимо для uci"
	;;
esac

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты имени секции UCI пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
