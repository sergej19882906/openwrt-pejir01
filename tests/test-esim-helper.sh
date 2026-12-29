#!/bin/sh
# Проверка helper'а pejir-lpac и реестра модемов.
#
# ЧТО ПРОВЕРЯЕМ:
#   1. Helper есть в дереве, исполняемый и синтаксически корректный.
#   2. Helper ВКЛЮЧАЕТ проверку TLS (LPAC_HTTP_SSL_VERIFY=1). Это не
#      косметика: в lpac проверка выключена по умолчанию
#      (ssl_verifypeer=0, ssl_verifyhost=0), то есть сертификат сервера
#      оператора (SM-DP+) не проверяется никогда.
#   3. Helper умеет оба AT-бэкенда: AT+CSIM (чипы Qualcomm) и AT+CCHO
#      (ETSI 127 007), и выбирает транспорт пробой.
#   4. При ошибке helper отдаёт JSON с code=-1 и текстом, а не пустой
#      вывод: страница показывает ошибку пользователю.
#   5. Реестр модемов есть и содержит секцию modem1.
#   6. В ACL LuCI есть exec для helper'а и доступ к pejir_modem.
#
# На старом дереве тест падает: helper'а там нет.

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

H="$OW_TEST/package/pejir-lpac/root/usr/libexec/pejir-lpac"
CFG="$OW_TEST/package/pejir-lpac/root/etc/config/pejir_modem"
ACL="$OW_TEST/package/luci-app-perenio/root/usr/share/rpcd/acl.d/luci-app-perenio.json"

if [ ! -f "$H" ]; then
	fail "нет helper'а $H"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi
ok "helper pejir-lpac есть в дереве"

if [ -x "$H" ]; then
	ok "helper исполняемый"
else
	fail "helper не исполняемый"
fi

if dash -n "$H" 2>/dev/null; then
	ok "синтаксис helper'а корректен (dash -n)"
else
	fail "синтаксис helper'а сломан"
fi

# --- TLS ---
if grep -q 'LPAC_HTTP_SSL_VERIFY=1' "$H"; then
	ok "helper включает проверку TLS (LPAC_HTTP_SSL_VERIFY=1)"
else
	fail "helper не включает проверку TLS - сертификат SM-DP+ не проверяется"
fi
if grep -q 'LPAC_HTTP=curl' "$H"; then
	ok "helper выбирает HTTP-бэкенд curl"
else
	fail "helper не задаёт LPAC_HTTP=curl"
fi

# --- Транспорт ---
for pat in 'AT+CSIM=?' 'AT+CCHO=?' 'at_csim'; do
	if grep -q "$pat" "$H"; then
		ok "helper знает про $pat"
	else
		fail "в helper'е нет $pat"
	fi
done

# --- JSON-ошибка ---
OUT="$(sh "$H" 2>/dev/null || true)"
case "$OUT" in
	*'"code":-1'*) ok "helper отдаёт JSON-ошибку (code=-1)" ;;
	*) fail "helper не отдал JSON-ошибку: $OUT" ;;
esac
case "$OUT" in
	*'"message":'*) ok "в JSON-ошибке есть текст сообщения" ;;
	*) fail "в JSON-ошибке нет текста сообщения" ;;
esac

# --- Проверка наличия lpac ---
if grep -q '"present"' "$H"; then
	ok "helper умеет отвечать, установлен ли lpac (present)"
else
	fail "helper не умеет проверять наличие lpac - страница не покажет вкладку eSIM"
fi

# --- Реестр модемов ---
if [ -f "$CFG" ]; then
	ok "реестр модемов есть ($CFG)"
else
	fail "нет реестра модемов $CFG"
fi
if [ -f "$CFG" ] && grep -q "config modem 'modem1'" "$CFG"; then
	ok "в реестре есть секция modem1"
else
	fail "в реестре нет секции modem1"
fi

# --- ACL ---
if [ -f "$ACL" ]; then
	if grep -q '"/usr/libexec/pejir-lpac"' "$ACL"; then
		ok "ACL разрешает exec для /usr/libexec/pejir-lpac"
	else
		fail "ACL не разрешает exec для /usr/libexec/pejir-lpac - вкладка eSIM получит Access denied"
	fi
	if grep -q '"pejir_modem"' "$ACL"; then
		ok "ACL открывает секции pejir_modem"
	else
		fail "ACL не открывает секции pejir_modem"
	fi
else
	fail "нет ACL: $ACL"
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1