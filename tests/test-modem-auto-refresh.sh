#!/bin/sh
# Тест: вкладка «Статус» страницы «Модем» обновляется сама, а IPv6
# оператора показывается даже если модем его не сообщает (патч 0282).
#
# ЧТО ЛОВИТ.
#   1) На странице стоял `poll.add(..., 10)`, но никогда не вызывался
#      `poll.start()`. В LuCI poll.add только РЕГИСТРИРУЕТ функцию, а сам
#      опрос начинается с poll.start(). Без него данные на вкладке «Статус»
#      появлялись только после нажатия кнопки «Обновить».
#   2) IPv6 показывался только из AT-ответа модема (ext_ipv6). Операторы,
#      которые выдают IPv6 по DHCPv6 (A1 BY), в AT-ответах его не отдают
#      (ext_ipv6 = "--"), поэтому на странице IPv6 не было видно, хотя он
#      есть и работает. Теперь сборщик состояния отдаёт ещё и адрес
#      интерфейса LTE (lte_ipv6), а страница показывает его, если модем
#      своего не сообщил.
#
# На старом дереве тест падает.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package"; exit 1; }
else
	TREE="${PEJIR_TREE:-/workspace/ow-test}"
	[ -d "$TREE/package" ] || { echo "FAIL: нет $TREE/package (задайте OW_TEST с деревом OpenWrt)"; exit 1; }
fi

PAGE="$TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/modem.js"
INFO="$TREE/package/modeminfo/root/usr/share/modeminfo/modeminfo"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

for f in "$PAGE" "$INFO"; do
	[ -f "$f" ] || { echo "FAIL: нет $f"; exit 1; }
done

# --- 1) опрос страницы реально запускается ---------------------------------
if grep -q 'poll\.add(' "$PAGE"; then
	ok "страница регистрирует функцию опроса (poll.add)"
else
	fail "страница не регистрирует опрос (poll.add)"
fi

if grep -q 'poll\.start()' "$PAGE"; then
	ok "страница запускает опрос (poll.start) - данные обновляются сами"
else
	fail "нет poll.start() - poll.add только регистрирует функцию, опрос не идёт: данные появляются лишь по кнопке «Обновить»"
fi

# poll.start() должен идти после poll.add, иначе он ничего не запустит
ADD_LINE="$(grep -n 'poll\.add(' "$PAGE" | head -1 | cut -d: -f1)"
START_LINE="$(grep -n 'poll\.start()' "$PAGE" | head -1 | cut -d: -f1)"
if [ -n "$ADD_LINE" ] && [ -n "$START_LINE" ] && [ "$START_LINE" -gt "$ADD_LINE" ]; then
	ok "poll.start() вызывается после poll.add (строка $START_LINE > $ADD_LINE)"
else
	fail "poll.start() вызывается не после poll.add - опрос может не стартовать"
fi

# --- 2) IPv6 интерфейса LTE попадает в состояние --------------------------
if grep -q '"lte_ipv6"' "$INFO"; then
	ok "сборщик состояния отдаёт поле lte_ipv6"
else
	fail "в JSON состояния нет поля lte_ipv6 - адрес IPv6 на интерфейсе LTE не попадёт на страницу"
fi

if grep -q 'get_iface_ipv6' "$INFO"; then
	ok "сборщик состояния умеет брать IPv6 с интерфейса LTE"
else
	fail "сборщик состояния не берёт IPv6 с интерфейса LTE"
fi

if grep -q 'scope global' "$INFO"; then
	ok "адрес берётся глобальный (scope global), а не link-local"
else
	fail "адрес интерфейса берётся без фильтра scope global - покажется fe80::"
fi

# --- 3) страница показывает IPv6, когда модем его не сообщил ---------------
if grep -q 'm\.lte_ipv6' "$PAGE"; then
	ok "страница использует lte_ipv6"
else
	fail "страница не использует lte_ipv6 - IPv6 от оператора не покажется"
fi

if grep -q "ext6 === '--'" "$PAGE"; then
	ok "страница подставляет адрес интерфейса, когда модем отдал \"--\""
else
	fail "страница не подставляет адрес интерфейса вместо \"--\""
fi

if grep -q "setText('pm-ext-ipv6'" "$PAGE"; then
	ok "адрес выводится в строку «Внешний IPv6»"
else
	fail "строка «Внешний IPv6» не заполняется"
fi

if [ "$FAILED" = "0" ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi

echo "ИТОГ: провалено проверок: $FAILED"
exit 1