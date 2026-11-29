#!/bin/sh
# Тест: значок непрочитанных SMS в шапке веб-интерфейса.
#
# Что проверяется:
#   1) файлы значка на месте (модуль, preload-обёртка, иконка);
#   2) значок читает готовый файл состояния и показывает число
#      непрочитанных (в шапке, рядом со значком батареи);
#   3) демон pejir-signal считает непрочитанные: входящие, пришедшие
#      ПОСЛЕ метки последнего просмотра переписки;
#   4) helper pejir-sms-ctl умеет ставить метку просмотра, а страница
#      SMS вызывает её при открытии;
#   5) в ACL есть чтение файла состояния.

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
SMS_PAGE="$RES/view/perenio/sms.js"
SMSCTL="${PEJIR_SMSCTL:-$DEFAULT_PKG/../pejir-sms/root/usr/libexec/pejir-sms-ctl}"
LTE_PKG="${PEJIR_LTE_PKG:-${OW_TEST:-/workspace/ow-test}/package/pejir-lte-base}"
SIGNAL="$LTE_PKG/root/usr/libexec/pejir-signal"
ACL="$LUCI_PKG/root/usr/share/rpcd/acl.d/luci-app-perenio.json"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

# --- 1) файлы на месте ------------------------------------------------------
for f in "$RES/sms-indicator.js" "$RES/preload/sms-indicator.js" \
         "$LUCI_PKG/root/www/luci-static/perenio/images/sms/envelope.svg"; do
	if [ -f "$f" ]; then
		ok "файл есть: ${f#$LUCI_PKG/}"
	else
		fail "нет файла: $f"
	fi
done

for f in "$SIGNAL" "$SMSCTL"; do
	if [ -f "$f" ]; then
		ok "файл есть: $f"
	else
		fail "нет файла: $f"
	fi
done

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

# --- 2) значок --------------------------------------------------------------
if grep -q "getElementById('indicators')" "$RES/sms-indicator.js"; then
	ok "значок вставляется в #indicators"
else
	fail "значок не использует #indicators"
fi

if grep -q 'data-indicator="sms-status"' "$RES/sms-indicator.js"; then
	ok "у значка SMS свой data-indicator"
else
	fail "у значка SMS нет data-indicator"
fi

if grep -q "/tmp/pejir-sms-badge" "$RES/sms-indicator.js"; then
	ok "значок читает файл состояния"
else
	fail "значок не читает файл состояния"
fi

if grep -q "fs.exec" "$RES/sms-indicator.js"; then
	fail "значок запускает процесс из браузера (fs.exec)"
else
	ok "значок не запускает процессы из браузера"
fi

# --- 3) ACL -----------------------------------------------------------------
if grep -q '"/tmp/pejir-sms-badge"' "$ACL"; then
	ok "в ACL есть чтение файла состояния"
else
	fail "в ACL нет /tmp/pejir-sms-badge"
fi

# --- 4) демон считает непрочитанные ----------------------------------------
if grep -q "refresh_sms" "$SIGNAL"; then
	ok "демон считает непрочитанные SMS"
else
	fail "демон не считает непрочитанные SMS"
fi

if grep -q "unread=" "$SIGNAL"; then
	ok "демон пишет счётчик (unread/total)"
else
	fail "демон не пишет счётчик"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

