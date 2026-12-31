#!/bin/sh
# Тест: страница «Модем» показывает внешние IPv4/IPv6, выданные модему оператором.
#
# ЧТО ЛОВИТ:
#   1) Сборщик /usr/share/modeminfo/modeminfo не умеет разбирать ответы
#      AT+CGPADDR / AT+CGIPADDR, поэтому в JSON нет полей ext_ipv4 /
#      ext_ipv6. На странице «Модем» показывается только внутренний адрес
#      LTE-интерфейса (192.168.0.100, его выдал модем по DHCP) - по нему
#      нельзя понять, какой адрес открыт наружу: публичный IPv4 или CGNAT,
#      и выдан ли оператором IPv6.
#   2) В блоке «Состояние» стоит подпись «Подключение» (msgid Connection).
#   3) Вкладка с настройками подключения называется «Подключение» вместо
#      «Настройки LTE».
#
# На старом дереве тест падает: в JSON нет ext_ipv4/ext_ipv6, на странице
# нет pm-ext-ipv4/pm-ext-ipv6, а msgid Connection ещё на месте.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_PKG="$OW_TEST/package/modeminfo"
	[ -d "$DEFAULT_PKG" ] || { echo "FAIL: нет $DEFAULT_PKG"; exit 1; }
else
	DEFAULT_PKG="/workspace/ow-test/package/modeminfo"
	[ -d "$DEFAULT_PKG" ] || { echo "FAIL: нет $DEFAULT_PKG (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi
PKG="${PEJIR_PKG:-$DEFAULT_PKG}"
LUCI="${PEJIR_LUCI:-$DEFAULT_PKG/../luci-app-perenio}"

DISPATCH="$PKG/root/usr/share/modeminfo/modeminfo"
GOSUN_AT="$PKG/root/usr/share/modeminfo/scripts/GOSUN.at"
GENERIC_AT="$PKG/root/usr/share/modeminfo/scripts/GENERIC.at"
PAGE="$LUCI/htdocs/luci-static/resources/view/perenio/modem.js"
PO_RU="$LUCI/po/ru/luci-app-perenio.po"
PO_BE="$LUCI/po/be/luci-app-perenio.po"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

for f in "$DISPATCH" "$GOSUN_AT" "$GENERIC_AT" "$PAGE" "$PO_RU" "$PO_BE"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 1) AT-команды, спрашивающие адреса оператора ------------------------
for cmd in "AT+CGPADDR" "AT+CGCONTRDP" "AT+CGIPADDR"; do
	if grep -qF "$cmd" "$GOSUN_AT"; then
		ok "GOSUN.at: есть команда $cmd"
	else
		fail "GOSUN.at: нет команды $cmd - адреса оператора не спросить"
	fi

	if grep -qF "$cmd" "$GENERIC_AT"; then
		ok "GENERIC.at: есть команда $cmd"
	else
		fail "GENERIC.at: нет команды $cmd"
	fi
done

# --- 2) сборщик умеет разбирать ответы ------------------------------------
if grep -q 'get_ext_ips' "$DISPATCH"; then
	ok "сборщик: есть функция get_ext_ips"
else
	fail "сборщик: нет функции get_ext_ips - ответы AT не разбираются"
fi

if grep -q '"ext_ipv4"' "$DISPATCH" && grep -q '"ext_ipv6"' "$DISPATCH"; then
	ok "сборщик: в JSON есть поля ext_ipv4 и ext_ipv6"
else
	fail "сборщик: в JSON нет полей ext_ipv4/ext_ipv6"
fi

# --- 3) сквозной прогон сборщика на моках ---------------------------------
# Модем отвечает на AT+CGPADDR / AT+CGIPADDR - сборщик обязан вытащить
# из ответа адреса и положить их в JSON.
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

mkdir -p "$T/usr/share/modeminfo/scripts" "$T/usr/share/libubox" "$T/usr/bin" "$T/bin"

cp "$PKG/root/usr/share/modeminfo/modeminfo" "$T/usr/share/modeminfo/"
cp "$PKG/root/usr/share/modeminfo/modem.list" "$T/usr/share/modeminfo/"
cp "$PKG/root/usr/share/modeminfo/scripts/"* "$T/usr/share/modeminfo/scripts/" 2>/dev/null
cp "$PKG/root/usr/bin/modeminfo" "$T/usr/bin/modeminfo"

for f in "$T/usr/bin/modeminfo" "$T/usr/share/modeminfo/modeminfo" \
         "$T/usr/share/modeminfo/scripts/modeminfo"; do
	[ -f "$f" ] || continue
	sed -i "s#/usr/share/modeminfo#$T/usr/share/modeminfo#g; s#/usr/share/libubox/jshn.sh#$T/usr/share/libubox/jshn.sh#g" "$f"
	sed -i "1s#.*#!/bin/bash#" "$f"
done

cat > "$T/usr/share/libubox/jshn.sh" <<'JSHN'
json_load() { JSON_IN="$1"; }
json_dump() { printf '%s\n' "$JSON_IN"; }
JSHN

cat > "$T/bin/uci" <<'UCI'
#!/bin/sh
[ "$1" = "-q" ] && shift
cmd="$1"; shift
case "$cmd" in
	show)  cat "$MOCK_UCI_SHOW"; exit 0 ;;
	get)   opt="${1##*.}"
	       case "$opt" in
		device) echo "$MOCK_DEVICE" ;;
		*) echo "" ;;
	       esac
	       exit 0 ;;
