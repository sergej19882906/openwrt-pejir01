#!/bin/sh
# Тест: водяной знак «официальная сборка» (патч 0268).
#
# ЧТО ПРОВЕРЯЕМ:
#   1) helper pejir-build-check есть, синтаксически корректен (sh и dash)
#      и ВЕДЁТ СЕБЯ ПРАВИЛЬНО:
#        - релиз с такой версией есть   -> yes;
#        - такого релиза нет (форк)      -> no;
#        - связи с GitHub нет            -> unknown;
#        - повторный запрос не ходит в сеть (кэш на 6 часов);
#        - после смены версии кэш сбрасывается;
#   2) helper ставится в образ (Makefile) и есть грант exec в ACL;
#   3) страница OTA показывает строку «Сборка» (official= из helper'а);
#   4) в шапке LuCI есть значок неофициальной сборки (модуль + preload);
#   5) все новые строки переведены в ru и be;
#   6) в README есть раздел про официальные сборки и форки.
#
# На старом дереве тест падает: helper'а нет.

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

HELPER="$TREE/package/pejir-ota/files/pejir-build-check"
OTA="$TREE/package/pejir-ota"
PERENIO="$TREE/package/luci-app-perenio"

if [ ! -f "$HELPER" ]; then
	echo "FAIL: нет helper'а $HELPER"
	echo "Провалено проверок: $((FAILED+1))"
	exit 1
fi
ok "helper pejir-build-check есть в дереве"

for sh_ in sh dash; do
	if command -v $sh_ >/dev/null 2>&1; then
		if $sh_ -n "$HELPER" 2>/dev/null; then
			ok "синтаксис helper'а в порядке ($sh_)"
		else
			fail "синтаксис helper'а сломан ($sh_)"
		fi
	fi
done

# --- поведение helper'а на моке wget ---------------------------------------
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM
MOCK="$WORK/bin"
mkdir -p "$MOCK"

mock_wget() {
	# $1 - тело ответа, $2 - код возврата
	cat > "$MOCK/wget" <<EOF
#!/bin/sh
echo call >> "$WORK/wget.log"
cat <<'BODY'
$1
BODY
exit $2
EOF
	chmod +x "$MOCK/wget"
}

run_check() {
	PEJIR_BUILD_CACHE="$WORK/cache" PATH="$MOCK:$PATH" \
		sh "$HELPER" 25.12.7-pejir01.999 2>/dev/null
}

mock_wget '{"tag_name": "v25.12.7-pejir01.999"}' 0
out="$(run_check)"
if [ "$out" = "yes" ]; then
	ok "официальный релиз найден -> yes"
else
	fail "ожидалось yes, получено '$out'"
fi

rm -f "$WORK/cache" "$WORK/wget.log"
mock_wget '{"message": "Not Found"}' 0
out="$(run_check)"
if [ "$out" = "no" ]; then
	ok "такого релиза нет -> no (сборка из форка)"
else
	fail "ожидалось no, получено '$out'"
fi

rm -f "$WORK/cache" "$WORK/wget.log"
mock_wget '' 1
out="$(run_check)"
if [ "$out" = "unknown" ]; then
	ok "нет связи с GitHub -> unknown"
else
	fail "ожидалось unknown, получено '$out'"
fi

# кэш: повторный запрос не должен ходить в сеть
rm -f "$WORK/cache" "$WORK/wget.log"
mock_wget '{"message": "Not Found"}' 0
run_check >/dev/null
run_check >/dev/null
calls="$(wc -l < "$WORK/wget.log" 2>/dev/null || echo 0)"
if [ "$calls" -eq 1 ]; then
	ok "результат кэшируется (wget вызван один раз)"
else
	fail "кэш не работает: wget вызван $calls раз"
fi

# смена версии должна сбрасывать кэш
rm -f "$WORK/cache" "$WORK/wget.log"
mock_wget '{"message": "Not Found"}' 0
PEJIR_BUILD_CACHE="$WORK/cache" PATH="$MOCK:$PATH" \
	sh "$HELPER" 25.12.7-pejir01.998 2>/dev/null >/dev/null
PEJIR_BUILD_CACHE="$WORK/cache" PATH="$MOCK:$PATH" \
	sh "$HELPER" 25.12.7-pejir01.997 2>/dev/null >/dev/null
calls="$(wc -l < "$WORK/wget.log" 2>/dev/null || echo 0)"
if [ "$calls" -eq 2 ]; then
	ok "после смены версии кэш сбрасывается"
else
	fail "кэш не сбросился после смены версии (wget вызван $calls раз)"
fi

