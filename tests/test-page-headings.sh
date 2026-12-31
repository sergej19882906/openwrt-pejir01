#!/bin/sh
# Тест: заголовки страниц совпадают с названиями пунктов меню (патч 0267).
#
# ЧТО ПРОВЕРЯЕМ:
#   1) заголовок каждой нашей страницы - то же слово, что и название
#      пункта меню («Батарея», «Заводские данные», «Индикация»,
#      «Zigbee-модуль», «Веб-терминал», «Multi-WAN», «Диагностика
#      оборудования», «OTA-обновления»);
#   2) старых заголовков («Батарея и питание (Perenio STM32)»,
#      «Терминал (PEJIR01)», «Обновление прошивки (PEJIR01)» и т.д.)
#      в исходниках страниц больше нет;
#   3) для каждого нового заголовка есть перевод ru и be;
#   4) старых msgid не осталось в каталогах переводов.
#
# На старом дереве тест падает: заголовки страниц ещё старые.

set -u

if [ -n "${OW_TEST:-}" ]; then
	TREE="$OW_TEST"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE"; exit 1; }
else
	TREE="/workspace/ow-test"
	[ -d "$TREE" ] || { echo "FAIL: нет дерева OpenWrt $TREE (задайте OW_TEST)"; exit 1; }
fi

python3 - "$TREE" <<'PYEOF'
import json, os, re, sys

tree = sys.argv[1]
errs = []
oks = []

VIEWS = os.path.join(tree, 'package/luci-app-perenio/htdocs/luci-static/resources/view/perenio')
MENU = os.path.join(tree, 'package/luci-app-perenio/root/usr/share/luci/menu.d/luci-app-perenio.json')
MENU_OTA = os.path.join(tree, 'package/pejir-ota/root/usr/share/luci/menu.d/luci-app-pejir-ota.json')
PO_RU = os.path.join(tree, 'package/luci-app-perenio/po/ru/luci-app-perenio.po')
PO_BE = os.path.join(tree, 'package/luci-app-perenio/po/be/luci-app-perenio.po')
PO_OTA_RU = os.path.join(tree, 'package/pejir-ota/po/ru/luci-app-pejir-ota.po')
PO_OTA_BE = os.path.join(tree, 'package/pejir-ota/po/be/luci-app-pejir-ota.po')

# файл страницы -> заголовок (msgid)
HEADS = {
    'battery.js': 'Battery',
    'idata.js': 'Factory data',
    'led.js': 'LED indication',
    'zigbee.js': 'Zigbee module',
    'term.js': 'Web terminal',
    'mwan.js': 'Multi-WAN',
    'diag.js': 'Hardware diagnostics',
}

OLD = [
    'Battery and power (Perenio STM32)',
    'Factory data (Perenio)',
    'LED indication (Perenio STM32)',
    'Zigbee module (PEJIR01)',
    'Terminal (PEJIR01)',
    'Multi-WAN: WAN and LTE (PEJIR01)',
    'USB, LTE and battery diagnostics (PEJIR01)',
    'USB, LTE and battery diagnostics (Perenio)',
    'Firmware update (PEJIR01)',
    'Telegram bot (PEJIR01)',
    'Battery and power (Perenio)',
    'LED indicators (Perenio)',
]

EXPECT_RU = {
    'Battery': 'Батарея',
    'Factory data': 'Заводские данные',
    'LED indication': 'Индикация',
    'Zigbee module': 'Zigbee-модуль',
    'Web terminal': 'Веб-терминал',
    'Multi-WAN': 'Multi-WAN',
    'Hardware diagnostics': 'Диагностика оборудования',
}

def unq(x):
    parts = re.findall(r'"((?:[^"\\\\]|\\\\.)*)"', x)
    out = ''
    for p in parts:
        out += p.replace('\\\\"', '"').replace('\\\\n', '\\n').replace('\\\\\\\\', '\\\\')
    return out

def load_po(path):
    if not os.path.isfile(path):
        errs.append('нет каталога переводов %s' % os.path.relpath(path, tree))
        return {}
    txt = open(path, encoding='utf-8').read()
    d = {}
    for a, c in re.findall(r'msgid ((?:"(?:[^"\\\\]|\\\\.)*"\s*)+)msgstr ((?:"(?:[^"\\\\]|\\\\.)*"\s*)+)', txt):
        k = unq(a)
        if k:
            d[k] = unq(c)
    return d

# --- 1) заголовки страниц --------------------------------------------------
for fn, head in sorted(HEADS.items()):
    path = os.path.join(VIEWS, fn)
    if not os.path.isfile(path):
        errs.append('нет страницы %s' % fn)
        continue
    s = open(path, encoding='utf-8').read()
    if "_('%s')" % head in s:
        oks.append('%s: заголовок «%s»' % (fn, head))
    else:
        errs.append('%s: нет заголовка «%s»' % (fn, head))

