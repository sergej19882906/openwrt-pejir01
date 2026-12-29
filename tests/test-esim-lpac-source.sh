#!/bin/sh
# Проверка загрузки исходников пакета pejir-lpac (сборка в CI).
#
# ЧТО ПРОВЕРЯЕМ:
#   1. URL исходников заканчивается знаком "?". OpenWrt склеивает адрес как
#      "PKG_SOURCE_URL + / + PKG_SOURCE", поэтому без "?" получается 404:
#      codeload отдаёт архив только по имени файла, переданному в URL
#      (так же сделано в utils/lpac в openwrt/packages).
#   2. PKG_BUILD_DIR указывает на каталог lpac-<commit> - именно такой
#      корень внутри архива. Без этого распаковка уезжает в
#      build_dir/lpac-<commit>/, а cmake ищет CMakeLists.txt в пустом
#      каталоге pejir-lpac-2.3.0/ и роняет сборку.
#   3. Нет зависимостей на несуществующие -dev-пакеты: в OpenWrt 25.12
#      заголовки и .pc-файлы лежат внутри самих libqmi, libmbim, libcurl.
#
# На старом дереве тест падает: там URL без "?" и нет PKG_BUILD_DIR.

set -u

OW_TEST="${OW_TEST:-}"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

MK="$OW_TEST/package/pejir-lpac/Makefile"

if [ ! -f "$MK" ]; then
	fail "нет пакета pejir-lpac в дереве: $MK"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi
ok "пакет pejir-lpac есть в дереве"

# --- 1. URL со знаком "?" ---
if grep -q 'PKG_SOURCE_URL:=.*?$' "$MK"; then
	ok "PKG_SOURCE_URL заканчивается знаком ? (codeload отдаёт архив по имени)"
else
	fail "PKG_SOURCE_URL без знака ? - загрузка исходников даст 404"
fi

# --- 2. Каталог сборки ---
if grep -q 'PKG_BUILD_DIR:=$(BUILD_DIR)/lpac-$(PKG_COMMIT)' "$MK"; then
	ok "PKG_BUILD_DIR указывает на lpac-<commit> (корень архива)"
else
	fail "PKG_BUILD_DIR не совпадает с корнем архива lpac-<commit> - cmake не найдёт исходники"
fi

# --- 3. Нет несуществующих -dev-зависимостей ---
for dep in libqmi-dev libmbim-dev libcurl-dev; do
	if grep -q -- "+$dep" "$MK" || grep -q -- ":$dep" "$MK"; then
		fail "объявлена зависимость $dep - в OpenWrt 25.12 такого пакета нет"
	else
		ok "зависимости $dep нет"
	fi
done
for dep in libcurl libqmi libmbim uqmi; do
	if grep -q "+$dep" "$MK"; then
		ok "зависимость +$dep объявлена"
	else
		fail "нет зависимости +$dep"
	fi
done

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1
