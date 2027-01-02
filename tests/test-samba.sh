#!/bin/sh
# Тест Samba (SMB/CIFS) в образе PEJIR01 - патч 0283.
#
# ЗАЧЕМ: пользователь попросил Samba - и сервер, и веб-интерфейс LuCI.
# В фиде packages есть net/samba4 (Samba 4.22), в luci - приложение
# luci-app-samba4 (страница "Network Shares"). Но пакет samba4 ставит
# /etc/config/samba4 с примером в комментариях: без настроек наружу не
# видно ни одной шары, клиенты не находят ни одного ресурса.
#
# ЧТО ПРОВЕРЯЕМ:
#   * пакет pejir-samba есть в дереве и ставит в образ свой uci-defaults;
#   * uci-defaults создаёт гостевую шару на /mnt (extroot и накопители),
#     с force_root и масками 0666/0777 - иначе Samba не пишет в /mnt;
#   * служба samba4 включается на автозапуск;
#   * build.sh включает samba4-server, samba4-utils, luci-app-samba4 и
#     pejir-samba и проверяет их наличие в собранном образе;
#   * функционально: скрипт на подменённом uci создаёт секцию sambashare
#     с нужными параметрами и включает init-скрипт.

set -u

BASE="$(cd "$(dirname "$0")/.." && pwd)"
OW="${OW_TEST:-${OPENWRT_TREE:-/workspace/ow-test}}"
[ -d "$OW" ] || { echo "FAIL: нет дерева OpenWrt $OW (задайте OW_TEST)"; exit 1; }

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

PKG="$OW/package/pejir-samba"
MK="$PKG/Makefile"
DEFAULTS="$PKG/root/etc/uci-defaults/50-pejir-samba"

# --- 1) пакет есть ---------------------------------------------------------
if [ -f "$MK" ]; then
	ok "пакет pejir-samba есть в дереве"
else
	fail "нет пакета pejir-samba - Samba в образе не настроена"
	echo "FAIL: провалено проверок: $((FAILED + 1))"
	exit 1
fi

if [ -f "$DEFAULTS" ]; then
	ok "uci-defaults есть"
else
	fail "нет uci-defaults 50-pejir-samba - шара не создастся"
fi

if [ -x "$DEFAULTS" ]; then
	ok "uci-defaults исполняемый"
else
	fail "нет бита execute у 50-pejir-samba - uci-defaults его не запустит"
fi

# --- 2) Makefile -----------------------------------------------------------
for dep in samba4-server luci-app-samba4; do
	if grep -q "+$dep" "$MK"; then
		ok "pejir-samba зависит от $dep"
	else
		fail "pejir-samba НЕ зависит от $dep - в образе не будет $([ "$dep" = samba4-server ] && echo 'сервера' || echo 'веб-интерфейса')"
	fi
done

if grep -q '50-pejir-samba' "$MK"; then
	ok "Makefile ставит 50-pejir-samba в образ"
else
	fail "Makefile НЕ ставит 50-pejir-samba - файл есть в дереве, но в образе его не будет"
fi

# --- 3) содержимое uci-defaults -------------------------------------------
check_def() {
	pat="$1"; what="$2"
	if grep -qF "$pat" "$DEFAULTS"; then
		ok "$what"
	else
		fail "$what (в скрипте нет '$pat')"
	fi
}

check_def "uci add samba4 sambashare" "создаётся секция sambashare"
check_def "sambashare[0].path='/mnt'" "шара на /mnt (extroot и накопители)"
check_def "sambashare[0].guest_ok='yes'" "гостевой доступ включён"
check_def "sambashare[0].guest_only='yes'" "только гость (без пароля)"
check_def "sambashare[0].create_mask='0666'" "маска файлов 0666"
check_def "sambashare[0].dir_mask='0777'" "маска каталогов 0777"
check_def "sambashare[0].force_root='1'" "Samba работает от root (иначе не пишет в /mnt)"
check_def "uci commit samba4" "конфигурация сохраняется"
check_def '"$INITD" enable' "служба samba4 включена на автозапуск"
check_def "samba4.@samba[0].interface='lan'" "шары объявляются только в локальной сети"

