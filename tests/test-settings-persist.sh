#!/bin/sh
# Тест: настройки пользователя не должны теряться при прошивке.
#
# Дефект, который закрывает тест. В релизе .81 после обновления слетели
# настройки multi-WAN (модуль снова выключен) и токен Telegram. Две
# причины:
#   1) страницы LuCI сохраняли часть настроек только в памяти rpcd
#      (uci.save() без uci.apply()), поэтому после перезагрузки их не
#      было в файле;
#   2) при прошивке без сохранения (/etc/config из образа) файлы
#      /etc/config/pejir_mwan и pejir_telegram заменяются дефолтами.
#
# Что проверяется:
#   1) страницы multi-WAN и LTE коммитят настройки (uci.apply после
#      uci.save), страница SMS - тоже;
#   2) есть скрипты сохранения и восстановления настроек, init-скрипт
#      восстановления и список файлов в /lib/upgrade/keep.d/pejir-ota;
#   3) сохранение копирует конфиги, а восстановление возвращает их
#      только если текущий файл старее копии (то есть настройки
#      слетели), и НЕ трогает более новый файл.

set -u

if [ -n "${OW_TEST:-}" ]; then
	DEFAULT_TREE="$OW_TEST"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE"; exit 1; }
else
	DEFAULT_TREE="/workspace/ow-test"
	[ -d "$DEFAULT_TREE" ] || { echo "FAIL: нет дерева OpenWrt $DEFAULT_TREE (задайте OW_TEST)"; exit 1; }
fi

LUCI="$DEFAULT_TREE/package/luci-app-perenio"
OTA="$DEFAULT_TREE/package/pejir-ota"
LTE="$DEFAULT_TREE/package/pejir-lte-base"

FAILED=0
ok()   { echo "OK: $1"; }
fail() { echo "FAIL: $1"; FAILED=$((FAILED+1)); }

# --- 1) страницы коммитят настройки ----------------------------------------
for p in "mwan.js:pejir_mwan" "lte.js:network" "sms.js:pejir_telegram"; do
	f="${p%%:*}"
	page="$LUCI/htdocs/luci-static/resources/view/perenio/$f"

	if [ ! -f "$page" ]; then
		fail "нет страницы: $f"
		continue
	fi

	if grep -q "uci.save()" "$page" && grep -q "uci.apply()" "$page"; then
		ok "$f сохраняет и коммитит настройки (uci.apply)"
	else
		fail "$f делает uci.save(), но без uci.apply() - настройка не попадёт в файл и потеряется при перезагрузке"
	fi
done

# --- 2) страховка: скрипты, init и список сохраняемых файлов ----------------
for f in "$OTA/files/pejir-save-settings" "$OTA/files/pejir-restore-settings" \
         "$OTA/root/etc/init.d/11-pejir-settings-restore" \
         "$OTA/root/lib/upgrade/keep.d/pejir-ota"; do
	if [ -f "$f" ]; then
		ok "файл есть: ${f#$DEFAULT_TREE/}"
	else
		fail "нет файла: $f"
	fi
done

# Свой /etc/sysupgrade.conf ставить нельзя: файл принадлежит пакету
# base-files, и apk отказывается его перезаписывать ("trying to
# overwrite etc/sysupgrade.conf owned by base-files") - сборка образа
# на этом падает.
if [ -f "$OTA/root/etc/sysupgrade.conf" ]; then
	fail "пакет ставит свой /etc/sysupgrade.conf - конфликт с base-files, сборка упадёт"
else
	ok "своего /etc/sysupgrade.conf нет (список в keep.d)"
fi

if grep -q "keep.d/pejir-ota" "$OTA/Makefile"; then
	ok "Makefile устанавливает список в /lib/upgrade/keep.d"
else
	fail "Makefile не устанавливает /lib/upgrade/keep.d/pejir-ota"
fi

if [ -f "$OTA/root/lib/upgrade/keep.d/pejir-ota" ]; then
	for c in pejir_mwan pejir_telegram; do
		if grep -q "/etc/config/$c" "$OTA/root/lib/upgrade/keep.d/pejir-ota"; then
			ok "keep.d сохраняет /etc/config/$c"
		else
			fail "keep.d не сохраняет /etc/config/$c"
		fi
	done
fi

if grep -q "pejir-save-settings" "$LTE/root/usr/libexec/pejir-signal" 2>/dev/null; then
	ok "демон сохраняет копию настроек"
else
	fail "демон не сохраняет копию настроек"
fi

# --- 3) поведение скриптов на временных файлах -----------------------------
if [ -x "$OTA/files/pejir-save-settings" ] || [ -f "$OTA/files/pejir-save-settings" ]; then
	WORK="$(mktemp -d)"
	trap 'rm -rf "$WORK"' EXIT INT TERM

	mkdir -p "$WORK/config" "$WORK/backup"

	printf "config mwan 'main'\n\toption enabled '1'\n\toption mode 'failover'\n" \
		> "$WORK/config/pejir_mwan"

	PEJIR_CONFIG_DIR="$WORK/config" \
	PEJIR_SETTINGS_BACKUP_DIR="$WORK/backup" \
	PEJIR_SETTINGS_CONFIGS="pejir_mwan" \
		sh "$OTA/files/pejir-save-settings" >/dev/null 2>&1

	if [ -f "$WORK/backup/pejir_mwan" ]; then
		ok "копия настроек создана"
	else
		fail "копия настроек не создана"
	fi

	# Настройки слетели: в /etc/config лежит дефолт из образа (старше
	# копии) - восстановление обязано вернуть настройки.
	printf "config mwan 'main'\n\toption enabled '0'\n\toption mode 'balance'\n" \
		> "$WORK/config/pejir_mwan"
	touch -d '2020-01-01 00:00:00' "$WORK/config/pejir_mwan" 2>/dev/null
	touch -d '2030-01-01 00:00:00' "$WORK/backup/pejir_mwan" 2>/dev/null

	out="$(PEJIR_CONFIG_DIR="$WORK/config" \
		PEJIR_SETTINGS_BACKUP_DIR="$WORK/backup" \
		PEJIR_SETTINGS_CONFIGS="pejir_mwan" \
			sh "$OTA/files/pejir-restore-settings" 2>&1)"

	if grep -q "option enabled '1'" "$WORK/config/pejir_mwan" 2>/dev/null; then
		ok "слетевшие настройки восстановлены из копии"
	else
		fail "настройки не восстановлены: $out"
	fi

	# Пользователь поменял настройки ПОСЛЕ копии - не трогаем.
	printf "config mwan 'main'\n\toption enabled '0'\n\toption mode 'pbr'\n" \
		> "$WORK/config/pejir_mwan"
	touch -d '2031-01-01 00:00:00' "$WORK/config/pejir_mwan" 2>/dev/null

	PEJIR_CONFIG_DIR="$WORK/config" \
	PEJIR_SETTINGS_BACKUP_DIR="$WORK/backup" \
	PEJIR_SETTINGS_CONFIGS="pejir_mwan" \
		sh "$OTA/files/pejir-restore-settings" >/dev/null 2>&1

	if grep -q "option mode 'pbr'" "$WORK/config/pejir_mwan" 2>/dev/null; then
		ok "настройки, изменённые после копии, не перезаписаны"
	else
		fail "восстановление затерело свежие настройки"
	fi

	rm -rf "$WORK"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты сохранения настроек пройдены"
