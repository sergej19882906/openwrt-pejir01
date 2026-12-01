#!/bin/sh
# Тест: расширенный Telegram-мост (релиз .87).
#
# Что добавлено в .87 (сверх проверок .86):
#
#  62) состояние и сеть: /mwan, /extroot, /disk, /net;
#  63) подробный /modem: сеть, диапазон LTE, SINR/RSRP/RSRQ - раньше
#      в чат уходили только 4 поля из двадцати;
#  64) диагностика: /ping, /traceroute, /dns, /log;
#  65) оповещения об изменениях (LTE, WAN, интернет, батарея) - и без
#      повторов: сообщение только при ИЗМЕНЕНИИ состояния;
#  66) /sms list - чтение входящих SMS из чата (без защитного кода);
#  67) /backup - выгрузка резервной копии настроек файлом (с кодом).
#
# Тест обязан падать на старом коде (нет helper'а pejir-tg-events и новых
# подкоманд pejir-sys).

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

PKG="$DEFAULT_TREE/package/pejir-telegram"
SYS="$PKG/root/usr/libexec/pejir-sys"
TG="$PKG/root/usr/libexec/pejir-tg"
EV="$PKG/root/usr/libexec/pejir-tg-events"
CONF="$PKG/root/etc/config/pejir_telegram"
UCIDEF="$PKG/root/etc/uci-defaults/49-pejir-tg-events"
MK="$PKG/Makefile"
SMSJS="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/sms.js"
PORU="$DEFAULT_TREE/package/luci-app-perenio/po/ru/luci-app-perenio.po"
POBE="$DEFAULT_TREE/package/luci-app-perenio/po/be/luci-app-perenio.po"

for f in "$SYS" "$TG" "$CONF" "$MK" "$SMSJS" "$PORU" "$POBE"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 62) helper оповещений и его установка ---------------------------------
if [ -f "$EV" ]; then
	ok "helper оповещений на месте: pejir-tg-events"
else
	fail "нет helper'а оповещений: pejir-tg-events"
fi

if grep -q "pejir-tg-events" "$MK"; then
	ok "Makefile ставит helper оповещений"
else
	fail "Makefile не ставит helper оповещений"
fi

if grep -q "49-pejir-tg-events" "$MK"; then
	ok "Makefile ставит uci-defaults с новыми опциями"
else
	fail "Makefile не ставит uci-defaults с новыми опциями"
fi

if [ -f "$UCIDEF" ]; then
	ok "uci-defaults для новых опций на месте"
	if grep -q "pejir_telegram.main.events" "$UCIDEF" && grep -q "pejir_telegram.main.battery_low" "$UCIDEF"; then
		ok "uci-defaults добавляет опции events и battery_low"
	else
		fail "uci-defaults не добавляет опции events/battery_low"
	fi
else
	fail "нет uci-defaults для новых опций"
fi

if grep -q "option events" "$CONF" && grep -q "option battery_low" "$CONF"; then
	ok "в конфиге моста есть опции events и battery_low"
else
	fail "в конфиге моста нет опций events/battery_low"
fi

# --- 63) новые команды в pejir-sys ----------------------------------------
for sub in mwan extroot disk net modem ping traceroute dns log smslist backup; do
	if grep -q "^$sub)" "$SYS"; then
		ok "pejir-sys умеет $sub"
	else
		fail "pejir-sys не умеет $sub"
	fi
done

# --- 64) новые команды в pejir-tg -----------------------------------------
for cmd in /mwan /extroot /disk /net /modem /ping /traceroute /dns /log /backup; do
	if grep -q "^	$cmd\\*)" "$TG"; then
		ok "мост принимает $cmd"
	else
		fail "мост не принимает $cmd"
	fi
done

if grep -q "smslist" "$TG"; then
	ok "мост умеет показывать входящие SMS (/sms list)"
else
	fail "мост не умеет показывать входящие SMS"
fi

if grep -q "cmd_events" "$TG"; then
	ok "мост вызывает оповещения (cmd_events)"
else
	fail "мост не вызывает оповещения"
fi

# справка перечисляет новые команды
for cmd in /mwan /extroot /disk /net /modem /ping /traceroute /dns /log /backup; do
	if grep -q "$cmd" "$TG"; then
		ok "справка упоминает $cmd"
	else
		fail "справка не упоминает $cmd"
	fi
done

