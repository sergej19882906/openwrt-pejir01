#!/bin/sh
# Тест: состояние сервиса SMS перенесено на вкладку «Диагностика»
# страницы «Модем», а со страницы SMS убраны упоминания USSD и
# Telegram-бота (патч 0262).
#
# До патча 0262 на странице SMS была карточка «Service state» (AT-порты,
# порт из smsd.conf, состояние очереди, журнал smsd, память модема) и
# две карточки-указателя: «USSD request» и «Telegram bridge».
# Тест падает на дереве без патча 0262.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE"; exit 1; }
else
	TREE="/workspace/ow-test"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE (задайте OW_TEST)"; exit 1; }
fi

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

BASE="$TREE/package/luci-app-perenio"
PAGE="$BASE/htdocs/luci-static/resources/view/perenio/modem.js"
SMS="$BASE/htdocs/luci-static/resources/view/perenio/sms.js"
PO_RU="$BASE/po/ru/luci-app-perenio.po"
PO_BE="$BASE/po/be/luci-app-perenio.po"

for f in "$PAGE" "$SMS"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 1) страница SMS: упоминаний USSD и Telegram больше нет ----------------
if grep -q 'USSD' "$SMS"; then
	fail "на странице SMS остались упоминания USSD"
	grep -n 'USSD' "$SMS" | sed 's/^/     /'
else
	ok "на странице SMS упоминаний USSD нет"
fi

if grep -qi 'telegram' "$SMS"; then
	fail "на странице SMS остались упоминания Telegram-бота"
	grep -ni 'telegram' "$SMS" | sed 's/^/     /'
else
	ok "на странице SMS упоминаний Telegram-бота нет"
fi

if grep -q 'perenio-tg' "$SMS"; then
	fail "страница SMS всё ещё ссылается на страницу Telegram-бота"
else
	ok "страница SMS не ссылается на страницу Telegram-бота"
fi

# --- 2) карточка «Service state» убрана со страницы SMS --------------------
for id in sms-ports sms-device sms-state sms-log sms-modem-mem-out; do
	if grep -q "'$id'" "$SMS"; then
		fail "на странице SMS остался блок состояния сервиса ($id)"
	else
		ok "состояние сервиса со страницы SMS убрано ($id)"
	fi
done

# Пилюля в шапке страницы SMS осталась: она показывает, работает ли smsd.
grep -q "sms-svc" "$SMS" \
	&& ok "пилюля состояния smsd в шапке SMS осталась" \
	|| fail "в шапке SMS нет пилюли состояния smsd"

grep -q "running (smsd)" "$SMS" \
	&& ok "пилюля показывает running (smsd)" \
	|| fail "пилюля не показывает running (smsd)"

# --- 3) блок состояния сервиса на вкладке «Диагностика» --------------------
for id in pm-sms-svc pm-sms-ports pm-sms-device pm-sms-state pm-sms-log pm-sms-mem-out; do
	grep -q "'$id'" "$PAGE" \
		&& ok "в блоке состояния сервиса есть $id" \
		|| fail "в блоке состояния сервиса нет $id"
done

grep -q "readSmsServiceState" "$PAGE" \
	&& ok "страница читает состояние сервиса (readSmsServiceState)" \
	|| fail "в странице нет readSmsServiceState"

grep -q "pejir-sms-ctl" "$PAGE" \
	&& ok "состояние сервиса читается через helper pejir-sms-ctl" \
	|| fail "в странице нет helper pejir-sms-ctl"

grep -q "pejir-modem-sms-clean" "$PAGE" \
	&& ok "есть кнопки памяти модема (pejir-modem-sms-clean)" \
	|| fail "в странице нет helper pejir-modem-sms-clean"

grep -q "_('Service state')" "$PAGE" \
	&& ok "есть заголовок «Service state»" \
	|| fail "нет заголовка «Service state»"

# Блок состояния должен быть именно внутри панели «Диагностика».
if python3 - "$PAGE" <<'PY'
import sys

s = open(sys.argv[1], encoding='utf-8').read()
start = s.find("'class': 'pm-panel', 'id': 'pm-diag'")

if start < 0:
	print("  не нашёл панель pm-diag")
	sys.exit(1)

# Панель заканчивается вызовом root.appendChild( ... ]));
end = s.find("]));", start)

if end < 0:
	print("  не нашёл конец панели pm-diag")
	sys.exit(1)

panel = s[start:end]

for needle in ("'id': 'pm-sms-svc'", "_('Service state')", "'id': 'pm-sms-log'"):
	if needle not in panel:
		print("  в панели pm-diag нет %s" % needle)
		sys.exit(1)

sys.exit(0)
PY
then
	ok "блок состояния сервиса находится внутри вкладки «Диагностика»"
else
	fail "блок состояния сервиса не в панели «Диагностика»"
fi

# --- 4) состояние обновляется при открытии вкладки ------------------------
if grep -q "id == 'pm-diag'" "$PAGE"; then
	ok "вкладка «Диагностика» обновляет состояние сервиса"
else
	fail "вкладка «Диагностика» не обновляет состояние сервиса"
fi

# --- 5) переводы ------------------------------------------------------------
NEW_MSG="The state of the SMS service (smsd): the AT ports, the port from smsd.conf, the queue, the journal and the memory of the modem."

for PO in "$PO_RU" "$PO_BE"; do
	if [ ! -f "$PO" ]; then
		fail "нет файла переводов $PO"
		continue
	fi

	grep -qF "msgid \"$NEW_MSG\"" "$PO" \
		&& ok "перевод есть: состояние сервиса SMS ($(basename "$(dirname "$PO")"))" \
		|| fail "нет перевода: состояние сервиса SMS ($(basename "$(dirname "$PO")"))"

	for s in "USSD requests are moved to the USSD tab of the Modem page - the operator answers are shown there." \
	         "Telegram bot settings" \
	         "The bot token, chat ID and notification settings are on the Telegram bot page."; do
		if grep -qF "msgid \"$s\"" "$PO"; then
			fail "в каталоге остался неиспользуемый msgid: $s"
		else
			ok "неиспользуемый msgid убран: $s"
		fi
	done
done

# --- 6) синтаксис страниц --------------------------------------------------
if command -v node >/dev/null 2>&1; then
	node --check "$PAGE" >/dev/null 2>&1 \
		&& ok "синтаксис modem.js в порядке" \
		|| fail "синтаксис modem.js сломан"

	node --check "$SMS" >/dev/null 2>&1 \
		&& ok "синтаксис sms.js в порядке" \
		|| fail "синтаксис sms.js сломан"
fi

# --- итого ------------------------------------------------------------------
if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты переноса состояния сервиса SMS пройдены"
exit 0
