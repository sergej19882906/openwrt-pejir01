#!/bin/sh
# Тест: устаревшая опция autostart убирается из конфига туннеля (релиз .92).
#
# Что проверяем:
#
#  86) /etc/config/pejir_tunnel - conffile, он переживает обновление
#      прошивки. Опция autostart оставалась в нём от прежних версий,
#      хотя давно ничего не делает (туннель поднимает только
#      /tunnel start), и вводила в заблуждение;
#  87) пакет ставит uci-defaults, который удаляет эту опцию при
#      установке пакета - то есть остаток уходит сам после обновления.
#
# Тест обязан падать на старом коде (.91): там нет ни скрипта
# очистки, ни его установки пакетом.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
else
	TREE="${PEJIR_OW_TEST:-/workspace/ow-test}"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева $TREE (задайте OW_TEST)"; exit 1; }
fi

PKG="$TREE/package/pejir-telegram"
DEF="$PKG/root/etc/uci-defaults/50-pejir-tunnel-clean"
MAKE="$PKG/Makefile"
CONF="$PKG/root/etc/config/pejir_tunnel"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

# --- 86) в образе опции autostart нет ------------------------------------
if [ -f "$CONF" ]; then
	if grep -q 'autostart' "$CONF"; then
		fail "в конфиге образа осталась опция autostart"
	else
		ok "в конфиге образа опции autostart нет"
	fi
else
	fail "нет $CONF"
fi

# --- 87) чистка остатка в сохранённом конфиге -----------------------------
if [ -f "$DEF" ]; then
	ok "скрипт очистки на месте"
	if [ -x "$DEF" ]; then
		ok "скрипт очистки исполняемый"
	else
		fail "скрипт очистки не исполняемый"
	fi
	if grep -q 'pejir_tunnel.main.autostart' "$DEF"; then
		ok "скрипт удаляет опцию autostart"
	else
		fail "скрипт не удаляет опцию autostart"
	fi
	if grep -q 'uci commit pejir_tunnel' "$DEF"; then
		ok "скрипт сохраняет изменения конфига"
	else
		fail "скрипт не сохраняет изменения конфига (uci commit)"
	fi
	if sh -n "$DEF" 2>/dev/null; then
		ok "синтаксис скрипта очистки корректен"
	else
		fail "синтаксис скрипта очистки неверен"
	fi
else
	fail "нет скрипта очистки $DEF"
fi

if [ -f "$MAKE" ]; then
	if grep -q '50-pejir-tunnel-clean' "$MAKE"; then
		ok "пакет ставит скрипт очистки"
	else
		fail "пакет не ставит скрипт очистки"
	fi
else
	fail "нет $MAKE"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "провалено проверок: $FAILED"
	exit 1
fi
echo "все проверки пройдены"
exit 0
