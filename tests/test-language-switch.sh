#!/bin/sh
# Тест: переключатель языка в шапке веб-интерфейса.
#
# Значок должен стоять в шапке рядом со значком батареи (блок
# #indicators), по клику открывать выпадающий список языков, а выбор
# языка - действительно менять язык интерфейса.
#
# Язык в LuCI 25.12 задаётся опцией luci.main.lang в /etc/config/luci
# (секция настроек называется "main"), dispatcher читает её при каждом
# запросе, поэтому после смены языка страницу перезагружают.
#
# Проверяется поведение на макете DOM (node):
#   1) модуль и его preload-обёртка на месте;
#   2) значок добавлен в #indicators со своим data-indicator;
#   3) по клику открывается список языков (ru, be, en);
#   4) выбор языка вызывает uci.set с языком, apply, confirm и
#      перезагрузку страницы;
#   5) переводы "Language" и "Switch language" есть в .po.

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
		},
		click: function() {
			(this._listeners['click'] || []).forEach(fn => fn({ stopPropagation: function() {} }));
		}
	};
}

const indicators = El('div');
indicators.setAttribute('id', 'indicators');

global.document = {
	body: { className: 'lang_ru' },
	createElement: function(tag) { return El(tag); },
	getElementById: function(id) { return id === 'indicators' ? indicators : null; },
	addEventListener: function() {}
};

/* Вызовы uci: запоминаем, что делал модуль. */
const calls = [];
global.uci = {
	get: function() { return 'ru'; },
	callSet: function(c, s, v) { calls.push('set:' + c + '.' + s + '=' + JSON.stringify(v)); return Promise.resolve(0); },
	callApply: function(t, r) { calls.push('callApply:' + t + ',' + r); return Promise.resolve(0); },
	callConfirm: function() { calls.push('confirm'); return Promise.resolve(0); },
	apply: function(t) {
		calls.push('apply:' + t);
		/* Штатный uci.apply() сам коммитит и подтверждает изменение. */
		calls.push('callApply:' + t + ',true');
		calls.push('confirm');
		return Promise.resolve(0);
	}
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

/* Клик по значку - открывается список языков. */
if (el)
	el.click();

const menu = el ? el.querySelector('ul[data-indicator="language-menu"]') : null;

let langs = '';
if (menu) {
	menu.children.forEach(li => { langs += li.getAttribute('data-lang') + ' '; });
}

console.log('badge=' + (el ? 'есть' : 'нет'));
console.log('menu=' + (menu && menu.style.display != 'none' ? 'открыт' : 'закрыт'));
console.log('langs=' + langs.trim());

/* Выбор английского языка. */
if (menu) {
	const en = menu.querySelector('li[data-lang="en"]');
	if (en)
		en.click();
}

setImmediate(function() {
	console.log('calls=' + calls.join(' '));
	process.exit(0);
});
JS

out="$(node "$WORK/sim.js" "$RES/language-indicator.js" 2>&1)"

badge="$(printf '%s\n' "$out" | sed -n 's/^badge=//p')"
menu="$(printf '%s\n' "$out" | sed -n 's/^menu=//p')"
langs="$(printf '%s\n' "$out" | sed -n 's/^langs=//p')"
calls="$(printf '%s\n' "$out" | sed -n 's/^calls=//p')"

if [ "$badge" = "есть" ]; then
	ok "переключатель языка добавлен в шапку"
else
	fail "переключатель языка не появился в шапке: $out"
fi

if [ "$menu" = "открыт" ]; then
	ok "по клику открывается выпадающий список языков"
else
	fail "список языков не открылся: $out"
fi

for l in ru be en; do
	case " $langs " in
	*" $l "*) ok "в списке есть язык $l" ;;
	*) fail "в списке нет языка $l (список: $langs)" ;;
	esac
done

case "$calls" in
*"set:luci.main={\"lang\":\"en\"}"*) ok "выбор языка меняет luci.main.lang" ;;
*) fail "выбор языка не меняет luci.main.lang: $calls" ;;
esac

case "$calls" in
*"apply:"*) ok "изменение применено (uci apply)" ;;
*) fail "изменение не применено: $calls" ;;
esac

case "$calls" in
*confirm*) ok "откат отменён (uci confirm)" ;;
*) fail "откат не отменён: $calls" ;;
esac

# Порядок важен: confirm ДО set снимает занятую apply-сессию rpcd,
# иначе новый apply отклоняется с "доступ запрещён" (ubus code 6).
order="$(printf '%s\n' "$calls" | tr ' ' '\n' | grep -n 'confirm\|set:\|apply:' | head -1 | cut -d: -f1)"
order_set="$(printf '%s\n' "$calls" | tr ' ' '\n' | grep -n 'set:' | head -1 | cut -d: -f1)"
if [ -n "$order" ] && [ -n "$order_set" ] && [ "$order" -lt "$order_set" ]; then
	ok "confirm вызывается до set (снимает занятую apply-сессию rpcd)"
else
	fail "confirm должен вызываться до set: $calls"
fi

# Ручной callApply с rollback=true больше не используется: он конфликтует
# с apply-сессией rpcd (ubus code 6) и не успевает подтвердить откат.
if grep -q "callApply(5" "$RES/language-indicator.js"; then
	fail "в переключателе остался ручной callApply(5, true) - откат языка не отменяется"
else
	ok "ручного callApply(5, true) больше нет - используется штатный uci.apply()"
fi

case "$calls" in
*reload*) ok "страница перезагружена (язык выбирается заново)" ;;
*) fail "страница не перезагружена: $calls" ;;
esac

# --- 3) переводы -------------------------------------------------------------
for m in "Language" "Switch language"; do
	if grep -qF "msgid \"$m\"" "$PO" &&
	   grep -A1 -F "msgid \"$m\"" "$PO" | grep -q 'msgstr "[^"]'; then
		ok "перевод есть: $m"
	else
		fail "нет перевода для: $m"
	fi
done

# --- 4) синтаксис JS ---------------------------------------------------------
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
