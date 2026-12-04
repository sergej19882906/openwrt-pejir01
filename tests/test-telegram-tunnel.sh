#!/bin/sh
# Тест: SSH-туннель из Telegram-бота (релиз .89).
#
# Что проверяем:
#
#  69) helper pejir-tunnel на месте: умеет keygen, pubkey, parse, start,
#      stop, status;
#  70) init-скрипт pejir-tunnel ставится пакетом и держит туннель живым;
#  71) конфиг pejir_tunnel (conffile) с сервисом и портом;
#  72) мост принимает /tunnel start|stop|status|key, а опасные команды
#      (start, stop) требуют защитный код;
#  73) разбор ответа сервиса: serveo ("Forwarding remote port N") и
#      localhost.run ("forwarded from tcp://host:port"); мусор порта не
#      даёт.
#
# Тест обязан падать на старом коде (.88): там нет ни helper'а, ни
# init-скрипта, ни команд /tunnel.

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

PKG="$DEFAULT_TREE/package/pejir-telegram"
SYS="$PKG/root/usr/libexec/pejir-sys"
TG="$PKG/root/usr/libexec/pejir-tg"
TUN="$PKG/root/usr/libexec/pejir-tunnel"
INIT="$PKG/root/etc/init.d/pejir-tunnel"
CONF="$PKG/root/etc/config/pejir_tunnel"
MK="$PKG/Makefile"

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-tunnel-$$)"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

# --- 69) helper ------------------------------------------------------------

if [ -f "$TUN" ]; then
	ok "helper SSH-туннеля на месте: pejir-tunnel"
	if [ -x "$TUN" ]; then
		ok "helper pejir-tunnel исполняемый"
	else
		fail "helper pejir-tunnel не исполняемый"
	fi
	for sub in keygen pubkey parse daemon start stop status; do
		if grep -q "^$sub)" "$TUN"; then
			ok "helper pejir-tunnel умеет $sub"
		else
			fail "helper pejir-tunnel не умеет $sub"
		fi
	done
else
	fail "нет helper'а SSH-туннеля: pejir-tunnel"
fi

# --- 70) init-скрипт -------------------------------------------------------

if [ -f "$INIT" ]; then
	ok "init-скрипт pejir-tunnel на месте"
	if grep -q "start_service()" "$INIT" && grep -q "stop_service()" "$INIT"; then
		ok "init-скрипт умеет старт и стоп"
	else
		fail "init-скрипт не умеет старт и стоп"
	fi
	if grep -q "pejir-tunnel daemon" "$INIT"; then
		ok "init-скрипт запускает надзиратель (daemon)"
	else
		fail "init-скрипт не запускает надзиратель"
	fi
else
	fail "нет init-скрипта pejir-tunnel"
fi

# --- 71) установка пакета и конфиг -----------------------------------------

if [ -f "$MK" ]; then
	if grep -q "pejir-tunnel" "$MK"; then
		ok "Makefile ставит helper и init-скрипт туннеля"
	else
		fail "Makefile не ставит helper и init-скрипт туннеля"
	fi
	if grep -q "pejir_tunnel" "$MK"; then
		ok "конфиг pejir_tunnel объявлен в пакете"
	else
		fail "конфиг pejir_tunnel не объявлен в пакете"
	fi
else
	fail "нет Makefile пакета"
fi

if [ -f "$CONF" ]; then
	ok "конфиг pejir_tunnel на месте"
	if grep -q "option service" "$CONF" && grep -q "option port" "$CONF"; then
		ok "в конфиге есть сервис и порт"
	else
		fail "в конфиге нет опций service/port"
	fi
else
	fail "нет конфига pejir_tunnel"
fi

# --- 72) команды в мосте ----------------------------------------------------