esac
exit 0
UCI

cat > "$T/bin/ubus" <<'UBUS'
#!/bin/sh
cat "$MOCK_UBUS_JSON" 2>/dev/null
exit 0
UBUS

cat > "$T/bin/jsonfilter" <<'JF'
#!/bin/sh
expr=""
while [ $# -gt 0 ]; do
	case "$1" in
		-e) expr="$2"; shift 2 ;;
		*) shift ;;
	esac
done
case "$expr" in
	*ipv4-address*address*)
		sed -n 's/.*"address": *"\([0-9.]*\)".*/\1/p' "$MOCK_UBUS_JSON" 2>/dev/null | head -1
		;;
esac
exit 0
JF

cat > "$T/bin/atinout" <<'ATINOUT'
#!/bin/sh
cat <<'EOF'
OK
+COPS: 0,1,"MTS RUS",7
+CSQ: 16,99
+CGPADDR: 1,"10.55.12.34"
+CGIPADDR: 1,"2a00:1450:4001:80f::1"
EOF
ATINOUT

chmod +x "$T/bin/uci" "$T/bin/atinout" "$T/bin/ubus" "$T/bin/jsonfilter"

cat > "$T/show.txt" <<EOF
modeminfo.general=general
modeminfo.general.index='1'
modeminfo.general.decimail='1'
modeminfo.general.delay='0'
modeminfo.modeminfo=modeminfo
modeminfo.modeminfo.device='/dev/ttyUSB2'
EOF

cat > "$T/ubus.json" <<'UBUSJSON'
{"interface":"lte","up":true,"ipv4-address":[{"address":"192.168.0.100","mask":24}]}
UBUSJSON

OUT=$(MOCK_UCI_SHOW="$T/show.txt" MOCK_DEVICE="/dev/ttyUSB2" MOCK_UBUS_JSON="$T/ubus.json" \
	PATH="$T/bin:$PATH" bash "$T/usr/bin/modeminfo" 2>/dev/null)

if printf '%s' "$OUT" | grep -q '"ext_ipv4": *"10.55.12.34"'; then
	ok "сборщик: IPv4 из AT+CGPADDR попал в JSON"
else
	fail "сборщик: IPv4 из AT+CGPADDR не попал в JSON: $OUT"
fi

if printf '%s' "$OUT" | grep -q '"ext_ipv6": *"2a00:1450:4001:80f::1"'; then
	ok "сборщик: IPv6 из AT+CGIPADDR попал в JSON"
else
	fail "сборщик: IPv6 из AT+CGIPADDR не попал в JSON: $OUT"
fi

if printf '%s' "$OUT" | grep -q '"ip": *"192.168.0.100"'; then
	ok "сборщик: внутренний адрес LTE-интерфейса на месте"
else
	fail "сборщик: пропал внутренний адрес LTE-интерфейса: $OUT"
fi

# --- 4) страница ----------------------------------------------------------
for id in pm-ext-ipv4 pm-ext-ipv6; do
	grep -q "'$id'" "$PAGE" \
		&& ok "страница: есть элемент $id" \
		|| fail "страница: нет элемента $id"
done

if grep -q "pm-ext-ipv4" "$PAGE" && grep -q "m.ext_ipv4" "$PAGE"; then
	ok "страница: значение подставляется из JSON (ext_ipv4)"
else
	fail "страница: нет подстановки ext_ipv4 из JSON"
fi

if grep -q "m.ext_ipv6" "$PAGE"; then
	ok "страница: значение подставляется из JSON (ext_ipv6)"
else
	fail "страница: нет подстановки ext_ipv6 из JSON"
fi

# Слово «Подключение» убрано и из подписи, и из названия вкладки.
if grep -q "_('Connection')" "$PAGE"; then
	fail "страница: на странице остался msgid Connection - слово «Подключение» не убрано"
	grep -n "_('Connection')" "$PAGE" | sed 's/^/     /'
else
	ok "страница: msgid Connection убран (слово «Подключение» не показывается)"
fi

if grep -q "_('LTE settings')" "$PAGE"; then
	ok "страница: вкладка подключения называется «Настройки LTE»"
else
	fail "страница: вкладка подключения не переименована в «Настройки LTE»"
fi

# --- 5) переводы ----------------------------------------------------------
for PO in "$PO_RU" "$PO_BE"; do
	tag="$(basename "$(dirname "$PO")")"
	for m in "External IPv4" "External IPv6" "Local IP" "LTE settings"; do
		if grep -q "^msgid \"$m\"$" "$PO"; then
			ok "перевод есть: $m ($tag)"
		else
			fail "нет перевода: $m ($tag)"
		fi
	done

	if grep -q "^msgid \"Connection\"$" "$PO"; then
		fail "в каталоге $tag остался неиспользуемый msgid Connection"
	else
		ok "в каталоге $tag msgid Connection удалён"
	fi
done

echo ""
if [ "$FAILED" -eq 0 ]; then
	echo "Все тесты внешних IP пройдены"
	exit 0
fi
echo "Провалено тестов: $FAILED"
exit 1
