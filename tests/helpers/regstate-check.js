// Проверка функции regState() страницы «Модем» без браузера.
//
// Зачем: функция решает, показывать чип «В сети» или «Не зарегистрирован»,
// и по ошибке в регулярном выражении модем в сети помечался как
// незарегистрированный (и наоборот).
//
// Функции достаются из исходника страницы по скобкам и выполняются
// в node с заглушкой перевода _('строка') -> строка.

const fs = require('fs');

const page = process.argv[2];

if (!page) {
	console.error('нужно указать modem.js');
	process.exit(2);
}

const src = fs.readFileSync(page, 'utf8');

function extract(name) {
	const start = src.indexOf('function ' + name + '(');

	if (start < 0)
		return null;

	const open = src.indexOf('{', start);
	let depth = 0, i = open;

	for (; i < src.length; i++) {
		if (src[i] === '{')
			depth++;
		else if (src[i] === '}') {
			depth--;

			if (depth === 0)
				break;
		}
	}

	return src.slice(start, i + 1);
}

const dashSrc = extract('dash');
const regSrc = extract('regState');

if (!dashSrc || !regSrc) {
	console.error('в странице нет функций dash() или regState()');
	process.exit(2);
}

const factory = new Function('_', dashSrc + '\n' + regSrc + '\nreturn regState;');
const regState = factory(function(s) { return s; });

/* [значение reg, ожидается "в сети", ожидается текст] */
const cases = [
	[ '1', true,  'Registered (home)' ],
	[ '5', true,  'Registered (roaming)' ],
	[ '0', false, 'Not registered' ],
	[ '2', false, 'Searching' ],
	[ '3', false, 'Registration denied' ],
	[ '4', false, 'Unknown' ],
	[ 'Not registered', false, 'Not registered' ],
	[ 'Registered', true, 'Registered' ],
	[ 'Home', true, 'Home' ],
	[ 'not registered', false, 'not registered' ],
	[ '-', false, '-' ],
	[ '', false, '-' ],
	[ undefined, false, '-' ]
];

let bad = 0;

cases.forEach(function(c) {
	let r;

	try {
		r = regState(c[0]);
	}
	catch (e) {
		bad++;
		console.error('ИСКЛЮЧЕНИЕ на reg=' + JSON.stringify(c[0]) + ': ' + (e && e.message));

		return;
	}

	if (r.online !== c[1] || r.text !== c[2]) {
		bad++;
		console.error('НЕВЕРНО reg=' + JSON.stringify(c[0]) +
			' -> online=' + r.online + ' text=' + JSON.stringify(r.text) +
			' (ожидалось online=' + c[1] + ' text=' + JSON.stringify(c[2]) + ')');
	}
});

if (bad) {
	console.error('провалено случаев: ' + bad);
	process.exit(1);
}

console.log('REGSTATE_OK');
