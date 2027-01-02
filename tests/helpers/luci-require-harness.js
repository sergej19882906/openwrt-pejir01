// Харнесс: моделирует штатный механизм подключения модулей LuCI 25.12.
//
// ЧТО ПРОВЕРЯЕМ:
//   1) страница «Модем» подключает страницу SMS через заголовок
//      'require view.perenio.sms as SmsView' - а не через глобальную
//      функцию require(), которой в LuCI 25.12 нет;
//   2) модуль SMS - обычный класс: его экземпляр НЕ подменяет
//      содержимое контейнера #view (иначе страница модема исчезла бы);
//   3) при открытии вкладки «Переписка» в панель попадает содержимое
//      SMS, а не текст "Failed to load the messages page: ...".
//
// КАК УСТРОЕН ЗАГЛУШИ:
//   Механизм LuCI 25.12 (luci.js, LuCI.prototype.require) читает из
//   файла строки вида 'require X' / 'require X as Y', грузит модуль X и
//   передаёт ЕГО ЭКЗЕМПЛЯР в фабрику страницы под именем Y. Стратеги
//   'require X as Y' в LuCI 25.12 нет - есть только require() у
//   LuCI.prototype, поэтому вызов require() из кода страницы падает с
//   "require is not defined".
//
// Использование:
//   node luci-require-harness.js <modem.js> <sms.js>

const fs = require('fs');

/* Отклонённые промисы (fs.exec и т.п.) никто не ждёт - node ругался бы
 * на unhandledRejection. Молча глушим. */
process.on('unhandledRejection', function() {});

const modemPath = process.argv[2];
const smsPath = process.argv[3];

if (!modemPath || !smsPath) {
	console.error('нужно указать modem.js и sms.js');
	process.exit(2);
}

/* --- разбор заголовков require (как в LuCI 25.12) ------------------------ */

/* Возвращает список зависимостей в порядке появления.
 * Строки читаются только до первой строки, которая не является
 * 'require ...' или 'use strict' - ровно как в LuCI. */
function parseRequires(src) {
	var deps = [];
	var re = /^require[ \t]+(\S+)(?:[ \t]+as[ \t]+([a-zA-Z_]\S*))?$/;
	var strict = /^use[ \t]+strict$/;

	var off = -1, quote = -1, comment = -1, esc = false, prev = -1;

	for (var i = 0; i < src.length; i++) {
		var chr = src.charCodeAt(i);

		if (esc) {
			esc = false;
		}
		else if (comment != -1) {
			if ((comment == 47 && chr == 10) || (comment == 42 && prev == 42 && chr == 47))
				comment = -1;
		}
		else if ((chr == 42 || chr == 47) && prev == 47) {
			comment = chr;
		}
		else if (chr == 92) {
			esc = true;
		}
		else if (chr == quote) {
			var s = src.substring(off, i);
			var m = re.exec(s);

			if (m)
				deps.push({ 'name': m[1], 'as': m[2] || m[1].replace(/[^a-zA-Z0-9_]/g, '_') });
			else if (!strict.exec(s))
				break;

			off = -1;
			quote = -1;
		}
		else if (quote == -1 && (chr == 34 || chr == 39)) {
			off = i + 1;
			quote = chr;
		}

		prev = chr;
	}

	return deps;
}

/* --- простой DOM ------------------------------------------------------- */

var ALL = [];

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
		textContent: '',
		innerHTML: '',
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
			(node.listeners[type] = node.listeners[type] || []).push(fn);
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

	node.classList = {
		add: function(c) {
			var v = node.attrs['class'];

			node.attrs['class'] = v ? (v + ' ' + c) : c;
		},
		remove: function(c) {
			var v = node.attrs['class'];

			if (!v)
				return;

			node.attrs['class'] = String(v).split(/\s+/).filter(function(x) {
				return x && x != c;
			}).join(' ');
		},
		contains: function(c) { return hasClass(node, c); },
		toggle: function(c, on) {
			if (on)
				node.classList.add(c);
			else
				node.classList.remove(c);
		}
	};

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

/* Контейнер LuCI: если модуль - view, его конструктор подменяет
 * содержимое этого узла. */
var VIEWBOX = makeNode('div', { 'id': 'view' });

BODY.appendChild(VIEWBOX);

function findInserted(id) {
	var found = null;

	walk(BODY, function(n) {
		if (!found && n.id === id)
			found = n;
	});

	return found;
}

/* --- классы LuCI ------------------------------------------------------- */

/* Минимальный аналог LuCI.baseclass: extend() возвращает подкласс. */
function Class() {}

Class.extend = function(props) {
	var C = function() {
		if (this.__init__)
			this.__init__.apply(this, arguments);
	};

	C.prototype = Object.create(this.prototype);
	Object.assign(C.prototype, props);
	Object.assign(C, this);

	return C;
};

/* Признак: экземпляр view подменяет контейнер LuCI. */
var VIEW_TOUCHED = false;

var ViewClass = Class.extend({
	__init__: function() {
		VIEW_TOUCHED = true;
		VIEWBOX.children = [];
	}
});

var domStub = {
	append: function(node, children) {
		[].concat(children).forEach(function(c) {
			node.appendChild(c);
		});

		return node;
	},
	attr: function(k, v) {},
	content: function(node, children) {
		if (!node)
			return null;

		node.children = [];

		[].concat(children).forEach(function(c) {
			if (c && typeof c === 'object')
				node.appendChild(c);
			else
				node.children.push(String(c));
		});

		return node;
	}
};

var noop = function() { return Promise.reject(new Error('нет данных')); };

