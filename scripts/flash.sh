#!/bin/sh
# Прошивка Perenio PEJIR01 по SSH.
#
# Что делает:
#   1) находит последний релиз (или берёт указанную версию);
#   2) скачивает sysupgrade-образ и файл sha256sums;
#   3) сверяет контрольную сумму;
#   4) проверяет образ на роутере (sysupgrade --test);
#   5) делает резервную копию настроек (sysupgrade -b) и сохраняет её
#      на флешке в /overlay/pejir;
#   6) запускает прошивку. Роутер перезагрузится.
#
# Два режима:
#   remote (по умолчанию) - образ качает сам роутер. Трафик идёт через
#           LTE/WAN роутера, по SSH передаётся только вывод.
#   local  - образ качает этот компьютер, проверяет сумму тут же и
#           заливает на роутер по scp. Полезно, если у роутера нет
#           доступа в интернет, но есть - к вашему компьютеру.
#
# Использование:
#   ./flash.sh                       последний релиз, remote, root@192.168.2.1
#   ./flash.sh 192.168.2.1           другой адрес
#   ./flash.sh -t v25.12.6-pejir01.85 конкретная версия
#   ./flash.sh --local               качать и проверять на этом компьютере
#   ./flash.sh --dry-run             только показать план, ничего не делать
#
# Нужен SSH-клиент (ssh, опционально scp) и curl или wget.

set -u

REPO="sergej19882906/openwrt-pejir01"
ASSET="openwrt-ramips-mt7621-perenio_pejir01-34-BA-squashfs-sysupgrade.bin"
BASE_URL="https://github.com/$REPO/releases/download"

HOST="192.168.2.1"
USER="root"
PORT="22"
TAG=""
MODE="remote"
DRY="no"

# --- разбор аргументов -------------------------------------------------------
while [ $# -gt 0 ]; do
	case "$1" in
		-l|--local)  MODE="local"; shift ;;
		-r|--remote) MODE="remote"; shift ;;
		-n|--dry-run) DRY="yes"; shift ;;
		-t|--tag)    TAG="${2:-}"; shift 2 ;;
		-u|--user)   USER="${2:-}"; shift 2 ;;
		-p|--port)   PORT="${2:-}"; shift 2 ;;
		-h|--help)   sed -n '2,30p' "$0"; exit 0 ;;
		*)           HOST="$1"; shift ;;
	esac
done

say() { printf '%s\n' "$*"; }
die() { printf 'ОШИБКА: %s\n' "$*" >&2; exit 1; }

SSH_OPT="-o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new"

# --- чем качать ---------------------------------------------------------------
if command -v curl >/dev/null 2>&1; then
	fetch() { curl -fsSL -o "$2" "$1"; }
	fetch_text() { curl -fsSL "$1"; }
elif command -v wget >/dev/null 2>&1; then
	fetch() { wget -q -O "$2" "$1"; }
	fetch_text() { wget -q -O - "$1"; }
else
	die "нужен curl или wget"
fi

command -v ssh >/dev/null 2>&1 || die "не найден ssh"

# --- какой релиз ставить ------------------------------------------------------
if [ -z "$TAG" ]; then
	api="https://api.github.com/repos/$REPO/releases/latest"
	say "Ищу последний релиз..."
	raw="$(fetch_text "$api" 2>/dev/null)" || die "не удалось узнать последний релиз"
	TAG="$(printf '%s' "$raw" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)"
	[ -n "$TAG" ] || die "не удалось разобрать последний релиз"
fi

case "$TAG" in
	v*) ;;
	*) TAG="v$TAG" ;;
esac

url="$BASE_URL/$TAG/$ASSET"
say ""
say "Роутер   : $USER@$HOST:$PORT"
say "Версия   : $TAG"
say "Образ    : $ASSET"
say "Режим    : $MODE"
say ""

if [ "$DRY" = "yes" ]; then
	say "Это пробный запуск (--dry-run): ничего не меняется."
	say "Скачать можно так:"
	say "  $url"
	exit 0
fi

# --- временный каталог --------------------------------------------------------
tmp="$(mktemp -d)" || die "не удалось создать временный каталог"
trap 'rm -rf "$tmp"' EXIT INT TERM

# --- скрипт, который выполняется на роутере -----------------------------------
# Параметры: <путь к образу> <путь к файлу sha256sums>
cat > "$tmp/remote.sh" <<'REMOTE_SCRIPT'
set -u
IMG="$1"
SUMS="$2"

