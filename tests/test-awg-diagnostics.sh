#!/bin/sh
# Тест: блок «Диагностика PEJIR01» на странице «Состояние AmneziaWG»
# (патч 0264).
#
# Проверяется:
#   1) helper pejir-awg-info есть в дереве, ставится в образ и проходит
#      проверку синтаксиса;
#   2) на странице статуса есть блок pejir и он стоит в самом низу;
#   3) в ucode есть четыре новых метода, в ACL - четыре новых гранта;
#   4) стили блока есть в CSS;
#   5) все новые строки переведены в ru и be;
#   6) пакет luci-proto-amneziawg зависит от pejir-awg.
#
# Тест падает на дереве без патча 0264: helper'а там нет.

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
fail() { echo "FAIL: $1"; FAILED=$((FAILED + 1)); }

AWGPKG="$TREE/package/pejir-awg"
LUCI="$TREE/package/luci-proto-amneziawg"
HELPER="$AWGPKG/root/usr/libexec/pejir-awg-info"
STATUSJS="$LUCI/htdocs/luci-static/resources/view/amneziawg/status.js"
CSS="$LUCI/htdocs/luci-static/resources/amneziawg.css"
UCODE="$LUCI/root/usr/share/rpcd/ucode/luci.amneziawg"
ACL="$LUCI/root/usr/share/rpcd/acl.d/luci-amneziawg.json"
RUPO="$LUCI/po/ru/status.po"
BEPO="$TREE/package/luci-i18n-pejir-be/po/be/status.po"

# Есть ли в po-файле перевод для msgid.
po_has() {
	awk -v want="$2" '
		/^msgid "/ {
			cur = $0
			sub(/^msgid "/, "", cur)
			sub(/"$/, "", cur)
			next
		}
		/^msgstr "/ {
			s = $0
			sub(/^msgstr "/, "", s)
			sub(/"$/, "", s)
			if (cur == want && s != "") {
				found = 1
			}
		}
		END { exit !found }
	' "$1" 2>/dev/null
}

# --- 1) helper --------------------------------------------------------------
if [ ! -f "$HELPER" ]; then
	echo "FAIL: нет helper'а pejir-awg-info ($HELPER)"
	exit 1
fi
ok "helper pejir-awg-info есть в дереве"

if grep -q "pejir-awg-info" "$AWGPKG/Makefile"; then
	ok "helper ставится в образ"
else
	fail "в Makefile нет установки pejir-awg-info"
fi

if sh -n "$HELPER" 2>/dev/null; then
	ok "синтаксис helper'а в порядке (sh)"
else
	fail "синтаксис helper'а сломан (sh)"
fi

if dash -n "$HELPER" 2>/dev/null; then
	ok "синтаксис helper'а в порядке (dash)"
else
	fail "синтаксис helper'а сломан (dash)"
fi

# --- 2) страница статуса ---------------------------------------------------
for pat in "renderPejirBlock" "parsePejirState" "awg-pejir" "content.push(renderPejirBlock())"; do
	if grep -Fq "$pat" "$STATUSJS"; then
		ok "в status.js есть $pat"
	else
		fail "в status.js нет $pat"
	fi
done

if command -v node >/dev/null 2>&1 && node --check "$STATUSJS" >/dev/null 2>&1; then
	ok "status.js проходит node --check"
else
	fail "status.js не проходит node --check"
fi

# Блок должен стоять в самом низу страницы.
PEJIR_LINE="$(grep -n 'content.push(renderPejirBlock())' "$STATUSJS" | head -1 | cut -d: -f1)"
LAST_PUSH="$(grep -n 'content.push' "$STATUSJS" | tail -1 | cut -d: -f1)"
if [ -n "$PEJIR_LINE" ] && [ "$PEJIR_LINE" = "$LAST_PUSH" ]; then
	ok "блок диагностики стоит внизу страницы"
else
	fail "блок диагностики не внизу страницы (строка $PEJIR_LINE, последний push $LAST_PUSH)"
fi

# --- 3) ucode и ACL ---------------------------------------------------------
for m in getPejirState runSelftest getSelftestLog restartTunnel; do
	if grep -Fq "$m" "$UCODE"; then
		ok "в luci.amneziawg есть метод $m"
	else
		fail "в luci.amneziawg нет метода $m"
	fi
done

for m in getPejirState getSelftestLog runSelftest restartTunnel; do
	if grep -Fq "\"$m\"" "$ACL"; then
		ok "в ACL есть грант $m"
	else
		fail "в ACL нет гранта $m"
	fi
done

# --- 4) стили ---------------------------------------------------------------
if grep -Fq ".awg-pejir" "$CSS"; then
	ok "в amneziawg.css есть стили .awg-pejir"
else
	fail "в amneziawg.css нет стилей .awg-pejir"
fi

# --- 5) переводы ------------------------------------------------------------
for msg in "Connection diagnostics" "Copy peer config" "Peer QR" "Self-test" "Restart tunnel" "Refresh"; do
	if po_has "$RUPO" "$msg"; then
		ok "ru: перевод есть - $msg"
	else
		fail "ru: нет перевода - $msg"
	fi

	if po_has "$BEPO" "$msg"; then
		ok "be: перевод есть - $msg"
	else
		fail "be: нет перевода - $msg"
	fi
done

# --- 6) зависимость пакета --------------------------------------------------
if grep -q "+pejir-awg" "$LUCI/Makefile"; then
	ok "luci-proto-amneziawg зависит от pejir-awg"
else
	fail "нет зависимости luci-proto-amneziawg -> pejir-awg"
fi

if [ "$FAILED" -gt 0 ]; then
	echo "Провалено тестов: $FAILED"
	exit 1
fi

echo "Все тесты диагностики AmneziaWG пройдены"
exit 0
