// Harness: запускает render() страницы в node с заглушками LuCI.
//
// ЧТО ПРОВЕРЯЕМ:
//   1) синтаксис (node --check) - это делает сам тест;
//   2) ошибки времени выполнения при отрисовке.
//
// ВАЖНО, как здесь устроен DOM:
//   В LuCI 25.12 render() только возвращает дерево, а вставляет его в
//   документ LuCI ПОСЛЕ вызова (View.__init -> DOM.content(vp, nodes)).
//   Значит внутри render() элементов в документе ещё нет, и
//   document.getElementById() обязан возвращать null.
//
//   Раньше заглушка всегда возвращала фиктивный узел, и страница «Модем»
//   падала в браузере с "TypeError: Cannot read properties of null
//   (reading 'addEventListener')", а тест проходил. Теперь getElementById
//   ищет только по ВСТАВЛЕННОМУ дереву, поэтому такой баг ловится.
//
//   После render() харнесс вставляет дерево в body - дальше
//   getElementById() находит элементы, как в настоящем браузере.

const fs = require('fs');

// Заглушки fs/uci возвращают отклонённые промисы - их никто не ждёт,
// и node падал бы с unhandledRejection. Молча глушим.
process.on('unhandledRejection', function() {});

const page = process.argv[2];
const src = fs.readFileSync(page, 'utf8');

/* Все созданные узлы - чтобы посчитать слушатели и показать, какие
 * элементы получили обработчики. */
var ALL = [];

function classListOf(node) {
	return {
		add: function() {},
		remove: function() {},
		contains: function(c) { return hasClass(node, c); },
		toggle: function() {}
	};
}

function hasClass(node, c) {
	var v = node.attrs['class'];

	if (!v)
		return false;

	return String(v).split(/\s+/).indexOf(c) >= 0;
}

function makeNode(tag, attrs, children) {
	var node = {
		tag: tag,
		attrs: attrs || {},
		children: [],
		parentNode: null,
		style: {},
		dataset: {},
		listeners: {},
		classList: null,
		appendChild: function(c) {
			node.children.push(c);

			if (c && typeof c === 'object')
				c.parentNode = node;

			return c;
		},
		removeChild: function(c) {
			var i = node.children.indexOf(c);

			if (i >= 0)
				node.children.splice(i, 1);

			return c;
		},
		addEventListener: function(type, fn) {
			node.listeners[type] = (node.listeners[type] || 0) + 1;
		},
		removeEventListener: function() {},
		setAttribute: function(k, v) {
			node.attrs[k] = v;

			if (k === 'id')
				node.id = v;
		},
		getAttribute: function(k) {
			return (node.attrs[k] === undefined) ? null : node.attrs[k];
		},
		textContent: '',
		innerHTML: '',
		remove: function() {
			if (node.parentNode)
				node.parentNode.removeChild(node);
		},
		querySelector: function(sel) {
			var list = queryAll(node, sel);

			return list.length ? list[0] : null;
		},
		querySelectorAll: function(sel) {
			return queryAll(node, sel);
		}
	};

	node.classList = classListOf(node);

	if (node.attrs.id !== undefined)
		node.id = node.attrs.id;

	if (children) {
		[].concat(children).forEach(function(c) {
			if (c && typeof c === 'object')
				node.appendChild(c);
			else
				node.children.push(String(c));
		});
	}

	ALL.push(node);

	return node;
}

/* Поиск по дереву. Поддерживаются селекторы, которые используют
 * страницы порта: "#id" и ".pm-tab[data-tab=значение]". */
function queryAll(root, sel) {
	var out = [];

	sel = String(sel).trim();

	if (sel.charAt(0) === '#') {
		var id = sel.slice(1);

		walk(root, function(n) {
			if (n.id === id)
				out.push(n);
		});

		return out;
	}

	var m = sel.match(/^\.([a-z0-9_-]+)\[data-tab=([^\]]+)\]$/i);

	if (m) {
		var cls = m[1];
		var tab = m[2].replace(/^['"]|['"]$/g, '');

		walk(root, function(n) {
			if (hasClass(n, cls) && n.attrs['data-tab'] === tab)
				out.push(n);
		});

		return out;
	}

	walk(root, function(n) {
		if (hasClass(n, sel.replace(/^\./, '')))
			out.push(n);
	});

	return out;
}

function walk(node, fn) {
	if (!node || typeof node !== 'object')
		return;

	(node.children || []).forEach(function(c) {
		if (c && typeof c === 'object') {
			fn(c);
			walk(c, fn);
		}
	});
}

var BODY = makeNode('body');
var HEAD = makeNode('head');

function insertedIds() {
	var out = [];

	walk(BODY, function(n) {
		if (n.id)
			out.push(n.id);
	});

	return out;
}

function findInserted(id) {
	var found = null;

	walk(BODY, function(n) {
		if (!found && n.id === id)
			found = n;
	});

	return found;
}

const noop = function() { return Promise.reject(new Error('нет данных')); };

const ctx = {
	view: { extend: function(obj) { return obj; } },
	/* baseclass - обычный класс LuCI (не view). */
	baseclass: { extend: function(obj) { return obj; } },
	/* Модуль страницы SMS: LuCI 25.12 отдаёт готовый экземпляр. */
	SmsView: {
		render: function() { return makeNode('div', { 'class': 'pejir-sms' }); }
	},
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
	// В LuCI 25.12 у poll есть add/remove/start/stop: страница «Модем»
	// добавляет функцию опроса (poll.add) и запускает таймер (poll.start).
	// Без start() в харнессе страница падала бы с "poll.start is not a
	// function" - и тесты проверки страницы были бы красными.
	poll: { add: function() {}, remove: function() {},
		start: function() {}, stop: function() {} },
	dom: { content: function() {} },
	/* Глобальной require() в LuCI 25.12 нет - если страница её зовёт,
	 * ошибка ReferenceError и есть тот самый баг с вкладкой «Переписка». */
	_: function(s) { return s; },
	document: {
		/* Ключевое отличие от прежней заглушки: элемент находится только
		 * если он уже вставлен в документ. */
		getElementById: function(id) { return findInserted(id); },
		querySelector: function(sel) {
			var list = queryAll(BODY, sel);

			return list.length ? list[0] : null;
		},
		querySelectorAll: function(sel) { return queryAll(BODY, sel); },
		createElement: function(tag) { return makeNode(tag); },
		body: BODY,
		head: HEAD,
		getElementsByTagName: function() { return [ HEAD ]; }
	},
	/* Адресная строка: страница читает якорь (#pm-sms) и параметр
	 * ?tab=, чтобы открыться на нужной вкладке. */
	location: { hash: '', search: '' },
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

let root;
try {
	root = view.render.call(view);
} catch (e) {
	console.error('ОШИБКА ПРИ РИСОВАНИИ СТРАНИЦА: ' + (e && e.message));
	process.exit(4);
}

/* LuCI вставляет дерево в документ после render() - делаем то же. */
if (root && typeof root === 'object')
	BODY.appendChild(root);

/* Отчёт: какие элементы получили обработчики. */
var listened = [];

ALL.forEach(function(n) {
	var count = 0;

	Object.keys(n.listeners || {}).forEach(function(t) { count += n.listeners[t]; });

	if (count && n.id)
		listened.push(n.id);
});

console.log('RENDER_OK');
console.log('LISTENED ' + listened.join(','));
console.log('IDS ' + insertedIds().join(','));