say() { printf "%s\n" "$*"; }

if [ ! -s "$IMG" ]; then
	say "НЕТ ФАЛА: $IMG"
	exit 1
fi

want="$(awk -v a="$(basename "$IMG")" '$2 == a { print $1 }' "$SUMS" | head -1)"
[ -n "$want" ] || { say "НЕТ СУММЫ для $(basename "$IMG")"; exit 1; }

got="$(sha256sum "$IMG" | awk '{ print $1 }')"
if [ "$want" != "$got" ]; then
	say "СУММА НЕ СОВПАДАЕТ:"
	say "  ожидалось $want"
	say "  получено  $got"
	exit 1
fi
say "Контрольная сумма совпала: $got"

say "Проверяю образ (sysupgrade --test)..."
if ! sysupgrade --test "$IMG"; then
	say "ОБРАЗ НЕ ПРИНИМАЕТСЯ РОУТЕРОМ - прошивка отменена"
	exit 1
fi

say "Делаю резервную копию настроек..."
mkdir -p /overlay/pejir
if sysupgrade -b /tmp/pejir-backup.tar.gz && [ -s /tmp/pejir-backup.tar.gz ]; then
	cp /tmp/pejir-backup.tar.gz "/overlay/pejir/backup-$(date +%Y%m%d-%H%M).tar.gz" 2>/dev/null \
		&& say "Копия настроек: /overlay/pejir/backup-$(date +%Y%m%d-%H%M).tar.gz"
else
	say "Бэкап не получился, продолжаю без него"
fi

say "Запускаю прошивку. Роутер перезагрузится."
sysupgrade "$IMG"
say "Команда sysupgrade завершилась (роутер уходит в перезагрузку)"
REMOTE_SCRIPT

# --- режим remote: образ качает сам роутер -----------------------------------
if [ "$MODE" = "remote" ]; then
	say "Роутер сам скачает образ (нужен интернет на роутере)."
	ssh -p "$PORT" $SSH_OPT "$USER@$HOST" "
		set -u
		cd /tmp || exit 1
		if [ -x /usr/bin/wget ]; then W=/usr/bin/wget
		elif [ -x /usr/libexec/wget-ssl ]; then W=/usr/libexec/wget-ssl
		else echo 'НЕТ wget с поддержкой TLS'; exit 1; fi
		echo 'Скачиваю $TAG...'
		\$W -q -O '$ASSET' '$url' || exit 1
		\$W -q -O sha256sums '$BASE_URL/$TAG/sha256sums' || exit 1
		sh -s '/tmp/$ASSET' '/tmp/sha256sums'
	" < "$tmp/remote.sh"
	exit $?
fi

# --- режим local: качаем и проверяем тут, заливаем по scp --------------------
command -v scp >/dev/null 2>&1 || die "для --local нужен scp"

say "Качаю образ на этот компьютер..."
fetch "$url" "$tmp/$ASSET" || die "не удалось скачать образ"
fetch "$BASE_URL/$TAG/sha256sums" "$tmp/sha256sums" || die "не удалось скачать sha256sums"

want="$(awk -v a="$ASSET" '$2 == a { print $1 }' "$tmp/sha256sums" | head -1)"
[ -n "$want" ] || die "нет суммы для $ASSET"

if command -v sha256sum >/dev/null 2>&1; then
	got="$(sha256sum "$tmp/$ASSET" | awk '{ print $1 }')"
elif command -v shasum >/dev/null 2>&1; then
	got="$(shasum -a 256 "$tmp/$ASSET" | awk '{ print $1 }')"
else
	die "нужен sha256sum или shasum"
fi

if [ "$want" != "$got" ]; then
	die "сумма не совпала: ожидалось $want, получено $got"
fi
say "Контрольная сумма совпала: $got"

say "Заливаю образ на роутер..."
scp -P "$PORT" $SSH_OPT "$tmp/$ASSET" "$USER@$HOST:/tmp/$ASSET" || die "scp не удался"
scp -P "$PORT" $SSH_OPT "$tmp/sha256sums" "$USER@$HOST:/tmp/sha256sums" || die "scp не удался"

ssh -p "$PORT" $SSH_OPT "$USER@$HOST" "sh -s '/tmp/$ASSET' '/tmp/sha256sums'" < "$tmp/remote.sh"
exit $?
