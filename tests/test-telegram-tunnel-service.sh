#!/bin/sh
# Тест: SSH-туннель - сервисы, разбор ключа, добавление ключа (релиз .90).
#
# Что проверяем:
#
#  74) публичный ключ роутера разбирается правильно: dropbearkey -y
#      печатает ДВЕ строки (заголовок и сам ключ), и раньше в чат
#      уходила первая строка вместо ключа;
#  75) helper знает список сервисов и начинает с живого (localhost.run),
#      а не с serveo.net, который не отвечает - раньше туннель просто
#      не поднимался, и бот молчал;
#  76) helper умеет addkey: положить публичный ключ клиента в
#      /etc/dropbear/authorized_keys (вход без пароля);
#  77) мост умеет ставить ключ по команде /tunnel key (с защитным
#      кодом) и сообщает в чат, что туннель не поднялся.
#
# Тест обязан падать на старом коде (.89): там нет подкоманды services,
# нет addkey, ключ разбирается неверно, а сервис по умолчанию -
# serveo.net.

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

PKG="$TREE/package/pejir-telegram"
TUN="$PKG/root/usr/libexec/pejir-tunnel"
TG="$PKG/root/usr/libexec/pejir-tg"
CONF="$PKG/root/etc/config/pejir_tunnel"

TMP="$(mktemp -d 2>/dev/null || echo /tmp/pejir-tunnelsvc-$$)"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

if [ ! -f "$TUN" ]; then
	echo "FAIL: нет helper'а pejir-tunnel"
	exit 1
fi

# --- 74) разбор публичного ключа ------------------------------------------

cat > "$TMP/fakekey" <<'FAKEKEY_EOF'
#!/bin/sh
if [ "$1" = "-y" ]; then
	echo "Public key portion is:"
	echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyForTest root@pejir01"
	exit 0
fi
_f=""
for _a in "$@"; do _f="$_a"; done
echo "fake" > "$_f"
exit 0
FAKEKEY_EOF
chmod +x "$TMP/fakekey"
mkdir -p "$TMP/tun"
: > "$TMP/tun/id_dropbear"

_out="$(PEJIR_TUN_DIR="$TMP/tun" PEJIR_TUN_KEY="$TMP/tun/id_dropbear" PEJIR_TUN_KEYGEN="$TMP/fakekey" PEJIR_TUN_CONF="$TMP/none" sh "$TUN" pubkey 2>/dev/null)"

_want="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyForTest root@pejir01"
if [ "$_out" = "$_want" ]; then
	ok "публичный ключ роутера - одна строка с ключом"
else
	fail "публичный ключ разбирается неверно: '$_out'"
fi

# --- 75) список сервисов ---------------------------------------------------

_svc="$(PEJIR_TUN_CONF="$TMP/none" sh "$TUN" services 2>/dev/null)"
if printf '%s' "$_svc" | grep -q 'localhost.run'; then
	ok "helper знает сервис localhost.run: $_svc"
else
	fail "helper не знает про localhost.run: '$_svc'"
fi

_n="$(printf '%s\n' "$_svc" | tr ' ' '\n' | grep -c .)"
if [ "$_n" -ge 2 ]; then
	ok "сервисов в списке несколько ($_n) - есть запасные варианты"
else
	fail "в списке сервисов всего один - падать нечему"
fi

# С .97 сервисом по умолчанию выбран рабочий pinggy (localhost.run
# закрывает соединение сразу и порта не даёт).
if [ -f "$CONF" ] && grep -q "option service 'pinggy.io'" "$CONF"; then
	ok "сервис по умолчанию - pinggy.io"
else
	fail "сервис по умолчанию не pinggy.io"
fi

# Сервис из конфига должен читаться: конфиг в формате uci
# ("option service '...'"), а не "service=...". Раньше читался только
# второй вид, и на устройстве выбор сервиса молча игнорировался.
_cat="$TMP/cfg-uci"
cat > "$_cat" <<'CFGEOF'
config pejir_tunnel 'main'
	option service 'telebit.io'
	option port '22'
CFGEOF
_svc2="$(PEJIR_TUN_CONF="$_cat" sh "$TUN" services 2>/dev/null)"
case " $_svc2 " in
*" telebit.io "*)
	ok "сервис из конфига (uci-формат) читается: $_svc2" ;;
*)
	fail "сервис из конфига не прочитан: '$_svc2'" ;;
esac

# Первым должен идти сервис, который реально работает. С 25.12.6-pejir01.95
# это a.pinggy.io в TCP-режиме: localhost.run не принимает запрос проброса
# порта, telebit обрывает соединение, serveo требует аккаунт.
_first="$(PEJIR_TUN_CONF="$_cat" sh "$TUN" services 2>/dev/null | awk '{print $1}')"
if [ "$_first" = "a.pinggy.io" ]; then
	ok "первым в списке идёт рабочий сервис pinggy (a.pinggy.io)"
else
	fail "первым в списке идёт '$_first' (ожидался a.pinggy.io)"
fi

# --- 76) добавление доверенного ключа --------------------------------------

_auth="$TMP/authorized_keys"
_pub="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestClientKey phone@pejir01"
_out="$(PEJIR_TUN_AUTH="$_auth" PEJIR_TUN_CONF="$TMP/none" sh "$TUN" addkey "$_pub" 2>&1)"
if grep -qxF "$_pub" "$_auth" 2>/dev/null; then
	ok "публичный ключ добавлен в список доверенных"
else
	fail "ключ не добавлен: '$_out'"
fi

_out="$(PEJIR_TUN_AUTH="$_auth" PEJIR_TUN_CONF="$TMP/none" sh "$TUN" addkey "$_pub" 2>&1)"
if printf '%s' "$_out" | grep -q 'уже'; then
	ok "повторное добавление ключа не дублирует его"
else
	fail "повторное добавление ключа: '$_out'"
fi

_out="$(PEJIR_TUN_AUTH="$_auth" PEJIR_TUN_CONF="$TMP/none" sh "$TUN" addkey 'это не ключ' 2>&1)"
if printf '%s' "$_out" | grep -q 'не публичный'; then
	ok "мусор вместо ключа отвергается"
else
	fail "мусор вместо ключа принят: '$_out'"
fi

# --- 77) мост ---------------------------------------------------------------

if [ -f "$TG" ]; then
	_block="$(grep -B 25 '"$TUNNEL_BIN" addkey' "$TG")"
	if printf '%s' "$_block" | grep -q 'addkey'; then
		ok "мост умеет ставить ключ командой /tunnel key"
	else
		fail "мост не умеет ставить ключ командой /tunnel key"
	fi
	if printf '%s' "$_block" | grep -q 'protect_ok'; then
		ok "установка ключа требует защитный код"
	else
		fail "установка ключа не требует защитный код"
	fi
	if grep -q 'не поднялся' "$TG"; then
		ok "мост сообщает в чат, что туннель не поднялся"
	else
		fail "мост не сообщает об ошибке туннеля"
	fi
	# Защитный код не должен попасть в сам ключ: раньше ключ брался из
	# команды как есть, вместе с кодом, и переставал быть ключом.
	if printf '%s' "$_block" | grep -q 'strip_protect'; then
		ok "защитный код вырезается из ключа (strip_protect)"
	else
		fail "защитный код не вырезается из ключа - ключ будет испорчен"
	fi
else
	fail "нет /usr/libexec/pejir-tg"
fi

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ИТОГ: все проверки пройдены"
	exit 0
fi
echo "ИТОГ: провалено проверок: $FAILED"
exit 1