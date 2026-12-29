#!/bin/sh
# Тест: страница LuCI не ищет свои элементы в документе до вставки в DOM.
#
# ЧТО ЛОВИТ:
#   В LuCI 25.12 render() только возвращает дерево, а вставляет его LuCI
#   ПОСЛЕ вызова (View.__init -> DOM.content(vp, nodes)). Поэтому
#   document.getElementById() внутри render() всегда возвращает null.
#
#   Страница «Модем» цепляла 17 обработчиков именно так:
#       byId('pm-refresh').addEventListener('click', ...)
#   и на устройстве падала с
#       TypeError: Cannot read properties of null (reading 'addEventListener')
#   Страница не открывалась вообще.
#
#   Прежний харнесс скрывал этот баг: его getElementById() всегда
#   возвращал фиктивный узел, поэтому node --check и рендер-тест
#   проходили. Теперь харнесс ищет элемент только по ВСТАВЛЕННОМУ дереву.
#
# На старом дереве тест падает: modem.js обращается к byId(...).addEventListener
# внутри render(), и render() падает с TypeError.

set -u

OW_TEST="${OW_TEST:-}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
ok()   { echo "  OK   $1"; }
fail() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }

if [ -z "$OW_TEST" ]; then
	echo "  FAIL не задан OW_TEST (дерево OpenWrt)"
	exit 1
fi

HARNESS="$REPO/tests/helpers/modem-render-harness.js"
if [ ! -f "$HARNESS" ]; then
	fail "нет харнесса $HARNESS"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

if ! command -v node >/dev/null 2>&1; then
	echo "  ПРОПУСК: node не установлен"
	exit 0
fi

# --- 1) синтаксис страницы --------------------------------------------------
PAGE="$OW_TEST/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/modem.js"
if [ ! -f "$PAGE" ]; then
	fail "нет страницы modem.js"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi

if node --check "$PAGE" >/dev/null 2>&1; then
	ok "modem.js проходит node --check"
else
	fail "modem.js не проходит node --check"
fi

# --- 2) отрисовка при честном DOM ------------------------------------------
# Харнесс вставляет дерево в body только ПОСЛЕ render(), поэтому
# getElementById() внутри render() даёт null - как в настоящем LuCI.
OUT="$(node "$HARNESS" "$PAGE" 2>&1)"
if printf '%s' "$OUT" | grep -q '^RENDER_OK$'; then
	ok "страница отрисовалась без ошибок"
else
	fail "страница не отрисовалась:"
	printf '%s\n' "$OUT" | sed 's/^/       /' | head -5
fi

# --- 3) обработчики висят на кнопках ---------------------------------------
# Каждая кнопка страницы должна получить обработчик. Список - по
# вкладкам страницы «Модем».
LISTENED="$(printf '%s\n' "$OUT" | sed -n 's/^LISTENED //p')"

for id in pm-refresh \
           pm-bands-save pm-bands-apply pm-bands-show \
           pm-conn-save pm-conn-apply \
           pm-pin-status pm-pin-enable pm-pin-disable pm-cnum pm-reset \
           pm-ussd-send pm-diag-run; do
	case ",$LISTENED," in
		*,"$id,"*)
			ok "кнопка $id получила обработчик"
			;;
		*)
			fail "у кнопки $id нет обработчика"
			;;
	esac
done

# --- 4) в render() не ищут элементы в документе ----------------------------
# Прямой запрет на getElementById(...).addEventListener: такой вызов
# внутри render() всегда упадёт в настоящем LuCI.
if grep -n "byId('[a-z0-9-]*')\.addEventListener" "$PAGE" >/dev/null 2>&1; then
	fail "в modem.js есть byId(...).addEventListener - в render() элементов ещё нет в DOM"
	grep -n "byId('[a-z0-9-]*')\.addEventListener" "$PAGE" | sed 's/^/       /' | head -5
else
	ok "обработчики цепляются к самим узлам, а не ищутся в документе"
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1
