#!/bin/sh
# Тест: туннель не поднимается автоматически (релиз .91).
#
# Что проверяем:
#
#  87) init-скрипт туннеля не стартует надзиратель при загрузке
#      прошивки, если туннель явно не запрашивали: без метки
#      "wanted" скрипт выходит молча;
#  88) helper создаёт метку при /tunnel start и снимает её при
#      /tunnel stop - иначе после перезагрузки туннель вернулся бы
#      сам;
#  89) в конфиге туннеля больше нет опции autostart: она ничего не
#      делала и вводила в заблуждение (казалось, что автозапуск
#      выключается опцией, а на деле туннель поднимался всегда).
#
# Тест обязан падать на старом коде (.90): там init-скрипт всегда
# поднимал надзиратель, а опция autostart '0' просто игнорировалась.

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
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

INIT="$TREE/package/pejir-telegram/root/etc/init.d/pejir-tunnel"
TUN="$TREE/package/pejir-telegram/root/usr/libexec/pejir-tunnel"
CONF="$TREE/package/pejir-telegram/root/etc/config/pejir_tunnel"

for f in "$INIT" "$TUN" "$CONF"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

# --- 87) init-скрипт не поднимает надзиратель сам --------------------------

if grep -q 'WANTED' "$INIT"; then
	ok "init-скрипт знает про метку wanted"
else
	fail "init-скрипт не знает про метку wanted - надзиратель поднимется при загрузке"
fi

if grep -q 'if \[ ! -f "\$WANTED" \]; then' "$INIT"; then
	ok "без метки wanted init-скрипт не стартует надзиратель"
else
	fail "init-скрипт стартует надзиратель всегда (туннель лезет наружу сам)"
fi

# Метка должна проверяться ДО procd_open_instance: иначе процесс
# всё равно запустится.
if [ "$(grep -n 'WANTED" \]; then' "$INIT" | head -1 | cut -d: -f1)" ] \
   && [ "$(grep -n 'WANTED" \]; then' "$INIT" | head -1 | cut -d: -f1)" -lt \
      "$(grep -n 'procd_open_instance' "$INIT" | head -1 | cut -d: -f1)" ]; then
	ok "проверка метки идёт до procd_open_instance"
else
	fail "проверка метки не перед procd_open_instance"
fi

# --- 88) helper управляет меткой ------------------------------------------

if grep -q ': > "\$WANTED"' "$TUN"; then
	ok "start создаёт метку wanted (туннель живёт по запросу)"
else
	fail "start не создаёт метку wanted"
fi

if grep -q 'rm -f "\$WANTED"' "$TUN"; then
	ok "stop снимает метку wanted (после перезагрузки туннель не вернётся)"
else
	fail "stop не снимает метку wanted - туннель вернётся после перезагрузки"
fi

# Метка должна сниматься ДО остановки init-скрипта? Нет - важно, что
# она снимается вовсе. Проверяем, что rm идёт в cmd_stop, а не в
# cmd_start.
_stop="$(awk '/^cmd_stop\(\)/,/^}/' "$TUN")"
case "$_stop" in
*'rm -f "$WANTED"'*) ok "метка снимается именно при остановке" ;;
*) fail "метка не снимается при остановке" ;;
esac

# --- 89) в конфиге больше нет опции autostart ----------------------------

if grep -q 'autostart' "$CONF"; then
	fail "в конфиге осталась опция autostart - она ничего не делала"
else
	ok "опции autostart в конфиге нет (автозапуск туннеля отменён)"
fi

# --- итог -------------------------------------------------------------------

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1
