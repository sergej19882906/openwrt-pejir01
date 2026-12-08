#!/bin/sh
# Тест: протухшие копии наших файлов в верхнем слое не перекрывают образ
# (релиз .102).
#
# Что проверяем:
#
#  136) чистильщик верхнего слоя умеет находить файлы НАШИХ пакетов,
#       оставшиеся в overlay от прежней прошивки или от ручных правок,
#       и удалять их, если в образе (/rom) лежит другая (свежая) версия;
#  137) файлы, совпадающие с образом, не трогаются;
#  138) чужие файлы (не наши) не трогаются.
#
# Дефект (релиз .101): на устройстве остался старый /usr/libexec/pejir-tunnel
# в верхнем слое - он перекрывал новый helper из образа, и в чат уезжал pid
# вместо порта. Раньше чистильщик знал только про остатки СТОЧНЫХ пакетов.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE"; exit 1; }
else
	TREE="/workspace/ow-test"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

PURGE="$TREE/package/pejir-ota/files/pejir-upgrade-purge"
[ -f "$PURGE" ] || { echo "FAIL: нет чистильщика $PURGE"; exit 1; }

# --- 136) чистильщик умеет сносить протухшие копии -------------------------

if grep -q 'верхний слой: удалена протухшая копия' "$PURGE" 2>/dev/null; then
	ok "чистильщик удаляет протухшие копии наших файлов из верхнего слоя"
else
	fail "чистильщик не умеет сносить протухшие копии наших файлов"
fi

if grep -q 'PEJIR_PURGE_ROM_DIR' "$PURGE" 2>/dev/null; then
	ok "у чистильщика есть путь к образу (ROM_DIR) - его можно задать в тестах"
else
	fail "нет ROM_DIR - чистильщик не сможет сверяться с образом"
fi

# --- 137, 138) функциональная проверка -------------------------------------

WORK="$(mktemp -d 2>/dev/null)"
if [ -z "$WORK" ] || [ ! -d "$WORK" ]; then
	echo "SKIP: не удалось создать временный каталог"
	echo "провалено проверок: $FAILED"
	exit 1
fi

UPPER="$WORK/upper"
ROM="$WORK/rom"
mkdir -p "$UPPER/usr/libexec" "$UPPER/usr/bin" "$UPPER/etc/config" \
	 "$ROM/usr/libexec" "$ROM/usr/bin" "$ROM/etc/config" 2>/dev/null

# Протухшая копия нашего helper'а в верхнем слое (старая версия).
printf 'старый helper\n' > "$UPPER/usr/libexec/pejir-tunnel" 2>/dev/null
# В образе - свежая версия.
printf 'новый helper\n' > "$ROM/usr/libexec/pejir-tunnel" 2>/dev/null
# Файл нашего пакета, совпадающий с образом: трогать его нельзя.
printf 'одинаковый\n' > "$UPPER/usr/bin/pejir-upgrade-purge" 2>/dev/null
printf 'одинаковый\n' > "$ROM/usr/bin/pejir-upgrade-purge" 2>/dev/null
# Чужой файл в верхнем слое: его не трогаем.
printf 'чужое\n' > "$UPPER/etc/config/network" 2>/dev/null
printf 'чужое из образа\n' > "$ROM/etc/config/network" 2>/dev/null

printf '25.12.6-pejir01.102\n' > "$WORK/version" 2>/dev/null

OUT="$(PEJIR_PURGE_VERSION_FILE="$WORK/version" \
	PEJIR_PURGE_MARKER="$WORK/marker" \
	PEJIR_PURGE_UPPER_DIR="$UPPER" \
	PEJIR_PURGE_ROM_DIR="$ROM" \
	PEJIR_PURGE_CMD="/bin/true" \
	PEJIR_ROM_PURGE="$WORK/none" \
	sh "$PURGE" 2>&1)"

if [ ! -e "$UPPER/usr/libexec/pejir-tunnel" ]; then
	ok "протухшая копия helper'а удалена из верхнего слоя (в образе - свежая)"
else
	fail "протухшая копия helper'а осталась в верхнем слое и перекрывает образ"
fi

if [ -e "$UPPER/usr/bin/pejir-upgrade-purge" ]; then
	ok "файл, совпадающий с образом, не тронут"
else
	fail "чистильщик удалил файл, совпадающий с образом"
fi

if [ -e "$UPPER/etc/config/network" ]; then
	ok "чужой файл в верхнем слое не тронут"
else
	fail "чистильщик удалил чужой файл"
fi

case "$OUT" in
*протухшая\ копия*) ok "чистильщик сообщил, что именно удалил" ;;
*) fail "чистильщик не отчитался об удалении" ;;
esac

rm -rf "$WORK" 2>/dev/null

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0