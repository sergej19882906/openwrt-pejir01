#!/bin/sh
# Тест: перестройка меню LuCI (патч 0266).
#
# ЧТО ПРОВЕРЯЕМ:
#   1) пункты «Батарея», «Заводские данные», «Индикация», «Zigbee-модуль»,
#      «Веб-терминал» и «Диагностика оборудования» лежат в разделе
#      «Система» (admin/system/...);
#   2) «Multi-WAN» и AmneziaWG лежат в разделе «Сеть» (admin/network/...);
#   3) «Telegram-бот» остался в «Службах», «OTA-обновления» - в «Системе»;
#   4) названия пунктов именно такие (это msgid) и для каждого есть
#      перевод ru и be, русский - ровно тот, что просил пользователь;
#   5) стоковая страница «Индикаторы» (LED Configuration) убрана из меню:
#      наш поздний menu.d-файл перекрывает узел admin/system/leds
#      зависимостью, которая на устройстве никогда не выполняется;
#   6) блок диагностики AmneziaWG называется «Диагностика соединения»
#      (msgid "Connection diagnostics"), перевод есть в ru и be;
#   7) ссылка индикатора батареи в панели ведёт на новый путь.
#
# На старом дереве тест падает: пункты лежат в «Состоянии» и «Модеме»,
# а стоковая страница «Индикаторы» видна в меню.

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

python3 - "$TREE" <<'PYEOF'
import json, os, re, sys

tree = sys.argv[1]
errs = []
oks = []

def perenio(p):
    return os.path.join(tree, 'package/luci-app-perenio', p)

MENU = perenio('root/usr/share/luci/menu.d/luci-app-perenio.json')
AWG = os.path.join(tree, 'package/luci-proto-amneziawg/root/usr/share/luci/menu.d/luci-proto-amneziawg.json')
OTA = os.path.join(tree, 'package/pejir-ota/root/usr/share/luci/menu.d/luci-app-pejir-ota.json')
ZZ = perenio('root/usr/share/luci/menu.d/zz-pejir-menu.json')
PO_RU = perenio('po/ru/luci-app-perenio.po')
PO_BE = perenio('po/be/luci-app-perenio.po')
PO_OTA_RU = os.path.join(tree, 'package/pejir-ota/po/ru/luci-app-pejir-ota.po')
PO_OTA_BE = os.path.join(tree, 'package/pejir-ota/po/be/luci-app-pejir-ota.po')
STATUS_JS = os.path.join(tree, 'package/luci-proto-amneziawg/htdocs/luci-static/resources/view/amneziawg/status.js')
PO_AWG_RU = os.path.join(tree, 'package/luci-proto-amneziawg/po/ru/status.po')
PO_AWG_BE = os.path.join(tree, 'package/luci-i18n-pejir-be/po/be/status.po')
BATT = perenio('htdocs/luci-static/resources/battery-indicator.js')

def load_json(path):
    try:
        with open(path, encoding='utf-8') as fh:
            return json.load(fh)
    except Exception as e:
        errs.append('%s: JSON не разбирается: %s' % (os.path.relpath(path, tree), e))
        return {}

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

menu = load_json(MENU)
awg = load_json(AWG)
ota = load_json(OTA)

# --- 1) пункты в нужных разделах -----------------------------------------
moved = {
    'admin/system/perenio-battery': 'Battery',
    'admin/system/perenio-idata': 'Factory data',
    'admin/system/perenio-led': 'LED indication',
    'admin/system/perenio-zigbee': 'Zigbee module',
    'admin/system/perenio-term': 'Web terminal',
    'admin/system/perenio-diag': 'Hardware diagnostics',
    'admin/network/perenio-mwan': 'Multi-WAN',
    'admin/services/perenio-tg': 'Telegram bot',
}

for node, title in sorted(moved.items()):
    if node not in menu:
        errs.append('в меню нет узла %s' % node)
        continue
    got = menu[node].get('title', '')
    if got != title:
        errs.append('%s: название %r, ожидалось %r' % (node, got, title))
    else:
        oks.append('пункт %s («%s»)' % (node, title))

gone = ['admin/status/perenio-battery', 'admin/status/perenio-idata',
        'admin/status/perenio-led', 'admin/status/perenio-zigbee',
        'admin/status/perenio-term', 'admin/status/perenio-mwan',
        'admin/modem/diag']

for node in gone:
    if node in menu:
        errs.append('старый узел %s всё ещё в меню' % node)
    else:
        oks.append('старый узел %s убран' % node)

