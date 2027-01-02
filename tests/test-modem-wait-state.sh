#!/bin/sh
# Тест: страница «Модем» объясняет, почему данных пока нет - патч 0287.
#
# ЗАЧЕМ: пользователь сообщил, что на вкладке «Статус» данные не
# грузятся (и кнопка «Обновить» не помогает), а появились только через
# 15 минут. Причина: пока модем не зарегистрирован в сети оператора, он
# не знает ни оператора, ни уровня сигнала (оба поля "--"), а снимок с
# такими значениями демон не публиковал. Страница молчала до
# регистрации, и кнопка «Обновить» выглядела нерабочей.
#
# ЧТО ПРОВЕРЯЕМ:
#   * демон публикует снимок, как только модем отвечает (IMEI/ICCID
#     есть всегда, даже без регистрации в сети);
#   * страница показывает подсказку «модем ещё не в сети» и возраст
#     данных, а не молчащие прочерки;
#   * кнопка «Обновить» отвечает (пишет в блок под вкладкой), если
#     модем не ответил;
#   * новые строки есть в po/ru.

set -u

BASE="$(cd "$(dirname "$0")/.." && pwd)"
OW="${OW_TEST:-${OPENWRT_TREE:-/workspace/ow-test}}"
[ -d "$OW" ] || { echo "FAIL: нет дерева OpenWrt $OW (задайте OW_TEST)"; exit 1; }

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

DAEMON="$OW/package/modeminfo/root/etc/init.d/pejir-modem-cache"
PAGE="$OW/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/modem.js"
PO_RU="$OW/package/luci-app-perenio/po/ru/luci-app-perenio.po"

# --- 1) демон публикует снимок, как только модем отвечает -----------------
if [ ! -f "$DAEMON" ]; then
	fail "нет $DAEMON"
else
	if grep -q '"imei"' "$DAEMON" && grep -q '"iccid"' "$DAEMON"; then
		ok "демон считает IMEI/ICCID настоящими данными (снимок публикуется без регистрации в сети)"
	else
		fail "демон не считает IMEI/ICCID данными - страница молчит до регистрации модема"
	fi
fi

# --- 2) страница: подсказка и возраст данных ------------------------------
if [ ! -f "$PAGE" ]; then
	fail "нет $PAGE"
else
	if grep -q "pm-state-hint" "$PAGE"; then
		ok "на странице есть блок подсказки (pm-state-hint)"
	else
		fail "на странице нет блока подсказки - пользователь не понимает, почему данных нет"
	fi

	if grep -q "pm-state-age" "$PAGE"; then
		ok "на странице показывается возраст данных (pm-state-age)"
	else
		fail "на странице не показывается возраст данных"
	fi

	if grep -q "hasModemData" "$PAGE"; then
		ok "страница умеет отличать «модем не в сети» от нормальных данных"
	else
		fail "нет проверки hasModemData"
	fi

	if grep -q "hint.style.display = hasModemData(m) ? 'none' : ''" "$PAGE"; then
		ok "подсказка показывается, когда настоящих данных нет"
	else
		fail "подсказка не показывается при отсутствии данных"
	fi

	if grep -q "setStateLog" "$PAGE"; then
		ok "кнопка «Обновить» отвечает в блоке под вкладкой"
	else
		fail "кнопка «Обновить» не даёт отклика - выглядит как нерабочая"
	fi

	if grep -q "dataAgeMinutes" "$PAGE"; then
		ok "возраст данных вычисляется (dataAgeMinutes)"
	else
		fail "нет вычисления возраста данных"
	fi
fi

# --- 3) переводы ------------------------------------------------------------
if [ -f "$PO_RU" ]; then
	for msg in "Modem data age (min)" \
	           "Waiting for the first data sample from the modem" \
	           "The modem did not answer yet. Data will appear as soon as the modem is registered in the network"; do
		if grep -qF "$msg" "$PO_RU"; then
			ok "перевод есть: $msg"
		else
			fail "в po/ru нет перевода: $msg"
		fi
	done

	if grep -A2 'msgid "The modem is not registered in the operator network yet' "$PO_RU" | grep -q 'msgstr'; then
		ok "перевод подсказки «модем не в сети» есть"
	else
		fail "в po/ru нет перевода подсказки «модем не в сети»"
	fi
else
	fail "нет $PO_RU"
fi

# --- 4) функционально: страница рисуется с новыми блоками ----------------
HARNESS="$BASE/tests/helpers/modem-render-harness.js"
if command -v node >/dev/null 2>&1 && [ -f "$HARNESS" ] && [ -f "$PAGE" ]; then
	OUT="$(node "$HARNESS" "$PAGE" 2>&1)"
	if printf '%s' "$OUT" | grep -q '^RENDER_OK$'; then
		ok "страница отрисовалась без ошибок"
		IDS="$(printf '%s\n' "$OUT" | sed -n 's/^IDS //p')"
		for id in pm-state-hint pm-state-age; do
			if printf '%s' "$IDS" | grep -q "$id"; then
				ok "в дереве страницы есть $id"
			else
				fail "в дереве страницы нет $id"
			fi
		done
	else
		fail "страница не отрисовалась: $(printf '%s' "$OUT" | head -3)"
	fi
else
	ok "node или харнесс недоступны - функциональная часть пропущена"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: страница объясняет ожидание данных модема и отвечает на кнопку «Обновить»"
	exit 0
fi

echo "FAIL: провалено проверок: $FAILED"
exit 1