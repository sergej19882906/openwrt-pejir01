// Harness: запускает render() страницы «Модем» в node с заглушками LuCI.
// Ловит ошибки времени выполнения (например "tabs is not a function"),
// которые node --check не видит.
const fs = require('fs');

// Заглушки fs/uci возвращают отклонённые промисы - их никто не ждёт,
// и node падал бы с unhandledRejection. Молча глушим.
process.on('unhandledRejection', function() {});

const page = process.argv[2];
const src = fs.readFileSync(page, 'utf8');

function makeNode(tag, attrs, children) {
	const node = {
		tag: tag,
		attrs: attrs || {},
		children: [],
		style: {},
		dataset: {},
		classList: { add: function() {}, remove: function() {}, contains: function() { return false; } },
		appendChild: function(c) { node.children.push(c); return c; },
		addEventListener: function() {},
		removeEventListener: function() {},
		setAttribute: function() {},
		getAttribute: function() { return null; },
		textContent: '',
		innerHTML: '',
		remove: function() {}
	};
	if (children) {
		[].concat(children).forEach(function(c) {
			if (c && typeof c === 'object') node.children.push(c);
			else node.children.push(String(c));
		});
	}
	return node;
}

const noop = function() { return Promise.reject(new Error('нет данных')); };

const ctx = {
	view: { extend: function(obj) { return obj; } },
	E: makeNode,
	L: {
		bind: function(fn, self) {
			var args = Array.prototype.slice.call(arguments, 2);
			return function() { return fn.apply(self, args.concat(Array.prototype.slice.call(arguments))); };
		},
		env: { locale: 'ru' },
		resource: function(p) { return p; },
		location: { pathname: '/admin/modem' },
		url: function(p) { return '/cgi-bin/luci/' + p; },
		class: function() { return function() {}; }
	},
	fs: { readfile: noop, exec: noop, list: noop, stat: noop, read: noop },
	uci: { load: noop, set: noop, get: noop, unset: noop, commit: noop },
	ui: { showModal: function() {}, addNotification: function() {}, addNotificationOverlay: function() {}, createHandlerFn: function(fn) { return fn; } },
	poll: { add: function() {}, remove: function() {} },
	dom: { content: function() {} },
	require: function(name) {
		if (name === 'view.perenio.sms') {
			function SmsView() {}
			SmsView.prototype.render = function() {};
			return SmsView;
		}
		throw new Error('модуль не найден: ' + name);
	},
	_: function(s) { return s; },
	document: {
		getElementById: function() { return makeNode('div'); },
		querySelector: function() { return makeNode('div'); },
		querySelectorAll: function() { return []; },
		createElement: function(tag) { return makeNode(tag); },
		body: makeNode('body'),
		head: makeNode('head'),
		getElementsByTagName: function() { return [ makeNode('head') ]; }
	},
	console: console,
	Promise: Promise,
	JSON: JSON,
	Math: Math,
	Date: Date,
	setTimeout: setTimeout,
	clearTimeout: clearTimeout,
	setInterval: setInterval,
	clearInterval: clearInterval,
	parseInt: parseInt,
	parseFloat: parseFloat,
	encodeURIComponent: encodeURIComponent,
	decodeURIComponent: decodeURIComponent,
	Object: Object,
	Array: Array,
	String: String,
	Number: Number,
	Error: Error,
	isNaN: isNaN
};
ctx.globalThis = ctx;
ctx.window = ctx;

let view;
try {
	const names = Object.keys(ctx);
	const fn = new Function(names.join(','), src);
	view = fn.apply(null, names.map(function(n) { return ctx[n]; }));
} catch (e) {
	console.error('НЕ СОБРАЛАСЬ СТРАНИЦА: ' + (e && e.message));
	process.exit(2);
}

if (!view || typeof view.render !== 'function') {
	console.error('в странице нет render()');
	process.exit(3);
}

try {
	view.render.call(view);
} catch (e) {
	console.error('ОШИБКА ПРИ РИСОВАНИИ СТРАНИЦЫ: ' + (e && e.message));
	process.exit(4);
}

console.log('RENDER_OK');