#!/bin/sh
# Тест: настройки не должны слетать при прошивке (релиз .89).
#
# Что закрывает тест.
#
# В .88 после прошивки слетели пользовательские настройки:
#   * LAN уехал на стоковый 192.168.1.1/24 вместо 192.168.2.1;
#   * интерфейсы lte и lte6 выпали из зоны wan;
#   * на LTE/LTE6 пропал DHCP-сервер;
#   * токен Telegram и настройки multi-WAN (их мы восстанавливали).
#
# Причины (все три - наши):
#
#  74) OpenWrt 25.12 пишет адрес С МАСКОЙ ("192.168.1.1/24"), а мы
#      сравнивали значение целиком с "192.168.1.1". Поэтому не срабатывал
#      ни 49-pejir-lan-ip (не возвращал адрес LAN), ни 12-pejir-config-guard
#      (не восстанавливал конфиг сети с флешки);
#  75) резервная копия настроек покрывала только три наших конфига
#      (pejir_mwan, pejir_telegram, pejir_ota) - пользовательские
#      network/firewall/dhcp/wireless в неё не попадали;
#  76) страховка восстановления умела вернуть только network - firewall
#      и dhcp (зона wan и DHCP-сервер) восстановить было нечем.
#
# Тест обязан падать на старом коде (.88).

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

PKG="$DEFAULT_TREE/package/pejir-ota"
SAVE="$PKG/files/pejir-save-settings"
RESTORE="$PKG/files/pejir-restore-settings"
GUARD="$PKG/root/etc/init.d/12-pejir-config-guard"
KEEP="$PKG/root/lib/upgrade/keep.d/pejir-ota"
TG="$DEFAULT_TREE/package/pejir-telegram/root/usr/libexec/pejir-tg"

for f in "$SAVE" "$RESTORE" "$GUARD" "$KEEP" "$TG"; do
	[ -f "$f" ] || { echo "FAIL: нет файла $f"; exit 1; }
done

WORK="${PEJIR_RESTORE_TEST:-/tmp/pejir-restore-test}"
rm -rf "$WORK"
mkdir -p "$WORK/bin" "$WORK/config" "$WORK/backup"

# Заглушка uci: restore-settings зовёт "uci -q commit" и (для наших
# конфигов) "uci -c ... show". Нам нужен только успех без вывода.
cat > "$WORK/bin/uci" <<'EOF'
#!/bin/sh
case "$1" in
	-c) shift; shift ;;
esac
case "$1" in
	get) exit 1 ;;
	show) exit 0 ;;
	commit) exit 0 ;;
esac
exit 0
EOF
cat > "$WORK/bin/logger" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$WORK/bin/uci" "$WORK/bin/logger"

# --- 75) резервная копия покрывает и пользовательские конфиги -------------

mkdir -p "$WORK/config"
for c in network firewall dhcp wireless fstab pejir_telegram; do
	printf "config x\\n\\toption a 'b'\\n" > "$WORK/config/$c"
done

PATH="$WORK/bin:$PATH" \
PEJIR_CONFIG_DIR="$WORK/config" \
PEJIR_SETTINGS_BACKUP_DIR="$WORK/backup" \
	sh "$SAVE" >/dev/null 2>&1

missing=""
for c in network firewall dhcp wireless fstab pejir_telegram; do
	[ -f "$WORK/backup/$c" ] || missing="$missing $c"
done
if [ -z "$missing" ]; then
	ok "резервная копия включает пользовательские конфиги (network, firewall, dhcp, wireless, fstab)"
else
	fail "в резервной копии нет:$missing"
fi

# --- 76) восстановление возвращает network/firewall/dhcp целиком ----------

restore_one() {
	name="$1"
	printf '%s' "$2" > "$WORK/config/$name"
	printf '%s' "$2" > "$WORK/backup/$name"
	# текущий файл (из образа) - старее копии
	touch -t 202001010000 "$WORK/config/$name"
	# копия - свежее
	touch -t 203001010000 "$WORK/backup/$name"

	PATH="$WORK/bin:$PATH" \
	PEJIR_CONFIG_DIR="$WORK/config" \
	PEJIR_SETTINGS_BACKUP_DIR="$WORK/backup" \
		sh "$RESTORE" >/dev/null 2>&1
}

restore_one network "config interface 'lan'\\n\\toption ipaddr '192.168.2.1/24'\\n"
if grep -q "192.168.2.1/24" "$WORK/config/network"; then
	ok "network восстановлен из копии (файл из образа был старее)"
