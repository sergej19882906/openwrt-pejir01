#!/bin/sh
# Тест: страница «Модем» не падает, а модем отдаёт оператора и сеть (релиз .79).
#
# Дефекты, которые закрывает тест:
#
#  1) Страница LuCI «Модем» падала с TypeError: Cannot read properties of
#     undefined (reading 'length'). Файл состояния модема в этом случае
#     содержал "{}" (модем не ответил, сборщик записал пустой объект), а
#     JSON.parse("{}") проходит без ошибки - но поля "modem" в нём нет,
#     и обращение к json.modem.length роняло страницу.
#  2) В файле состояния сети (/tmp/pejir-signal) оставались пустые
#     operator= и net=: AT+COPS? без AT+COPS=3,0 отдаёт короткий ответ
#     ("+COPS: 0,2") - без имени оператора и кода активности.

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

MAIN="$DEFAULT_TREE/package/luci-app-modeminfo/htdocs/luci-static/resources/view/modem/main.js"
HW="$DEFAULT_TREE/package/luci-app-modeminfo/htdocs/luci-static/resources/view/modem/hw.js"
MI="$DEFAULT_TREE/package/modeminfo/root/usr/bin/modeminfo"
CACHE="$DEFAULT_TREE/package/modeminfo/root/etc/init.d/pejir-modem-cache"
SIGNAL="$DEFAULT_TREE/package/pejir-lte-base/root/usr/libexec/pejir-signal"

for f in "$MAIN" "$HW" "$MI" "$CACHE" "$SIGNAL"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 1) страница не падает на неполном JSON --------------------------------
# Проверка должна стоять в обоих местах: в опросе (polldata) и в
# render() - именно render() падал на json.modem.length.
_n="$(grep -c "Array.isArray(json.modem)" "$MAIN" 2>/dev/null)"
[ "${_n:-0}" -ge 2 ] \
	&& ok "main.js: неполный JSON не роняет страницу (проверка и в render)" \
	|| fail "main.js: в render() нет проверки json.modem - страница падает с TypeError"

grep -q "Array.isArray(json.modem)" "$HW" \
	&& ok "hw.js: неполный JSON не роняет страницу" \
	|| fail "hw.js: нет проверки json.modem - страница падает с TypeError"

# --- 2) сборщик всегда отдаёт корректный JSON -------------------------------
grep -q '{"modem": \[\]}' "$MI" \
	&& ok "modeminfo: есть запасной пустой список модемов" \
	|| fail "modeminfo: нет запасного ответа - при неудаче получается '{}'"

# jshn (json_load/json_dump) понимает формат "ключ=значение", а не JSON:
# наш вывод он не разбирал вовсе, и наружу уходил "{}".
if grep -q "jshn.sh" "$MI"; then
	fail "modeminfo всё ещё гоняет JSON через jshn - на выходе будет '{}'"
else
	ok "modeminfo отдаёт JSON сборщика напрямую, без jshn"
fi

# Функциональная проверка: подставной сборщик.
WORK2="${PEJIR_MODEMINFO_TEST:-/tmp/pejir-modeminfo-test}"
rm -rf "$WORK2"
mkdir -p "$WORK2"

cat > "$WORK2/good" <<'EOF'
#!/bin/sh
printf '{ "modem" : [ { "device": "GM510", "cops": "MegaFon" } ] }\n'
EOF
cat > "$WORK2/bad" <<'EOF'
#!/bin/sh
printf '{}\n'
EOF
cat > "$WORK2/empty" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$WORK2/good" "$WORK2/bad" "$WORK2/empty"

out="$(PEJIR_MODEMINFO_SRC="$WORK2/good" sh "$MI" 2>/dev/null)"
case "$out" in
*'"cops"'*) ok "modeminfo: данные модема доходят без изменений" ;;
*) fail "modeminfo потерял данные модема: $out" ;;
esac

out="$(PEJIR_MODEMINFO_SRC="$WORK2/bad" sh "$MI" 2>/dev/null)"
case "$out" in
*'"modem"'*) ok "modeminfo: вместо '{}' отдаётся корректный пустой список" ;;
*) fail "modeminfo отдал '$out' вместо корректного JSON" ;;
esac

out="$(PEJIR_MODEMINFO_SRC="$WORK2/empty" sh "$MI" 2>/dev/null)"
case "$out" in
*'"modem"'*) ok "modeminfo: при пустом ответе отдаётся корректный JSON" ;;
*) fail "modeminfo при пустом ответе отдал '$out'" ;;
esac

# --- 3) демон не записывает неполный JSON -----------------------------------
grep -q "неполный JSON" "$CACHE" \
	&& ok "pejir-modem-cache: неполный JSON отбраковывается" \
	|| fail "pejir-modem-cache: записывает любой ответ, даже '{}'"

# Функциональная проверка: сборщик с подставным modeminfo не должен
# записать "{}" в файл состояния.
WORK="${PEJIR_MODEM_JSON_TEST:-/tmp/pejir-modem-json-test}"
rm -rf "$WORK"
mkdir -p "$WORK"

cat > "$WORK/modeminfo" <<'EOF'
#!/bin/sh
echo '{}'
EOF
chmod +x "$WORK/modeminfo"

printf '{"modem":[{"device":"старые данные"}]}\n' > "$WORK/state.json"

PEJIR_MODEM_STATE="$WORK/state.json" \
PEJIR_MODEMINFO_BIN="$WORK/modeminfo" \
PEJIR_MODEM_LOCK="$WORK/lock" \
PEJIR_SIGNAL_LOCK="$WORK/nolock" \
PEJIR_SMS_OUTBOX="$WORK/outbox" \
PEJIR_MODEM_SELF="$CACHE" \
	sh "$CACHE" collect >/dev/null 2>&1

if grep -q '"modem": *\[\]' "$WORK/state.json" 2>/dev/null; then
	fail "сборщик записал пустой объект вместо прежних данных"
elif grep -q "старые данные" "$WORK/state.json" 2>/dev/null; then
	ok "сборщик сохранил прежние данные, а не записал '{}'"
else
	fail "файл состояния неожиданно изменился: $(cat "$WORK/state.json" 2>/dev/null)"
fi

# --- 4) оператор и тип сети читаются в расширенном формате -----------------
grep -q 'AT+COPS=3,0' "$SIGNAL" \
	&& ok "pejir-signal: сначала включает расширенный формат COPS" \
	|| fail "pejir-signal: читает AT+COPS? без AT+COPS=3,0 - оператор и сеть пустые"

# Расширенный формат включается ДО запроса COPS - иначе модем отдаёт
# короткий ответ без имени оператора.
_n="$(grep -n "AT+COPS=3,0" "$SIGNAL" | head -1 | cut -d: -f1)"
_m="$(grep -n "AT+COPS?" "$SIGNAL" | head -1 | cut -d: -f1)"
if [ -n "$_n" ] && [ -n "$_m" ] && [ "$_n" -lt "$_m" ]; then
	ok "pejir-signal: расширенный формат COPS включается до запроса"
else
	fail "pejir-signal: сначала читается COPS?, и только потом (или вообще) - AT+COPS=3,0"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
