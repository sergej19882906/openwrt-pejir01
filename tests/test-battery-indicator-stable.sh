#!/bin/sh
# Тест: значок батареи в шапке не должен пропадать.
#
# Дефект, который закрывает тест. Значок аккумулятора в шапке LuCI
# исчезал на полминуты - до следующего опроса - когда чтение файла
# состояния не удавалось (файл ещё не создан, демон pejir-signal не
# смог опросить STM32, или запрос к rpcd не успел уложиться в отведённое
# время). Пользователь видел это как "значок батареи пропадает время от
# времени".
#
# Правильное поведение: при неудачном чтении значок остаётся на месте
# (с последним известным значением, а если данных ещё не было - с
# прочерком) и не исчезает до следующего успешного опроса.
#
# Проверяется поведение на макете DOM (node):
#   1) при пустом файле состояния значок виден (не скрыт);
#   2) после успешного чтения показан уровень заряда.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_PKG="$OW_TEST/package/luci-app-perenio"
	[ -d "$DEFAULT_PKG" ] || { echo "FAIL: нет $DEFAULT_PKG"; exit 1; }
else
	DEFAULT_PKG="/workspace/ow-test/package/luci-app-perenio"
	[ -d "$DEFAULT_PKG" ] || { echo "FAIL: нет $DEFAULT_PKG (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi
LUCI_PKG="${PEJIR_LUCI_PKG:-$DEFAULT_PKG}"
RES="$LUCI_PKG/htdocs/luci-static/resources"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

IND="$RES/battery-indicator.js"
MOD="$RES/perenio-battery.js"

for f in "$IND" "$MOD"; do
	if [ -f "$f" ]; then
		ok "файл есть: ${f#$RES/}"
	else
		fail "нет файла: $f"
	fi
done

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

if ! command -v node >/dev/null 2>&1; then
	echo "FAIL: node не найден - поведение значка проверить нечем"
	exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

cat > "$WORK/sim.js" <<'JS'
'use strict';
const fs = require('fs');

const ind = process.argv[2];
const mod = process.argv[3];

function El(tag) {
	return {
		tag: tag, style: {}, attrs: {}, children: [], textContent: '',
		className: '', _listeners: {},
		setAttribute: function(k, v) { this.attrs[k] = v; },
		getAttribute: function(k) { return this.attrs[k]; },
		addEventListener: function(ev, fn) {
			(this._listeners[ev] = this._listeners[ev] || []).push(fn);
		},
		appendChild: function(c) { this.children.push(c); return c; },
		removeChild: function(c) {
			const i = this.children.indexOf(c);
			if (i >= 0)
				this.children.splice(i, 1);
			return c;
		},
		get firstChild() { return this.children.length ? this.children[0] : null; },
		querySelector: function(sel) {
			const m = sel.match(/^([a-z]+)\[([a-z-]+)="([^"]+)"\]$/);
			for (const c of this.children) {
				if (m) {
					if (c.tag === m[1] && c.attrs[m[2]] === m[3])
						return c;
				}
				else if (c.querySelector(sel))
					return c.querySelector(sel);
			}
			return null;
		}
	};
}

const indicators = El('div');
indicators.setAttribute('id', 'indicators');

const polls = [];

global.document = {
	body: { className: 'lang_ru' },
	createElement: function(tag) { return El(tag); },
	getElementById: function(id) { return id === 'indicators' ? indicators : null; }
};

/* Содержимое файла состояния: сначала пусто (данных нет), потом ответ
 * STM32. */
let state = '';
global.fs = {
	read: function() { return Promise.resolve(state); },
	exec: function() { return Promise.resolve({ code: 0, stdout: '', stderr: '' }); }
};

global.poll = { add: function(fn, iv) { polls.push({ fn: fn, iv: iv }); } };
global._ = function(s) { return s; };
global.L = { url: function(x) { return x; } };
global.baseclass = { extend: function(o) { global.__m = o; return o; } };

let bsrc = fs.readFileSync(mod, 'utf-8').replace(/^'require .*$/gm, '');
new Function(bsrc)();
global.perenio_battery = global.__m;

let src = fs.readFileSync(ind, 'utf-8').replace(/^'require .*$/gm, '');
new Function(src)();

function el() {
	return indicators.querySelector('span[data-indicator="battery-status"]');
}

function textOf(node) {
	if (!node)
		return '';
	let s = node.textContent || '';
	node.children.forEach(c => { s += textOf(c); });
	return s;
}

setImmediate(function() {
	const e1 = el();
	console.log('empty_visible=' + (e1 && e1.style.display !== 'none' ? 'да' : 'нет'));
	console.log('empty_text=' + textOf(e1).trim());

	/* Теперь демон принёс данные. */
	state = 'OK ChrgConn=1 ChrgType=3 ChrgStat=0 BatLev=95% VBat=4164 VBus=12200 ' +
		'VSys=4224 IChrgBat=0 TBat=51 TCpu=76 TMcu=58 PaErr=0/0/0 Clk=0/0/0/0';

	/* Повторный опрос выполняется по таймеру, но для проверки дёргаем
	 * ту же функцию, которую значок отдал в общий опрос LuCI. */
	if (polls.length)
		polls[0].fn();

	setImmediate(function() {
		const e2 = el();
		console.log('data_visible=' + (e2 && e2.style.display !== 'none' ? 'да' : 'нет'));
		console.log('data_text=' + textOf(e2).trim());
		process.exit(0);
	});
});
JS

out="$(node "$WORK/sim.js" "$IND" "$MOD" 2>&1)"

empty_visible="$(printf '%s\n' "$out" | sed -n 's/^empty_visible=//p')"
empty_text="$(printf '%s\n' "$out" | sed -n 's/^empty_text=//p')"
data_text="$(printf '%s\n' "$out" | sed -n 's/^data_text=//p')"

if [ "$empty_visible" = "да" ]; then
	ok "без данных значок остаётся видимым (не пропадает)"
else
	fail "без данных значок скрылся: $out"
fi

if [ -n "$empty_text" ]; then
	ok "без данных показан прочерк: '$empty_text'"
else
	fail "без данных значок пустой"
fi

case "$data_text" in
*95*) ok "после успешного чтения показан уровень заряда ($data_text)" ;;
*)    fail "после успешного чтения уровень заряда не показан: '$data_text'" ;;
esac

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты значка батареи пройдены"
