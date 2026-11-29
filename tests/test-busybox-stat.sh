#!/bin/sh
# Тест: апплет stat действительно попадает в образ.
#
# Дефект, который закрывает тест. В образе .80 команды stat не было,
# хотя в build.sh стояла строка "CONFIG_BUSYBOX_CONFIG_STAT=y".
#
# Почему так. В OpenWrt опции вида CONFIG_BUSYBOX_CONFIG_* (выбор
# конкретных апплетов) существуют ТОЛЬКО при CONFIG_BUSYBOX_CUSTOM=y
# ("Customize busybox options"). Без этой опции kconfig их отбрасывает,
# и busybox собирается по умолчаниям - а включаются апплеты опциями
# вида BUSYBOX_DEFAULT_*. Итог: строка в build.sh была, а апплета в
# образе не было, и все "stat -c %Y" молча возвращали пустоту (дата
# 01.01.1970 у сообщений SMS).
#
# Проверяется:
#   1) в build.sh включён stat именно через рабочий механизм;
#   2) включён формат "-c" (без него "stat -c %Y" не работает);
#   3) CI проверяет наличие stat в собранном rootfs.

set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_SH="$REPO/build.sh"
WORKFLOW="$REPO/.github/workflows/build.yml"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

[ -f "$BUILD_SH" ] || { echo "FAIL: нет файла $BUILD_SH"; exit 1; }
[ -f "$WORKFLOW" ] || { echo "FAIL: нет файла $WORKFLOW"; exit 1; }

# --- 1) stat включён рабочим способом --------------------------------------
if grep -q '^CONFIG_BUSYBOX_DEFAULT_STAT=y' "$BUILD_SH"; then
	ok "в build.sh есть CONFIG_BUSYBOX_DEFAULT_STAT=y"
else
	fail "в build.sh нет CONFIG_BUSYBOX_DEFAULT_STAT=y - апплет stat не попадёт в образ"
fi

# Опция CONFIG_BUSYBOX_CONFIG_STAT работает только при BUSYBOX_CUSTOM.
if grep -q '^CONFIG_BUSYBOX_CONFIG_STAT=y' "$BUILD_SH"; then
	if grep -q '^CONFIG_BUSYBOX_CUSTOM=y' "$BUILD_SH"; then
		ok "CONFIG_BUSYBOX_CONFIG_STAT=y идёт вместе с BUSYBOX_CUSTOM=y"
	else
		fail "CONFIG_BUSYBOX_CONFIG_STAT=y без BUSYBOX_CUSTOM=y - опция отбрасывается kconfig"
	fi
fi

# --- 2) формат "-c" ---------------------------------------------------------
if grep -q '^CONFIG_BUSYBOX_DEFAULT_FEATURE_STAT_FORMAT=y' "$BUILD_SH"; then
	ok "включён формат stat -c (нужен для stat -c %Y)"
else
	fail "не включён CONFIG_BUSYBOX_DEFAULT_FEATURE_STAT_FORMAT - stat не поймёт -c %Y"
fi

# --- 3) CI проверяет наличие stat в образе ----------------------------------
if grep -q 'check_file_any "usr/bin/stat" "bin/stat"' "$WORKFLOW"; then
	ok "CI проверяет наличие stat в собранном rootfs"
else
	fail "CI не проверяет наличие stat в rootfs"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
