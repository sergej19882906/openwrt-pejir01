#!/bin/sh
# Тест: в образе есть команда stat.
#
# Дефект, который закрывает тест. В образе .80 команды stat не было, и
# все "stat -c %Y" молча возвращали пустоту: время сообщений SMS было
# нулевым (дата 01.01.1970), чистка очереди ничего не удаляла, а
# Telegram-мост не проверял размер файла.
#
# Почему это произошло. В build.sh была строка
# "CONFIG_BUSYBOX_CONFIG_STAT=y", но опции выбора апплетов busybox
# (CONFIG_BUSYBOX_CONFIG_*) действуют ТОЛЬКО при CONFIG_BUSYBOX_CUSTOM=y.
# Без "кастомизации" kconfig их отбрасывает, и апплет в образ не попадает
# (проверено на двух сборках: busybox собирался байт-в-байт одинаково).
# Обычный busybox собирается по умолчаниям, и включить апплет оттуда
# нельзя - нужен отдельный пакет coreutils-stat.
#
# Проверяется:
#   1) в build.sh включён coreutils-stat (или корректная опция busybox);
#   2) CI проверяет наличие stat в собранном rootfs.

set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_SH="$REPO/build.sh"
WORKFLOW="$REPO/.github/workflows/build.yml"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

[ -f "$BUILD_SH" ] || { echo "FAIL: нет файла $BUILD_SH"; exit 1; }
[ -f "$WORKFLOW" ] || { echo "FAIL: нет файла $WORKFLOW"; exit 1; }

# --- 1) как именно включён stat --------------------------------------------
if grep -q '^CONFIG_PACKAGE_coreutils-stat=y' "$BUILD_SH"; then
	ok "в build.sh есть CONFIG_PACKAGE_coreutils-stat=y (GNU stat в образе)"
else
	fail "в build.sh нет CONFIG_PACKAGE_coreutils-stat=y - команды stat в образе не будет"
fi

# Опция BUSYBOX_CONFIG_STAT без BUSYBOX_CUSTOM отбрасывается kconfig -
# такая комбинация недопустима.
if grep -q '^CONFIG_BUSYBOX_CONFIG_STAT=y' "$BUILD_SH"; then
	if grep -q '^CONFIG_BUSYBOX_CUSTOM=y' "$BUILD_SH"; then
		ok "CONFIG_BUSYBOX_CONFIG_STAT=y идёт вместе с BUSYBOX_CUSTOM=y"
	else
		fail "CONFIG_BUSYBOX_CONFIG_STAT=y без BUSYBOX_CUSTOM=y - опция отбрасывается kconfig"
	fi
fi

# --- 2) CI проверяет наличие stat в образе ---------------------------------
if grep -q 'check_file_any "usr/bin/stat" "bin/stat"' "$WORKFLOW"; then
	ok "CI проверяет наличие stat в собранном rootfs"
else
	fail "CI не проверяет наличие stat в rootfs - регрессия пройдёт незамеченной"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
