#!/bin/sh
# Тест: чистка верхнего слоя убирает и битые симлинки запуска.
#
# ЧТО ЛОВИТ:
#   В .110 из образа убраны collectd, nlbwmon, banip и luci-app-statistics.
#   Скрипт чистки удалял /etc/init.d/<скрипт>, но не симлинки
#   /etc/rc.d/S*<скрипт> и /etc/rc.d/K*<скрипт>. Они остаются битыми
#   (самого init-скрипта в образе уже нет), и при следующем обновлении
#   sysupgrade обходит /etc/rc.d/S* и пытается остановить такой сервис:
#       /sbin/sysupgrade: eval: line 5: /etc/init.d/luci_statistics: not found
#   Само обновление не ломается, но мусор в overlay остаётся.
#
# На старом дереве тест падает: функции rm_glob_list() в скрипте нет.

set -u

OW_TEST="${OW_TEST:-}"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

SCRIPT="$OW_TEST/package/luci-app-perenio/root/etc/uci-defaults/99-pejir-cleanup-removed"

if [ ! -f "$SCRIPT" ]; then
	fail "нет скрипта чистки $SCRIPT"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

# --- 1) функция удаления по шаблону ---------------------------------------
FUNC="$(awk '/^rm_glob_list\(\)/,/^}/' "$SCRIPT")"

if [ -z "$FUNC" ]; then
	fail "в скрипте чистки нет функции rm_glob_list()"
else
	ok "функция rm_glob_list() есть"

	TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-rc-d-test)"
	mkdir -p "$TMP/etc/rc.d"

	# Битый симлинк: сам init-скрипт в образе уже отсутствует.
	ln -s /nonexistent/init.d/luci_statistics "$TMP/etc/rc.d/S50luci_statistics"
	ln -s /nonexistent/init.d/collectd "$TMP/etc/rc.d/S20collectd"
	ln -s /nonexistent/init.d/nlbwmon "$TMP/etc/rc.d/S10nlbwmon"
	ln -s /nonexistent/init.d/banip "$TMP/etc/rc.d/S05banip"
	# А этот пакет в образе есть - его трогать нельзя.
	ln -s /etc/init.d/vnstat "$TMP/etc/rc.d/S10vnstat"

	printf '%s\n' "$FUNC" > "$TMP/func.sh"
	LOG="$TMP/log"
	export LOG

	# shellcheck disable=SC1090
	. "$TMP/func.sh"

	rm_glob_list \
		"$TMP/etc/rc.d/S*collectd" "$TMP/etc/rc.d/K*collectd" \
		"$TMP/etc/rc.d/S*luci_statistics" "$TMP/etc/rc.d/K*luci_statistics" \
		"$TMP/etc/rc.d/S*nlbwmon" "$TMP/etc/rc.d/K*nlbwmon" \
		"$TMP/etc/rc.d/S*banip" "$TMP/etc/rc.d/K*banip"

	for s in S50luci_statistics S20collectd S10nlbwmon S05banip; do
		if [ -L "$TMP/etc/rc.d/$s" ] || [ -e "$TMP/etc/rc.d/$s" ]; then
			fail "битый симлинк $s не убран"
		else
			ok "битый симлинк $s убран"
		fi
	done

	if [ -L "$TMP/etc/rc.d/S10vnstat" ] || [ -e "$TMP/etc/rc.d/S10vnstat" ]; then
		ok "симлинк живого пакета (vnstat) не тронут"
	else
		fail "симлинк живого пакета (vnstat) убран - это неверно"
	fi

	rm -rf "$TMP"
fi

# --- 2) шаблоны для всех убранных пакетов ---------------------------------
for p in collectd luci_statistics nlbwmon banip; do
	if grep -q "/etc/rc.d/S\*$p" "$SCRIPT"; then
		ok "есть шаблон /etc/rc.d/S*$p"
	else
		fail "нет шаблона /etc/rc.d/S*$p"
	fi
done

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1
