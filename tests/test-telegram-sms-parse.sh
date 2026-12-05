#!/bin/sh
# Тест: разбор входящих SMS (релиз .88).
#
# Что чиним (релиз .88):
#
#  68) smstools3 пишет файл сообщения НЕ как "номер, дата, текст", а как
#      ЗАГОЛОВКИ ("From:", "From_SMSC:", "Sent:", "Received:", "Subject:",
#      "Modem:") и только потом - пустая строка и тело сообщения.
#      Старый разбор в мосте читал файл как "номер, дата, текст", поэтому
#      в чат уходило "SMS от From: A1 , From_TOA: D0 alphanumeric, unknown"
#      вместе с заголовками вместо номера и текста;
#  69) /sms list - та же беда: в чат уходили заголовки вместо текста;
#  70) мусорные файлы (например, недоразобранный UCS2-файл сборки) не
#      должны уходить в чат и не должны мешать разбору остальных SMS.
#
# Тест обязан падать на старом коде (.87): там нет парсера smstools3,
# мост читает файл первой/второй/третьей строкой, а /sms list - так же.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

PKG="$DEFAULT_TREE/package/pejir-telegram"
SYS="$PKG/root/usr/libexec/pejir-sys"
TG="$PKG/root/usr/libexec/pejir-tg"

[ -f "$SYS" ] || { echo "FAIL: нет $SYS"; exit 1; }
[ -f "$TG" ] || { echo "FAIL: нет $TG"; exit 1; }

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-smsparse-$$)"
mkdir -p "$TMP/spool" "$TMP/state"
trap 'rm -rf "$TMP"' EXIT INT TERM

# --- образцы сообщений ------------------------------------------------------

# 1) настоящий формат smstools3 (как на устройстве)
cat > "$TMP/smsd-format" <<'EOF'
From: A1 , From_TOA: D0 alphanumeric, unknown
From_SMSC: 375296009014
Sent: 26-11-27 22:04:13
Received: 26-11-27 19:04:23
Subject: GM510
Modem: GM510

Ваш баланс: 12.34 BYN
EOF

# 2) числовой отправитель в формате smstools3
cat > "$TMP/smsd-number" <<'EOF'
From: +375293146555
Sent: 26-11-27 21:00:00
Received: 26-11-27 21:00:05

Проверка связи
EOF

# 3) старый формат "номер, дата, текст"
cat > "$TMP/old-format" <<'EOF'
+375293146555
26-11-27 20:10:00
Старый формат сообщения
EOF

# 4) файл smstools3 БЕЗ пустой строки-разделителя (редкий случай)
cat > "$TMP/smsd-noblank" <<'EOF'
From: A1 , From_TOA: D0 alphanumeric, unknown
Sent: 26-11-27 23:00:00
Сообщение без пустой строки
EOF

# 5) мусор: недоразобранный UCS2-файл сборки
printf '\040\060\012\004\000\122\000\120\377\376\377\376\000\000' > "$TMP/junk-ucs2"

# --- 68) парсер в pejir-sys -------------------------------------------------

if grep -q 'cmd_smsparse()' "$SYS"; then
	ok "в pejir-sys есть парсер cmd_smsparse()"
else
	fail "в pejir-sys нет парсера cmd_smsparse()"
fi

if grep -q '^smsparse)' "$SYS"; then
	ok "в pejir-sys есть подкоманда smsparse"
else
	fail "в pejir-sys нет подкоманды smsparse"
fi

if sh "$SYS" smsparse "$TMP/smsd-format" > "$TMP/out1" 2>/dev/null; then
	ok "парсер отработал на файле smstools3"
else
	fail "парсер не отработал на файле smstools3"
fi

_from="$(sed -n '1p' "$TMP/out1" 2>/dev/null)"
_date="$(sed -n '2p' "$TMP/out1" 2>/dev/null)"
_text="$(sed -n '3,$p' "$TMP/out1" 2>/dev/null)"

if [ "$_from" = "A1" ]; then
	ok "отправитель разобран как номер/имя: A1"
else
	fail "отправитель разобран неверно: '$_from' (ожидалось A1)"
fi

if [ "$_date" = "26-11-27 22:04:13" ]; then
	ok "дата разобрана из заголовка Sent"
else
	fail "дата разобрана неверно: '$_date'"
fi

case "$_text" in
*"Ваш баланс: 12.34 BYN"*)
	ok "текст сообщения разобран из тела" ;;
*)
	fail "текст сообщения не разобран: '$_text'" ;;
esac

if grep -q 'From:' "$TMP/out1"; then
	fail "в разборе остались сырые заголовки (From:)"
else
	ok "сырых заголовков в разборе нет"
fi

if grep -q 'From_TOA' "$TMP/out1"; then
	fail "в разборе остался хвост , From_TOA: ..."
else
	ok "хвост ', From_TOA: ...' убран"
fi

sh "$SYS" smsparse "$TMP/smsd-number" > "$TMP/out2" 2>/dev/null
_nfrom="$(sed -n '1p' "$TMP/out2" 2>/dev/null)"
if [ "$_nfrom" = "+375293146555" ]; then
	ok "числовой отправитель разобран верно"
else
	fail "числовой отправитель разобран неверно: '$_nfrom'"
fi

sh "$SYS" smsparse "$TMP/old-format" > "$TMP/out3" 2>/dev/null
_ofrom="$(sed -n '1p' "$TMP/out3" 2>/dev/null)"
_otext="$(sed -n '3,$p' "$TMP/out3" 2>/dev/null)"
if [ "$_ofrom" = "+375293146555" ] && [ "$_otext" = "Старый формат сообщения" ]; then
	ok "старый формат 'номер, дата, текст' тоже понимается"
