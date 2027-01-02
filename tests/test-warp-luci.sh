#!/bin/sh
# Тест: страница WARP в LuCI - патч 0288.
#
# ЗАЧЕМ: пользователь спросил, можно ли настроить WARP из веб-интерфейса.
# Раньше это было только командами в консоли. Теперь есть страница
# "Сеть -> Cloudflare WARP": состояние туннеля, переключатель вкл/выкл,
# кнопка регистрации аккаунта и хвост журнала.
#
# ЧТО ПРОВЕРЯЕМ:
#   * страница warp.js есть, синтаксически корректна и рисуется;
#   * в меню LuCI есть пункт с этой страницей;
#   * в ACL есть гранты на запуск pejir-warp-control (rpcd требует
#     грант по конкретному пути файла и его аргументам);
#   * helper умеет регистрацию в фоне и отдаёт журнал;
#   * переводы новых строк есть в po/ru.

set -u

BASE="$(cd "$(dirname "$0")/.." && pwd)"
OW="${OW_TEST:-${OPENWRT_TREE:-/workspace/ow-test}}"
[ -d "$OW" ] || { echo "FAIL: нет дерева OpenWrt $OW (задайте OW_TEST)"; exit 1; }

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

PAGE="$OW/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/warp.js"
MENU="$OW/package/luci-app-perenio/root/usr/share/luci/menu.d/luci-app-perenio.json"
ACL="$OW/package/luci-app-perenio/root/usr/share/rpcd/acl.d/luci-app-perenio.json"
CTRL="$OW/package/pejir-warp/root/usr/libexec/pejir-warp-control"
PO_RU="$OW/package/luci-app-perenio/po/ru/luci-app-perenio.po"

# --- 1) страница ----------------------------------------------------------
if [ -f "$PAGE" ]; then
	ok "страница warp.js есть"
else
	fail "нет страницы warp.js - настроить WARP из LuCI нечем"
	echo "FAIL: провалено проверок: $((FAILED + 1))"
	exit 1
fi

if command -v node >/dev/null 2>&1; then
	if node --check "$PAGE" >/dev/null 2>&1; then
		ok "страница синтаксически корректна"
	else
		fail "страница не проходит node --check"
	fi

	HARNESS="$BASE/tests/helpers/modem-render-harness.js"
	if [ -f "$HARNESS" ]; then
		OUT="$(node "$HARNESS" "$PAGE" 2>&1)"
		if printf '%s' "$OUT" | grep -q '^RENDER_OK$'; then
			ok "страница отрисовалась без ошибок"
			for id in warp-enabled warp-register warp-refresh; do
				if printf '%s' "$OUT" | grep -q "$id"; then
					ok "на странице есть элемент $id"
				else
					fail "на странице нет элемента $id"
				fi
			done
		else
			fail "страница не отрисовалась: $(printf '%s' "$OUT" | head -3)"
		fi
	fi
fi

# --- 2) меню --------------------------------------------------------------
if [ -f "$MENU" ]; then
	if grep -q 'perenio-warp' "$MENU" && grep -q 'perenio/warp' "$MENU"; then
		ok "в меню LuCI есть пункт с этой страницей"
	else
		fail "в меню LuCI нет пункта со страницей WARP"
	fi
else
	fail "нет $MENU"
fi

# --- 3) ACL ---------------------------------------------------------------
if [ -f "$ACL" ]; then
	for arg in "" " status" " enable" " disable" " register-bg" " log"; do
		if grep -q "\"/usr/libexec/pejir-warp-control$arg\"" "$ACL"; then
			ok "ACL: есть грант на exec pejir-warp-control$arg"
		else
			fail "ACL: нет гранта на exec pejir-warp-control$arg - rpcd не пустит"
		fi
	done
else
	fail "нет $ACL"
fi

# --- 4) helper ------------------------------------------------------------
if [ -f "$CTRL" ]; then
	if grep -q 'register-bg)' "$CTRL"; then
		ok "helper умеет регистрировать в фоне (register-bg)"
	else
		fail "helper не умеет регистрировать в фоне"
	fi
	if grep -q 'log)' "$CTRL"; then
		ok "helper умеет отдавать журнал регистрации (log)"
	else
		fail "helper не отдаёт журнал регистрации"
	fi
	if grep -q 'pejir-warp-control status' "$PAGE"; then
		ok "страница читает состояние через helper"
	else
		fail "страница не читает состояние через helper"
	fi
else
	fail "нет $CTRL"
fi

# --- 5) переводы ----------------------------------------------------------
if [ -f "$PO_RU" ]; then
	for msg in "Register account" "Account registered" "Last handshake" "Routing rules"; do
		if grep -qF "msgid \"$msg\"" "$PO_RU"; then
			ok "перевод есть: $msg"
		else
			fail "в po/ru нет перевода: $msg"
		fi
	done
else
	fail "нет $PO_RU"
fi

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: WARP настраивается из LuCI (состояние, включение, регистрация)"
	exit 0
fi

echo "FAIL: провалено проверок: $FAILED"
exit 1