# --- установка в образ и права ---------------------------------------------
if grep -q 'pejir-build-check' "$OTA/Makefile"; then
	ok "helper ставится в образ"
else
	fail "в Makefile нет установки pejir-build-check"
fi

if grep -q '"/usr/bin/pejir-build-check"' \
		"$PERENIO/root/usr/share/rpcd/acl.d/luci-app-perenio.json"; then
	ok "в ACL есть грант exec на pejir-build-check"
else
	fail "в ACL нет гранта exec на pejir-build-check"
fi

# --- страница OTA ------------------------------------------------------------
OTA_JS="$OTA/htdocs/luci-static/resources/view/perenio/ota.js"
if [ -f "$OTA_JS" ]; then
	for pat in 'pejir-ota-build' 'buildText(d.official)' "_('Official build')" "_('Unofficial build')"; do
		if grep -Fq "$pat" "$OTA_JS"; then
			ok "в ota.js есть $pat"
		else
			fail "в ota.js нет $pat"
		fi
	done
	if command -v node >/dev/null 2>&1 && node --check "$OTA_JS" >/dev/null 2>&1; then
		ok "ota.js проходит node --check"
	else
		fail "ota.js не проходит node --check"
	fi
else
	fail "нет страницы OTA"
fi

if grep -q 'official=' "$OTA/files/pejir-ota"; then
	ok "helper pejir-ota отдаёт official="
else
	fail "helper pejir-ota не отдаёт official="
fi

# --- значок в шапке ----------------------------------------------------------
IND="$PERENIO/htdocs/luci-static/resources/build-indicator.js"
PRE="$PERENIO/htdocs/luci-static/resources/preload/build-indicator.js"
if [ -f "$IND" ]; then
	ok "модуль значка есть"
	for pat in '/usr/bin/pejir-build-check' "_('Unofficial build')" "data-indicator"; do
		if grep -Fq "$pat" "$IND"; then
			ok "в модуле значка есть $pat"
		else
			fail "в модуле значка нет $pat"
		fi
	done
	if command -v node >/dev/null 2>&1 && node --check "$IND" >/dev/null 2>&1; then
		ok "модуль значка проходит node --check"
	else
		fail "модуль значка не проходит node --check"
	fi
else
	fail "нет модуля значка ($IND)"
fi

if [ -f "$PRE" ]; then
	ok "preload-заглушка значка есть"
else
	fail "нет preload-заглушки значка ($PRE)"
fi

# --- переводы ----------------------------------------------------------------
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
			if (cur == want && s != "")
				found = 1
		}
		END { exit !found }
	' "$1" 2>/dev/null
}

for pair in \
	"$PERENIO/po/ru/luci-app-perenio.po:ru:Unofficial build" \
	"$PERENIO/po/ru/luci-app-perenio.po:ru:This firmware does not match any official release" \
	"$PERENIO/po/be/luci-app-perenio.po:be:Unofficial build" \
	"$PERENIO/po/be/luci-app-perenio.po:be:This firmware does not match any official release" \
	"$OTA/po/ru/luci-app-pejir-ota.po:ru:Build" \
	"$OTA/po/ru/luci-app-pejir-ota.po:ru:Official build" \
	"$OTA/po/ru/luci-app-pejir-ota.po:ru:Unofficial build" \
	"$OTA/po/be/luci-app-pejir-ota.po:be:Build" \
	"$OTA/po/be/luci-app-pejir-ota.po:be:Official build" \
	"$OTA/po/be/luci-app-pejir-ota.po:be:Unofficial build"
do
	pofile="$(echo "$pair" | cut -d: -f1)"
	lang="$(echo "$pair" | cut -d: -f2)"
	msg="$(echo "$pair" | cut -d: -f3-)"

	if po_has "$pofile" "$msg"; then
		ok "$lang: перевод есть - $msg"
	else
		fail "$lang: нет перевода - $msg"
	fi
done

# --- README ------------------------------------------------------------------
# README проекта лежит в репозитории, а не в дереве OpenWrt.
README="$(cd "$(dirname "$0")/.." && pwd)/README.md"
if [ -f "$README" ]; then
	if grep -q 'Официальные сборки и форки' "$README"; then
		ok "в README есть раздел про официальные сборки и форки"
	else
		fail "в README нет раздела про официальные сборки и форки"
	fi
else
	echo "  (README в дереве нет - проверка пропущена)"
fi

echo "---"
if [ "$FAILED" -eq 0 ]; then
	echo "ТЕСТ ПРОЙДЕН"
	exit 0
fi
echo "ПРОВАЛЕНО проверок: $FAILED"
exit 1
