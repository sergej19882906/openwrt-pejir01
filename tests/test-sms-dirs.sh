#!/bin/sh
# Тест: страница SMS показывает переписку (релиз .78).
#
# Дефект, который закрывает тест: после патча 0173 helper отдавал в выгрузке
# ИМЯ каталога ("incoming"), а страница сравнивала его с полным путём
# ("/var/spool/sms/incoming"). Сравнение не сходилось, и переписка выглядела
# пустой - при том что файлы на флешке лежали, а helper отдавал их нормально.
#
# Тест проверяет две стороны:
#   1) helper отдаёт в поле каталога ПОЛНЫЙ путь;
#   2) страница сравнивает каталоги по ИМЕНИ (устойчива к обоим форматам).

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

PAGE="$DEFAULT_TREE/package/luci-app-perenio/htdocs/luci-static/resources/view/perenio/sms.js"
CTL="$DEFAULT_TREE/package/pejir-sms/root/usr/libexec/pejir-sms-ctl"

[ -f "$PAGE" ] || { echo "FAIL: нет файла $PAGE"; exit 1; }
[ -f "$CTL" ] || { echo "FAIL: нет файла $CTL"; exit 1; }

# --- helper: в выгрузке полный путь каталога -------------------------------
WORK="${PEJIR_SMS_DIRS_TEST:-/tmp/pejir-sms-dirs-test}"
rm -rf "$WORK"
mkdir -p "$WORK/pool/incoming" "$WORK/pool/sent"

printf 'From: +79991234567\nDate: 2026-11-28 10:00:00\n\nПривет\n' > "$WORK/pool/incoming/GM510.aaa"
printf 'отправлено\n' > "$WORK/pool/sent/GM510.ccc"

out="$(PEJIR_SPOOL_POOL="$WORK/pool" sh "$CTL" dump 2>/dev/null)"

printf '%s' "$out" | grep -q "@@MSG	$WORK/pool/incoming	GM510.aaa" \
	&& ok "helper отдаёт полный путь каталога входящих" \
	|| fail "helper отдаёт не полный путь каталога (страница покажет пустую переписку)"

printf '%s' "$out" | grep -q "@@MSG	$WORK/pool/sent	GM510.ccc" \
	&& ok "helper отдаёт полный путь каталога отправленных" \
	|| fail "helper отдаёт не полный путь каталога отправленных"

if printf '%s' "$out" | grep -q "@@MSG	incoming	"; then
	fail "helper отдаёт только имя каталога - страница его не узнаёт"
else
	ok "helper больше не отдаёт только имя каталога"
fi

# --- страница: сравнение по имени каталога ---------------------------------
grep -q "function dirName(" "$PAGE" \
	&& ok "в странице есть функция dirName (имя каталога из пути)" \
	|| fail "в странице нет функции dirName - каталоги сравниваются как есть"

if grep -qE "dirName\(m\.dir\) *=== *dirName\(DIR" "$PAGE"; then
	ok "входящие сравниваются по имени каталога"
else
	fail "входящие сравниваются не по имени каталога (переписка будет пустой)"
fi

for v in DIR_OUT DIR_SENT DIR_FAILED; do
	if grep -qE "dirName\(m\.dir\) *=== *dirName\($v\)" "$PAGE"; then
		ok "$v сравнивается по имени каталога"
	else
		fail "$v сравнивается не по имени каталога"
	fi
done

if [ "$FAILED" -eq 0 ]; then
	echo "Все проверки пройдены"
	exit 0
fi
echo "Провалено проверок: $FAILED"
exit 1
