#!/bin/sh
# Тест: страница модема не "подтупливает" - данные появляются сразу,
# а DOM не пересобирается на каждом тике опроса.
#
# Дефект, который закрывает тест (релиз .85):
#   Опрос страницы регистрировался через poll.add() на этапе загрузки
#   модуля (свойство polldata объекта view) - то есть до render().
#   Из-за этого:
#     * первая выборка откладывалась до ближайшего тика общего
#       счётчика - страница несколько секунд стояла с "--";
#     * каждая перерисовка полностью пересобирала содержимое ячеек
#       (innerHTML заново, вместе с новым <img> значка сигнала), а
#       полосы получали animationDirection='reverse' - в теме Argon
#       анимации у полосы нет, поэтому он только её перезапускал.
#   Итог: страница "подтупливала", значок сигнала перезапрашивался из
#   браузера каждые пять секунд.
#
# Что проверяется:
#   1) poll.add() вызывается внутри render(), а не при загрузке модуля;
#   2) данные применяются сразу, до первого тика опроса;
#   3) интервал опроса явный и не меньше 10 секунд;
#   4) ячейки обновляются только при изменении значения (кэш показанного);
#   5) полосы сигнала не перезапускают анимацию (нет animationDirection).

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

MODEM_DIR="$DEFAULT_TREE/package/luci-app-modeminfo/htdocs/luci-static/resources"
MAIN="$MODEM_DIR/view/modem/main.js"
HW="$MODEM_DIR/view/modem/hw.js"

for f in "$MAIN" "$HW"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

check_page() {
	f="$1"
	name="$(basename "$f")"

	# --- 1) никаких "polldata" ---------------------------------------------
	if grep -q "polldata" "$f"; then
		fail "$name: опрос зарегистрирован через polldata (до render()) - данные появятся с задержкой"
	else
		ok "$name: свойства polldata нет"
	fi

	# --- 2) poll.add() внутри render() -------------------------------------
	rline="$(grep -n "render: function" "$f" | head -1 | cut -d: -f1)"
	pline="$(grep -n "poll.add(" "$f" | head -1 | cut -d: -f1)"
	if [ -z "$rline" ] || [ -z "$pline" ]; then
		fail "$name: не найдены render() или poll.add()"
	elif [ "$pline" -gt "$rline" ]; then
		ok "$name: опрос регистрируется внутри render() (строка $pline > $rline)"
	else
		fail "$name: poll.add() (строка $pline) раньше render() (строка $rline)"
	fi

	# --- 3) данные применяются сразу, до ожидания тика --------------------
	aline="$(grep -n "applyModemData(" "$f" | grep -v "function applyModemData" | head -1 | cut -d: -f1)"
	if [ -z "$aline" ]; then
		fail "$name: данные не применяются сразу после отрисовки"
	elif [ -n "$pline" ] && [ "$aline" -lt "$pline" ]; then
		ok "$name: данные применяются сразу (строка $aline < $pline)"
	else
		fail "$name: данные применяются только на тике опроса"
	fi

	# --- 4) интервал опроса явный и не меньше 10 секунд --------------------
	ival="$(grep -o "MODEM_POLL_INTERVAL[[:space:]]*=[[:space:]]*[0-9]\+" "$f" | head -1 | grep -o "[0-9]\+$")"
	if [ -z "$ival" ]; then
		fail "$name: нет явного интервала опроса (MODEM_POLL_INTERVAL)"
	elif [ "$ival" -lt 10 ]; then
		fail "$name: интервал опроса $ival с - слишком часто, страница будет дёргаться"
	else
		ok "$name: интервал опроса $ival с"
	fi

	# --- 5) ячейки обновляются только при изменении значения --------------
	if grep -q "shown\[" "$f"; then
		ok "$name: значения ячеек сравниваются с предыдущими (DOM не пересобирается зря)"
	else
		fail "$name: ячейки перерисовываются целиком на каждом тике"
	fi

	# --- 6) опрос снимается при уходе со страницы -------------------------
	if grep -q "poll.remove(" "$f"; then
		ok "$name: опрос снимается при уходе со страницы"
	else
		fail "$name: опрос не снимается при уходе со страницы"
	fi
}

check_page "$MAIN"
check_page "$HW"

# --- 7) полосы сигнала не перезапускают анимацию ---------------------------
if grep -q "animationDirection" "$MAIN"; then
	fail "main.js: полосы получают animationDirection - анимация перезапускается на каждом тике"
else
	ok "main.js: полосы сигнала не перезапускают анимацию"
fi

echo
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1