var fsStub = { 'readfile': noop, 'exec': noop, 'list': noop, 'stat': noop, 'read': noop };
var uciStub = { 'load': noop, 'set': noop, 'get': noop, 'unset': noop, 'commit': noop };
var uiStub = {
	'showModal': function() {},
	'addNotification': function() {},
	'addNotificationOverlay': function() {},
	'createHandlerFn': function(ctx, fn) {
		return fn;
	}
};
// В LuCI 25.12 у poll есть add/remove/start/stop: страница «Модем»
// добавляет функцию опроса (poll.add) и запускает таймер (poll.start).
var pollStub = { 'add': function() {}, 'remove': function() {},
	'start': function() {}, 'stop': function() {} };

var L = {
	'bind': function(fn, self) {
		var args = Array.prototype.slice.call(arguments, 2);

		return function() { return fn.apply(self, args.concat(Array.prototype.slice.call(arguments))); };
	},
	'env': { 'locale': 'ru' },
	'resource': function(p) { return p; },
	'location': { 'pathname': '/admin/modem' },
	'url': function(p) { return '/cgi-bin/luci/' + p; },
	'class': function() { return function() {}; }
};

var doc = {
	'getElementById': function(id) { return findInserted(id); },
	'querySelector': function(sel) {
		var list = queryAll(BODY, sel);

		return list.length ? list[0] : null;
	},
	'querySelectorAll': function(sel) { return queryAll(BODY, sel); },
	'createElement': function(tag) { return makeNode(tag); },
	'body': BODY,
	'head': HEAD,
	'getElementsByTagName': function() { return [ HEAD ]; }
};

var win = {
	'setTimeout': setTimeout,
	'clearTimeout': clearTimeout,
	'setInterval': setInterval,
	'clearInterval': clearInterval,
	'document': doc
};

/* E и _ в LuCI - глобальные объекты. */
global.E = makeNode;
global._ = function(s) { return s; };
global.window = win;
global.document = doc;

/* --- загрузка модулей -------------------------------------------------- */

function depValue(name) {
	switch (name) {
		case 'baseclass': return Class;
		case 'view': return ViewClass;
		case 'dom': return domStub;
		case 'fs': return fsStub;
		case 'uci': return uciStub;
		case 'ui': return uiStub;
		case 'poll': return pollStub;
		default: return undefined;
	}
}

/* Загружает файл-модуль так, как это делает LuCI 25.12: читает
 * заголовки require, подставляет зависимости и возвращает ЭКЗЕМПЛЯР
 * класса, который вернул файл. */
function loadModule(path, extra) {
	var src = fs.readFileSync(path, 'utf8');
	var deps = parseRequires(src);
	var names = [], values = [];

	deps.forEach(function(d) {
		var v = (extra && extra[d.name] !== undefined) ? extra[d.name] : depValue(d.name);

		if (v === undefined)
			throw new Error('модуль не найден: ' + d.name);

		names.push(d.as);
		values.push(v);
	});

	var fn = new Function([ 'window', 'document', 'L' ].concat(names).join(','), src);

	return fn.apply(null, [ win, doc, L ].concat(values));
}

var fail = function(msg) {
	console.error('ПРОВАЛ: ' + msg);
	process.exit(1);
};

/* --- 1) модуль SMS ----------------------------------------------------- */

var smsCls, smsInst;

try {
	smsCls = loadModule(smsPath);
	smsInst = new smsCls();
}
catch (e) {
	fail('модуль SMS не загрузился: ' + (e && e.message ? e.message : String(e)));
}

if (typeof smsInst.render !== 'function')
	fail('у модуля SMS нет метода render()');

if (VIEW_TOUCHED)
	fail('экземпляр модуля SMS подменил контейнер LuCI - это view, а не модуль');

/* --- 2) страница модема ------------------------------------------------ */

var modemCls, modemInst;

try {
	modemCls = loadModule(modemPath, { 'view.perenio.sms': smsInst });
	modemInst = new modemCls();
}
catch (e) {
	fail('страница модема не загрузилась: ' + (e && e.message ? e.message : String(e)));
}

if (typeof modemInst.render !== 'function')
	fail('у страницы модема нет метода render()');

var root;

try {
	root = modemInst.render.call(modemInst);
}
catch (e) {
	fail('страница модема упала при отрисовке: ' + (e && e.message ? e.message : String(e)));
}

if (root && typeof root === 'object')
	BODY.appendChild(root);

/* --- 3) открываем вкладку «Переписка» --------------------------------- */

var tab = null;

walk(BODY, function(n) {
	if (!tab && n.attrs['data-tab'] === 'pm-sms')
		tab = n;
});

if (!tab)
	fail('на странице нет вкладки pm-sms');

var handlers = tab.listeners['click'] || [];

if (!handlers.length)
	fail('у вкладки pm-sms нет обработчика');

handlers.forEach(function(fn) {
	try {
		fn({});
	}
	catch (e) {
		fail('вкладка pm-sms упала: ' + (e && e.message ? e.message : String(e)));
	}
});

var box = findInserted('pm-sms-body');

if (!box)
	fail('нет контейнера pm-sms-body');

if (String(box.textContent || '').indexOf('Failed to load') >= 0)
	fail('вкладка «Переписка» не загрузилась: ' + String(box.textContent));

if (!box.children.length)
	fail('в панель переписки ничего не вставили');

var smsMark = null;

walk(box, function(n) {
	if (!smsMark && n.attrs['class'] && String(n.attrs['class']).indexOf('pejir-sms') >= 0)
		smsMark = n;
});

if (!smsMark)
	fail('в панель переписки не вставилось содержимое страницы SMS');

console.log('SMS_OK');
process.exit(0);
