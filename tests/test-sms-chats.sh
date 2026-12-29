#!/bin/sh
# Тест: переписка разложена по чатам - отдельный диалог на каждый номер.
#
# Задача (релиз .110): на странице SMS переписка была одним общим
# списком. На телефоне так не работает - там у каждого номера свой
# чат. Теперь на странице есть вкладка "Чаты" со списком диалогов:
# номер, последнее сообщение, время и счётчик входящих. По клику на
# чат открывается переписка с этим собеседником, кнопка "Назад к чатам"
# возвращает к списку.
#
# Собеседник определяется так:
#   * входящие  - отправитель (заголовок "From:");
#   * отправленные, очередь и неотправленные - получатель ("To:").
# Номер, записанный по-разному ("+7 (900) 000-00-00" и "+79000000000"),
# это один и тот же чат.
#
# Тест падает на дереве без патча 0244: функций чатов там нет, вкладки
# "Чаты" нет, переводов нет.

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

BASE="$TREE/package/luci-app-perenio"
JS="$BASE/htdocs/luci-static/resources/view/perenio/sms.js"
CSS="$BASE/htdocs/luci-static/resources/view/perenio/sms.css"
PO_RU="$BASE/po/ru/luci-app-perenio.po"
PO_BE="$BASE/po/be/luci-app-perenio.po"

[ -f "$JS" ] || { echo "FAIL: нет страницы SMS $JS"; exit 1; }

# --- 1) функции чатов в странице ------------------------------------------
for fn in normalizeChat chatKey buildChats openChat closeChat renderChatList; do
	if grep -q "function $fn(" "$JS"; then
		ok "есть функция $fn"
	else
		fail "нет функции $fn - чатов на странице нет"
	fi
done

# --- 2) вкладка "Чаты" ----------------------------------------------------
if grep -q "tabBtn('chats'" "$JS"; then
	ok "есть вкладка «Чаты»"
else
	fail "нет вкладки «Чаты»"
fi

if grep -q "sms-tab-chats" "$JS"; then
	ok "у вкладки чатов есть счётчик"
else
	fail "у вкладки чатов нет счётчика"
fi

if grep -q "var TAB = 'chats';" "$JS"; then
	ok "по умолчанию открыта вкладка чатов"
else
	fail "по умолчанию открыта не вкладка чатов"
fi

# --- 3) разбор отправителя и получателя -----------------------------------
if grep -qF "var to = hdr['to'] || '';" "$JS"; then
	ok "получатель разбирается отдельно от отправителя"
else
	fail "получатель не разбирается - чат нельзя построить"
fi

# --- 4) стили --------------------------------------------------------------
for sel in pejir-sms-chat-item pejir-sms-chat-name pejir-sms-chat-badge pejir-sms-chat-head; do
	if grep -q "$sel" "$JS"; then
		ok "правило $sel встроено в страницу"
	else
		fail "правило $sel не встроено в страницу"
	fi

	if [ -f "$CSS" ] && grep -q "$sel" "$CSS"; then
		ok "правило $sel есть в sms.css"
	else
		fail "правило $sel нет в sms.css"
	fi
done

# --- 5) переводы ------------------------------------------------------------
for PO in "$PO_RU" "$PO_BE"; do
	if [ ! -f "$PO" ]; then
		fail "нет файла переводов $PO"
		continue
	fi

	for s in "Chats" "Back to chats"; do
		if grep -q "^msgid \"$s\"" "$PO"; then
			ok "перевод есть: $s"
		else
			fail "нет перевода: $s"
		fi
	done
done

# --- 6) поведение: один номер - один чат ----------------------------------
if command -v node >/dev/null 2>&1; then
	WORK="$(mktemp -d)"
	trap 'rm -rf "$WORK"' EXIT INT TERM

	cat > "$WORK/check.js" <<'JS'
'use strict';
const fs = require('fs');

const src = fs.readFileSync(process.argv[2], 'utf-8');

function grab(name) {
	const re = new RegExp('function ' + name + '\\([^)]*\\) \\{[\\s\\S]*?\\n\\}');
	const m = src.match(re);

	if (!m) {
		console.log('FAIL: в sms.js нет функции ' + name);
		process.exit(1);
	}

	return eval('(' + m[0] + ')');
}

const normalizeChat = grab('normalizeChat');
const chatKey = grab('chatKey');
const parseMessage = grab('parseMessage');

let fails = 0;

function check(name, cond, detail) {
	if (cond)
		console.log('OK: ' + name);
	else {
		console.log('FAIL: ' + name + (detail ? ' (' + detail + ')' : ''));
		fails++;
	}
}

check('номер с пробелами и скобками сводится к одному виду',
	normalizeChat('+7 (900) 000-00-00') === '+79000000000',
	normalizeChat('+7 (900) 000-00-00'));

check('номер с дефисами сводится к одному виду',
	normalizeChat('+7-900-000-00-00') === '+79000000000',
	normalizeChat('+7-900-000-00-00'));

check('имя отправителя не трогаем',
	normalizeChat('A1') === 'A1',
	normalizeChat('A1'));

check('у входящего собеседник - отправитель',
	chatKey({ dir: 'in', m: { from: '+79990000000' } }) === '+79990000000');

check('у отправленного собеседник - получатель, а не наш номер',
	chatKey({ dir: 'out', m: { from: '+79990000001', to: '+79990000002' } }) === '+79990000002',
	chatKey({ dir: 'out', m: { from: '+79990000001', to: '+79990000002' } }));

check('у отправленного без заголовка To берётся From',
	chatKey({ dir: 'out', m: { from: '+79990000001' } }) === '+79990000001');

check('в очереди собеседник - получатель',
	chatKey({ dir: 'queued', m: { from: '+79990000001', to: '+79990000003' } }) === '+79990000003');

check('один и тот же номер, записанный по-разному, - один чат',
	normalizeChat('+7 (900) 000-00-00') === normalizeChat('+79000000000'));

// Имя отправителя: smstools3 пишет несколько заголовков в одной строке.
// Раньше в имя попадал хвост строки - и в переписке, и в списке чатов.
const named = parseMessage('From: A1 , From_TOA: D0 alphanumeric, unknown\n' +
	'From_SMSC: 375296009014\nSent: 26-11-27 22:04:13\n\nТекст\n');
check('имя отправителя не захватывает хвост строки',
	named.from === 'A1', JSON.stringify(named.from));

const numeric = parseMessage('From: +375293146555\nSent: 26-11-27 21:00:00\n\nТекст\n');
check('номер отправителя разбирается как есть',
	numeric.from === '+375293146555', JSON.stringify(numeric.from));

const sent = parseMessage('To: +375293146555\nFrom: +375447001122\n' +
	'Sent: 26-11-27 21:10:00\n\nТекст\n');
check('у отправленного разобраны и отправитель, и получатель',
	sent.from === '+375447001122' && sent.to === '+375293146555',
	JSON.stringify(sent));

process.exit(fails ? 1 : 0);
JS

	if node "$WORK/check.js" "$JS"; then
		ok "нумер�� чатов считаются правильно"
	else
		fail "нумерация чатов неверна"
	fi
else
	fail "node не найден - поведение чатов проверить нечем"
fi

# --- 7) синтаксис ------------------------------------------------------------
if command -v node >/dev/null 2>&1; then
	if node --check "$JS" >/dev/null 2>&1; then
		ok "синтаксис страницы SMS в порядке"
	else
		fail "синтаксис страницы SMS сломан"
	fi
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi

echo "Провалено проверок: $FAILED"
exit 1