# --- 65) поведение pejir-sys на подставных данных -------------------------
WORK="${PEJIR_TG_EXPANDED_TEST:-/tmp/pejir-tg-expanded-test}"
rm -rf "$WORK"
mkdir -p "$WORK/spool" "$WORK/bin"

# кеш модема: полный набор полей
cat > "$WORK/modem.json" <<'EOF'
{"modem":[{"device":"GM510","cops":"MegaFon","mode":"LTE","csq_per":"58","lac":"1234","cid":"5678","rssi":"-75 dBm","sinr":"13 dB","rsrp":"-95 dBm","rsrq":"-9 dB","imei":"862784042920880","reg":"1","csq_col":"#00cc00","arfcn":"1850","chiptemp":"42","firmware":"1.2.3","bwdl":"5","lteca":"0","enbid":"","distance":"2.5","cell":"","scc":"","bwca":"","iccid":"25001","imsi":"25701","pci":"123"}]}
EOF

out="$(PEJIR_SYS_MODEM_JSON="$WORK/modem.json" sh "$SYS" modem 2>&1)"
case "$out" in
*"диапазон LTE: B3"*) ok "/modem показывает диапазон LTE (B3 по EARFCN 1850)" ;;
*) fail "/modem не показывает диапазон LTE: $out" ;;
esac
case "$out" in
*"SINR: 13"*) ok "/modem показывает SINR" ;;
*) fail "/modem не показывает SINR: $out" ;;
esac
case "$out" in
*"RSRQ: -9"*) ok "/modem показывает RSRQ" ;;
*) fail "/modem не показывает RSRQ: $out" ;;
esac

# адреса и маршруты
cat > "$WORK/bin/ip" <<'EOF'
#!/bin/sh
case "$*" in
*"route show default"*) echo "default via 192.168.1.1 dev wan" ;;
*"addr show"*) echo "2: eth1    inet 192.168.0.100/24 brd 192.168.0.255 scope global eth1" ;;
esac
EOF
chmod +x "$WORK/bin/ip"

out="$(PEJIR_SYS_IP="$WORK/bin/ip" sh "$SYS" net 2>&1)"
case "$out" in
*"192.168.0.100/24"*) ok "/net показывает адреса" ;;
*) fail "/net не показывает адреса: $out" ;;
esac
case "$out" in
*"default via 192.168.1.1"*) ok "/net показывает маршрут по умолчанию" ;;
*) fail "/net не показывает маршрут: $out" ;;
esac

# ping: хост проверяется
cat > "$WORK/bin/ping" <<'EOF'
#!/bin/sh
echo "PING $*"
EOF
chmod +x "$WORK/bin/ping"

out="$(PEJIR_SYS_PING="$WORK/bin/ping" sh "$SYS" ping 'example.org; rm -rf /' 2>&1)"
case "$out" in
*"usage:"*) ok "/ping отклоняет некорректный хост" ;;
*) fail "/ping принял некорректный хост: $out" ;;
esac

out="$(PEJIR_SYS_PING="$WORK/bin/ping" sh "$SYS" ping example.org 2>&1)"
case "$out" in
*"PING"*) ok "/ping выполняется" ;;
*) fail "/ping не выполняется: $out" ;;
esac

# список входящих SMS
cat > "$WORK/spool/incoming-1" <<'EOF'
+375291868263
26-11-26 01:24:27
Привет с роутера
EOF
out="$(PEJIR_SYS_SPOOL="$WORK/spool" sh "$SYS" smslist 2>&1)"
case "$out" in
*"+375291868263"*) ok "/smslist показывает отправителя" ;;
*) fail "/smslist не показывает отправителя: $out" ;;
esac
case "$out" in
*"Привет с роутера"*) ok "/smslist показывает текст" ;;
*) fail "/smslist не показывает текст: $out" ;;
esac

# резервная копия настроек
cat > "$WORK/bin/sysupgrade" <<'EOF'
#!/bin/sh
# sysupgrade -b <файл>
out=""
prev=""
for a in "$@"; do
	if [ "$prev" = "-b" ]; then out="$a"; fi
	prev="$a"
done
[ -n "$out" ] || exit 1
echo "backup-data" > "$out"
exit 0
EOF
chmod +x "$WORK/bin/sysupgrade"

