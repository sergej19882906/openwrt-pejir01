#!/bin/sh
# Проверка состава образа после чистки: из счётчиков трафика остаётся
# только vnstat, banip и gawk убраны, а фаервол и единственный счётчик
# на месте.
#
# ФОН (решение владельца порта, 29.12.2026):
#   В образе были три счётчика трафика - collectd+rrdtool (со страницей
#   LuCI "Статистика"), nlbwmon (со страницей "Счётчики соединений") и
#   vnstat (со страницей "Статистика трафика"). Оставлен только vnstat:
#   он самый лёгкий, работает без демона и имеет свою страницу LuCI.
#   Убран также banip с gawk: блоклист IP по внешним фидам на домашнем
#   роутере за NAT бесполезен, а gawk больше ни для чего не нужен.
#
# ПОЧЕМУ ОТДЕЛЬНЫЙ СКРИПТ:
#   build.sh (проверка собранного образа) и tests/test-image-cleanup.sh
#   должны проверять ОДНО И ТО ЖЕ. Иначе тест ничего не гарантирует.
#
# ГРАБЛИ (важно, найдено при разборе образа .109):
#   В apk-базе `firewall4` и `rpcd-mod-rpcsys` числятся зависимостями
#   banip - якобы "тянутся только banip". Это ложь: firewall4 выбран
#   самим build.sh (это сам фаервол: /etc/init.d/firewall, sbin/fw4,
#   usr/share/ucode/fw4.uc), а rpcd-mod-rpcsys нужен LuCI. Если удалить
#   banip "вместе с зависимостями", образ останется без фаервола.
#   Поэтому ниже firewall4 и rpcd-mod-rpcsys стоят в ОБЯЗАТЕЛЬНЫХ.
#
# ИСПОЛЬЗОВАНИЕ:
#   image-cleanup-check.sh --config <файл .config>
#       Проверяет, что запрещённые пакеты выключены, а vnstat включён.
#       Код 0 - ок, код 1 - нарушение (сообщение в stdout).
#
#   image-cleanup-check.sh --files <файл со списком файлов образа>
#       Список в формате `unsquashfs -l` (строки вида squashfs-root/...).
#       Проверяет, что запрещённых файлов нет, а обязательные есть.
#       Код 0 - ок, код 1 - нарушение (сообщение в stdout).
#
#   image-cleanup-check.sh --print
#       Печатает списки (для отладки).

set -u

# Пакеты, которых не должно быть в образе (проверяем по .config).
FORBIDDEN_PKGS="collectd luci-app-statistics nlbwmon luci-app-nlbwmon banip luci-app-banip"

# Пакеты, которые обязаны остаться.
REQUIRED_PKGS="vnstat2 luci-app-vnstat2"

# Файлы, которых не должно быть в образе.
FORBIDDEN_FILES="
etc/config/collectd
etc/init.d/collectd
etc/init.d/luci_statistics
etc/config/luci_statistics
usr/sbin/collectd
usr/share/luci/menu.d/luci-app-statistics.json
usr/share/rpcd/acl.d/luci-app-statistics.json
www/luci-static/resources/view/statistics/collectd.js
usr/sbin/nlbw
usr/sbin/nlbwmon
etc/config/nlbwmon
etc/init.d/nlbwmon
etc/hotplug.d/iface/30-nlbwmon
usr/share/luci/menu.d/luci-app-nlbwmon.json
www/luci-static/resources/nlbw.chart.min.js
etc/init.d/banip
etc/config/banip
etc/banip/banip.feeds
usr/share/luci/menu.d/luci-app-banip.json
www/cgi-bin/banip
usr/bin/gawk
usr/bin/rrdtool
usr/bin/rrdupdate
usr/lib/librrd.so.0
"

# Файлы, которые обязаны быть в образе.
REQUIRED_FILES="
etc/init.d/vnstat
usr/bin/vnstat
usr/bin/vnstati
usr/share/luci/menu.d/luci-app-vnstat2.json
etc/init.d/firewall
sbin/fw4
usr/share/ucode/fw4.uc
usr/lib/rpcd/rpcsys.so
"

print_lists() {
	echo "ЗАПРЕЩЁННЫЕ ПАКЕТЫ:"
	for p in $FORBIDDEN_PKGS; do echo "  $p"; done
	echo "ОБЯЗАТЕЛЬНЫЕ ПАКЕТЫ:"
	for p in $REQUIRED_PKGS; do echo "  $p"; done
	echo "ЗАПРЕЩЁННЫЕ ФАЙЛЫ:"
	for f in $FORBIDDEN_FILES; do echo "  $f"; done
	echo "ОБЯЗАТЕЛЬНЫЕ ФАЙЛЫ:"
	for f in $REQUIRED_FILES; do echo "  $f"; done
}

check_config() {
	f="${1:-}"
	if [ ! -f "$f" ]; then
		echo "НЕТ ФАЙЛА: $f"
		return 1
	fi
	rc=0
	for p in $FORBIDDEN_PKGS; do
		if grep -q "^CONFIG_PACKAGE_$p=y" "$f"; then
			echo "ПЛОХО: пакет $p включён в .config - он должен быть выключен"
			rc=1
		fi
	done
	for p in $REQUIRED_PKGS; do
		if ! grep -q "^CONFIG_PACKAGE_$p=y" "$f"; then
			echo "ПЛОХО: пакет $p не включён в .config - единственный счётчик трафика должен остаться"
			rc=1
		fi
	done
	[ $rc -eq 0 ] && echo "OK: в .config только vnstat, collectd/nlbwmon/banip выключены"
	return $rc
}

check_files() {
	f="${1:-}"
	if [ ! -f "$f" ]; then
		echo "НЕТ ФАЙЛА: $f"
		return 1
	fi
	rc=0
	for x in $FORBIDDEN_FILES; do
		if grep -q "squashfs-root/$x" "$f"; then
			echo "ПЛОХО: в образе есть $x"
			rc=1
		fi
	done
	for x in $REQUIRED_FILES; do
		if ! grep -q "squashfs-root/$x" "$f"; then
			echo "ПЛОХО: в образе нет $x"
			rc=1
		fi
	done
	[ $rc -eq 0 ] && echo "OK: в образе только vnstat, фаервол на месте, collectd/nlbwmon/banip/gawk убраны"
	return $rc
}

case "${1:-}" in
	--config) check_config "${2:-}" ;;
	--files)  check_files  "${2:-}" ;;
	--print)  print_lists ;;
	*)
		echo "ИСПОЛЬЗОВАНИЕ: image-cleanup-check.sh --config <файл> | --files <файл> | --print" >&2
		exit 2
		;;
esac