#!/bin/sh
# Тест: самопроверка AmneziaWG объясняет, почему не создался интерфейс.
#
# ЧТО ЛОВИТ:
#   1) Причина сбоя была заглушена: make_iface выполнял команды с
#      2>/dev/null, поэтому в логе оставалось только «не удалось создать
#      интерфейс awgtest-srv» - и на устройстве невозможно понять, что
#      именно сломалось.
#   2) Оставшийся от прерванного прогона тестовый интерфейс ломал
#      следующий запуск: «ip link add» падал с «File exists».
#
# На старом дереве тест падает: вывод команд заглушен, причину ошибки
# не показывают, старые интерфейсы не убирают, запасного типа линка нет.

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

# --- 1) причина ошибки показывается ---------------------------------------
if grep -q 'ERR=' "$HELPER"; then
	ok "helper: запоминает причину последней ошибки (ERR)"
else
	fail "helper: нет переменной ERR - причину сбоя не узнать"
fi

if grep -q '${ERR:+: $ERR}' "$HELPER"; then
	ok "helper: причина ошибки попадает в отчёт"
else
	fail "helper: причина ошибки не попадает в отчёт"
fi

if grep -q '2>/dev/null || return 1' "$HELPER"; then
	fail "helper: вывод команд всё ещё заглушается (2>/dev/null || return 1)"
else
	ok "helper: вывод команд не заглушается"
fi

if grep -q 'ip link add: $OUT' "$HELPER" && grep -q 'awg set: $OUT' "$HELPER"; then
	ok "helper: показывает причину для ip link add и awg set"
else
	fail "helper: причина ошибки не собирается по шагам"
fi

# --- 2) запасной тип линка -------------------------------------------------
if grep -q 'type wireguard' "$HELPER"; then
	ok "helper: есть запасной вариант - тип линка wireguard"
else
	fail "helper: нет запасного варианта типа линка"
fi

# --- 3) старые тестовые интерфейсы убираются -------------------------------
if grep -q 'ip link show dev' "$HELPER" && grep -q 'ip link del dev' "$HELPER"; then
	ok "helper: перед созданием убирает оставшиеся тестовые интерфейсы"
else
	fail "helper: старые тестовые интерфейсы не убираются - следующий запуск упадёт"
fi

if grep -q 'старый тестовый интерфейс' "$HELPER"; then
	ok "helper: сообщает, что нашёл и удалил старый интерфейс"
else
	fail "helper: не сообщает об удалении старого интерфейса"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты диагностики самопроверки AWG пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