if 'admin/network/amneziawg' in awg:
    oks.append('AmneziaWG в разделе «Сеть» (admin/network/amneziawg)')
else:
    errs.append('AmneziaWG не перенесён в «Сеть»: нет узла admin/network/amneziawg')

if 'admin/status/amneziawg' in awg:
    errs.append('AmneziaWG всё ещё в разделе «Состояние»')
else:
    oks.append('в разделе «Состояние» AmneziaWG больше нет')

if ota.get('admin/system/pejir-ota', {}).get('title') != 'OTA update':
    errs.append('пункт OTA не переименован в «OTA update»')
else:
    oks.append('пункт «OTA-обновления» в разделе «Система»')

# --- 2) переводы ----------------------------------------------------------
ru = load_po(PO_RU)
be = load_po(PO_BE)
ru_ota = load_po(PO_OTA_RU)
be_ota = load_po(PO_OTA_BE)

expect = [
    ('Battery', 'Батарея'),
    ('Factory data', 'Заводские данные'),
    ('LED indication', 'Индикация'),
    ('Zigbee module', 'Zigbee-модуль'),
    ('Web terminal', 'Веб-терминал'),
    ('Hardware diagnostics', 'Диагностика оборудования'),
    ('Multi-WAN', 'Multi-WAN'),
    ('Telegram bot', 'Telegram-бот'),
]

for mid, want in expect:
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
    errs.append('ru: нет перевода «OTA-обновления» для пункта OTA')
else:
    oks.append('ru: OTA update -> OTA-обновления')

if not be_ota.get('OTA update', ''):
    errs.append('be: нет перевода для пункта OTA')
else:
    oks.append('be: OTA update -> %s' % be_ota.get('OTA update', ''))

# --- 3) стоковая страница «Индикаторы» убрана ---------------------------
if not os.path.isfile(ZZ):
    errs.append('нет файла %s (перекрытие стоковой страницы «Индикаторы»)' % os.path.relpath(ZZ, tree))
else:
    zz = load_json(ZZ)
    leds = zz.get('admin/system/leds', {})
    if not leds:
        errs.append('в %s нет узла admin/system/leds' % os.path.basename(ZZ))
    else:
        if not leds.get('pejir_hidden'):
            errs.append('узел admin/system/leds не помечен как скрытый')
        fs = (leds.get('depends') or {}).get('fs') or {}
        unsat = [p for p in fs if not os.path.exists(os.path.join(tree, p.lstrip('/')))]
        if not fs:
            errs.append('у узла admin/system/leds нет зависимости fs - страница останется в меню')
        elif not unsat:
            errs.append('зависимость узла admin/system/leds выполняется на устройстве - страница останется в меню')
        else:
            oks.append('стоковая «Индикаторы» скрыта зависимостью %s' % ','.join(sorted(unsat)))
    if os.path.basename(ZZ) <= 'luci-mod-system.json':
        errs.append('файл %s сортируется раньше luci-mod-system.json - перекрытие не сработает' % os.path.basename(ZZ))
    else:
        oks.append('файл %s перекрывает стоковое меню' % os.path.basename(ZZ))

# --- 4) «Диагностика соединения» -----------------------------------------
if not os.path.isfile(STATUS_JS):
    errs.append('нет страницы статуса AmneziaWG')
else:
    s = open(STATUS_JS, encoding='utf-8').read()
    if "_('Connection diagnostics')" in s:
        oks.append('заголовок блока - «Connection diagnostics»')
    else:
        errs.append('в status.js нет заголовка «Connection diagnostics»')
    if 'PEJIR01 diagnostics' in s:
        errs.append('в status.js остался старый заголовок «PEJIR01 diagnostics»')

for path, tag in ((PO_AWG_RU, 'ru'), (PO_AWG_BE, 'be')):
    d = load_po(path)
    if not d.get('Connection diagnostics', ''):
        errs.append('%s: нет перевода «Connection diagnostics»' % tag)
    else:
        oks.append('%s: Connection diagnostics -> %s' % (tag, d.get('Connection diagnostics', '')))

# --- 5) ссылка индикатора батареи ----------------------------------------
if not os.path.isfile(BATT):
    errs.append('нет файла индикатора батареи')
else:
    s = open(BATT, encoding='utf-8').read()
    if "'admin/system/perenio-battery'" in s:
        oks.append('индикатор батареи ссылается на новый путь')
    else:
        errs.append('индикатор батареи ссылается на старый путь admin/status/perenio-battery')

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

echo "PASS: test-menu-restructured"