# --- 4) образ: пакеты включены и проверяются ------------------------------
BUILD_SH="$BASE/build.sh"
if [ -f "$BUILD_SH" ]; then
	for pkg in samba4-server samba4-utils luci-app-samba4 pejir-samba; do
		if grep -q "^CONFIG_PACKAGE_$pkg=y" "$BUILD_SH"; then
			ok "build.sh включает $pkg в образ"
		else
			fail "build.sh НЕ включает $pkg - пакета не будет в образе"
		fi
	done
	for f in usr/sbin/smbd usr/bin/smbpasswd usr/bin/testparm \
			 etc/config/samba4 etc/init.d/samba4 \
			 etc/uci-defaults/50-pejir-samba \
			 www/luci-static/resources/view/samba4.js; do
		if grep -q "$f" "$BUILD_SH"; then
			ok "build.sh проверяет наличие $f в образе"
		else
			fail "build.sh НЕ проверяет $f - дефект уедет в релиз молча"
		fi
	done
else
	fail "нет $BUILD_SH"
fi

WF="$BASE/.github/workflows/build.yml"
if [ -f "$WF" ]; then
	if grep -q 'tests/test-samba.sh' "$WF"; then
		ok "тест запускается в CI"
	else
		fail "тест не запускается в CI"
	fi
else
	fail "нет $WF"
fi

# --- 5) функционально: подменённый uci ------------------------------------
WORK="${PEJIR_TEST_WORK:-/tmp/pejir-samba-test}"
rm -rf "$WORK"
mkdir -p "$WORK/bin" "$WORK/etc"

cat > "$WORK/bin/uci" <<'UCIEOF'
#!/bin/sh
# Подмена uci: get отдаёт пустоту (секций нет), остальное пишется в лог.
LOG="${UCI_LOG:-/tmp/pejir-samba-test/uci.log}"
[ "$1" = "-q" ] && shift
cmd="$1"; shift
case "$cmd" in
	get)  exit 1 ;;
	add|set|delete|add_list) echo "$cmd $*" >> "$LOG" ;;
	commit) echo "commit $*" >> "$LOG" ;;
esac
exit 0
UCIEOF
chmod +x "$WORK/bin/uci"

cat > "$WORK/bin/samba4-init" <<'INITEOF'
#!/bin/sh
echo "init $*" >> "${INIT_LOG:-/tmp/pejir-samba-test/init.log}"
exit 0
INITEOF
chmod +x "$WORK/bin/samba4-init"

: > "$WORK/etc/samba4"
if [ -f "$DEFAULTS" ]; then
	PATH="$WORK/bin:$PATH" \
	UCI_LOG="$WORK/uci.log" \
	INIT_LOG="$WORK/init.log" \
	PEJIR_SAMBA_CONF="$WORK/etc/samba4" \
	PEJIR_SAMBA_INITD="$WORK/bin/samba4-init" \
	sh "$DEFAULTS" >/dev/null 2>&1
	LOG="$WORK/uci.log"
	if [ -f "$LOG" ]; then
		ok "скрипт отработал и записал изменения в uci"
	else
		fail "скрипт не записал изменения в uci"
	fi

	check_log() {
		pat="$1"; what="$2"
		if [ -f "$LOG" ] && grep -qF "$pat" "$LOG"; then
			ok "$what"
		else
			fail "$what (в логе uci нет '$pat')"
		fi
	}

	check_log "add samba4 sambashare" "секция sambashare создана"
	check_log "set samba4.@sambashare[0].path=/mnt" "шара на /mnt"
	check_log "set samba4.@sambashare[0].guest_ok=yes" "гостевой доступ"
	check_log "set samba4.@sambashare[0].guest_only=yes" "только гостевой доступ"
	check_log "set samba4.@sambashare[0].force_root=1" "работа от root"
	check_log "set samba4.@samba[0].interface=lan" "шары только в lan"
	check_log "commit samba4" "конфигурация сохранена"

	if [ -f "$WORK/init.log" ] && grep -qF "init enable" "$WORK/init.log"; then
		ok "служба samba4 включена на автозапуск"
	else
		fail "служба samba4 НЕ включена на автозапуск"
	fi
else
	fail "нет $DEFAULTS - функциональную часть проверять нечем"
fi

rm -rf "$WORK"

if [ "$FAILED" -eq 0 ]; then
	echo "PASS: Samba настроена (гостевая шара на /mnt, автозапуск, веб-интерфейс LuCI)"
	exit 0
fi

echo "FAIL: провалено проверок: $FAILED"
exit 1
