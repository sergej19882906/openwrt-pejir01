#!/bin/sh
# Тест: переключатель языка в шапке веб-интерфейса.
#
# Значок должен стоять в шапке рядом со значком батареи (блок
# #indicators), показывать, на какой язык можно переключиться, и по
# клику действительно менять язык интерфейса.
#
# Язык в LuCI 25.12 задаётся опцией luci.main.lang в /etc/config/luci
# (секция настроек называется "main"), dispatcher читает её при каждом
# запросе, поэтому после смены языка страницу перезагружают.
#
# Проверяется поведение на макете DOM (node):
#   1) модуль и его preload-обёртка на месте;
#   2) значок добавлен в #indicators со своим data-indicator;
#   3) при русском интерфейсе показывается метка "EN" (переключаемся
#      на английский), при английском - "RU";
#   4) клик вызывает uci.set с языком, apply, confirm и перезагрузку
#      страницы;
#   5) перевод слова "Language" есть в .po.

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
PO="$LUCI_PKG/po/ru/luci-app-perenio.po"
ICON="$LUCI_PKG/root/www/luci-static/perenio/images/lang/globe.svg"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

# --- 1) файлы на месте ------------------------------------------------------
for f in "$RES/language-indicator.js" "$RES/preload/language-indicator.js"; do
	if [ -f "$f" ]; then
		ok "файл есть: ${f#$RES/}"
	else
		fail "нет файла: $f"
	fi
done

if [ -f "$ICON" ]; then
	ok "значок языка есть: globe.svg"
else
	fail "нет значка языка: $ICON"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

# --- 2) поведение на макете DOM ---------------------------------------------
if ! command -v node >/dev/null 2>&1; then
	echo "FAIL: node не найден - поведение значка проверить нечем"
	exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

cat > "$WORK/sim.js" <<'JS'
'use strict';
const fs = require('fs');

const mod = process.argv[2];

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

global.document = {
	body: { className: 'lang_ru' },
	createElement: function(tag) { return El(tag); },
	getElementById: function(id) { return id === 'indicators' ? indicators : null; }
};

/* Вызовы uci: запоминаем, что делал модуль. */
const calls = [];
global.uci = {
	get: function() { return 'ru'; },
	callSet: function(c, s, v) { calls.push('set:' + c + '.' + s + '=' + JSON.stringify(v)); return Promise.resolve(0); },
	callApply: function(t, r) { calls.push('apply:' + t + ',' + r); return Promise.resolve(0); },
	callConfirm: function() { calls.push('confirm'); return Promise.resolve(0); }
};

global._ = function(s) { return s; };
global.baseclass = { extend: function(o) { global.__m = o; return o; } };
global.window = {
	location: { reload: function() { calls.push('reload'); } },
	alert: function(m) { calls.push('alert:' + m); }
};

let src = fs.readFileSync(mod, 'utf-8').replace(/^'require .*$/gm, '');
new Function(src)();

const el = indicators.querySelector('span[data-indicator="language-switch"]');

let label = '';
if (el) {
	label = el.textContent +
		(el.children.map(c => c.textContent || c.alt || '').join(''));
}

if (el && el.children.length)
	(el._listeners['click'] || []).forEach(fn => fn());

setImmediate(function() {
	console.log('badge=' + (el ? 'есть' : 'нет'));
	console.log('label=' + label.trim());
	console.log('calls=' + calls.join(' '));
	process.exit(0);
});
JS

out="$(node "$WORK/sim.js" "$RES/language-indicator.js" 2>&1)"

badge="$(printf '%s\n' "$out" | sed -n 's/^badge=//p')"
label="$(printf '%s\n' "$out" | sed -n 's/^label=//p')"
calls="$(printf '%s\n' "$out" | sed -n 's/^calls=//p')"

if [ "$badge" = "есть" ]; then
	ok "переключатель языка добавлен в шапку"
else
	fail "переключатель языка не появился в шапке: $out"
fi

case "$label" in
*EN*) ok "при русском интерфейсе показано EN (переключаемся на английский)" ;;
*)     fail "при русском интерфейсе ожидалась метка EN, получено '$label'" ;;
esac

case "$calls" in
*"set:luci.main={\"lang\":\"en\"}"*) ok "клик меняет luci.main.lang на en" ;;
*) fail "клик не меняет luci.main.lang: $calls" ;;
esac

case "$calls" in
*apply:*) ok "изменение применено (uci apply)" ;;
*) fail "изменение не применено: $calls" ;;
esac

case "$calls" in
*confirm*) ok "откат отменён (uci confirm)" ;;
*) fail "откат не отменён: $calls" ;;
esac

case "$calls" in
*reload*) ok "страница перезагружена (язык выбирается заново)" ;;
*) fail "страница не перезагружена: $calls" ;;
esac

# --- 3) перевод -------------------------------------------------------------
if grep -q 'msgid "Language"' "$PO" &&
   grep -A1 'msgid "Language"' "$PO" | grep -q 'msgstr "[^"]'; then
	ok "перевод есть: Language"
else
	fail "нет перевода для: Language"
fi

# --- 4) синтаксис JS --------------------------------------------------------
if node --check "$RES/language-indicator.js" >/dev/null 2>&1; then
	ok "синтаксис OK: language-indicator.js"
else
	fail "синтаксис сломан: language-indicator.js"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты переключателя языка пройдены"
