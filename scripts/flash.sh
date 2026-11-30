#!/bin/sh
# Прошивка Perenio PEJIR01 по SSH.
#
# СКРИПТ МОЖНО ЗАПУСКА И НА САМОМ РОУТЕРЕ (тогда curl не нужен, есть wget):
#
#   wget -O /tmp/flash.sh "https://github.com/sergej19882906/openwrt-pejir01/releases/download/v25.12.6-pejir01.85/flash.sh"
#   chmod +x /tmp/flash.sh
#   /tmp/flash.sh --dry-run
#   /tmp/flash.sh
#
# И с компьютера/телефона - тогда образ качает роутер сам (режим remote)
# или ваш компьютер (режим local, --local).
#
# Три режима:
#   self   (по умолчанию, если скрипт запущен на роутере) - образ качает
#           сам роутер через wget, сверяет сумму, проверяет образ
#           (sysupgrade --test), чистит верхний слой, делает бэкап
#           настроек и прошивает. SSH не нужен.
#   remote - скрипт запущен на компьютере/телефоне, образ качает сам
#           роутер по SSH. Трафик идёт через LTE/WAN роутера, по SSH
#           передаётся только вывод.
#   local  - скрипт запущен на компьютере/телефоне, образ качает и
#           проверяет этот компьютер, на роутер заливает по scp. Нужен
#           интернет на компьютере, на роутере - не нужен.
#
# Использование:
#   ./flash.sh                       последний релиз, root@192.168.2.1
#   ./flash.sh 192.168.2.1           другой адрес
#   ./flash.sh -t v25.12.6-pejir01.85 конкретная версия
#   ./flash.sh --local               качать и проверять на этом компьютере
#   ./flash.sh --dry-run             только показать план, ничего не делать
#
# Нужен SSH-клиент (ssh, опционально scp) в режимах remote/local,
# curl или wget в любом режиме.

set -u

REPO="sergej19882906/openwrt-pejir01"
ASSET="openwrt-ramips-mt7621-perenio_pejir01-34-BA-squashfs-sysupgrade.bin"
BASE_URL="https://github.com/$REPO/releases/download"
DEFAULT_TAG="v25.12.6-pejir01.85"

HOST="192.168.2.1"
USER="root"
PORT="22"
TAG=""
MODE=""
DRY="no"

# --- разбор аргументов -------------------------------------------------------
while [ $# -gt 0 ]; do
	case "$1" in
		-l|--local)  MODE="local"; shift ;;
		-r|--remote) MODE="remote"; shift ;;
		-s|--self)   MODE="self"; shift ;;
		-n|--dry-run) DRY="yes"; shift ;;
		-t|--tag)    TAG="${2:-}"; shift 2 ;;
		-u|--user)   USER="${2:-}"; shift 2 ;;
		-p|--port)   PORT="${2:-}"; shift 2 ;;
		-h|--help)   sed -n '2,38p' "$0"; exit 0 ;;
		*)           HOST="$1"; shift ;;
	esac
done

say() { printf '%s\n' "$*"; }
die() { printf 'ОШИБКА: %s\n' "$*" >&2; exit 1; }

SSH_OPT="-o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new"

# --- мы на роутере? -----------------------------------------------------------
# Признак: /etc/openwrt_release есть только на самом устройстве. В этом
# случае curl отсутствует, зато есть wget, и проще прошивать прямо тут.
on_router() { [ -f /etc/openwrt_release ]; }

if [ -z "$MODE" ]; then
	if on_router; then MODE="self"; else MODE="remote"; fi
fi

# --- чем качать ---------------------------------------------------------------
# На роутере curl нет, есть wget (GNU wget с TLS). Если проверка сертификата
# не прошла (старые корни CA) - повторяем без проверки: сумму образа мы всё
# равно сверяем, а канал идёт по HTTPS.
if command -v curl >/dev/null 2>&1; then
	fetch() { curl -fsSL -o "$2" "$1"; }
	fetch_text() { curl -fsSL "$1"; }
elif command -v wget >/dev/null 2>&1; then
	fetch() {
		wget -q -T 60 -O "$2" "$1" 2>/dev/null && return 0
		wget -q -T 60 --no-check-certificate -O "$2" "$1" 2>/dev/null
	}
	fetch_text() {
		wget -q -T 30 -O - "$1" 2>/dev/null && return 0
		wget -q -T 30 --no-check-certificate -O - "$1" 2>/dev/null
	}
