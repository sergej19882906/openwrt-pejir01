#!/bin/sh
# Тест: длинные сообщения бота (/help) и оформление ответов (релиз .91).
#
# Что проверяем:
#
#  86) /help больше не молчит: справка делится на две карточки, каждая
#      укладывается в лимит Telegram (4096 символов). Раньше карточка была
#      одна (5517 байт), её резали посреди HTML-тега - и Telegram
#      отвергал сообщение целиком: пользователь не видел ничего;
#  87) мост режет длинную разметку на части по целым строкам и никогда
#      не обрезает тег;
#  88) если разметку отвергли - есть запасной путь (тот же текст без
#      тегов), сообщение не пропадает молча;
#  89) обычные ответы бота (/status, /signal, /net) оформлены карточками;
#  90) dbclient получает -y: туннель не спрашивает подтверждение ключа
#      хоста (в фоне ответа нет, и туннель всегда падал);
#  91) /tunnel stop реально останавливает надзиратель (по его pid),
#      а бот не присылает «Туннель не поднялся» в ответ на остановку.
#
# Тест обязан падать на старом коде (.90): там справка - одна карточка
# без разбиения, обрезки HTML нет, а dbclient работает без -y.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

PKG="$TREE/package/pejir-telegram"
TG="$PKG/root/usr/libexec/pejir-tg"
TUN="$PKG/root/usr/libexec/pejir-tunnel"
FMT="$PKG/root/usr/libexec/pejir-tg-fmt"
SEND="$PKG/root/usr/libexec/pejir-tg-send"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

WORK="${PEJIR_TEST_WORK:-/tmp/pejir-test-longhelp}"
rm -rf "$WORK"; mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT INT TERM

for f in "$TG" "$TUN" "$FMT" "$SEND"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 86) справка делится на части -----------------------------------------
sed -n '/^help_text()/,/^}/p' "$TG" > "$WORK/help.sh"
if [ -s "$WORK/help.sh" ]; then
	ok "функция help_text найдена"
else
	fail "функция help_text не найдена"
fi

cat > "$WORK/run_help.sh" <<HELPEOF
FMT_BIN=$FMT
PEJIR_TG_FMT_TMP=$WORK
. $WORK/help.sh
help_text
HELPEOF
_help="$(sh "$WORK/run_help.sh" 2>/dev/null)"

if [ -n "$_help" ]; then
	ok "справка собирается"
else
	fail "справка не собралась"
fi

if printf '%s\n' "$_help" | grep -q 'SPLIT'; then
	ok "справка разделена на несколько сообщений"
else
	fail "справка не разделена: это одна карточка, а Telegram не примет сообщение длиннее 4096 символов"
fi

# Каждая часть должна быть короче лимита Telegram.
printf '%s\n' "$_help" | awk -v RS='SPLIT' '{ if (length($0) > 4000) print "LONG " length($0); else print "OK " length($0); }' > "$WORK/parts.txt"
while IFS= read -r _l; do
	case "$_l" in
	OK\ *) ok "часть справки в лимите Telegram" ;;
	LONG\ *) fail "часть справки длиннее лимита Telegram: $_l" ;;
	esac
done < "$WORK/parts.txt"

# --- 87) разметка не обрезается -------------------------------------------
if grep -q 'HTML_MAX' "$TG"; then
	ok "мост умеет делить длинную разметку на части"
else
	fail "мост не умеет делить длинную разметку (нет HTML_MAX)"
fi

if grep -q 'tg_send_blocks' "$TG"; then
	ok "есть отправка нескольких блоков разметки"
else
	fail "нет отправки нескольких блоков разметки"
fi

# helper отправки не должен резать HTML посреди тега.
if grep -q 'разметка длиннее' "$SEND"; then
	ok "helper отправки не режет разметку"
else
	fail "helper отправки режет разметку (разрыв тега - Telegram отвергнет сообщение)"
fi

# --- 88) запасной путь без разметки ---------------------------------------
if grep -q 'tg_send_html_one' "$TG"; then
	ok "есть запасной путь: отправить текст без разметки"
else
	fail "нет запасного пути: сообщение пропадёт молча, если Telegram отвергнет разметку"
fi

# --- 89) ответы оформлены карточками --------------------------------------
if grep -q 'cmd_title' "$TG"; then
	ok "у ответов бота есть заголовки карточек"
else
	fail "нет заголовков карточек у ответов бота"
fi

if grep -q 'report' "$FMT"; then
	ok "helper оформления умеет карточку из обычного вывода"
else
	fail "helper оформления не умеет карточку из обычного вывода"
fi

# --- 90) dbclient с -y ----------------------------------------------------
if grep -q 'DBCLIENT.*-y' "$TUN"; then
	ok "dbclient принимает ключ хоста без вопроса (-y)"
else
	fail "dbclient без -y: спрашивает подтверждение ключа хоста, в фоне ответа нет - туннель всегда падает"
fi

# --- 91) остановка туннеля ------------------------------------------------
if grep -q 'daemon.pid' "$TUN"; then
	ok "надзиратель туннеля запоминает свой pid"
else
	fail "надзиратель не запоминает pid - его нечем убить"
fi

if grep -q 'wanted' "$TUN"; then
	ok "есть подкоманда wanted (нужен ли туннель сейчас)"
else
	fail "нет подкоманды wanted"
fi

if grep -q 'TUNNEL_BIN" wanted' "$TG"; then
	ok "бот молчит, если туннель не запрошен (и не ругается на остановку)"
else
	fail "бот ругается на несуществующий туннель - пользователь думает, что команда не сработала"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0

