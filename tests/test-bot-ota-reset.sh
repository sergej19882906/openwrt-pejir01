#!/bin/sh
# Тест: OTA, сброс и восстановление настроек из чата (релиз .90).
#
# Что проверяем:
#
#  78) мост принимает /ota (status|check|backup|install), /reset net|all
#      и /restore saved|file;
#  79) опасные подкоманды (/ota install, /reset, /restore) требуют
#      защитного кода, а /reset all - ещё и слова RESET;
#  80) helper'ы pejir-reset-net (мягкий сброс сети из /rom),
#      pejir-factory-reset (firstboot) и pejir-restore-file (восстановление
#      из архива) стоят пакетом pejir-ota;
#  81) бот умеет принимать файл, присланный в чат (нужен для /restore
#      file) и сообщает об обновлении прошивки.
#
# Тест обязан падать на старом коде (.89): там нет ни этих команд,
# ни helper'ов, ни приёма файлов из чата.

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
OTA_PKG="$TREE/package/pejir-ota"

[ -f "$TG" ] || { echo "FAIL: нет моста $TG"; exit 1; }

# --- 78) команды ----------------------------------------------------------

for _c in /ota /reset /restore /device; do
	if grep -q "$_c\\*)" "$TG"; then
		ok "мост принимает $_c"
	else
		fail "мост не принимает $_c"
	fi
done

for _s in status check backup install; do
	if grep -q "$_s)" "$TG"; then
		ok "есть подкоманда $_s (в блоке /ota)"
	else
		fail "нет подкоманды $_s"
	fi
done

if grep -q 'pejir-restore-settings' "$TG" && grep -q 'pejir-restore-file' "$TG"; then
	ok "мост умеет восстанавливать настройки (из копии и из файла)"
else
	fail "мост не умеет восстанавливать настройки"
fi

# --- 79) защита -----------------------------------------------------------

_ota_block="$(awk '/^\t\/ota\*\)/{f=1} f{print} f&&/^\t;;/{exit}' "$TG")"
case "$_ota_block" in
*protect_ok*) ok "установка образа требует защитный код" ;;
*) fail "установка образа не требует защитный код" ;;
esac

_reset_block="$(awk '/^\t\/reset\*\)/{f=1} f{print} f&&/^\t;;/{exit}' "$TG")"
case "$_reset_block" in
*protect_ok*) ok "сброс требует защитный код" ;;
*) fail "сброс не требует защитный код" ;;
esac
case "$_reset_block" in
*RESET*) ok "полный сброс требует слово RESET" ;;
*) fail "полный сброс не требует подтверждения RESET" ;;
esac

_restore_block="$(awk '/^\t\/restore\*\)/{f=1} f{print} f&&/^\t;;/{exit}' "$TG")"
case "$_restore_block" in
*protect_ok*) ok "восстановление требует защитный код" ;;
*) fail "восстановление не требует защитный код" ;;
esac

# --- 80) helper'ы ---------------------------------------------------------

for _f in pejir-reset-net pejir-factory-reset pejir-restore-file; do
	if [ -f "$OTA_PKG/files/$_f" ]; then
		ok "helper $_f на месте"
	else
		fail "нет helper'а $_f"
	fi
	if grep -q "$_f" "$OTA_PKG/Makefile"; then
		ok "пакет ставит $_f"
	else
		fail "пакет не ставит $_f"
	fi
done

if [ -f "$OTA_PKG/files/pejir-reset-net" ]; then
	if grep -q '/rom/etc/config' "$OTA_PKG/files/pejir-reset-net"; then
		ok "мягкий сброс берёт конфиги из образа (/rom)"
	else
		fail "мягкий сброс не берёт конфиги из образа"
	fi
fi

if [ -f "$OTA_PKG/files/pejir-factory-reset" ]; then
	if grep -q 'firstboot' "$OTA_PKG/files/pejir-factory-reset"; then
		ok "полный сброс стирает верхний слой (firstboot)"
	else
		fail "полный сброс не стирает верхний слой"
	fi
fi

if [ -f "$OTA_PKG/files/pejir-restore-file" ]; then
	if grep -q '/etc/config' "$OTA_PKG/files/pejir-restore-file"; then
		ok "восстановление из файла кладёт конфиги в /etc/config"
	else
		fail "восстановление из файла не кладёт конфиги в /etc/config"
	fi
fi

# --- 81) файлы из чата и отчёт об обновлении ------------------------------

if grep -q 'cmd_document' "$TG"; then
	ok "бот принимает файл, присланный в чат"
else
	fail "бот не умеет принимать файлы из чата"
fi

if grep -q 'cmd_ota_report' "$TG"; then
	ok "бот сообщает об обновлении прошивки"
else
	fail "бот не сообщает об обновлении прошивки"
fi

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1