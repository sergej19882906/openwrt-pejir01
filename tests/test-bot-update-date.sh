#!/bin/sh
# Тест: бот правильно достаёт дату обновления Telegram (релиз .95).
#
# Что проверяем:
#
#  99) дата обновления достаётся РОВНО (только цифры). Раньше вырезка
#      шла со сдвигом на 6 символов вместо 7, и в результат попадало
#      двоеточие - значение не было числом, и проверка "команда старше
#      10 минут" работала неправильно;
# 100) если даты в обновлении нет, разбор НЕ выдаёт update_id: раньше
#      именно так команда молча отбрасывалась как "старше 10 минут"
#      и терялась - бот не отвечал и не писал в журнал.
#
# Тест - поведенческий: он запускает НАСТОЯЩИЙ код разбора из бота
# (программа awk вытаскивается из исходника) на поддельном ответе
# Telegram и проверяет результат. На старом коде (.94) он падает:
# при отсутствии даты выходит update_id.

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

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-date-$$)"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

# Ответ Telegram: первое обновление - сообщение (с датой), второе -
# обновление без даты (например опрос).
cat > "$TMP/upd.json" <<'JSON_EOF'
{"ok":true,"result":[{"update_id":9001,"message":{"message_id":41,"from":{"id":111,"is_bot":false,"first_name":"Sergey"},"chat":{"id":111,"first_name":"Sergey","username":"user","type":"private"},"date":1789512345,"text":"/tunnel stop code"}},{"update_id":9002,"poll":{"id":"1","question":"?","options":[],"total_voter_count":0,"is_closed":false,"is_anonymous":true,"type":"regular","allows_multiple_answers":false}}]}
JSON_EOF

# Вытаскиваем из бота НАСТОЯЩУЮ программу awk разбора даты: от строки
# с "awk -v n=" до строки, которой заканчивается программа (}'), и
# обрезаем хвост вида }')" - он принадлежит shell, а не awk.
awk '
BEGIN { q = sprintf("%c", 39) }
/awk -v n=/ {
	inprog = 1
	sub(/^.*awk -v n="[^"]*".*$/, "")
	print
	next
}
inprog && index($0, "}" q) > 0 {
	sub("}" q ".*$", "}")
	print
	exit
}
inprog { print }
' "$TG" > "$TMP/prog.awk" 2>/dev/null

if [ ! -s "$TMP/prog.awk" ]; then
	fail "не удалось вытащить программу разбора даты из бота"
else
	_d1="$(LC_ALL=C awk -v n=9001 -f "$TMP/prog.awk" "$TMP/upd.json" 2>/dev/null)"
	case "$_d1" in
	1789512345)
		ok "дата обновления достаётся точно: $_d1" ;;
	*)
		fail "дата обновления досталась неверно: '$_d1' (ожидалось 1789512345)" ;;
	esac

	_d2="$(LC_ALL=C awk -v n=9002 -f "$TMP/prog.awk" "$TMP/upd.json" 2>/dev/null)"
	if [ -z "$_d2" ]; then
		ok "если даты нет - разбор ничего не выдаёт (команда не теряется)"
	else
		fail "если даты нет, разбор выдал '$_d2' (это update_id - команда была бы отброшена)"
	fi
fi

echo "провалено проверок: $FAILED"
[ "$FAILED" -eq 0 ] || exit 1
exit 0