if [ -f "$TG" ]; then
	if grep -q "/tunnel" "$TG"; then
		ok "мост принимает /tunnel"
	else
		fail "мост не принимает /tunnel"
	fi
	if grep -q "tunnel start" "$TG"; then
		ok "в справке есть /tunnel start"
	else
		fail "в справке нет /tunnel start"
	fi
	# Защитный код: в блоке /tunnel должен быть вызов protect_ok.
	_block="$(sed -n '/^	\/tunnel\*)/,/^	;;/p' "$TG")"
	case "$_block" in
	*protect_ok*) ok "команды туннеля требуют защитный код" ;;
	*) fail "команды туннеля не требуют защитный код" ;;
	esac
	case "$_block" in
	*start*) ok "есть команда /tunnel start" ;;
	*) fail "нет команды /tunnel start" ;;
	esac
	case "$_block" in
	*stop*) ok "есть команда /tunnel stop" ;;
	*) fail "нет команды /tunnel stop" ;;
	esac
	case "$_block" in
	*status*) ok "есть команда /tunnel status" ;;
	*) fail "нет команды /tunnel status" ;;
	esac
	if grep -q "TUNNEL_BIN" "$TG"; then
		ok "в мосте есть путь к helper'у туннеля"
	else
		fail "в мосте нет пути к helper'у туннеля"
	fi
else
	fail "нет /usr/libexec/pejir-tg"
fi

# --- 73) разбор ответа сервиса --------------------------------------------

if [ -f "$TUN" ]; then
	printf 'Forwarding remote port 42123\n' > "$TMP/serveo"
	printf '7f4e2f5b forwarded from tcp://abcd.localthunder.io:38771\n' > "$TMP/lhrun"
	printf 'ничего полезного тут нет\n' > "$TMP/junk"

	_r="$(PEJIR_TUN_CONF="$TMP/none" sh "$TUN" parse "$TMP/serveo" 2>/dev/null)"
	case "$_r" in
	*42123*) ok "ответ serveo разобран: порт 42123" ;;
	*) fail "ответ serveo не разобран: '$_r'" ;;
	esac

	_r="$(PEJIR_TUN_CONF="$TMP/none" sh "$TUN" parse "$TMP/lhrun" 2>/dev/null)"
	case "$_r" in
	*"abcd.localthunder.io 38771"*) ok "ответ localhost.run разобран: хост и порт" ;;
	*) fail "ответ localhost.run не разобран: '$_r'" ;;
	esac

	if PEJIR_TUN_CONF="$TMP/none" sh "$TUN" parse "$TMP/junk" >/dev/null 2>&1; then
		fail "мусорный ответ принят за туннель"
	else
		ok "мусорный ответ отброшен"
	fi

	# Без туннеля статус честно говорит, что его нет.
	_out="$(PEJIR_TUN_DIR="$TMP/tun" PEJIR_TUN_STATE="$TMP/tun/state" \
		PEJIR_TUN_CONF="$TMP/none" sh "$TUN" status 2>/dev/null)"
	case "$_out" in
	*"не поднят"*) ok "без туннеля статус сообщает, что туннеля нет" ;;
	*) fail "статус без туннеля врёт: '$_out'" ;;
	esac

	# Генерация ключа: подменяем dropbearkey заглушкой.
	cat > "$TMP/fakekey" <<'EOF'
#!/bin/sh
case "$1" in
-y) echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyForTest root@pejir01" ;;
*)
	# последний аргумент - путь к файлу ключа
	_f=""
	for _a in "$@"; do _f="$_a"; done
	echo "fake" > "$_f"
	;;
esac
exit 0
EOF
	chmod +x "$TMP/fakekey"
	_out="$(PEJIR_TUN_DIR="$TMP/tun2" PEJIR_TUN_KEY="$TMP/tun2/id_dropbear" \
		PEJIR_TUN_KEYGEN="$TMP/fakekey" PEJIR_TUN_CONF="$TMP/none" \
		sh "$TUN" keygen 2>/dev/null)"
	case "$_out" in
	*"ssh-ed25519"*) ok "ключ генерируется, публичный пригоден для чата" ;;
	*) fail "ключ не генерируется: '$_out'" ;;
	esac
	if [ -f "$TMP/tun2/id_dropbear" ]; then
		ok "приватный ключ лежит на роутере (/etc/pejir/tunnel)"
	else
		fail "приватный ключ не создан"
	fi
else
	fail "нет helper'а - разбор ответа сервиса не проверен"
fi

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1
