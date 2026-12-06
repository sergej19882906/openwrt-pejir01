#!/bin/sh
# Тест: бот ОТПРАВЛЯЕТ нормальную справку /help (релиз .92).
#
# Что проверяем:
#
#  86) команда /help из чата доходит до Telegram с НОРМАЛЬНЫМ
#      содержимым: видны сами команды (/device, /tunnel и другие),
#      а не служебные слова. В релиз .91 склейка строк в shell-
#      переменной дала '$_line' вместо текста, и в чат уходило слово
#      $_line вместо списка команд - пользователь видел мусор;
#  87) справка приходит двумя карточками (лимит Telegram - 4096
#      символов, одна карточка не влезала);
#  88) мост не склеивает многострочные значения в переменных: части
#      разметки пишутся в отдельные файлы (иначе дефект повторится);
#  89) устаревшая опция autostart убирается из конфига туннеля
#      (конфиг - conffile, он переживает обновление прошивки).
#
# Тест обязан падать на старом коде (.91): там в чат уходит '$_line'
# вместо команд.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

PKG="$TREE/package/pejir-telegram"
TG="$PKG/root/usr/libexec/pejir-tg"
FMT="$PKG/root/usr/libexec/pejir-tg-fmt"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

WORK="${PEJIR_TEST_WORK:-/tmp/pejir-test-helpsend}"
rm -rf "$WORK"; mkdir -p "$WORK/bin" "$WORK/state"
trap 'rm -rf "$WORK"' EXIT INT TERM

[ -f "$TG" ] || { echo "FAIL: нет $TG"; exit 1; }
[ -f "$FMT" ] || { echo "FAIL: нет $FMT"; exit 1; }

# Подменяем helper отправки: он пишет, что реально уходит в Telegram.
cat > "$WORK/bin/pejir-tg-send" <<'SENDEOF'
#!/bin/sh
printf '%s\n' "$2" >> "$TG_CARDS"
exit 0
SENDEOF
chmod 0755 "$WORK/bin/pejir-tg-send"

cat > "$WORK/bin/pejir-sys" <<'SYSEOF'
#!/bin/sh
exit 0
SYSEOF
chmod 0755 "$WORK/bin/pejir-sys"

# Подменяем wget: он отдаёт команду /help из чата.
cat > "$WORK/bin/wget" <<'WGETEOF'
#!/bin/sh
url=""
for a in "$@"; do
	case "$a" in
	http*) url="$a" ;;
	esac
done
case "$url" in
*getUpdates*) cat "$TG_FAKE_JSON" ;;
*) printf '{"ok":true}\n' ;;
esac
exit 0
WGETEOF
chmod 0755 "$WORK/bin/wget"

cat > "$WORK/telegram.conf" <<'CONFEOF'
enabled=1
token=TESTTOKEN
chat=12345
interval=60
commands=1
protect=secret
CONFEOF

NOW="$(date +%s)"
cat > "$WORK/updates.json" <<JSONEOF
{"ok":true,"result":[
{"update_id":900,"message":{"message_id":1,"chat":{"id":12345,"type":"private"},"date":$NOW,"text":"/help"}}]}
JSONEOF

export PATH="$WORK/bin:$PATH"
export PEJIR_TG_CONF="$WORK/telegram.conf"
export PEJIR_TG_STATE="$WORK/state"
export PEJIR_TG_SPOOL="$WORK/spool"
export PEJIR_TG_SEND="$WORK/bin/pejir-tg-send"
export PEJIR_TG_SYS="$WORK/bin/pejir-sys"
export PEJIR_TG_FMT="$FMT"
export PEJIR_TG_WGET="$WORK/bin/wget"
export TG_FAKE_JSON="$WORK/updates.json"
export TG_CARDS="$WORK/cards.txt"

: > "$TG_CARDS"
"$TG" commands >/dev/null 2>&1

if [ -s "$TG_CARDS" ]; then
	ok "бот что-то отправил в ответ на /help"
else
	fail "бот ничего не отправил в ответ на /help"
fi

# --- 86) в отправленном видны команды, а не служебные слова -----------------
if grep -q '/device' "$TG_CARDS"; then
	ok "в отправленном есть команда /device"
else
	fail "в отправленном нет /device - вместо команд ушёл мусор"
fi

if grep -q '/tunnel' "$TG_CARDS"; then
	ok "в отправленном есть команда /tunnel"
else
	fail "в отправленном нет /tunnel"
fi

if grep -q 'line' "$TG_CARDS"; then
	fail "в отправленном осталось служебное слово line - это дефект релиза .91"
else
	ok "служебного слова line в отправленном нет"
fi

# --- 87) справка приходит двумя карточками ---------------------------------
_parts="$(grep -c . "$TG_CARDS" 2>/dev/null)"
if [ "$_parts" -ge 2 ]; then
	ok "справка отправлена несколькими сообщениями"
else
	fail "справка отправлена одним сообщением - она не влезет в лимит Telegram"
fi

# --- 88) нет многострочных переменных -------------------------------------
if grep -q '_chunk=' "$TG"; then
	fail "мост склеивает строки в переменной _chunk - многострочный текст снова вылезет"
else
	ok "мост не склеивает строки в переменных"
fi

# --- 89) чистка устаревшей опции autostart --------------------------------
if grep -q 'pejir_tunnel.main.autostart' "$PKG/root/etc/uci-defaults/50-pejir-tunnel-clean" 2>/dev/null; then
	ok "есть чистка устаревшей опции autostart"
else
	fail "нет чистки устаревшей опции autostart (конфиг - conffile, он переживает обновление)"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0