else
	die "нужен curl или wget"
fi

# --- какой релиз ставить ------------------------------------------------------
if [ -z "$TAG" ]; then
	api="https://api.github.com/repos/$REPO/releases/latest"
	say "Ищу последний релиз..."
	raw="$(fetch_text "$api" 2>/dev/null)" || raw=""
	TAG="$(printf '%s' "$raw" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)"
	if [ -z "$TAG" ]; then
		TAG="$DEFAULT_TAG"
		say "Не удалось узнать последний релиз, беру $TAG"
	fi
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

# Чистим верхний слой overlay от протухших копий файлов наших пакетов.
# Без этого старые копии переживают прошивку и перекрывают свежие файлы
# из образа (в apk-образе нет списков файлов пакетов, по которым шла
# штатная чистка). Тот же helper использует OTA-модуль.
OVL_PURGE="/usr/bin/pejir-ovl-purge"
if [ ! -x "$OVL_PURGE" ]; then
	OVL_PURGE="$(command -v pejir-ovl-purge 2>/dev/null)"
fi
if [ -n "$OVL_PURGE" ] && [ -x "$OVL_PURGE" ]; then
	say "Чищу верхний слой от старых копий файлов..."
	"$OVL_PURGE" || say "Чистка верхнего слоя не удалась, продолжаю"
else
	say "helper очистки верхнего слоя не найден, продолжаю без чистки"
fi

say "Делаю резервную копию настроек..."
mkdir -p /overlay/pejir
if sysupgrade -b /tmp/pejir-backup.tar.gz >/dev/null 2>&1 && [ -s /tmp/pejir-backup.tar.gz ]; then
	cp /tmp/pejir-backup.tar.gz "/overlay/pejir/backup-$(date +%Y%m%d-%H%M).tar.gz" 2>/dev/null \
		&& say "Копия настроек: /overlay/pejir/backup-$(date +%Y%m%d-%H%M).tar.gz"
else
	say "Бэкап не получился, продолжаю без него"
fi

say "Запускаю прошивку. Роутер перезагрузится, соединение оборвётся."
sysupgrade "$IMG"
say "Команда sysupgrade завершилась (роутер уходит в перезагрузку)"
REMOTE_SCRIPT

# --- режим self: скрипт запущен на самом роутере ------------------------------
if [ "$MODE" = "self" ]; then
	say "Скачиваю образ на роутер (нужен интернет на роутере)..."
	mkdir -p /tmp/pejir-flash

	# /tmp на роутере - это оперативная память. Образ занимает ~18 МБ,
	# поэтому предупреждаем, если места мало.
	if command -v df >/dev/null 2>&1; then
		free_kb="$(df -k /tmp 2>/dev/null | awk 'NR==2 { print $4 }')"
		case "$free_kb" in
			''|*[!0-9]*) : ;;
			*)
				if [ "$free_kb" -lt 30000 ]; then
					say "Внимание: в /tmp свободно $((free_kb / 1024)) МБ, образу нужно ~20 МБ"
					say "Освободите память (или прошейте с компьютера в режиме --local)"
				fi
				;;
		esac
	fi

	fetch "$url" "/tmp/pejir-flash/$ASSET" || die "не удалось скачать образ"
	fetch "$BASE_URL/$TAG/sha256sums" "/tmp/pejir-flash/sha256sums" || die "не удалось скачать sha256sums"
	sh "$tmp/remote.sh" "/tmp/pejir-flash/$ASSET" "/tmp/pejir-flash/sha256sums"
	exit $?
fi

# --- режим remote: образ качает сам роутер -----------------------------------
if [ "$MODE" = "remote" ]; then
	command -v ssh >/dev/null 2>&1 || die "не найден ssh"
	say "Роутер сам скачает образ (нужен интернет на роутере)."
	ssh -p "$PORT" $SSH_OPT "$USER@$HOST" "
		set -u
		cd /tmp || exit 1
		if [ -x /usr/bin/wget ]; then W=/usr/bin/wget
		elif [ -x /usr/libexec/wget-ssl ]; then W=/usr/libexec/wget-ssl
		else echo 'НЕТ wget с поддержкой TLS'; exit 1; fi
		echo 'Скачиваю $TAG...'
		\$W -q -T 60 -O '$ASSET' '$url' || exit 1
		\$W -q -T 30 -O sha256sums '$BASE_URL/$TAG/sha256sums' || exit 1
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
