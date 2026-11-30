#!/bin/sh
# Диагностика "страница Модема подтормаживает".
#
# ЧТО ПРОВЕРЯЕМ (по порядку - от самого вероятного к менее вероятному):
#
#   1) СТАРАЯ КОПИЯ СТРАНИЦЫ В ВЕРХНЕМ СЛОЕ. При прошивке через штатную
#      страницу sysupgrade (а не через нашу OTA-страницу) файлы наших
#      страниц остаются в /overlay/upper. Браузер грузит СТАРУЮ версию
#      view/modem/main.js - ту, что дёргала /usr/bin/modeminfo (обмен с
#      модемом до 90 секунд). Симптом ровно тот: страница "подтупливает".
#      Сверяем контрольные суммы живых файлов с файлами из образа (/rom).
#
#   2) ЗАНЯТЫЙ AT-ПОРТ / МЕДЛЕННЫЙ RPcd. Демон pejir-modem-cache опрашивает
#      модем раз в 180 секунд (до 120 секунд на обмен). Пока идёт обмен,
#      страница ждёт ответа rpcd. Замеряем задержку rpcd и uhttpd.
#
#   3) ЗАГРУЗКА ЦПУ. Если модем занят - процессор загружен.
#
#   4) СВЕЖЕСТЬ ДАННЫХ МОДЕМА (/tmp/pejir-modem.json).
#
# ИСПОЛЬЗОВАНИЕ:
#   sh diag-modem-page.sh
#   (скрипт ничего не меняет, только читает)

set -u

UPPER="/overlay/upper"
[ -d "$UPPER" ] || UPPER="$(ls -d /overlay/root/upper 2>/dev/null)"

say() { echo "$*"; }
hdr() { echo; echo "===== $* ====="; }

hdr "1) ЗАГРУЗКА И ПАМЯТЬ"
uptime 2>/dev/null
cat /proc/loadavg 2>/dev/null
grep -E "MemTotal|MemFree|MemAvailable|Buffers|Cached" /proc/meminfo 2>/dev/null

hdr "2) ЖИВЫЕ ФАЙЛЫ СТРАНИЦ МОДЕМА vs ФАЙЛЫ ИЗ ОБРАЗА"
say "Если суммы разные - браузер грузит СТАРУЮ версию из верхнего слоя."
say "Это и есть причина подтормаживания."
for f in www/luci-static/resources/view/modem/main.js \
	 www/luci-static/resources/view/modem/hw.js \
	 www/luci-static/resources/view/status/include/26_modeminfo.js \
	 www/luci-static/resources/modem-indicator.js \
	 www/luci-static/resources/preload/lte-indicator.js \
	 www/luci-static/resources/preload/battery-indicator.js; do
	live="/$f"
	rom="/rom/$f"
	[ -e "$live" ] || continue
	if [ -e "$rom" ]; then
		a="$(md5sum "$live" 2>/dev/null | cut -d' ' -f1)"
		b="$(md5sum "$rom" 2>/dev/null | cut -d' ' -f1)"
		if [ -n "$a" ] && [ "$a" = "$b" ]; then
			say "OK      $f (совпадает с образом)"
		else
			say "СТАРАЯ! $f  live=$a  rom=$b"
		fi
	else
		say "нет файла образа: $rom"
	fi
done

hdr "3) ЧТО ЛЕЖИТ В ВЕРХНЕМ СЛОЕ ПО НАШИМ СТРАНИЦАМ"
if [ -n "$UPPER" ] && [ -d "$UPPER" ]; then
	say "верхний слой: $UPPER"
	for d in www/luci-static/resources/view/modem \
		 www/luci-static/resources/view/perenio \
		 www/luci-static/resources/preload; do
		if [ -d "$UPPER/$d" ]; then
			say "каталог есть: $UPPER/$d"
			ls -l "$UPPER/$d" 2>/dev/null | sed 's/^/    /'
		else
			say "нет каталога: $UPPER/$d"
		fi
	done
else
	say "верхний слой не найден"
fi

hdr "4) КТО ДЕРЖИТ AT-ПОРТ И МОДЕМ"
for l in /tmp/pejir-modem-cache.lock /tmp/pejir-signal.lock \
	 /tmp/pejir-modem-cache.pid; do
	[ -e "$l" ] && say "есть: $l" || say "нет: $l"
done
say "процессы (модем/AT/rpcd):"
for p in /proc/[0-9]*; do
	[ -r "$p/cmdline" ] || continue
	c="$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null)"
	case "$c" in
	*modeminfo*|*atinout*|*mdm-at*|*pejir-signal*|*pejir-modem*|*rpcd*|*uhttpd*)
		say "  ${p#/proc/}: $c"
		;;
	esac
done

hdr "5) СВЕЖЕСТЬ ДАННЫХ МОДЕМА"
if [ -f /tmp/pejir-modem.json ]; then
	now="$(cut -d' ' -f1 /proc/uptime 2>/dev/null | cut -d. -f1)"
	mt="$(date -r /tmp/pejir-modem.json +%s 2>/dev/null)"
	say "размер: $(wc -c < /tmp/pejir-modem.json 2>/dev/null) Б"
	if [ -n "$mt" ]; then
		say "изменён: $mt  (сейчас $now - отстаёт на $((now - mt)) с)"
	else
		say "время изменения узнать не удалось"
	fi
	say "первые 200 байт:"
	head -c 200 /tmp/pejir-modem.json 2>/dev/null | sed 's/^/    /'
	echo
else
	say "файла /tmp/pejir-modem.json нет - демон pejir-modem-cache не отработал"
fi

hdr "6) ЗАДЕРЖКА RPCD (10 запросов чтения файла)"
t0="$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
i=0
while [ "$i" -lt 10 ]; do
	ubus call file read '{"path":"/tmp/pejir-modem.json"}' >/dev/null 2>&1
	i=$((i + 1))
done
t1="$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
say "10 запросов за $(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.2f", b-a}') с"
say "в среднем $(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.3f", (b-a)/10}') с на запрос"
say "(норма - сотые доли секунды; десятки - rpcd занят)"

hdr "7) ЗАДЕРЖКА UHTPD (5 обращений к странице LuCI)"
t0="$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
i=0
while [ "$i" -lt 5 ]; do
	wget -q -O /dev/null "http://127.0.0.1/cgi-bin/luci/admin/modem/main" 2>/dev/null
	i=$((i + 1))
done
t1="$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
say "5 обращений за $(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.2f", b-a}') с"
say "в среднем $(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.3f", (b-a)/5}') с на обращение"

hdr "8) ЖУРНАЛ ПО MODEMУ (последние 20 строк)"
logread 2>/dev/null | grep -iE "modem|pejir-signal|atinout|rpc" | tail -20 | sed 's/^/    /'

say ""
say "ГОТОВО. Скопируйте весь вывод и пришлите."