else
	fail "старый формат не разобран: from='$_ofrom' text='$_otext'"
fi

# 70) мусорный файл - код возврата 2 и пустой вывод
sh "$SYS" smsparse "$TMP/junk-ucs2" > "$TMP/out4" 2>/dev/null
_rc=$?
if [ "$_rc" -eq 2 ]; then
	ok "мусорный файл отброшен парсером (код 2)"
else
	fail "мусорный файл не отброшен: код $_rc (ожидался 2)"
fi

if [ ! -s "$TMP/out4" ]; then
	ok "мусорный файл не дал вывода"
else
	fail "мусорный файл дал вывод: $(cat "$TMP/out4")"
fi

# 70b) файл без пустой строки-разделителя
sh "$SYS" smsparse "$TMP/smsd-noblank" > "$TMP/out5" 2>/dev/null
_bfrom="$(sed -n '1p' "$TMP/out5" 2>/dev/null)"
_btext="$(sed -n '3,$p' "$TMP/out5" 2>/dev/null)"
if [ "$_bfrom" = "A1" ] && [ "$_btext" = "Сообщение без пустой строки" ]; then
	ok "файл smstools3 без пустой строки тоже разобран"
else
	fail "файл без пустой строки не разобран: from='$_bfrom' text='$_btext'"
fi

# --- 69) /sms list (pejir-sys smslist) --------------------------------------

cp "$TMP/smsd-format" "$TMP/spool/msg1"
cp "$TMP/smsd-number" "$TMP/spool/msg2"
cp "$TMP/junk-ucs2" "$TMP/spool/msg3"

PEJIR_SYS_SPOOL="$TMP/spool" sh "$SYS" smslist 10 > "$TMP/list" 2>/dev/null

if grep -q 'от A1' "$TMP/list"; then
	ok "/sms list показывает отправителя A1"
else
	fail "/sms list не показывает отправителя A1"
fi

if grep -q 'Ваш баланс: 12.34 BYN' "$TMP/list"; then
	ok "/sms list показывает текст сообщения"
else
	fail "/sms list не показывает текст сообщения"
fi

if grep -q 'From:' "$TMP/list"; then
	fail "/sms list выводит сырые заголовки"
else
	ok "/sms list без сырых заголовков"
fi

if grep -q 'NOTICE:' "$TMP/list"; then
	fail "/sms list выводит служебные строки NOTICE:"
else
	ok "/sms list не выводит строки NOTICE:"
fi

# --- пересылка SMS в Telegram (pejir-tg forward) ----------------------------

if grep -q 'smsparse' "$TG"; then
	ok "мост использует общий парсер (smsparse)"
else
	fail "мост не использует парсер smsparse"
fi

# Подменяем отправку: fake-helper пишет текст сообщения в файл.
cat > "$TMP/fake-send" <<EOF
#!/bin/sh
# fake pejir-tg-send: печатает текст сообщения в файл
# С релиза .90 мост шлёт сообщения как HTML (parse_mode=HTML),
# поэтому принимаем и "text", и "html".
case "\$1" in
text|html)
	shift
	printf '%s\n' "\$*" >> "$TMP/sent.txt"
	exit 0
	;;
esac
exit 0
EOF
chmod +x "$TMP/fake-send"

cat > "$TMP/conf" <<EOF
enabled=1
token=123456:TESTTOKEN
chat=4242
interval=60
commands=0
protect=
whitelist=
EOF

: > "$TMP/sent.txt"

rm -f "$TMP/state/tg-seen"
PEJIR_TG_CONF="$TMP/conf" \
PEJIR_TG_SPOOL="$TMP/spool" \
PEJIR_TG_SYS="$SYS" \
PEJIR_TG_SEND="$TMP/fake-send" \
PEJIR_TG_STATE="$TMP/state" \
PEJIR_TG_WGET=/bin/false \
	sh "$TG" forward >/dev/null 2>&1

if [ -s "$TMP/sent.txt" ]; then
	ok "мост что-то переслал в чат"
else
	fail "мост ничего не переслал"
fi

if grep -q 'Ваш баланс: 12.34 BYN' "$TMP/sent.txt" 2>/dev/null; then
	ok "в чат ушёл текст сообщения"
else
	fail "в чат не ушёл текст сообщения: $(cat "$TMP/sent.txt" 2>/dev/null)"
fi

if grep -q 'A1' "$TMP/sent.txt" 2>/dev/null; then
	ok "в чат ушёл отправитель A1"
else
	fail "в чат не ушёл отправитель A1: $(cat "$TMP/sent.txt" 2>/dev/null)"
fi

if grep -q 'From_TOA\|Subject:\|From:' "$TMP/sent.txt" 2>/dev/null; then
	fail "в чат ушли сырые заголовки smstools3"
else
	ok "в чат не ушли сырые заголовки smstools3"
fi

# мусорный файл не должен уйти в чат: в чат уходят только два
# настоящих сообщения
_nsent="$(grep -c '^SMS от ' "$TMP/sent.txt" 2>/dev/null)"
case "$_nsent" in ''|*[!0-9]*) _nsent=0 ;; esac
if [ "$_nsent" -eq 2 ]; then
	ok "в чат ушли только 2 настоящих сообщения (мусор пропущен)"
else
	fail "в чат ушло сообщений: $_nsent (ожидалось 2 - мусорный файл лишний)"
fi

# --- итог -------------------------------------------------------------------

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1