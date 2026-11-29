#!/bin/sh
# Тест: переписка SMS - отдельные пузыри, а не один большой кусок.
#
# Дефект, который закрывает тест. Файл сообщения smstools3 НЕ заканчивается
# переводом строки. Helper pejir-sms-ctl отдаёт выгрузку так:
#
#     @@MSG<TAB>каталог<TAB>имя<TAB>mtime
#     <содержимое файла>
#
# и содержимое файла без перевода строки приклеивалось к заголовку
# следующего сообщения:
#
#     Привет@@MSG	/var/spool/sms/incoming	GM510.bbb
#
# Страница разбирает выгрузку построчно и начинает новое сообщение только
# со строки, начинающейся с "@@MSG". Склеенная строка такой не является -
# вся переписка попадала в ОДИН пузырь, а счётчик показывал "1".
#
# Проверяется поведение (не grep по исходнику):
#   1) helper отделяет сообщения друг от друга (каждое "@@MSG" - в начале
#      строки, тексты сообщений не склеены);
#   2) страница разбирает такую выгрузку в отдельные сообщения;
#   3) если время файла неизвестно (нет утилиты stat в образе), дата
#      берётся из заголовка сообщения, а не показывается 01.01.1970;
#   4) утилита stat включена в образ (build.sh), а helper'ы не зависят
#      от неё намертво.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

REPO="$(cd "$(dirname "$0")/.." && pwd)"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

PAGE="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/sms.js"
CTL="$DEFAULT_TREE/package/pejir-sms/root/usr/libexec/pejir-sms-ctl"
SIGNAL="$DEFAULT_TREE/package/pejir-lte-base/root/usr/libexec/pejir-signal"
TGSEND="$DEFAULT_TREE/package/pejir-telegram/root/usr/libexec/pejir-tg-send"
BUILD_SH="$REPO/build.sh"

[ -f "$PAGE" ]   || { echo "FAIL: нет файла $PAGE"; exit 1; }
[ -f "$CTL" ]    || { echo "FAIL: нет файла $CTL"; exit 1; }
[ -f "$SIGNAL" ] || { echo "FAIL: нет файла $SIGNAL"; exit 1; }
[ -f "$TGSEND" ] || { echo "FAIL: нет файла $TGSEND"; exit 1; }
[ -f "$BUILD_SH" ] || { echo "FAIL: нет файла $BUILD_SH"; exit 1; }

# --- 1. helper: сообщения не склеены --------------------------------------
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

mkdir -p "$WORK/pool/incoming" "$WORK/pool/sent"

# Настоящий файл smstools3: без завершающего перевода строки.
printf 'From: 375293146555\nSent: 26-11-26 01:24:27\nLength: 13\n\nПривет' \
	> "$WORK/pool/incoming/GM510.aaa"
printf 'From: 375293146555\nSent: 26-11-25 19:15:26\nLength: 13\n\nПривет' \
	> "$WORK/pool/incoming/GM510.bbb"
printf 'To: +375293146555\nSent: 26-11-26 01:28:11\n\nи тебе' \
	> "$WORK/pool/sent/send_ccc"

out="$(PEJIR_SPOOL_POOL="$WORK/pool" sh "$CTL" dump 2>/dev/null)"

# Каждый "@@MSG" должен начинать строку.
glued="$(printf '%s\n' "$out" | grep -c '@@MSG' )"
at_start="$(printf '%s\n' "$out" | grep -c '^@@MSG')"

if [ "$glued" -eq "$at_start" ]; then
	ok "каждый заголовок @@MSG начинает строку (сообщения не склеены)"
else
	fail "заголовков @@MSG всего $glued, а в начале строки только $at_start - сообщения склеиваются"
fi

# Столько же сообщений, сколько файлов в очереди.
if [ "$at_start" -eq 3 ]; then
	ok "выгрузка содержит все три сообщения отдельными записями"
else
	fail "в выгрузке $at_start записей, а сообщений три"
fi

# Текст сообщения должен занимать свою строку целиком.
if printf '%s\n' "$out" | grep -qx 'Привет'; then
	ok "текст сообщения не приклеен к следующему заголовку"
else
	fail "текст сообщения приклеен к заголовку следующего (одна строка вместо двух)"
fi

# --- 2. страница разбирает выгрузку в отдельные сообщения ----------------
if command -v node >/dev/null 2>&1; then
	ok "node доступен"
else
	fail "node не найден - поведение разбора проверить нечем"
	exit 1
fi

cat > "$WORK/check.js" <<'JS'
'use strict';
const fs = require('fs');

const src = fs.readFileSync(process.argv[2], 'utf-8');

function grab(re, name) {
	const m = src.match(re);
	if (!m) {
		console.log('FAIL: в sms.js нет функции ' + name);
		process.exit(1);
	}
	return eval('(' + m[0] + ')');
}

