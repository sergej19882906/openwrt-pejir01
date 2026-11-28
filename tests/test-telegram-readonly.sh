#!/bin/sh
# Тест: расширенный Telegram-мост без ложных отказов (релиз .78).
#
# Дефекты, которые закрывает тест:
#
#  1) /wifi status и /lte status - команды только для чтения, но код
#     требовался для всей группы: пользователь получал "Нужен защитный
#     код" на безобидный запрос состояния.
#  2) pejir-sys wifi status печатал строки только если в конфиге есть
#     опция "disabled" (в стоковом конфиге её нет) - в чат уходило
#     "готово" вместо состояния Wi-Fi.
#  3) pejir-sys lte status брал имя интерфейса из network.lte.ifname,
#     а при DHCP его там нет (есть network.lte.device = eth1), и
#     состояние показывалось "не поднят" при работающем интернете.
#  4) одна команда могла получить два ответа (два экземпляра моста или
#     несохранённое смещение Telegram).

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

TG="$DEFAULT_TREE/package/pejir-telegram/root/usr/libexec/pejir-tg"
SYS="$DEFAULT_TREE/package/pejir-telegram/root/usr/libexec/pejir-sys"

[ -f "$TG" ] || { echo "FAIL: нет файла $TG"; exit 1; }
[ -f "$SYS" ] || { echo "FAIL: нет файла $SYS"; exit 1; }

sh -n "$TG" 2>/dev/null || fail "синтаксис pejir-tg"
sh -n "$SYS" 2>/dev/null || fail "синтаксис pejir-sys"

# --- 1) команды только для чтения идут без кода ----------------------------
grep -q "tg_readonly()" "$TG" \
	&& ok "в мосте есть функция tg_readonly" \
	|| fail "в мосте нет функции tg_readonly - чтение требует кода"

if grep -q 'tg_readonly "$_cmd" wifi status' "$TG"; then
	ok "/wifi status - без защитного кода"
else
	fail "/wifi status требует защитный код (надо читать состояние без кода)"
fi

if grep -q 'tg_readonly "$_cmd" lte status' "$TG"; then
	ok "/lte status - без защитного кода"
else
	fail "/lte status требует защитный код (надо читать состояние без кода)"
fi

# Функциональная проверка tg_readonly: вытащим её из моста и позовём.
FUNC="${PEJIR_TG_RO_TEST:-/tmp/pejir-tg-readonly-func.sh}"
sed -n '/^tg_readonly() {/,/^}/p' "$TG" > "$FUNC"
if [ -s "$FUNC" ]; then
	. "$FUNC"

	tg_readonly "/wifi status" wifi status \
		&& ok "tg_readonly: /wifi status - читает" \
		|| fail "tg_readonly: /wifi status не признан читающим"

	tg_readonly "/wifi status Ax3146555a" wifi status \
		&& ok "tg_readonly: /wifi status с кодом - читает" \
		|| fail "tg_readonly: /wifi status с кодом не признан читающим"

	tg_readonly "/wifi radio radio0 off" wifi status \
		&& fail "tg_readonly: /wifi radio принят за читающий (нужен код)" \
		|| ok "tg_readonly: /wifi radio требует кода"

	tg_readonly "/wifi ssid MyHome off" wifi status \
		&& fail "tg_readonly: /wifi ssid принят за читающий (нужен код)" \
		|| ok "tg_readonly: /wifi ssid требует кода"

	tg_readonly "/lte status" lte status \
		&& ok "tg_readonly: /lte status - читает" \
		|| fail "tg_readonly: /lte status не признан читающим"

	tg_readonly "/lte apn internet" lte status \
		&& fail "tg_readonly: /lte apn принят за читающий (нужен код)" \
		|| ok "tg_readonly: /lte apn требует кода"

	tg_readonly "/lte restart" lte status \
		&& fail "tg_readonly: /lte restart принят за читающий (нужен код)" \
		|| ok "tg_readonly: /lte restart требует кода"
else
	fail "не удалось вытащить функцию tg_readonly из моста"
fi

# --- 2) wifi status печатает состояние всегда ------------------------------
WIFI="${PEJIR_TG_WIFI_TEST:-/tmp/pejir-tg-wifi-test}"
rm -rf "$WIFI"
mkdir -p "$WIFI"

cat > "$WIFI/uci.conf" <<'EOF'
wireless.radio0=wifi-device
wireless.radio0.channel='11'
wireless.@wifi-iface[0]=wifi-iface
wireless.@wifi-iface[0].device='radio0'
wireless.@wifi-iface[0].network='lan'
wireless.@wifi-iface[0].ssid='MyHome'
EOF

cat > "$WIFI/uci" <<EOF
#!/bin/sh
cat "$WIFI/uci.conf"
EOF
chmod +x "$WIFI/uci"

out="$(PEJIR_SYS_WIRELESS="$WIFI/uci.conf" PEJIR_SYS_UCI="$WIFI/uci" \
	sh "$SYS" wifi status 2>/dev/null)"

if printf '%s' "$out" | grep -q "радио radio0"; then
	ok "wifi status печатает радиомодуль даже без опции disabled"
else
	fail "wifi status молчит, если в конфиге нет опции disabled (в чат уходит 'готово')"
fi

if printf '%s' "$out" | grep -q "сеть MyHome"; then
	ok "wifi status печатает сеть (SSID)"
else
	fail "wifi status не печатает сеть по SSID"
fi

# --- 3) lte status берёт настоящий интерфейс -------------------------------
LTE="${PEJIR_TG_LTE_TEST:-/tmp/pejir-tg-lte-test}"
rm -rf "$LTE"
mkdir -p "$LTE"

cat > "$LTE/ubus" <<'EOF'
#!/bin/sh
printf '{"up":true,"l3_device":"eth1","device":"eth1","proto":"dhcp"}\n'
EOF
chmod +x "$LTE/ubus"

cat > "$LTE/uci" <<'EOF'
#!/bin/sh
case "$*" in
*network.lte.apn*) echo internet ;;
*network.lte.device*) echo eth1 ;;
*network.lte.ifname*) ;;
esac
EOF
chmod +x "$LTE/uci"

out="$(PATH="$LTE:$PATH" PEJIR_SYS_UCI="$LTE/uci" sh "$SYS" lte status 2>/dev/null)"

if printf '%s' "$out" | grep -q "интерфейс: eth1"; then
	ok "lte status показывает настоящий интерфейс (l3_device из netifd)"
else
	fail "lte status не показывает интерфейс (ищет несуществующий network.lte.ifname)"
fi

if printf '%s' "$out" | grep -q "состояние: поднят"; then
	ok "lte status показывает состояние 'поднят' при работающем интерфейсе"
else
	fail "lte status показывает 'не поднят' при работающем интернете"
fi

# --- 4) одна команда - один ответ ------------------------------------------
grep -q "cmd_seen_has()" "$TG" \
	&& ok "в мосте есть проверка 'команда уже обработана'" \
	|| fail "в мосте нет защиты от повторной обработки команды"

if grep -q 'cmd_seen_has "$_uid" && continue' "$TG"; then
	ok "повторная команда пропускается"
else
	fail "повторная команда не пропускается (бот отвечает дважды)"
fi

grep -q "cmd_seen_add()" "$TG" \
	&& ok "в мосте есть запись обработанных команд" \
	|| fail "в мосте нет записи обработанных команд"

if grep -q "flock -n 8" "$TG"; then
	ok "мост защищён от второго экземпляра (flock)"
else
	fail "мост может работать в двух экземплярах (на команду придёт два ответа)"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