out="$(PEJIR_SYS_SYSUPGRADE="$WORK/bin/sysupgrade" PEJIR_SYS_BACKUP_OUT="$WORK/backup.tar.gz" sh "$SYS" backup 2>&1)"
case "$out" in
*"$WORK/backup.tar.gz"*) ok "/backup печатает путь к архиву" ;;
*) fail "/backup не напечатал путь: $out" ;;
esac
[ -s "$WORK/backup.tar.gz" ] && ok "архив настроек создан" \
	|| fail "архив настроек не создан"

# --- 66) поведение оповещений ---------------------------------------------
cat > "$WORK/bin/ubus" <<'EOF'
#!/bin/sh
case "$*" in
*"network.interface.lte"*) cat "$PEJIR_TG_TEST_LTE_STATE" ;;
*"network.interface.wan"*) cat "$PEJIR_TG_TEST_WAN_STATE" ;;
esac
EOF
chmod +x "$WORK/bin/ubus"

export PEJIR_TG_TEST_LTE_STATE="$WORK/lte.state"
export PEJIR_TG_TEST_WAN_STATE="$WORK/wan.state"
echo '{"up":true,"l3_device":"eth1"}' > "$PEJIR_TG_TEST_LTE_STATE"
echo '{"up":true}' > "$PEJIR_TG_TEST_WAN_STATE"

run_events() {
	PEJIR_TG_EVENTS_STATE="$WORK/events.state" \
	PEJIR_TG_EVENTS_BATTERY="$WORK/battery" \
	PEJIR_TG_EVENTS_LOW_BATT="20" \
	PEJIR_TG_EVENTS_UBUS="$WORK/bin/ubus" \
	PEJIR_TG_EVENTS_IP="$WORK/bin/ip" \
	PEJIR_TG_EVENTS_LTE_DEV="eth1" \
	PEJIR_TG_EVENTS_WAN_DEV="wan0" \
		sh "$EV" 2>&1
}

# первый запуск: тишина (чтобы не было потока уведомлений при старте)
out="$(run_events)"
if [ -z "$out" ]; then
	ok "первый запуск оповещений молчит"
else
	fail "первый запуск оповещений не молчит: $out"
fi

# состояние не изменилось - тоже тишина
out="$(run_events)"
if [ -z "$out" ]; then
	ok "повторный запуск без изменений молчит (нет спама)"
else
	fail "мост повторяет то же самое: $out"
fi

# LTE упал - сообщаем
echo '{"up":false}' > "$PEJIR_TG_TEST_LTE_STATE"
out="$(run_events)"
case "$out" in
*"LTE: соединение потеряно"*) ok "оповещение о потере LTE" ;;
*) fail "нет оповещения о потере LTE: $out" ;;
esac

# и снова тишина (состояние не изменилось)
out="$(run_events)"
if [ -z "$out" ]; then
	ok "повтор без изменений снова молчит"
else
	fail "повтор без изменений шумит: $out"
fi

# батарея ниже порога
printf 'OK ChrgConn=0 ChrgStat=0 VBat=3500 VBus=0 VSys=3600 BatLev=15%%\n' > "$WORK/battery"
out="$(run_events)"
case "$out" in
*"Батарея разряжена"*) ok "оповещение о разряде батареи" ;;
*) fail "нет оповещения о батарее: $out" ;;
esac

# батарея зарядилась
printf 'OK ChrgConn=1 ChrgStat=1 VBat=4100 VBus=0 VSys=4200 BatLev=90%%\n' > "$WORK/battery"
out="$(run_events)"
case "$out" in
*"Батарея заряжена"*) ok "оповещение о заряде батареи" ;;
*) fail "нет оповещения о заряде батареи: $out" ;;
esac

# --- 67) LuCI: настройки оповещений ----------------------------------------
if grep -q "tg-events" "$SMSJS" && grep -q "tg-battery-low" "$SMSJS"; then
	ok "на странице SMS есть поля оповещений и порога батареи"
else
	fail "на странице SMS нет полей оповещений и порога батареи"
fi

if grep -q "Notify about changes in LTE, WAN, internet and battery" "$SMSJS" \
   && grep -q "Notify about changes in LTE, WAN, internet and battery" "$PORU" \
   && grep -q "Notify about changes in LTE, WAN, internet and battery" "$POBE"; then
	ok "подписи оповещений переведены (ru/be)"
else
	fail "подписи оповещений не переведены"
fi

echo
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1
