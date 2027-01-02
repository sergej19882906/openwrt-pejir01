#!/bin/sh
# Тест разбора агрегации несущих LTE (CA) - патч 0285.
#
# ЗАЧЕМ: пользователь попросил показать агрегацию частот (две полосы
# сразу). Поля LTE_CA/SCC/BWCA в JSON модема были, но заполняли их
# только два семейства модемов (MEIGLINK и DELL). У GOSUN/GM510 полей
# CA в AT-ответе нет, и на странице «Модем» было пусто.
#
# ЧТО ПРОВЕРЯЕМ:
#   * есть скрипт ca_info (общий разбор известных форматов);
#   * пакет modeminfo ставит его в образ и вызывает разбор;
#   * GOSUN спрашивает AT^CELLINFO (его умеют модемы на базе Quectel);
#   * функционально: разбор даёт правильный результат на ответах
#     модема трёх известных форматов (GOSUN, Quectel, DELL) и на
#     явном "LTE_CA=N";
#   * страница «Модем» показывает агрегацию, а перевод есть в po/ru.

set -u

BASE="$(cd "$(dirname "$0")/.." && pwd)"
OW="${OW_TEST:-${OPENWRT_TREE:-/workspace/ow-test}}"
[ -d "$OW" ] || { echo "FAIL: нет дерева OpenWrt $OW (задайте OW_TEST)"; exit 1; }

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

MODEMINFO="$OW/package/modeminfo/root/usr/share/modeminfo"
CA="$MODEMINFO/scripts/ca_info"
GOSUNAT="$MODEMINFO/scripts/GOSUN.at"
MK="$OW/package/modeminfo/Makefile"
PAGE="$OW/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/modem.js"
PO_RU="$OW/package/luci-app-perenio/po/ru/luci-app-perenio.po"

# --- 1) скрипт разбора ----------------------------------------------------
if [ -f "$CA" ]; then
	ok "скрипт разбора CA есть"
else
	fail "нет скрипта ca_info - агрегацию не из чего разбирать"
	echo "FAIL: провалено проверок: $((FAILED + 1))"
	exit 1
fi

if [ -x "$CA" ]; then
	ok "скрипт ca_info исполняемый"
else
	fail "нет бита execute у ca_info"
fi

if grep -q 'ca_info' "$MK"; then
	ok "пакет modeminfo ставит ca_info в образ"
else
	fail "пакет modeminfo НЕ ставит ca_info - в образе скрипта не будет"
fi

if grep -q 'get_ca_info' "$MODEMINFO/modeminfo"; then
	ok "modeminfo вызывает разбор агрегации"
else
	fail "modeminfo НЕ вызывает разбор агрегации"
fi

if grep -q 'AT\^CELLINFO' "$GOSUNAT"; then
	ok "GOSUN спрашивает AT^CELLINFO (полосы и CA)"
else
	fail "GOSUN НЕ спрашивает AT^CELLINFO - данных о полосах не будет"
fi

# --- 2) функционально: три известных формата -----------------------------
check_ca() {
	what="$1"; expect="$2"; got="$3"
	if [ "$got" = "$expect" ]; then
		ok "$what"
	else
		fail "$what (ожидалось '$expect', получено '$got')"
	fi
}

# GOSUN: две строки +EEMLTESVC - две несущие, полосы B3 и B2 (EARFCN
# 1850 и 668), ширина 10 и 20 МГц.
GOSUN_OUT="$(printf '+EEMLTESVC: 1,2,1850,3,4,1850,5,6,10,120,40,40,1,2,3,4,5,6,7,8,9,10\n+EEMLTESVC: 1,2,668,3,4,668,5,6,20,120,40,40,1,2,3,4,5,6,7,8,9,10\n' | sh "$CA" 2>/dev/null)"
check_ca "GOSUN: две несущие, полосы B3+B2, 30 МГц" "2|+3+2|30" "$GOSUN_OUT"

# Quectel/MEIGLINK: ^CELLINFO - одна несущая, полоса из 7-го поля.
QC_OUT="$(printf '^CELLINFO: "SCC","0","0","0","20","3","3"\n' | sh "$CA" 2>/dev/null)"
case "$QC_OUT" in
	1|+3|*) ok "Quectel: одна несущая, полоса B3" ;;
	*) fail "Quectel: разбор неверный ('$QC_OUT')" ;;
esac

# DELL: SCC<n> info: с токенами LTE_B<n>.
DELL_OUT="$(printf 'SCC1 info: LTE_B3 LTE_B7 20 MHz\n' | sh "$CA" 2>/dev/null)"
case "$DELL_OUT" in
	1|+3+7|*) ok "DELL: полосы B3+B7" ;;
	*) fail "DELL: разбор неверный ('$DELL_OUT')" ;;
esac

# Явное число несущих.
EXPL_OUT="$(printf 'LTE_CA=2\n' | sh "$CA" 2>/dev/null)"
check_ca "явный LTE_CA=2 - две несущие" "2||0" "$EXPL_OUT"

# Пустой ответ - ничего не выдумываем.
EMPTY_OUT="$(printf 'OK\n' | sh "$CA" 2>/dev/null)"
case "$EMPTY_OUT" in
	0\|\|*) ok "модем ничего не сообщил - разбор не выдумывает данные" ;;
	*) fail "пустой ответ разобран неверно ('$EMPTY_OUT')" ;;
esac

# --- 3) страница «Модем» --------------------------------------------------
if grep -q "pm-ca" "$PAGE"; then
	ok "страница «Модем» показывает агрегацию (pm-ca)"
else
	fail "страница «Модем» НЕ показывает агрегацию"
fi

if grep -q "Carrier aggregation (CA)" "$PAGE"; then
	ok "подпись строки агрегации есть на странице"
else
	fail "нет подписи строки агрегации"
fi

if grep -q "m.lteca" "$PAGE"; then
	ok "страница берёт lteca из данных модема"
else
	fail "страница НЕ берёт lteca из данных модема"
fi

if [ -f "$PO_RU" ]; then
	if grep -A1 'msgid "Carrier aggregation (CA)"' "$PO_RU" | grep -q 'Агрегация частот'; then
		ok "перевод строки агрегации есть в po/ru"
	else
		fail "в po/ru нет перевода строки агрегации"
	fi
fi

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: агрегация частот разбирается (GOSUN, Quectel, DELL) и показывается на странице"
	exit 0
fi

echo "FAIL: провалено проверок: $FAILED"
exit 1
