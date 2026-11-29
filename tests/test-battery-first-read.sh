#!/bin/sh
# Тест: данные батареи появляются на странице сразу после её открытия.
#
# Дефект, который закрывает тест. Общий опрос LuCI (poll.add) выполняет
# новую запись только на ближайшем общем тике (tick кратен интервалу),
# поэтому страница «Батарея и питание» после открытия долго стояла
# пустыми («…»), хотя файлы с данными уже лежали на диске: реальные
# значения появлялись через полминуты-минуту.
#
# Проверяется поведение страницы на макете DOM (node):
#   1) страница зарегистрирована в общем опросе (данные обновляются
#      по расписанию, раз в 30 секунд);
#   2) сразу после вставки страницы в документ данные уже показаны;
#   3) если страница ещё не в документе, чтение откладывается и
#      повторяется (а не теряется).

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

PAGE="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/battery.js"
MOD="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/perenio-battery.js"

[ -f "$PAGE" ] || { echo "FAIL: нет файла $PAGE"; exit 1; }
[ -f "$MOD" ]  || { echo "FAIL: нет файла $MOD"; exit 1; }

if ! command -v node >/dev/null 2>&1; then
	echo "FAIL: node не найден - поведение страницы проверить нечем"
	exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

cat > "$WORK/sim.js" <<'JS'
'use strict';
const fs = require('fs');

const page = process.argv[2];
const mod = process.argv[3];

let src = fs.readFileSync(page, 'utf-8').replace(/^'require .*$/gm, '');

const registry = {};
let inserted = false;

function E(tag, attrs, kids) {
	if (Array.isArray(tag)) {
		const t = tag[0], a = tag[1] || {}, k = tag[2];
		return E(t, a, k);
	}

	const a = attrs || {};
	const node = { tag: tag, id: a.id || '', textContent: '', innerHTML: '',
		addEventListener: function() {} };

	if (node.id)
		registry[node.id] = node;

	return node;
}

global.E = E;

/* Таймеры вручную: видно, что и когда страница запускает. */
let timers = [];
global.window = { setTimeout: function(fn, ms) { timers.push(fn); return timers.length; } };
global.setTimeout = global.window.setTimeout;
global.clearTimeout = function() {};

global.document = {
	_c: '',
	get cookie() { return this._c; },
	set cookie(v) { this._c = v; },
	getElementById: function(id) { return inserted ? (registry[id] || null) : null; }
};

const polls = [];
global.poll = { add: function(fn, iv) { polls.push({ fn: fn, iv: iv }); } };

const BAT = 'OK ChrgConn=1 ChrgType=3 ChrgStat=0 BatLev=95% VBat=4164 VBus=12200 ' +
	'VSys=4224 IChrgBat=0 TBat=51 TCpu=76 TMcu=58 PaErr=0/0/0 Clk=0/0/0/0';

global.fs = {
	read: function(p) {
		return Promise.resolve(p === '/tmp/pejir-battery' ? BAT :
			(p === '/tmp/pejir-battery-ver' ? 'OK Ver=1.2.3' : ''));
	},
	exec: function() { return Promise.resolve({ code: 0, stdout: '', stderr: '' }); }
};

global._ = function(s) { return s; };
global.L = { bind: function(fn) { return fn; }, url: function(x) { return x; } };
global.baseclass = { extend: function(o) { global.__pb = o; return o; } };
global.view = { extend: function(o) { global.__v = o; return o; } };

/* Модуль разбора данных STM32. */
let bsrc = fs.readFileSync(mod, 'utf-8').replace(/^'require .*$/gm, '');
new Function(bsrc)();
global.perenio_battery = global.__pb;

new Function(src)();
const view = global.__v;

view.render();

const pollCount = polls.length;
const pollInterval = polls.length ? polls[0].iv : 0;

function runTimers() {
	const list = timers.slice();
	timers = [];
	list.forEach(function(fn) { fn(); });
}

/* Первый запуск: страницы в документе ещё нет - чтение откладывается. */
runTimers();

/* LuCI вставила страницу в документ. */
inserted = true;
runTimers();

setImmediate(function() {
	const level = registry['batt-level'];
	const volt = registry['batt-volt'];

	console.log('poll=' + pollCount + ' interval=' + pollInterval);
	console.log('level=' + (level ? level.textContent : 'нет'));
	console.log('volt=' + (volt ? volt.textContent : 'нет'));

	process.exit(0);
});
JS

out="$(node "$WORK/sim.js" "$PAGE" "$MOD" 2>&1)"

poll_n="$(printf '%s\n' "$out" | sed -n 's/^poll=\([0-9]*\).*/\1/p')"
poll_iv="$(printf '%s\n' "$out" | sed -n 's/^.*interval=\([0-9]*\).*/\1/p')"
level="$(printf '%s\n' "$out" | sed -n 's/^level=//p')"
volt="$(printf '%s\n' "$out" | sed -n 's/^volt=//p')"

if [ "${poll_n:-0}" -ge 1 ] && [ "${poll_iv:-0}" -ge 15 ]; then
	ok "страница обновляет данные по расписанию (раз в ${poll_iv:-?} с)"
else
	fail "страница не обновляет данные по расписанию (poll=${poll_n:-0}, интервал ${poll_iv:-0})"
fi

if [ "$level" = "95 %" ]; then
	ok "данные о батарее показаны сразу после открытия страницы"
else
	fail "данные о батарее не показаны сразу после открытия страницы (уровень: '${level:-нет}')"
fi

if printf '%s' "$volt" | grep -q "4.16 V"; then
	ok "напряжение показано сразу (4.16 V)"
else
	fail "напряжение не показано сразу ('${volt:-нет}')"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