if [ -x "$SIGNAL" ] || [ -f "$SIGNAL" ]; then
	mkdir -p "$WORK/pool/incoming"

	# Три входящих: два пришли после метки просмотра, одно - раньше.
	i=1
	while [ "$i" -le 3 ]; do
		printf 'Sender\n26-11-29 10:0%s:00\nText %s\n' "$i" "$i" > "$WORK/pool/incoming/$i.SMS"
		i=$((i + 1))
	done

	# Метка просмотра - между первым и вторым сообщением.
	touch -d '2025-01-01 00:00:00' "$WORK/seen" 2>/dev/null
	# Первое сообщение - до метки (уже прочитано), второе и третье -
	# после метки (непрочитанные).
	touch -d '2020-01-01 00:00:00' "$WORK/pool/incoming/1.SMS" 2>/dev/null
	touch -d '2030-01-01 00:00:00' "$WORK/pool/incoming/2.SMS" 2>/dev/null
	touch -d '2030-01-01 00:00:00' "$WORK/pool/incoming/3.SMS" 2>/dev/null

	PEJIR_SPOOL_POOL="$WORK/pool" \
	PEJIR_SMS_SEEN="$WORK/seen" \
	PEJIR_SMS_BADGE="$WORK/badge" \
		sh "$SIGNAL" sms >/dev/null 2>&1

	if [ -f "$WORK/badge" ]; then
		ok "файл состояния создан"

		unread="$(sed -n 's/^unread=//p' "$WORK/badge" | head -1)"
		total="$(sed -n 's/^total=//p' "$WORK/badge" | head -1)"

		[ "$total" = "3" ] && ok "всего входящих: 3" || fail "всего входящих неверно: ${total:-нет}"
		[ "$unread" = "2" ] && ok "непрочитанных (после метки просмотра): 2" ||
			fail "непрочитанных неверно: ${unread:-нет}"

		# Без метки просмотра все входящие считаются непрочитанными.
		rm -f "$WORK/seen"

		PEJIR_SPOOL_POOL="$WORK/pool" \
		PEJIR_SMS_SEEN="$WORK/seen" \
		PEJIR_SMS_BADGE="$WORK/badge" \
			sh "$SIGNAL" sms >/dev/null 2>&1

		unread="$(sed -n 's/^unread=//p' "$WORK/badge" | head -1)"
		[ "$unread" = "3" ] && ok "без метки просмотра непрочитанных: 3" ||
			fail "без метки просмотра непрочитанных неверно: ${unread:-нет}"
	else
		fail "файл состояния не создан"
	fi
fi

# --- 5) helper и страница ---------------------------------------------------
if grep -q "cmd_seen" "$SMSCTL"; then
	ok "helper умеет ставить метку просмотра"
else
	fail "helper не умеет ставить метку просмотра"
fi

if grep -q "markSeen" "$SMS_PAGE" && grep -q "'seen'" "$SMS_PAGE"; then
	ok "страница SMS отмечает просмотр переписки"
else
	fail "страница SMS не отмечает просмотр переписки"
fi

# --- 6) поведение значка на макете DOM --------------------------------------
if command -v node >/dev/null 2>&1; then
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

let badge = 'unread=2\ntotal=5\n';
global.fs = {
	read: function() { return Promise.resolve(badge); },
	exec: function() { return Promise.resolve({ code: 0, stdout: '', stderr: '' }); }
};

const polls = [];
global.poll = { add: function(fn, iv) { polls.push({ fn: fn, iv: iv }); } };
global._ = function(s) { return s; };
global.L = { url: function(x) { return x; } };
global.baseclass = { extend: function(o) { global.__m = o; return o; } };

let src = fs.readFileSync(mod, 'utf-8').replace(/^'require .*$/gm, '');
new Function(src)();

function el() { return indicators.querySelector('span[data-indicator="sms-status"]'); }

function textOf(node) {
	if (!node)
		return '';
	let s = node.textContent || '';
	node.children.forEach(c => { s += textOf(c); });
	return s;
}

setImmediate(function() {
	const e1 = el();
	console.log('badge_visible=' + (e1 && e1.style.display !== 'none' ? 'да' : 'нет'));
	console.log('badge_text=' + textOf(e1).trim());

	/* Непрочитанных больше нет - значок должен скрыться. */
	badge = 'unread=0\ntotal=5\n';

	if (polls.length)
		polls[0].fn();

	setImmediate(function() {
		const e2 = el();
		console.log('after_visible=' + (e2 && e2.style.display !== 'none' ? 'да' : 'нет'));
		process.exit(0);
	});
});
JS

	out="$(node "$WORK/sim.js" "$RES/sms-indicator.js" 2>&1)"

	vis="$(printf '%s\n' "$out" | sed -n 's/^badge_visible=//p')"
	txt="$(printf '%s\n' "$out" | sed -n 's/^badge_text=//p')"
	after="$(printf '%s\n' "$out" | sed -n 's/^after_visible=//p')"

	if [ "$vis" = "да" ]; then
		ok "значок показан, когда есть непрочитанные"
	else
		fail "значок не показан при непрочитанных: $out"
	fi

	case "$txt" in
	*2*) ok "показано число непрочитанных ($txt)" ;;
	*)    fail "число непрочитанных не показано: '$txt'" ;;
	esac

	if [ "$after" = "нет" ]; then
		ok "значок скрыт, когда непрочитанных нет"
	else
		fail "значок не скрыт без непрочитанных: $out"
	fi

	if node --check "$RES/sms-indicator.js" >/dev/null 2>&1; then
		ok "синтаксис OK: sms-indicator.js"
	else
		fail "синтаксис сломан: sms-indicator.js"
	fi
else
	echo "ПРОПУСК: нет node - поведение значка не проверено"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты значка SMS пройдены"
