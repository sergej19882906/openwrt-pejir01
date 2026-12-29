#!/bin/sh
# Проверка пакета pejir-lpac (eSIM) в дереве сборки.
#
# ЧТО ПРОВЕРЯЕМ:
#   1. Пакет есть в дереве OpenWrt и собирает lpac из апстрима main,
#      зафиксированного по коммиту (не "latest": ветку могут сломать).
#   2. Включены все нужные APDU-бэкенды: AT (ETSI 127 007), AT+CSIM,
#      QMI, QMI-over-QRTR, uQMI, MBIM и HTTP curl.
#   3. Отключены опции, которые в OpenWrt не собираются: тесты lpac
#      (нужен Criterion, которого нет) и PCSC (нет пакета pcsc-lite в
#      ветке openwrt-25.12 фида).
#   4. Есть два патча к апстриму, без которых сборка в OpenWrt 25.12
#      падает: cmake-policy-version (cJSON из FetchContent против cmake
#      4.2) и curl через pkg-config (в OpenWrt нет CURLConfig.cmake).
#   5. Пакет объявляет provides для своих библиотек - иначе проверка
#      зависимостей OpenWrt ("missing dependencies for the following
#      libraries") роняет сборку.
#   6. build.sh включает пакет, и в образе есть libcurl (HTTP-бэкенд
#      SM-DP+).
#
# На старом дереве тест падает: пакета pejir-lpac там нет.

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

PKG="$OW_TEST/package/pejir-lpac"
MK="$PKG/Makefile"

if [ ! -f "$MK" ]; then
	fail "нет пакета pejir-lpac в дереве: $MK"
	echo "ПРОВАЛЕНО: $FAIL"
	exit 1
fi
ok "пакет pejir-lpac есть в дереве"

# --- 1. Источник зафиксирован по коммиту ---
if grep -q 'PKG_COMMIT:=' "$MK"; then
	ok "источник зафиксирован по коммиту (PKG_COMMIT)"
else
	fail "в Makefile нет PKG_COMMIT - сборка не воспроизводима"
fi
if grep -q 'PKG_HASH:=' "$MK"; then
	ok "задан PKG_HASH для исходников"
else
	fail "в Makefile нет PKG_HASH"
fi
if grep -q 'codeload.github.com/estkme-group/lpac' "$MK"; then
	ok "источник - апстрим estkme-group/lpac"
else
	fail "Makefile ссылается не на estkme-group/lpac"
fi

# --- 2. Бэкенды включены ---
for opt in LPAC_WITH_APDU_AT LPAC_WITH_APDU_QMI LPAC_WITH_APDU_QMI_QRTR \
           LPAC_WITH_APDU_UQMI LPAC_WITH_APDU_MBIM LPAC_WITH_HTTP_CURL; do
	if grep -q -- "-D$opt=ON" "$MK"; then
		ok "опция $opt=ON"
	else
		fail "опция $opt не включена"
	fi
done

# --- 3. Опции, которые в OpenWrt не собираются, должны быть выключены ---
if grep -q -- '-DBUILD_TESTING=OFF' "$MK"; then
	ok "BUILD_TESTING=OFF (тесты lpac требуют Criterion)"
else
	fail "BUILD_TESTING не выключен - сборка упадёт на отсутствии Criterion"
fi
if grep -q -- '-DLPAC_WITH_APDU_PCSC=OFF' "$MK"; then
	ok "LPAC_WITH_APDU_PCSC=OFF (в ветке 25.12 нет пакета pcsc-lite)"
else
	fail "PCSC не выключен - сборка упадёт на отсутствии PCSCLite"
fi

# --- 4. Патчи к апстриму ---
for p in 010-cmake-policy-version-minimum.patch 020-cmake-curl-pkgconfig.patch; do
	if [ -f "$PKG/patches/$p" ]; then
		ok "патч $p на месте"
	else
		fail "нет патча $p"
	fi
done
if [ -f "$PKG/patches/010-cmake-policy-version-minimum.patch" ]; then
	if grep -q 'CMAKE_POLICY_VERSION_MINIMUM' "$PKG/patches/010-cmake-policy-version-minimum.patch"; then
		ok "патч 010 задаёт CMAKE_POLICY_VERSION_MINIMUM"
	else
		fail "патч 010 не задаёт CMAKE_POLICY_VERSION_MINIMUM"
	fi
fi
if [ -f "$PKG/patches/020-cmake-curl-pkgconfig.patch" ]; then
	if grep -q 'pkg_check_modules(CURL' "$PKG/patches/020-cmake-curl-pkgconfig.patch"; then
		ok "патч 020 переводит curl на pkg-config"
	else
		fail "патч 020 не переводит curl на pkg-config"
	fi
fi

# --- 5. provides для своих библиотек ---
for lib in liblpac-utils.so libeuicc-driver-loader.so.2; do
	if grep -q "$lib" "$MK"; then
		ok "provides содержит $lib"
	else
		fail "в Makefile нет $lib - проверка зависимостей OpenWrt уронит сборку"
	fi
done

# --- 6. Зависимости и сборка образа ---
for dep in libcurl libqmi libmbim uqmi; do
	if grep -q "+$dep" "$MK"; then
		ok "зависимость +$dep объявлена"
	else
		fail "нет зависимости +$dep"
	fi
done
if grep -q '^CONFIG_PACKAGE_pejir-lpac=y' "$REPO/build.sh"; then
	ok "build.sh включает pejir-lpac"
else
	fail "build.sh не включает pejir-lpac - пакета не будет в образе"
fi
if grep -q '^CONFIG_PACKAGE_libcurl=y' "$REPO/build.sh"; then
	ok "build.sh включает libcurl (HTTP-бэкенд SM-DP+)"
else
	fail "build.sh не включает libcurl"
fi

echo "---"
if [ "$FAIL" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAIL"
exit 1