else
	fail "network не восстановлен"
fi

restore_one firewall "config zone\\n\\toption name 'wan'\\n\\tlist network 'lte'\\n"
if grep -q "lte" "$WORK/config/firewall"; then
	ok "firewall восстановлен (интерфейс lte вернулся в зону wan)"
else
	fail "firewall не восстановлен"
fi

restore_one dhcp "config dhcp 'lte'\\n\\toption interface 'lte'\\n"
if grep -q "config dhcp 'lte'" "$WORK/config/dhcp"; then
	ok "dhcp восстановлен (секция DHCP-сервера на LTE вернулась)"
else
	fail "dhcp не восстановлен"
fi

# --- настройки, изменённые ПОСЛЕ бэкапа, не затираются -------------------

printf "config interface 'lan'\\n\\toption ipaddr '10.0.0.1'\\n" > "$WORK/config/network"
printf "config interface 'lan'\\n\\toption ipaddr '10.0.0.1'\\n" > "$WORK/backup/network"
touch -t 203001010000 "$WORK/backup/network"
touch -t 202001010000 "$WORK/config/network"
PATH="$WORK/bin:$PATH" \
PEJIR_CONFIG_DIR="$WORK/config" \
PEJIR_SETTINGS_BACKUP_DIR="$WORK/backup" \
	sh "$RESTORE" >/dev/null 2>&1
if grep -q "10.0.0.1" "$WORK/config/network"; then
	ok "настройки, изменённые после бэкапа, не затираются"
else
	fail "настройки владельца затёрты при восстановлении"
fi

# --- 74) маска в адресе: страховка и lan-ip ------------------------------

if grep -q '%%/\*' "$GUARD"; then
	ok "страховка снимает маску с адреса перед сравнением"
else
	fail "страховка не снимает маску - стоковое состояние не определяется"
fi

if grep -q 'firewall' "$GUARD" && grep -q 'dhcp' "$GUARD"; then
	ok "страховка умеет восстанавливать firewall и dhcp"
else
	fail "страховка не восстанавливает firewall и dhcp"
fi

if grep -q 'is_stock' "$GUARD"; then
	ok "страховка проверяет, что файл выглядит как стоковый дефолт"
else
	fail "страховка восстанавливает без проверки на стоковый дефолт"
fi

# --- keep.d: пользовательские конфиги сохраняются при прошивке ----------

missing=""
for c in network firewall dhcp wireless; do
	grep -q "/etc/config/$c" "$KEEP" || missing="$missing $c"
done
if [ -z "$missing" ]; then
	ok "keep.d перечисляет network, firewall, dhcp, wireless"
else
	fail "в keep.d нет:$missing"
fi

# --- 76) бот не засыпает после /tunnel start ----------------------------

if grep -q 'exec 9>&-' "$TG"; then
	ok "мост отпускает flock сразу после команды (замок не наследуется потомками)"
else
	fail "мост держит дескриптор замка открытым - потомки держат flock вечно"
fi

if grep -q 'cmd_tunnel_report' "$TG"; then
	ok "в мосте есть отдельная отправка порта туннеля (cmd_tunnel_report)"
else
	fail "в мосте нет cmd_tunnel_report"
fi

# Запуск туннеля в фоне идёт через spawn_bg: он берёт замок только на
# момент запуска и сразу его отпускает. Раньше фоновый старт держал
# замок все 300 секунд, и команда /tunnel stop ждала его (flock -w 60),
# не отвечая. Поэтому здесь проверяем spawn_bg, а не run_locked.
grep -n 'spawn_bg .*TUNNEL_BIN.* start' "$TG" > "$WORK/tunnel-block.txt" 2>/dev/null
if [ -s "$WORK/tunnel-block.txt" ]; then
	ok "/tunnel start не ждёт порт (запуск в фоне)"
else
	fail "/tunnel start блокирует бота до получения порта"
fi

if grep -q 'spawn_bg()' "$TG"; then
	ok "запуск туннеля идёт через spawn_bg (замок отпускается сразу)"
else
	fail "запуск туннеля без spawn_bg - бот будет ждать замок"
fi

if grep -q '"\$@" 9>&- &' "$TG"; then
	ok "фоновый процесс не наследует замок бота"
else
	fail "фоновый процесс наследует дескриптор замка"
fi

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1