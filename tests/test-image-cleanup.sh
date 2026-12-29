#!/bin/sh
# Проверка чистки образа: из счётчиков трафика остаётся только vnstat,
# banip и gawk убраны, фаервол и rpcd-mod-rpcsys на месте.
#
# ФОН (решение владельца порта, 29.12.2026):
#   В образе .109 было три счётчика трафика:
#     * collectd + rrdtool + luci-app-statistics (страница "Статистика"),
#     * nlbwmon + luci-app-nlbwmon (страница "Счётчики соединений"),
#     * vnstat + luci-app-vnstat2 (страница "Статистика трафика").
#   Оставлен только vnstat. Убран banip с gawk.
#
# ЧТО ЛОВИТ ЭТОТ ТЕСТ:
#   1. .config в build.sh: запрещённые пакеты выключены, vnstat включён.
#      Без этого defconfig подтянет их обратно по зависимостям.
#   2. Тот же скрипт на синтетическом списке файлов образа: запрещённых
#      файлов нет, обязательные есть.
#   3. ГРАБЛЯ (её надо закрыть проверкой, а не памятью): в apk-базе
#      firewall4 и rpcd-mod-rpcsys числятся зависимостями banip, но
#      удалять их нельзя - firewall4 это сам фаервол (etc/init.d/firewall,
#      sbin/fw4), rpcd-mod-rpcsys нужен LuCI (usr/lib/rpcd/rpcsys.so).
#      Если чистка утащит их за собой, образ останется без фаервола.
#
# На старом дереве (до чистки) тест падает: пакеты ещё включены.

set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$REPO/scripts/image-cleanup-check.sh"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

WORK="${PEJIR_TEST_WORK:-/tmp/ow-test-image-cleanup}"
rm -rf "$WORK"
mkdir -p "$WORK"

if [ ! -f "$CHECK" ]; then
	fail "нет скрипта проверки: $CHECK"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

# --- 1. Список файлов пакета в .config ---
# Берём настоящий фрагмент .config из build.sh: скрипт пишет его
# heredoc'ом, поэтому вырезаем блок между "cat > .config <<'EOF'" и EOF.
awk '/^cat > \.config <<.EOF.$/{f=1;next} f&&/^EOF$/{f=0} f{print}' "$REPO/build.sh" > "$WORK/config.fragment"
if [ ! -s "$WORK/config.fragment" ]; then
	fail "не удалось вырезать .config из build.sh"
else
	if sh "$CHECK" --config "$WORK/config.fragment" > "$WORK/cfg.out" 2>&1; then
		ok "в .config включён только vnstat, collectd/nlbwmon/banip выключены"
	else
		fail "состав .config неверный"
		sed 's/^/       /' "$WORK/cfg.out"
	fi
fi

# --- 2. Точечные проверки по build.sh ---
for p in collectd luci-app-statistics nlbwmon luci-app-nlbwmon banip luci-app-banip; do
	if grep -q "^CONFIG_PACKAGE_$p=y" "$REPO/build.sh"; then
		fail "build.sh всё ещё включает $p"
	else
		ok "build.sh не включает $p"
	fi
done
for p in vnstat2 luci-app-vnstat2; do
	if grep -q "^CONFIG_PACKAGE_$p=y" "$REPO/build.sh"; then
		ok "build.sh включает $p"
	else
		fail "build.sh потерял $p"
	fi
done

# РЕГРЕССИЯ (релиз .110): rpcd-mod-rpcsys попадал в образ только как
# зависимость banip/luci-app-banip. С выключением banip из образа
# выпал и rpcsys.so (usr/lib/rpcd/rpcsys.so), и сборка .110 упала на
# проверке состава образа. Теперь пакет выбирается ЯВНО.
if grep -q "^CONFIG_PACKAGE_rpcd-mod-rpcsys=y" "$REPO/build.sh"; then
	ok "build.sh явно включает rpcd-mod-rpcsys (иначе выпадет rpcsys.so)"
else
	fail "build.sh не включает rpcd-mod-rpcsys явно - образ останется без rpcsys.so"
fi

# --- 3. Синтетический список файлов образа ---
cat > "$WORK/files.good" <<'LIST'
squashfs-root/etc/init.d/vnstat
squashfs-root/usr/bin/vnstat
squashfs-root/usr/bin/vnstati
squashfs-root/usr/share/luci/menu.d/luci-app-vnstat2.json
squashfs-root/etc/init.d/firewall
squashfs-root/sbin/fw4
squashfs-root/usr/share/ucode/fw4.uc
squashfs-root/usr/lib/rpcd/rpcsys.so
squashfs-root/usr/sbin/collectd
squashfs-root/usr/sbin/nlbwmon
squashfs-root/etc/init.d/banip
squashfs-root/usr/bin/gawk
squashfs-root/usr/bin/rrdtool
LIST

if sh "$CHECK" --files "$WORK/files.good" > "$WORK/files.out" 2>&1; then
	fail "проверка состава образа пропустила collectd/nlbwmon/banip/gawk"
	sed 's/^/       /' "$WORK/files.out"
else
	ok "проверка состава образа ловит collectd/nlbwmon/banip/gawk"
fi

# Чистый образ должен пройти проверку.
cat > "$WORK/files.clean" <<'LIST'
squashfs-root/etc/init.d/vnstat
squashfs-root/usr/bin/vnstat
squashfs-root/usr/bin/vnstati
squashfs-root/usr/share/luci/menu.d/luci-app-vnstat2.json
squashfs-root/etc/init.d/firewall
squashfs-root/sbin/fw4
squashfs-root/usr/share/ucode/fw4.uc
squashfs-root/usr/lib/rpcd/rpcsys.so
LIST

if sh "$CHECK" --files "$WORK/files.clean" > "$WORK/clean.out" 2>&1; then
	ok "чистый образ (только vnstat + фаервол) проходит проверку"
else
	fail "чистый образ не проходит проверку"
	sed 's/^/       /' "$WORK/clean.out"
fi

# --- 4. ГРАБЛЯ: фаервол и rpcd-mod-rpcsys обязаны быть в списке ---
# Если их убрать из обязательных, чистка banip утащит фаервол за собой.
for f in etc/init.d/firewall sbin/fw4 usr/lib/rpcd/rpcsys.so; do
	if sh "$CHECK" --print | grep -q "^  $f$"; then
		ok "в обязательных: $f"
	else
		fail "из обязательных пропал $f (чистка утащит фаервол)"
	fi
done

# --- 5. Запрещённые файлы ---
for f in usr/sbin/collectd usr/sbin/nlbwmon etc/init.d/banip usr/bin/gawk usr/bin/rrdtool; do
	if sh "$CHECK" --print | grep -q "^  $f$"; then
		ok "в запрещённых: $f"
	else
		fail "из запрещённых пропал $f"
	fi
done

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1