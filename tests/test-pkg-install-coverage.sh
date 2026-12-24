#!/bin/sh
# Тест: каждый файл, который мы кладём в пакет, должен попасть в образ.
#
# Если у пакета свой блок install (Package/<имя>/install), то OpenWrt НЕ
# копирует каталог root/ автоматически: файлы перечисляются поимённо либо
# копируются шаблоном (./root/каталог/*). Забытая строка install означает,
# что файл молча пропадает из образа - страница LuCI есть, а helper/init/
# uci-defaults нет (так потерялись файлы веб-терминала в .104).
#
# Проверяем все наши пакеты в дереве OpenWrt (в CI - собранное дерево,
# локально - заданное OW_TEST).

set -u

TREE="${OW_TEST:-/workspace/ow-test}"
[ -d "$TREE/package" ] || { echo "FAIL: нет дерева $TREE"; exit 1; }

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

missing=$(python3 - "$TREE" <<'PY'
import fnmatch, os, re, sys

tree = sys.argv[1]
pkgroot = os.path.join(tree, 'package')
missing = []
checked = 0

# Шаблон копирования: ./root/путь/шаблон
pat_re = re.compile(r'\./root/([^\s\\]*\*[^\s\\]*)')

for name in sorted(os.listdir(pkgroot)):
    pkg = os.path.join(pkgroot, name)
    mk_path = os.path.join(pkg, 'Makefile')
    root_dir = os.path.join(pkg, 'root')
    if not (os.path.isfile(mk_path) and os.path.isdir(root_dir)):
        continue
    mk = open(mk_path, encoding='utf-8').read()
    # Пакет со своим блоком install: root/ копируется поимённо.
    if not re.search(r'Package/[^\n]*/install', mk):
        continue
    # Пакет копирует весь root/ целиком - проверять нечего.
    if './root/*' in mk:
        continue
    # Установка через макрос с параметрами (например modeminfo:
    # $(CP) ./root/usr/share/$(PKG_NAME)/scripts/$(4)*) - статически
    # проверить нельзя, доверяем макросу.
    if re.search(r'\$\([2-9]\)', mk):
        continue
    patterns = pat_re.findall(mk)
    for dirpath, dirnames, filenames in os.walk(root_dir):
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, root_dir)
            checked += 1
            if rel in mk:
                continue
            if any(fnmatch.fnmatch(rel, pat) for pat in patterns):
                continue
            missing.append('%s: root/%s' % (name, rel))

for m in missing:
    print(m)
print('ВСЕГО_ПРОПУЩЕНО=%d' % len(missing))
print('ВСЕГО_ПРОВЕРЕНО=%d' % checked)
PY
)

cnt=$(printf '%s\n' "$missing" | sed -n 's/^ВСЕГО_ПРОПУЩЕНО=//p')
checked=$(printf '%s\n' "$missing" | sed -n 's/^ВСЕГО_ПРОВЕРЕНО=//p')

if [ "${cnt:-1}" = "0" ]; then
	ok "все файлы пакетов перечислены в install ($checked файлов)"
else
	fail "файлы пакетов не попадают в образ: $cnt"
	printf '%s\n' "$missing" | grep -v '^ВСЕГО_'
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты покрытия install пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