const parseMessage = grab(/function parseMessage\(txt\) \{[\s\S]*?\n\}/, 'parseMessage');
const dateToEpoch = grab(/function dateToEpoch\(s\) \{[\s\S]*?\n\}/, 'dateToEpoch');
const parseSpoolDump = grab(/function parseSpoolDump\(text\) \{[\s\S]*?\n\}/, 'parseSpoolDump');

let fails = 0;
function check(name, cond, detail) {
	if (cond)
		console.log('OK: ' + name);
	else {
		console.log('FAIL: ' + name + (detail ? ' (' + detail + ')' : ''));
		fails++;
	}
}

/* Выгрузка helper'а для трёх сообщений. Время файла равно нулю - так
 * бывает, когда в образе нет утилиты stat. */
const dump = [
	'@@MSG\t/var/spool/sms/incoming\tGM510.aaa\t0',
	'From: 375293146555',
	'Sent: 26-11-26 01:24:27',
	'Length: 13',
	'',
	'Привет',
	'@@MSG\t/var/spool/sms/incoming\tGM510.bbb\t0',
	'From: 375293146555',
	'Sent: 26-11-25 19:15:26',
	'Length: 13',
	'',
	'Привет',
	'@@MSG\t/var/spool/sms/sent\tsend_ccc\t0',
	'To: +375293146555',
	'Sent: 26-11-26 01:28:11',
	'',
	'и тебе',
	''
].join('\n');

const msgs = parseSpoolDump(dump);

check('выгрузка разобрана в три сообщения', msgs.length === 3, 'получено ' + msgs.length);
check('у первого сообщения номер 375293146555',
	msgs.length > 0 && msgs[0].from === '375293146555', msgs.length ? msgs[0].from : '');
check('текст первого сообщения - "Привет"',
	msgs.length > 0 && msgs[0].text === 'Привет', msgs.length ? JSON.stringify(msgs[0].text) : '');
check('текст второго сообщения не содержит заголовков',
	msgs.length > 1 && msgs[1].text === 'Привет', msgs.length > 1 ? JSON.stringify(msgs[1].text) : '');
check('текст третьего сообщения - "и тебе"',
	msgs.length > 2 && msgs[2].text === 'и тебе', msgs.length > 2 ? JSON.stringify(msgs[2].text) : '');
check('ни в одном сообщении нет остатков заголовков @@MSG',
	msgs.every(function(m) { return m.text.indexOf('@@MSG') === -1; }), '');
check('ни одно сообщение не содержит "@@MSG" в номере',
	msgs.every(function(m) { return (m.from || '').indexOf('@@MSG') === -1; }), '');

/* Дата: при нулевом времени файла она берётся из заголовка. */
const d1 = new Date(2026, 10, 26, 1, 24, 27).getTime() / 1000;
check('дата сообщения взята из заголовка (26-11-26 01:24:27)',
	msgs.length > 0 && Math.abs(msgs[0].mtime - d1) < 2, msgs.length ? String(msgs[0].mtime) : '');

/* Если время файла известно - оно важнее даты из заголовка. */
const dump2 = dump.replace('@@MSG\t/var/spool/sms/incoming\tGM510.aaa\t0',
	'@@MSG\t/var/spool/sms/incoming\tGM510.aaa\t1700000000');
const msgs2 = parseSpoolDump(dump2);
check('известное время файла не перебивается датой из заголовка',
	msgs2.length > 0 && msgs2[0].mtime === 1700000000,
	msgs2.length ? String(msgs2[0].mtime) : '');

process.exit(fails ? 1 : 0);
JS

if node "$WORK/check.js" "$PAGE"; then
	ok "страница разбирает выгрузку в отдельные сообщения"
else
	fail "страница разбирает выгрузку неверно"
fi

# --- 3. stat в образе и запасные пути -------------------------------------
# stat берём пакетом coreutils-stat: опции выбора апплетов busybox
# (CONFIG_BUSYBOX_CONFIG_*) без CONFIG_BUSYBOX_CUSTOM kconfig отбрасывает,
# и апплета в образе не будет (проверено на сборках).
if grep -q "CONFIG_PACKAGE_coreutils-stat=y" "$BUILD_SH"; then
	ok "утилита stat включена в образ (coreutils-stat, build.sh)"
else
	fail "утилита stat не включена в образ - даты и размеры файлов не читаются"
fi

for f in "$CTL" "$SIGNAL"; do
	if grep -q "file_mtime()" "$f"; then
		ok "в $(basename "$f") есть запасной путь вместо stat"
	else
		fail "в $(basename "$f") нет запасного пути вместо stat"
	fi
done

if grep -q 'wc -c < "\$_path"' "$TGSEND"; then
	ok "pejir-tg-send умеет узнать размер файла без stat"
else
	fail "pejir-tg-send узнаёт размер файла только через stat"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
