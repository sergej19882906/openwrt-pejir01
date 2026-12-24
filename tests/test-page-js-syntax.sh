#!/bin/sh
# Тест: все страницы LuCI, которые мы везём, должны быть валидным JS.
#
# Дефект, который закрывает тест: в патче 0235 потерялась кавычка
# ("id': 'term-link'" вместо "'id': 'term-link'"), и страница терминала
# перестала парситься: LuCI показывал SyntaxError, страница не
# открывалась вообще. Синтаксис страниц в тестах не проверялся.
#
# Проверяем node --check по всем нашим .js (страницы LuCI и скрипты).
# Если node в среде нет - ПРОПУСК (в CI node есть).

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
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

NODE="$(command -v node 2>/dev/null || true)"
if [ -z "$NODE" ]; then
	echo "ПРОПУСК: нет node - синтаксис JS не проверяем"
	exit 0
fi

DIRS="
$DEFAULT_TREE/package/luci-app-perenio/htdocs
$DEFAULT_TREE/package/pejir-ota/htdocs
"

checked=0
bad=0
for d in $DIRS; do
	[ -d "$d" ] || continue
	for f in $(find "$d" -name '*.js' | sort); do
		checked=$((checked + 1))
		if "$NODE" --check "$f" >/dev/null 2>&1; then
			:
		else
			fail "синтаксис невалиден: ${f#$DEFAULT_TREE/}"
			"$NODE" --check "$f" 2>&1 | sed -n '2,4p' | sed 's/^/  /'
			bad=$((bad + 1))
		fi
	done
done

if [ "$bad" -eq 0 ]; then
	ok "синтаксис всех страниц в порядке ($checked файлов)"
else
	echo "Файлов с ошибкой: $bad"
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты синтаксиса страниц пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
