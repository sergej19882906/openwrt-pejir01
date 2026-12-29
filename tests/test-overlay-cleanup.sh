#!/bin/sh
# Проверка скрипта вычистки остатков удалённых пакетов.
#
# ЧТО ПРОВЕРЯЕМ:
#   1. Скрипт есть в дереве, исполняемый и синтаксически корректный.
#   2. В нём перечислены остатки collectd, rrdtool, nlbwmon, banip и
#      gawk: меню LuCI (luci-app-statistics/nlbwmon/banip.json), страницы
#      графиков и счётчика соединений, конфиги, ACL, бинарники.
#   3. Удаление идёт через объединённый корень (/), а не через
#      /overlay/upper: только так overlayfs создаёт whiteout и файл из
#      нижнего слоя тоже исчезает.
#   4. Скрипт заканчивается exit 0, иначе uci-defaults будет запускать
#      его при каждой загрузке.
#
# На старом дереве тест падает: скрипта там нет.

set -u

OW_TEST="${OW_TEST:-}"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

S="$OW_TEST/package/luci-app-perenio/root/etc/uci-defaults/99-pejir-cleanup-removed"

if [ ! -f "$S" ]; then
	fail "нет скрипта вычистки $S"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi
ok "скрипт вычистки есть в дереве"

if [ -x "$S" ]; then
	ok "скрипт исполняемый"
else
	fail "скрипт не исполняемый"
fi

if dash -n "$S" 2>/dev/null; then
	ok "синтаксис скрипта корректен (dash -n)"
else
	fail "синтаксис скрипта сломан"
fi

# Что именно вычищается
for f in \
	/usr/share/luci/menu.d/luci-app-statistics.json \
	/usr/share/luci/menu.d/luci-app-nlbwmon.json \
	/usr/share/luci/menu.d/luci-app-banip.json \
	/usr/sbin/collectd /usr/sbin/nlbwmon /usr/bin/rrdtool /usr/bin/gawk \
	/etc/config/collectd /etc/config/nlbwmon /etc/config/banip \
	/etc/init.d/collectd /etc/init.d/nlbwmon /etc/init.d/banip \
	/www/luci-static/resources/view/statistics \
	/www/luci-static/resources/view/nlbw; do
	if grep -qF "$f" "$S"; then
		ok "в скрипте есть $f"
	else
		fail "в скрипте нет $f"
	fi
done

# Удаление через объединённый корень, а не через /overlay/upper
if grep -E 'rm [^|]*/overlay/upper' "$S" | grep -q .; then
	fail "скрипт удаляет через /overlay/upper - whiteout не создастся"
else
	ok "удаление идёт через объединённый корень (whiteout создастся)"
fi

if grep -q '^exit 0' "$S"; then
	ok "скрипт завершается exit 0 (uci-defaults не будет повторяться)"
else
	fail "скрипт не завершается exit 0 - uci-defaults будет повторяться"
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1