#!/bin/sh
# Тест: бот пишет в чат, что появилось обновление прошивки (релиз .94).
#
# Что проверяем (сквозной тест: подменяем helper OTA и отправку):
#
# 106) если доступна более новая версия, бот отправляет в чат
#      сообщение с номером релиза;
# 107) одно и то же обновление сообщается ОДИН раз (проверка не чаще
#      раза в 10 минут + запомненный номер);
# 108) новое обновление (другая версия) сообщается снова.
#
# Тест обязан падать на старом коде (.93): там бот вообще не умеет
# проверять обновления и молчит в чат.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

TG="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tg"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

WORK="${PEJIR_TEST_WORK:-/tmp/pejir-test-update}"
rm -rf "$WORK"; mkdir -p "$WORK/bin" "$WORK/state"
trap 'rm -rf "$WORK"' EXIT INT TERM

[ -f "$TG" ] || { echo "FAIL: нет файла $TG"; exit 1; }

# Helper отправки: пишет, что реально уходит в Telegram.
cat > "$WORK/bin/pejir-tg-send" <<'SENDEOF'
#!/bin/sh
printf '%s\n' "$2" >> "$TG_SENT"
exit 0
SENDEOF
chmod 0755 "$WORK/bin/pejir-tg-send"

# Helper OTA: отдаёт заданную версию.
cat > "$WORK/bin/pejir-ota" <<'OTAEOF'
#!/bin/sh
echo "installed=25.12.6-pejir01.93"
echo "latest=$OTA_FAKE_LATEST"
echo "available=$OTA_FAKE_AVAIL"
exit 0
OTAEOF
chmod 0755 "$WORK/bin/pejir-ota"

cat > "$WORK/telegram.conf" <<'CONFEOF'
enabled=1
token=TESTTOKEN
chat=12345
interval=60
commands=1
protect=secret
CONFEOF

export TG_SENT="$WORK/sent.txt"
export OTA_FAKE_LATEST="v25.12.6-pejir01.94"
export OTA_FAKE_AVAIL="yes"
export PEJIR_TG_OTA="$WORK/bin/pejir-ota"
export PEJIR_TG_SEND="$WORK/bin/pejir-tg-send"
export PEJIR_TG_STATE="$WORK/state"
export PEJIR_TG_CONF="$WORK/telegram.conf"

# --- 106) сообщение об обновлении ----------------------------------------
sh "$TG" update-report >/dev/null 2>&1
if [ -s "$TG_SENT" ] && grep -q 'Появилось обновление прошивки' "$TG_SENT" 2>/dev/null; then
	ok "бот сообщил в чат об обновлении"
else
	fail "бот не сообщил в чат об обновлении (отправлено: $(cat "$TG_SENT" 2>/dev/null | tr '\n' ' '))"
fi

if grep -q '25.12.6-pejir01.94' "$TG_SENT" 2>/dev/null; then
	ok "в сообщении указан номер новой версии"
else
	fail "в сообщении нет номера версии"
fi

# --- 107) повторно то же обновление не сообщается ------------------------
_before="$(wc -l < "$TG_SENT" 2>/dev/null || echo 0)"
sh "$TG" update-report >/dev/null 2>&1
_after="$(wc -l < "$TG_SENT" 2>/dev/null || echo 0)"
if [ "$_before" = "$_after" ]; then
	ok "одно и то же обновление повторно не сообщается"
else
	fail "бот повторно написал про то же обновление"
fi

# --- 108) новое обновление сообщается снова -------------------------------
rm -f "$WORK/state/tg-update-check" "$WORK/state/tg-update-shown"
export OTA_FAKE_LATEST="v25.12.6-pejir01.95"
sh "$TG" update-report >/dev/null 2>&1
if grep -q '25.12.6-pejir01.95' "$TG_SENT" 2>/dev/null; then
	ok "новое обновление сообщено"
else
	fail "новое обновление не сообщено"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0