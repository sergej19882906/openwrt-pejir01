#!/bin/sh
# Проверка: в наших страницах LuCI нет затенения имён.
#
# ЧТО ЛОВИТ:
#   Локальная переменная, названная так же, как функция того же файла,
#   ЗАТЕНЯЕТ функцию: var поднимается до вершины функции, и вызов
#   tabs() уходит в переменную. В .110 так было в modem.js:
#       var tabs = E('div', { 'class': 'pm-tabs' });
#       tabs().forEach(...)
#   Страница падала с "TypeError: tabs is not a function" - то есть
#   не открывалась вообще.
#
#   node --check такой ошибки не ловит (синтаксис корректный), поэтому
#   проверяем явно: пересечение имён функций и var-переменных.
#
# На старом дереве тест падает: в modem.js есть var tabs.

set -u

OW_TEST="${OW_TEST:-}"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

OUT="$(python3 - "$OW_TEST" <<'PY'
import os, re, sys

ow = sys.argv[1]
js = []
for pkg in os.listdir(os.path.join(ow, 'package')):
    htdocs = os.path.join(ow, 'package', pkg, 'htdocs')
    if not os.path.isdir(htdocs):
        continue
    for root, dirs, files in os.walk(htdocs):
        dirs[:] = [d for d in dirs if d != '.git']
        for f in files:
            if f.endswith('.js'):
                js.append(os.path.join(root, f))

bad = 0
for path in sorted(js):
    try:
        src = open(path, encoding='utf-8', errors='replace').read()
    except OSError:
        continue
    funcs = set(re.findall(r'function\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(', src))
    vars_ = set(re.findall(r'\bvar\s+([A-Za-z_][A-Za-z0-9_]*)\s*=', src))
    for name in sorted(funcs & vars_):
        print('%s: переменная %s затеняет функцию %s' % (path, name, name))
        bad += 1
print('ЗАТЕНЕНИЙ=%d' % bad)
PY
)"

echo "$OUT" | sed 's/^/       /'

cnt="$(printf '%s\n' "$OUT" | sed -n 's/^ЗАТЕНЕНИЙ=//p')"
if [ "${cnt:-1}" = "0" ]; then
	ok "затенений имён нет"
else
	fail "найдено затенений: $cnt"
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1