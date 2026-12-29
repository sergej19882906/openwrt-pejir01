#!/bin/sh
# Проверка: наши переводы не противоречат базовому каталогу LuCI.
#
# ЧТО ПРОВЕРЯЕМ:
#   msgid, которые есть и в нашем каталоге, и в базовом каталоге LuCI
#   (modules/luci-base/po/ru/base.po), должны переводиться ОДИНАКОВО.
#   Иначе одно и то же английское слово на разных страницах LuCI
#   переводится по-разному (у нас было «Состояние» против «Статус»
#   у LuCI, «Отключён» против «Отключено»).
#
#   Если базового каталога нет (фид luci не скачан), проверяемся на
#   ожидаемые значения - тест всё равно падает на старом дереве.
#
# На старом дереве тест падает: переводы «Состояние» и «Отключён»
# расходятся с базовым каталогом LuCI.

set -u

OW_TEST="${OW_TEST:-}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

PO="$OW_TEST/package/luci-app-perenio/po/ru/luci-app-perenio.po"
if [ ! -f "$PO" ]; then
	fail "нет нашего каталога $PO"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

# Базовый каталог LuCI: в CI он лежит в дереве сборки (фид luci).
BASE=""
for c in "$OW_TEST/feeds/luci/modules/luci-base/po/ru/base.po" \
	      "$OW_TEST/../luci/modules/luci-base/po/ru/base.po" \
	      /tmp/lucib/modules/luci-base/po/ru/base.po; do
	if [ -f "$c" ]; then BASE="$c"; break; fi
done

# msgid -> ожидаемый перевод (как в базовом каталоге LuCI).
for m in "Status|Статус" "Disabled|Отключено"; do
	key="${m%%|*}"
	want="${m##*|}"
	got="$(sed -n "/^msgid \"$key\"$/,/^$/p" "$PO" | sed -n 's/^msgstr "\(.*\)"$/\1/p' | head -1)"
	if [ -n "$BASE" ]; then
		base="$(sed -n "/^msgid \"$key\"$/,/^$/p" "$BASE" | sed -n 's/^msgstr "\(.*\)"$/\1/p' | head -1)"
		if [ -z "$base" ]; then
			ok "в базовом каталоге нет перевода для $key"
		elif [ "$got" = "$base" ]; then
			ok "$key переводится так же, как в LuCI ($base)"
		else
			fail "$key: у нас «$got», у LuCI «$base» - одно слово переводится по-разному"
		fi
	else
		if [ "$got" = "$want" ]; then
			ok "$key переводится как в LuCI ($want)"
		else
			fail "$key: перевод «$got», ожидался «$want» (как в базовом каталоге LuCI)"
		fi
	fi
done

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1