# На странице диагностики есть ещё блок про Zigbee - он тоже переименован.
diag = os.path.join(VIEWS, 'diag.js')
if os.path.isfile(diag):
    s = open(diag, encoding='utf-8').read()
    if "_('Zigbee module')" in s:
        oks.append('diag.js: блок Zigbee - «Zigbee module»')
    else:
        errs.append('diag.js: старый заголовок «Zigbee module (PEJIR01)»')

ota_js = os.path.join(tree, 'package/pejir-ota/htdocs/luci-static/resources/view/perenio/ota.js')
if os.path.isfile(ota_js):
    s = open(ota_js, encoding='utf-8').read()
    if "_('OTA update')" in s:
        oks.append('ota.js: заголовок «OTA update»')
    else:
        errs.append('ota.js: нет заголовка «OTA update»')
else:
    errs.append('нет страницы OTA')

# --- 2) старых заголовков больше нет ---------------------------------------
for fn in sorted(os.listdir(VIEWS)):
    if not fn.endswith('.js'):
        continue
    s = open(os.path.join(VIEWS, fn), encoding='utf-8').read()
    for old in OLD:
        if "_('%s')" % old in s:
            errs.append('%s: остался старый заголовок «%s»' % (fn, old))

# --- 3) заголовок совпадает с названием пункта меню --------------------------
def load_json(path):
    try:
        return json.load(open(path, encoding='utf-8'))
    except Exception as e:
        errs.append('%s: JSON не разбирается: %s' % (os.path.relpath(path, tree), e))
        return {}

menu = load_json(MENU)
titles = {}
for node, val in menu.items():
    t = val.get('title')
    if t:
        titles[val.get('action', {}).get('path')] = t

path_to_head = {
    'perenio/battery': 'Battery',
    'perenio/idata': 'Factory data',
    'perenio/led': 'LED indication',
    'perenio/zigbee': 'Zigbee module',
    'perenio/term': 'Web terminal',
    'perenio/mwan': 'Multi-WAN',
    'perenio/diag': 'Hardware diagnostics',
}

for p, head in sorted(path_to_head.items()):
    got = titles.get(p)
    if got != head:
        errs.append('%s: в меню %r, а заголовок «%s»' % (p, got, head))
    else:
        oks.append('%s: в меню и на странице одно название «%s»' % (p, head))

ota_menu = load_json(MENU_OTA)
ota_titles = [v.get('title') for v in ota_menu.values()]
if 'OTA update' in ota_titles:
    oks.append('пункт OTA в меню: «OTA update»')
else:
    errs.append('пункт OTA в меню не называется «OTA update»: %r' % ota_titles)

# --- 4) переводы -----------------------------------------------------------
ru = load_po(PO_RU)
be = load_po(PO_BE)
ru_ota = load_po(PO_OTA_RU)
be_ota = load_po(PO_OTA_BE)

for mid, want in sorted(EXPECT_RU.items()):
    got = ru.get(mid, '')
    if got != want:
        errs.append('ru: %r -> %r, ожидалось %r' % (mid, got, want))
    else:
        oks.append('ru: %s -> %s' % (mid, got))
    if not be.get(mid, ''):
        errs.append('be: нет перевода для %r' % mid)
    else:
        oks.append('be: %s -> %s' % (mid, be.get(mid, '')))

if ru_ota.get('OTA update', '') != 'OTA-обновления':
    errs.append('ru: нет перевода «OTA-обновления»')
else:
    oks.append('ru: OTA update -> OTA-обновления')

if not be_ota.get('OTA update', ''):
    errs.append('be: нет перевода для OTA update')
else:
    oks.append('be: OTA update -> %s' % be_ota.get('OTA update', ''))

# --- 5) старых msgid в каталогах переводов не осталось ----------------------
for path, tag in ((PO_RU, 'ru'), (PO_BE, 'be'), (PO_OTA_RU, 'ru'), (PO_OTA_BE, 'be')):
    d = load_po(path)
    for old in OLD:
        if old in d:
            errs.append('%s: в каталоге остался старый msgid %r' % (tag, old))

for o in oks:
    print('OK: ' + o)
for e in errs:
    print('FAIL: ' + e)
if errs:
    print('ВСЕГО_ОШИБОК=%d' % len(errs))
    sys.exit(1)
print('ВСЕГО_ОШИБОК=0')
PYEOF
rc=$?
[ "$rc" -eq 0 ] || exit "$rc"

echo "PASS: test-page-headings"
