#!/bin/sh
# VERSION=0.6.10
# OWRTPSIPHON_ID=tan4ig-owrt-psiphon
# OWRTPsiphon 0.6.10 — LuCI controller for bepass-org/warp-plus (--cfon).
# Repository: Tan4ig/owrt-psiphon
# Independent project; not affiliated with Psiphon Inc. or Cloudflare, Inc.
set -eu
APP_VER="0.6.10"; APP="/opt/owrt-psiphon"; RUN="/var/run/owrt-psiphon"
CTLP="/usr/libexec/owrt-psiphon/owrt-psiphonctl"; TMP="/tmp/owrt-psiphon-install.$$"; WPV="1.2.6"
NO_LUCI=0; UPGRADE=0; NO_START=0
for a in "$@"; do case "$a" in
--no-luci) NO_LUCI=1 ;; --upgrade) UPGRADE=1 ;; --no-start) NO_START=1 ;;
-h|--help) printf 'OWRTPsiphon %s\n  --no-luci  без LuCI\n  --upgrade  обновить, сохранив настройки и состояние службы\n  --no-start не запускать службу и подбор\n' "$APP_VER"; exit 0 ;;
-V|--version) printf '%s\n' "$APP_VER"; exit 0 ;;
*) printf 'Неизвестный аргумент: %s\n' "$a" >&2; exit 2 ;;
esac; done
if [ -t 1 ]; then CG='\033[1;32m'; CR='\033[1;31m'; CY='\033[1;33m'; C0='\033[0m'; else CG=''; CR=''; CY=''; C0=''; fi
log() { printf "${CG}[OWRTPsiphon]${C0} %s\n" "$*"; }
warn() { printf "${CY}[ВНИМАНИЕ]${C0} %s\n" "$*" >&2; }
fail() { printf "${CR}[ОШИБКА]${C0} %s\n" "$*" >&2; exit 1; }
trap 'rm -rf "$TMP" 2>/dev/null || true' EXIT
trap 'rm -rf "$TMP" 2>/dev/null || true; exit 130' INT
trap 'rm -rf "$TMP" 2>/dev/null || true; exit 143' TERM
[ "$(id -u)" = 0 ] || fail 'Запустите от root.'
mkdir -p "$TMP" "$APP" "$APP/cache" "$RUN" || fail 'Не удалось создать каталоги.'
PKG_UPD=0
pkg_install() {
	if command -v apk >/dev/null 2>&1; then
		[ "$PKG_UPD" = 1 ] || { apk update >/dev/null 2>&1 || true; PKG_UPD=1; }
		apk add "$1" >/dev/null 2>&1 || apk add --no-cache "$1"
	elif command -v opkg >/dev/null 2>&1; then
		[ "$PKG_UPD" = 1 ] || { opkg update >/dev/null 2>&1 || true; PKG_UPD=1; }
		opkg install "$1"
	else return 1; fi
}
pkg_remove() {
	if command -v apk >/dev/null 2>&1; then apk del "$1" >/dev/null 2>&1 || true
	elif command -v opkg >/dev/null 2>&1; then opkg remove "$1" >/dev/null 2>&1 || true; fi
}
curl_big() { curl -4 -fL --connect-timeout 15 --max-time 300 --speed-time 30 --speed-limit 1024 --retry 2 --retry-delay 2 "$@"; }
mkbytes() { f="$1"; shift; fmt=""; for b in "$@"; do fmt="${fmt}\\$(printf '%03o' "$b")"; done; printf "$fmt" > "$f"; }
ddbytes() { dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null > "$TMP/.rd"; }
elf_ok() {
	[ -s "$1" ] || return 1
	ddbytes "$1" 0 4; printf '\177ELF' > "$TMP/.ex"; cmp -s "$TMP/.rd" "$TMP/.ex" || return 1
	ddbytes "$1" 4 1; mkbytes "$TMP/.ex" "$2"; cmp -s "$TMP/.rd" "$TMP/.ex" || return 1
	ddbytes "$1" 5 1; mkbytes "$TMP/.ex" "$3"; cmp -s "$TMP/.rd" "$TMP/.ex" || return 1
	lo=$(( $4 % 256 )); hi=$(( $4 / 256 ))
	if [ "$3" = 1 ]; then mkbytes "$TMP/.ex" "$lo" "$hi"; else mkbytes "$TMP/.ex" "$hi" "$lo"; fi
	ddbytes "$1" 18 2; cmp -s "$TMP/.rd" "$TMP/.ex"
}
sh_end() { ddbytes /bin/sh 5 1; mkbytes "$TMP/.ex" 2; if cmp -s "$TMP/.rd" "$TMP/.ex"; then printf 2; else printf 1; fi; }
m="$(uname -m)"
case "$m" in
aarch64|arm64) WA=linux-arm64; WC=2; WE=1; WM=183 ;;
armv7*|armhf) WA=linux-armv7; WC=1; WE=1; WM=40 ;;
armv6*|armv5*|arm*) WA=linux-armv6; WC=1; WE=1; WM=40 ;;
mips64el|mips64le) WA=linux-mips64le; WC=2; WE=1; WM=8 ;;
mips64) WC=2; WM=8; WE="$(sh_end)"; [ "$WE" = 1 ] && WA=linux-mips64le || WA=linux-mips64 ;;
mipsel|mipsle) WA=linux-mipsle; WC=1; WE=1; WM=8 ;;
mips) WC=1; WM=8; WE="$(sh_end)"; [ "$WE" = 1 ] && WA=linux-mipsle || WA=linux-mips ;;
x86_64|amd64) WA=linux-amd64; WC=2; WE=1; WM=62 ;;
i386|i486|i586|i686) WA=linux-386; WC=1; WE=1; WM=3 ;;
*) fail "Неподдерживаемая архитектура: $m. Установка отменена." ;;
esac
command -v curl >/dev/null 2>&1 || { log 'Установка curl...'; pkg_install curl || fail 'Не удалось установить curl.'; }
[ -s /etc/ssl/certs/ca-certificates.crt ] || warn 'Нет CA-сертификатов (обычно приходят с curl). Если HTTPS не работает — поставьте ca-bundle вручную.'
command -v uci >/dev/null 2>&1 || fail 'Не найден UCI.'
command -v jsonfilter >/dev/null 2>&1 || fail 'Не найден jsonfilter.'
command -v cmp >/dev/null 2>&1 || fail 'Не найден cmp (busybox).'
avail() { df -k "$1" 2>/dev/null | awk 'NR==2{print $4+0}'; }
wp_ver() { if command -v timeout >/dev/null 2>&1; then timeout 8 "$1" version 2>&1; else "$1" version 2>&1; fi | grep -Eo 'v?[0-9]+\.[0-9]+\.[0-9]+' | head -n 1; }
UZ=0
ensure_unzip() { command -v unzip >/dev/null 2>&1 && return 0; pkg_install unzip >/dev/null 2>&1 && UZ=1 || fail 'Не удалось установить unzip.'; }
zip_get() {
	mm="$(unzip -l "$1" 2>/dev/null | awk '{print $NF}' | grep -E '(^|/)warp-plus$' | head -n 1)"
	if [ -n "$mm" ] && unzip -p "$1" "$mm" > "$2" 2>/dev/null && [ -s "$2" ]; then return 0; fi
	rm -f "$2"; dd2="$2.d"; mkdir -p "$dd2"
	unzip -o -q "$1" -d "$dd2" >/dev/null 2>&1 || { rm -rf "$dd2"; return 1; }
	cc2="$(find "$dd2" -type f -name warp-plus 2>/dev/null | head -n 1)"
	[ -n "$cc2" ] && [ -s "$cc2" ] && cat "$cc2" > "$2"
	rm -rf "$dd2"; [ -s "$2" ]
}
if [ -f "$APP/warp-plus" ] && ! elf_ok "$APP/warp-plus" "$WC" "$WE" "$WM"; then
	warn 'Текущий бинарник не соответствует архитектуре — удаляю.'; rm -f "$APP/warp-plus"
fi
if [ ! -x "$APP/warp-plus" ]; then
	at="$(avail /tmp)"; aa="$(avail "$APP")"; [ -n "$at" ] || at=0; [ -n "$aa" ] || aa=0
	[ "$aa" -ge 30720 ] || fail "Мало места в $APP: ${aa} КБ (нужно ≥ 30 МБ). Используйте extroot/USB."
	if [ "$at" -ge 49152 ]; then dest="$TMP/warp.new"; else dest="$APP/warp.new"; warn "Мало места в /tmp — распаковка напрямую в $APP."; fi
	log "Загрузка warp-plus v${WPV} (${WA})..."
	curl_big "https://github.com/bepass-org/warp-plus/releases/download/v${WPV}/warp-plus_${WA}.zip" -o "$TMP/wp.zip" || fail "Ошибка загрузки warp-plus (${WA})."
	ensure_unzip
	zip_get "$TMP/wp.zip" "$dest" || fail 'Не удалось извлечь бинарник из архива.'
	rm -f "$TMP/wp.zip"
	elf_ok "$dest" "$WC" "$WE" "$WM" || fail "Бинарник не прошёл проверку ELF (class=$WC endian=$WE machine=$WM)."
	chmod 755 "$dest"
	[ ! -x "$APP/warp-plus" ] || cp -p "$APP/warp-plus" "$APP/warp.bak" 2>/dev/null || true
	mv -f "$dest" "$APP/warp-plus"
	v="$(wp_ver "$APP/warp-plus" || true)"
	if [ -z "$v" ] && [ -s "$APP/warp.bak" ]; then mv -f "$APP/warp.bak" "$APP/warp-plus"; fail 'Новый бинарник не запускается — возвращён прежний.'; fi
	printf '%s\n' "${v:-v$WPV}" > "$APP/warp.version"; rm -f "$APP/warp.bak"
else
	log "warp-plus уже установлен ($(cat "$APP/warp.version" 2>/dev/null || echo "$WPV"))."
	[ -s "$APP/warp.version" ] || printf '%s\n' "$(wp_ver "$APP/warp-plus" || echo "v$WPV")" > "$APP/warp.version"
fi
[ "$UZ" = 0 ] || pkg_remove unzip
LAN="$(uci -q get network.lan.ipaddr 2>/dev/null | cut -d/ -f1 || true)"
case "$LAN" in ''|*[!0-9.]*) LAN="192.168.1.1" ;; esac
if [ ! -f /etc/config/owrt-psiphon ]; then
	cat << EOF > /etc/config/owrt-psiphon
config owrt-psiphon 'main'
	option enabled '1'
	option autostart '1'
	option auto_scan_boot '1'
	option watchdog_hours 'boot'
	option country 'FI'
	option last_good_country 'FI'
	option bind '$LAN'
	option port '8086'
	option endpoint '188.114.99.150:1701'
	option test_url 'http://example.com'
EOF
	log "Создана конфигурация (SOCKS5 ${LAN}:8086)."
else
	ug() { uci -q get "owrt-psiphon.main.$1" 2>/dev/null || true; }
	[ "$(ug test_url)" = "https://ipinfo.io" ] && uci -q set owrt-psiphon.main.test_url='http://example.com'
	[ -n "$(ug last_good_country)" ] || uci -q set owrt-psiphon.main.last_good_country="$(ug country || echo FI)"
	[ -n "$(ug autostart)" ] || uci -q set owrt-psiphon.main.autostart='1'
	[ -n "$(ug auto_scan_boot)" ] || uci -q set owrt-psiphon.main.auto_scan_boot='0'
	[ -n "$(ug enabled)" ] || uci -q set owrt-psiphon.main.enabled='0'
	[ -n "$(ug country)" ] || uci -q set owrt-psiphon.main.country='FI'
	case "$(ug watchdog_hours)" in 0|1|2|3|6|boot) ;; *) uci -q set owrt-psiphon.main.watchdog_hours='0' ;; esac
	case "$(ug port)" in ''|*[!0-9]*) uci -q set owrt-psiphon.main.port='8086' ;; esac
	b="$(ug bind)"
	case "$b" in
	''|*[!0-9.]*) uci -q set owrt-psiphon.main.bind="$LAN" ;;
	192.168.1.1) if [ "$LAN" != "192.168.1.1" ] && ! { command -v ip >/dev/null 2>&1 && ip -4 -o addr show 2>/dev/null | grep -q " $b/"; }; then
		uci -q set owrt-psiphon.main.bind="$LAN"; log "Адрес SOCKS5 исправлен на $LAN"; fi ;;
	esac
	uci -q commit owrt-psiphon
fi
mkdir -p /etc/init.d /usr/libexec/rpcd /usr/libexec/owrt-psiphon /usr/share/luci/menu.d /usr/share/rpcd/acl.d /www/luci-static/resources/view/owrt-psiphon

cat << 'EOF' > /etc/init.d/owrt-psiphon
#!/bin/sh /etc/rc.common
USE_PROCD=1
START=95
STOP=10
BIN="/opt/owrt-psiphon/warp-plus"
CACHE="/opt/owrt-psiphon/cache"
RUN="/var/run/owrt-psiphon"
CTL="/usr/libexec/owrt-psiphon/owrt-psiphonctl"
start_service() {
	[ -x "$BIN" ] || return 1
	. /lib/functions.sh
	config_load owrt-psiphon
	local enabled country bind port endpoint test_url
	config_get_bool enabled main enabled 0
	[ "$enabled" -eq 1 ] || return 0
	config_get country main country FI
	config_get bind main bind 192.168.1.1
	config_get port main port 8086
	config_get endpoint main endpoint "188.114.99.150:1701"
	config_get test_url main test_url "http://example.com"
	case "$country" in [A-Z][A-Z]) ;; *) country=FI ;; esac
	case "$port" in ''|*[!0-9]*) port=8086 ;; esac
	[ "$port" -ge 1 ] 2>/dev/null && [ "$port" -le 65535 ] 2>/dev/null || port=8086
	case "$bind" in ''|*[!0-9.]*) bind=192.168.1.1 ;; esac
	case "$test_url" in http://*|https://*) ;; *) test_url="http://example.com" ;; esac
	case "$endpoint" in ''|*[!A-Za-z0-9.:_-]*) endpoint="" ;; esac
	mkdir -p "$CACHE" "$RUN"
	rm -f "$RUN/probe.state" "$RUN/stopped.flag"
	procd_open_instance main
	if [ -n "$endpoint" ]; then
		procd_set_param command "$BIN" -4 -e "$endpoint" --cfon --country "$country" -b "${bind}:${port}" --cache-dir "$CACHE" --test-url "$test_url"
	else
		procd_set_param command "$BIN" -4 --cfon --country "$country" -b "${bind}:${port}" --cache-dir "$CACHE" --test-url "$test_url"
	fi
	procd_set_param respawn 3600 10 0
	procd_set_param stdout 1
	procd_set_param stderr 1
	procd_close_instance
}
stop_service() { rm -f /var/run/owrt-psiphon/probe.state; }
boot() {
	. /lib/functions.sh
	config_load owrt-psiphon
	local autostart auto_scan_boot watchdog_hours
	config_get_bool autostart main autostart 1
	config_get_bool auto_scan_boot main auto_scan_boot 0
	config_get watchdog_hours main watchdog_hours 0
	mkdir -p "$RUN"
	rm -f "$RUN/boot.done" "$RUN/backoff.state" "$RUN/stopped.flag" "$RUN/scan-state.json" \
		"$RUN/switch-state.json" "$RUN/warp-update.json" "$RUN/app-update.json" \
		"$RUN/scan-abort.flag" "$RUN"/*.pid 2>/dev/null || true
	rm -rf "$RUN"/*.lock.d 2>/dev/null || true
	if [ "$autostart" -eq 1 ]; then
		uci -q set owrt-psiphon.main.enabled='1' && uci -q commit owrt-psiphon
		start
	else
		uci -q set owrt-psiphon.main.enabled='0' && uci -q commit owrt-psiphon
	fi
	if [ -x "$CTL" ] && { [ "$auto_scan_boot" -eq 1 ] || [ "$watchdog_hours" = boot ]; }; then
		"$CTL" boot_check >/dev/null 2>&1 || true
	fi
}
service_triggers() { procd_add_reload_trigger owrt-psiphon; }
EOF

cat << 'EOF' > /usr/libexec/rpcd/owrt-psiphon
#!/bin/sh
CTL="/usr/libexec/owrt-psiphon/owrt-psiphonctl"
bad() { printf '{"ok":false,"message":"%s"}\n' "$1"; exit 0; }
case "$1" in
list) printf '{"status":{},"start":{},"stop":{},"stop_scan":{},"set_country":{"country":"FI"},"set_auto":{"autostart":"1","auto_scan_boot":"0","watchdog_hours":"0"},"probe":{},"scan":{},"scan_first":{},"scan_status":{},"check_update":{},"apply_update":{},"check_warp_update":{},"apply_warp_update":{},"uninstall":{}}\n' ;;
call)
	in="$(cat)"; [ -n "$in" ] || in="{}"
	case "$2" in
	status|start|stop|stop_scan|probe|scan|scan_first|scan_status|check_update|apply_update|check_warp_update|apply_warp_update|uninstall) exec "$CTL" "$2" ;;
	set_country)
		c="$(jsonfilter -s "$in" -e '@.country' 2>/dev/null || true)"
		case "$c" in [A-Z][A-Z]) exec "$CTL" set_country "$c" ;; *) bad 'Некорректный код страны' ;; esac ;;
	set_auto)
		a="$(jsonfilter -s "$in" -e '@.autostart' 2>/dev/null || true)"
		b="$(jsonfilter -s "$in" -e '@.auto_scan_boot' 2>/dev/null || true)"
		w="$(jsonfilter -s "$in" -e '@.watchdog_hours' 2>/dev/null || true)"
		[ "$a" = true ] && a=1; [ "$a" = false ] && a=0
		[ "$b" = true ] && b=1; [ "$b" = false ] && b=0
		case "$a" in 0|1) ;; *) bad 'Некорректный autostart' ;; esac
		case "$b" in 0|1) ;; *) bad 'Некорректный auto_scan_boot' ;; esac
		case "$w" in 0|1|2|3|6|boot) ;; *) bad 'Некорректный watchdog_hours' ;; esac
		exec "$CTL" set_auto "$a" "$b" "$w" ;;
	*) bad 'Unknown method' ;;
	esac ;;
*) bad 'Unknown action' ;;
esac
EOF

cat << 'EOF' > /usr/libexec/owrt-psiphon/owrt-psiphonctl
#!/bin/sh
APP=/opt/owrt-psiphon
RUN=/var/run/owrt-psiphon
BIN="$APP/warp-plus"
CTL=/usr/libexec/owrt-psiphon/owrt-psiphonctl
CFG=owrt-psiphon.main
REPO_URL="https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh"
WARP_API="https://api.github.com/repos/bepass-org/warp-plus/releases/latest"
CODES="FI SE PL DE NL DK NO AT CH FR BE GB IE ES IT RS CA US IN SG JP AU"
NC="$(printf '%s\n' $CODES | wc -l | tr -d ' ')"
mkdir -p "$RUN" 2>/dev/null || true
ST="$RUN/scan-state.json"; HI="$APP/scan-results.json"
PB="$RUN/probe.state"; SF="$RUN/stopped.flag"; AF="$RUN/scan-abort.flag"
SPID="$RUN/scan-probe.pid"; WPID="$RUN/scan-worker.pid"; BGP="$RUN/bg-ready.pid"
SWP="$RUN/switch.pid"; SWS="$RUN/switch-state.json"; WUS="$RUN/warp-update.json"
AUS="$RUN/app-update.json"; UPP="$RUN/update.pid"; BO="$RUN/backoff.state"; BD="$RUN/boot.done"
LS="$RUN/scan.lock"; LW="$RUN/watchdog.lock"; LX="$RUN/switch.lock"; LH="$RUN/history.lock"
TD="$RUN/.t.$$"; mkdir -p "$TD" 2>/dev/null || true
now() { date +%s 2>/dev/null || echo 0; }
nap() { usleep "${1:-200000}" 2>/dev/null || sleep 1; }
jf() { jsonfilter -s "$1" -e "$2" 2>/dev/null || true; }
ug() { uci -q get "$CFG.$1" 2>/dev/null || true; }
esc() { printf '%s' "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g'; }
reply() { printf '{"ok":%s,"message":"%s"}\n' "$1" "$(esc "$2")"; }
vc() { for i in $CODES; do [ "$i" = "$1" ] && return 0; done; return 1; }
vp() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }
vi() { printf '%s' "$1" | awk -F. 'NF==4{for(i=1;i<=4;i++) if($i !~ /^[0-9]+$/ || $i+0>255) exit 1; exit 0} {exit 1}'; }
BIND="$(ug bind)"; vi "$BIND" || BIND="$(uci -q get network.lan.ipaddr 2>/dev/null | cut -d/ -f1)"
vi "$BIND" || BIND=192.168.1.1
PORT="$(ug port)"; vp "$PORT" || PORT=8086
CTRY="$(ug country)"; vc "$CTRY" || CTRY=FI
EP="$(ug endpoint)"; case "$EP" in ''|*[!A-Za-z0-9.:_-]*) EP="" ;; esac
TU="$(ug test_url)"; case "$TU" in http://*|https://*) ;; *) TU="http://example.com" ;; esac
cmeta() { curl -4 -fsSL --connect-timeout 10 --max-time 15 --retry 1 "$@" 2>/dev/null || true; }
cbig() { curl -4 -fL --connect-timeout 15 --max-time 300 --speed-time 30 --speed-limit 1024 --retry 2 --retry-delay 2 "$@"; }
pcmd() { tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null || true; }
palive() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; kill -0 "$1" 2>/dev/null; }
isctl() { palive "$1" || return 1; case "$(pcmd "$1")" in *owrt-psiphonctl*) return 0 ;; esac; return 1; }
iswp() { palive "$1" || return 1; case "$(pcmd "$1")" in *"$APP/warp-plus"*) return 0 ;; esac; return 1; }
isprobe() { iswp "$1" || return 1; case "$(pcmd "$1")" in *"127.0.0.1:18"*) return 0 ;; esac; return 1; }
ktree() { for c in $(cat "/proc/$1/task/$1/children" 2>/dev/null || true); do case "$c" in ''|*[!0-9]*) continue ;; esac; ktree "$c"; kill -TERM "$c" 2>/dev/null || true; done; }
twk() {
	p="$1"; fn="$2"; t="${3:-5}"
	palive "$p" || return 0; "$fn" "$p" || return 0
	ktree "$p"; kill -TERM "$p" 2>/dev/null || true
	d=$(( $(now) + t ))
	while [ "$(now)" -lt "$d" ]; do palive "$p" || return 0; nap 200000; done
	"$fn" "$p" || return 0
	ktree "$p"; kill -KILL "$p" 2>/dev/null || true; return 0
}
spid() { p="$(cat "$1" 2>/dev/null || true)"; [ -n "$p" ] && twk "$p" "$2" "${3:-5}"; rm -f "$1"; }
wppids() {
	if command -v pgrep >/dev/null 2>&1; then pgrep -f "$APP/warp-plus" 2>/dev/null || true; return 0; fi
	for d in /proc/[0-9]*; do p="${d#/proc/}"; [ "$p" = "$$" ] && continue; iswp "$p" && printf '%s\n' "$p"; done
}
probepids() {
	if command -v pgrep >/dev/null 2>&1; then pgrep -f "127\.0\.0\.1:18" 2>/dev/null || true; return 0; fi
	for d in /proc/[0-9]*; do p="${d#/proc/}"; isprobe "$p" && printf '%s\n' "$p"; done
}
FL=0; command -v flock >/dev/null 2>&1 && FL=1
lopen() { eval "exec $1>\"$2\"" 2>/dev/null; }
lclose() { eval "exec $1>&-" 2>/dev/null || true; }
down() { [ -d "$1" ] || return 1; isctl "$(cat "$1/pid" 2>/dev/null)"; }
dtake() {
	d="$1.d"
	if mkdir "$d" 2>/dev/null; then printf '%s\n' "$$" > "$d/pid"; return 0; fi
	down "$d" && return 1
	rm -rf "$d" 2>/dev/null || true
	mkdir "$d" 2>/dev/null || return 1
	printf '%s\n' "$$" > "$d/pid"
	[ "$(cat "$d/pid" 2>/dev/null)" = "$$" ]
}
ltry() {
	if [ "$FL" = 1 ]; then
		lopen "$1" "$2" || return 1
		flock -n "$1" 2>/dev/null && return 0
		lclose "$1"; return 1
	fi
	dtake "$2"
}
lwait() { n=0; while [ "$n" -lt "${3:-25}" ]; do ltry "$1" "$2" && return 0; nap 100000; n=$((n+1)); done; return 1; }
lrel() { [ "$FL" = 1 ] && lclose "$1"; rm -rf "$2.d" 2>/dev/null || true; }
lbusy() {
	if [ "$FL" = 1 ]; then
		if ( lopen 9 "$1" && flock -n 9 ) 2>/dev/null; then return 1; fi
		return 0
	fi
	down "$1.d"
}
scanning() { lbusy "$LS"; }
bg() {
	k="$1"; c="$2"; a="${3:-}"; r=""
	for f in 4 5 6 7 8 9; do [ "$f" = "$k" ] || r="$r $f>&-"; done
	if command -v setsid >/dev/null 2>&1; then eval "setsid '$CTL' '$c' '$a' </dev/null >/dev/null 2>&1 $r &"
	else eval "'$CTL' '$c' '$a' </dev/null >/dev/null 2>&1 $r &"; fi
}
mpid() {
	s="$(ubus call service list '{"name":"owrt-psiphon"}' 2>/dev/null || true)"
	[ -n "$_s" ] 2>/dev/null || [ -n "$s" ] || return 1
	p="$(jf "$s" "@['owrt-psiphon'].instances.main.pid")"
	iswp "$p" || return 1
	printf '%s\n' "$p"
}
rcountry() { p="$(mpid)" || return 1; pcmd "$p" | sed -n 's/.*--country \([A-Z][A-Z]\).*/\1/p' | head -n 1; }
sstart() { /etc/init.d/owrt-psiphon start >/dev/null 2>&1 || true; }
sstop() { /etc/init.d/owrt-psiphon stop >/dev/null 2>&1 || true; }
srestart() {
	sstop
	d=$(( $(now) + 8 ))
	while [ "$(now)" -lt "$d" ]; do mpid >/dev/null 2>&1 || break; nap 200000; done
	if p="$(mpid)"; then twk "$p" iswp 4; fi
	sstart
}
puse() {
	if command -v netstat >/dev/null 2>&1; then netstat -lnt 2>/dev/null | awk '{print $4}' | grep -Eq "(:|\.)${1}$"
	elif command -v ss >/dev/null 2>&1; then ss -lnt 2>/dev/null | awk '{print $4}' | grep -Eq "(:|\.)${1}$"
	else awk -v p=":$(printf '%04X' "$1")" '$2 ~ p"$" && $4=="0A"{f=1} END{exit !f}' /proc/net/tcp 2>/dev/null; fi
}
plisten() { puse "$PORT"; }
wan() {
	if command -v ip >/dev/null 2>&1; then ip route show default 2>/dev/null | grep -q .; return $?; fi
	awk '$2=="00000000"{f=1} END{exit !f}' /proc/net/route 2>/dev/null
}
lgood() { [ "$(ug last_good_country)" = "$1" ] || { uci -q set "$CFG.last_good_country=$1" && uci -q commit owrt-psiphon; }; }
rfromjson() {
	printf '%s' "$1" | sed 's/^\[//; s/\]$//; s/},{/}\
{/g' | awk '
	{ c="";e="";ip="";st="";lat=999999
	if (match($0,/"country":"[A-Z][A-Z]"/)) c=substr($0,RSTART+11,2)
	if (match($0,/"exit_country":"[^"]*"/)) e=substr($0,RSTART+16,RLENGTH-17)
	if (match($0,/"ip":"[^"]*"/)) ip=substr($0,RSTART+6,RLENGTH-7)
	if (match($0,/"state":"[^"]*"/)) st=substr($0,RSTART+9,RLENGTH-10)
	if (match($0,/"latency_ms":[0-9]+/)) lat=substr($0,RSTART+13,RLENGTH-13)+0
	if (c=="" || st=="") next
	r=(st=="ok")?1:((st=="wrong_country")?3:((st=="error")?4:2))
	if (st!="ok") lat=999999
	printf "%d|%d|%s|%s|%s|%s\n",r,lat,c,e,ip,st }'
}
rtojson() {
	awk -F'|' 'BEGIN{printf "[";n=0}
	NF>=6{ if(n++) printf ","
	lat=($6=="ok" && $2+0>0 && $2+0<999999)?$2:"null"
	printf "{\"country\":\"%s\",\"exit_country\":\"%s\",\"ip\":\"%s\",\"latency_ms\":%s,\"state\":\"%s\"}",$3,$4,$5,lat,$6 }
	END{printf "]"}'
}
hrows() { [ -s "$HI" ] || return 0; a="$(sed -n 's/.*"results":\(\[.*\]\).*/\1/p' "$HI" | head -n 1)"; [ -n "$a" ] && rfromjson "$a"; return 0; }
srows() { [ -s "$ST" ] || return 0; a="$(sed -n 's/.*"results":\(\[.*\]\).*/\1/p' "$ST" | head -n 1)"; [ -n "$a" ] && rfromjson "$a"; return 0; }
hstore() {
	lwait 6 "$LH" 30 || return 1
	cat > "$TD/hn"
	{ cat "$TD/hn"; hrows; } | awk -F'|' 'NF>=6 && !seen[$3]++' | sort -t'|' -k1,1n -k2,2n > "$TD/ha"
	printf '{"updated":%s,"results":%s}\n' "$(now)" "$(rtojson < "$TD/ha")" > "$HI.tmp.$$"
	mv -f "$HI.tmp.$$" "$HI"; rm -f "$TD/hn" "$TD/ha"; lrel 6 "$LH"
}
hupd() {
	[ -n "$1" ] || return 0
	r=2; ms=999999
	case "$5" in ok) r=1; case "$4" in ''|*[!0-9]*) ;; *) ms="$4" ;; esac ;; wrong_country) r=3 ;; error) r=4 ;; esac
	printf '%s|%s|%s|%s|%s|%s\n' "$r" "$ms" "$1" "$2" "$3" "$5" | hstore
}
swrite() { printf '%s\n' "$1" > "$ST.tmp.$$"; mv -f "$ST.tmp.$$" "$ST"; }
sget() { [ -s "$ST" ] || return 0; jf "$(cat "$ST")" "$1"; }
mkst() {
	b="$5"; case "$b" in ''|*[!0-9]*) b=null ;; esac
	printf '{"running":%s,"mode":"%s","current":"%s","best":"%s","best_ms":%s,"completed":%s,"total":%s,"message":"%s","restore_country":"%s","results":%s}' \
		"$1" "$2" "$3" "$4" "$b" "$6" "$NC" "$(esc "$7")" "$8" "$9"
}
pone() {
	t="${2:-4}"; [ "$t" -gt 8 ] && t=8
	o="$(curl -4 -fsS --connect-timeout 3 --max-time "$t" --socks5-hostname "$1" -w '\n__T__%{time_starttransfer}' https://1.1.1.1/cdn-cgi/trace 2>/dev/null || true)"
	case "$o" in *__T__*) ;; *) return 1 ;; esac
	s="${o##*__T__}"; b="${o%__T__*}"
	cc="$(printf '%s\n' "$b" | sed -n 's/^loc=\([A-Z][A-Z]\).*/\1/p' | head -n 1)"
	ip="$(printf '%s\n' "$b" | sed -n 's/^ip=\(.*\)/\1/p' | head -n 1)"
	[ -n "$cc" ] || return 1
	ms="$(awk -v s="$s" 'BEGIN{if(s ~ /^[0-9.]+$/ && s>0) printf "%d",s*1000; else print 0}')"
	[ "$ms" -gt 0 ] || return 1
	printf '%s|%s|%s\n' "$cc" "$ip" "$ms"
}
pseries() {
	: > "$TD/smp"; lc=""; li=""; i=1
	while [ "$i" -le 3 ]; do
		[ -f "$SF" ] && break
		[ -f "$AF" ] && break
		o="$(pone "$1" "${2:-4}" || true)"
		if [ -n "$o" ]; then
			c1="${o%%|*}"
			[ -n "$lc" ] && [ "$c1" != "$lc" ] && break
			lc="$c1"; rr="${o#*|}"; li="${rr%%|*}"
			printf '%s\n' "${o##*|}" >> "$TD/smp"
		fi
		i=$((i+1)); [ "$i" -le 3 ] && nap 250000
	done
	[ -s "$TD/smp" ] && [ -n "$lc" ] || return 1
	med="$(sort -n "$TD/smp" | awk '{a[NR]=$1+0} END{if(NR==0)exit 1; if(NR%2)printf "%d",a[(NR+1)/2]; else printf "%d",int((a[NR/2]+a[NR/2+1])/2)}')"
	[ -n "$med" ] && [ "$med" -gt 0 ] || return 1
	printf '%s|%s|%s\n' "$lc" "$li" "$med"
}
pint() {
	plisten || { rm -f "$PB"; return 1; }
	r="$(pone "${BIND}:${PORT}" "${2:-4}")" || { rm -f "$PB"; return 1; }
	P_CC="${r%%|*}"; rr="${r#*|}"; P_IP="${rr%%|*}"; P_MS="${rr##*|}"
	w="$(ug country)"; vc "$w" || w="$CTRY"
	P_OK=0; [ "$P_CC" = "$w" ] && P_OK=1
	printf "PROBE_COUNTRY='%s'\nPROBE_IP='%s'\nPROBE_MS='%s'\nPROBE_MATCH='%s'\nPROBE_WANT='%s'\nPROBE_TS='%s'\n" \
		"$P_CC" "$P_IP" "$P_MS" "$P_OK" "$w" "$(now)" > "$PB.tmp.$$"
	mv -f "$PB.tmp.$$" "$PB"
	if [ "${1:-0}" = 1 ]; then
		if [ "$P_OK" = 1 ]; then hupd "$w" "$P_CC" "$P_IP" "$P_MS" ok; else hupd "$w" "$P_CC" "$P_IP" "$P_MS" wrong_country; fi
	fi
	[ "$P_OK" = 1 ] && return 0
	return 2
}
wready() {
	b="${1:-30}"; sy="${2:-0}"; st=$(now); dl=$(( st + b )); seen=0
	while [ "$(now)" -lt "$dl" ]; do
		[ -f "$SF" ] && return 1
		if mpid >/dev/null 2>&1; then
			seen=1
			if plisten; then
				pint "$sy" 3; rc=$?
				[ "$rc" = 0 ] && return 0
				[ "$rc" = 2 ] && return 2
			fi
		else
			if [ "$seen" = 0 ] && [ $(( $(now) - st )) -ge 12 ]; then return 1; fi
		fi
		sleep 1
	done
	return 1
}
applyc() {
	uci -q set "$CFG.country=$1" && uci -q set "$CFG.enabled=1" && uci -q commit owrt-psiphon
	srestart
	wready "${2:-40}" 1; rc=$?
	r2="$(rcountry || true)"
	if [ -n "$r2" ] && [ "$r2" != "$1" ]; then srestart; wready "${2:-40}" 1; rc=$?; fi
	[ "$rc" = 0 ] && { lgood "$1"; cbo; }
	return "$rc"
}
boact() {
	[ -s "$BO" ] || return 1
	u="$(sed -n 's/^BACKOFF_UNTIL=//p' "$BO" | tr -d "'" | head -n 1)"
	case "$u" in ''|*[!0-9]*) return 1 ;; esac
	[ "$(now)" -lt "$u" ]
}
borec() {
	f=0; [ -s "$BO" ] && f="$(sed -n 's/^FAIL_COUNT=//p' "$BO" | tr -d "'" | head -n 1)"
	case "$f" in ''|*[!0-9]*) f=0 ;; esac
	f=$((f+1)); d=900; [ "$f" -eq 2 ] && d=1800; [ "$f" -ge 3 ] && d=3600
	printf "FAIL_COUNT='%s'\nBACKOFF_UNTIL='%s'\n" "$f" "$(( $(now) + d ))" > "$BO.tmp.$$"
	mv -f "$BO.tmp.$$" "$BO"
}
cbo() { rm -f "$BO"; }
sws() { printf '{"pending":%s,"ok":%s,"country":"%s","message":"%s","ts":%s}\n' "$1" "$2" "$3" "$(esc "$4")" "$(now)" > "$SWS.tmp.$$"; mv -f "$SWS.tmp.$$" "$SWS"; }
wus() { printf '{"pending":%s,"ok":%s,"message":"%s","ts":%s}\n' "$1" "$2" "$(esc "$3")" "$(now)" > "$WUS.tmp.$$"; mv -f "$WUS.tmp.$$" "$WUS"; }
aus() { printf '{"pending":%s,"ok":%s,"message":"%s","ts":%s}\n' "$1" "$2" "$(esc "$3")" "$(now)" > "$AUS.tmp.$$"; mv -f "$AUS.tmp.$$" "$AUS"; }
stopbg() { spid "$BGP" isctl 5; }
stopsw() { spid "$SWP" isctl 5; }
bgwatch() {
	printf '%s\n' "$$" > "$BGP"
	trap 'rm -f "$BGP"; rm -rf "$TD"' EXIT
	trap 'exit 130' INT TERM
	wready 45 1; rc=$?
	[ "$rc" = 0 ] && { lgood "${1:-$(ug country)}"; cbo; }
	rm -f "$BGP"
}
swwatch() {
	c="$1"
	printf '%s\n' "$$" > "$SWP"
	trap 'rm -f "$SWP"; rm -rf "$TD"' EXIT
	trap 'exit 130' INT TERM
	sws true false "$c" "Перезапуск warp-plus ($c)…"
	srestart
	sws true false "$c" "Ожидание SOCKS5 и проверка страны выхода…"
	wready 45 1; rc=$?
	case "$rc" in
	0) lgood "$c"; cbo; sws false true "$c" "Узел $c активен: ${P_IP:-—} ($P_CC), ${P_MS} мс" ;;
	2) sws false false "$c" "Узел $c ответил другой страной (${P_CC:-?}) — рабочим не считается. Страна сохранена." ;;
	*) sws false false "$c" "Узел $c: SOCKS5 не поднялся за 45 с. Страна сохранена." ;;
	esac
	rm -f "$SWP"
}
pqueue() {
	ok="$(hrows | awk -F'|' '$6=="ok"{print $2" "$3}' | sort -n -k1,1 | awk '{print $2}' | tr '\n' ' ')"
	o=""
	for c in $ok $CODES; do case " $o " in *" $c "*) ;; *) o="${o}${o:+ }$c" ;; esac; done
	printf '%s\n' "$o"
}
rqueue() {
	printf '%s\n' $CODES | awk 'BEGIN{srand();n=0}{a[++n]=$0}
	END{for(i=n;i>1;i--){j=int(rand()*i)+1;t=a[i];a[i]=a[j];a[j]=t}for(i=1;i<=n;i++){if(i>1)printf " ";printf "%s",a[i]}printf "\n"}'
}
halt() {
	: > "$AF"
	twk "$(cat "$WPID" 2>/dev/null)" isctl 6
	twk "$(cat "$SPID" 2>/dev/null)" isprobe 4
	for p in $(probepids); do twk "$p" isprobe 3; done
	rm -f "$AF" "$WPID" "$SPID"
	rm -rf /tmp/owrt-psiphon-scan-cache.* 2>/dev/null || true
	lrel 9 "$LS"
	rows="$(srows)"; rc="$(sget '@.restore_country')"
	comp="$(sget '@.completed')"; case "$comp" in ''|*[!0-9]*) comp=0 ;; esac
	[ -n "$rows" ] && printf '%s\n' "$rows" | hstore
	swrite "$(mkst false stopped "" "" null "$comp" "$2" "" "$(printf '%s\n' "$rows" | rtojson)")"
	if [ "$1" = 1 ] && vc "$rc" && [ ! -f "$SF" ] && ! mpid >/dev/null 2>&1; then
		uci -q set "$CFG.country=$rc" && uci -q set "$CFG.enabled=1" && uci -q commit owrt-psiphon
		sstart; bg - _bg_ready "$rc"; printf '%s\n' "$rc"
	fi
	return 0
}
stopscan() {
	r="$(halt 1 'Подбор остановлен пользователем')"
	if [ -n "$r" ]; then reply true "Подбор остановлен. Восстановлен прежний узел $r."; else reply true 'Подбор остановлен. Служба не изменялась.'; fi
}
launch() {
	[ -x "$BIN" ] || { reply false 'Бинарник warp-plus не найден'; return 0; }
	scanning && { reply false 'Подбор уже выполняется'; return 0; }
	rm -f "$SF" "$AF"
	o="$(ug country)"; vc "$o" || o=FI
	rst=""; mpid >/dev/null 2>&1 && rst="$o"
	swrite "$(mkst true "$2" "" "" null 0 'Подготовка очереди проверки' "$rst" '[]')"
	bg - "$1" ""
	reply true "Подбор запущен ($NC стран). Туннель будет восстановлен автоматически."
}
sabort() { [ -f "$SF" ] || [ -f "$AF" ] || [ $(( $(now) - SSTART )) -ge "$SMAX" ]; }
sone() {
	SP=""; R_ST=startup_timeout; R_GOT=""; R_IP=""; R_MS=999999
	cc="$SCACHE/$1"; mkdir -p "$cc"
	if [ -n "$EP" ]; then
		"$BIN" -4 -e "$EP" --cfon --country "$1" -b "127.0.0.1:$2" --cache-dir "$cc" --test-url "$TU" >/dev/null 2>&1 &
	else
		"$BIN" -4 --cfon --country "$1" -b "127.0.0.1:$2" --cache-dir "$cc" --test-url "$TU" >/dev/null 2>&1 &
	fi
	SP=$!; printf '%s\n' "$SP" > "$SPID"
	d=$(( $(now) + 25 ))
	while [ "$(now)" -lt "$d" ]; do
		sabort && return 1
		palive "$SP" || { R_ST=error; return 0; }
		puse "$2" && break
		sleep 1
	done
	puse "$2" || { palive "$SP" || R_ST=error; return 0; }
	R_ST=socks_error
	d=$(( $(now) + $3 ))
	while [ "$(now)" -lt "$d" ]; do
		sabort && return 1
		palive "$SP" || { R_ST=error; return 0; }
		pone "127.0.0.1:$2" 3 >/dev/null 2>&1 && break
		sleep 1
	done
	pone "127.0.0.1:$2" 3 >/dev/null 2>&1 || { palive "$SP" || R_ST=error; return 0; }
	r="$(pseries "127.0.0.1:$2" 4 || true)"
	[ -n "$r" ] || return 0
	R_GOT="${r%%|*}"; rr="${r#*|}"; R_IP="${rr%%|*}"; R_MS="${rr##*|}"
	if [ "$R_GOT" = "$1" ]; then R_ST=ok; else R_ST=wrong_country; R_MS=999999; fi
	return 0
}
worker() {
	SM="${1:-0}"
	ltry 9 "$LS" || return 0
	printf '%s\n' "$$" > "$WPID"
	SP=""; DONE=0; APPLIED=0
	OLD="$(ug country)"; vc "$OLD" || OLD=FI
	MAIN="$(mpid || true)"; WAS=0; [ -n "$MAIN" ] && WAS=1
	REST=""; [ "$WAS" = 1 ] && REST="$OLD"
	ROWS="$RUN/.rows.$$"; SCACHE="/tmp/owrt-psiphon-scan-cache.$$"
	SSTART=$(now); SMAX=2100; NAME=full
	case "$SM" in 1|2|3) SMAX=1500 ;; esac
	case "$SM" in 1) NAME=boot ;; 2) NAME=failover ;; 3) NAME=first ;; esac
	cleanup() {
		[ "$DONE" = 1 ] && return 0
		DONE=1
		[ -n "$SP" ] && twk "$SP" iswp 4
		[ -s "$ROWS" ] && hstore < "$ROWS"
		rm -rf "$SCACHE" 2>/dev/null || true
		rm -f "$ROWS" "$SPID" "$WPID"; rm -rf "$TD" 2>/dev/null || true
		if [ ! -f "$AF" ] && [ ! -f "$SF" ] && [ "$APPLIED" = 0 ] && [ -n "$REST" ] && ! mpid >/dev/null 2>&1; then
			uci -q set "$CFG.country=$REST" && uci -q set "$CFG.enabled=1" && uci -q commit owrt-psiphon
			sstart; bg - _bg_ready "$REST"
		fi
		lrel 9 "$LS"
	}
	trap 'cleanup' EXIT
	trap 'exit 130' INT TERM
	if ! wan; then swrite "$(mkst false "$NAME" "" "" null 0 'Нет WAN-подключения. Проверка отложена.' "$REST" '[]')"; return 0; fi
	P=18086
	while [ "$P" -le 18116 ]; do puse "$P" || break; P=$((P+1)); done
	if [ "$P" -gt 18116 ]; then swrite "$(mkst false "$NAME" "" "" null 0 'Нет свободного локального порта' "$REST" '[]')"; return 0; fi
	if [ "$SM" = 0 ] && [ -n "$MAIN" ]; then
		sstop
		d=$(( $(now) + 10 ))
		while [ "$(now)" -lt "$d" ]; do mpid >/dev/null 2>&1 || break; nap 200000; done
		if mpid >/dev/null 2>&1; then swrite "$(mkst false "$NAME" "" "" null 0 'Не удалось остановить основной warp-plus. Подбор отменён.' "$REST" '[]')"; return 0; fi
	fi
	mkdir -p "$SCACHE"; : > "$ROWS"
	if [ "$SM" = 1 ] || [ "$SM" = 3 ]; then Q="$(rqueue)"; else Q="$(pqueue)"; fi
	HS=25; [ "$SM" != 0 ] && HS=16
	BEST=""; BMS=999999; COMP=0
	for c in $Q; do
		sabort && break
		swrite "$(mkst true "$NAME" "$c" "$BEST" "$BMS" "$COMP" "Проверка узлов: $COMP из $NC" "$REST" "$(rtojson < "$ROWS")")"
		if sone "$c" "$P" "$HS"; then ok=1; else ok=0; fi
		twk "$SP" iswp 4; SP=""; rm -rf "$SCACHE/$c" 2>/dev/null || true; rm -f "$SPID"
		[ "$ok" = 0 ] && break
		case "$R_ST" in ok) rk=1 ;; wrong_country) rk=3 ;; error) rk=4 ;; *) rk=2 ;; esac
		sm="$R_MS"; [ "$R_ST" = ok ] || sm=999999
		printf '%s|%s|%s|%s|%s|%s\n' "$rk" "$sm" "$c" "$R_GOT" "$R_IP" "$R_ST" >> "$ROWS"
		COMP=$((COMP+1))
		if [ "$R_ST" = ok ] && [ "$R_MS" -lt "$BMS" ]; then BMS="$R_MS"; BEST="$c"; fi
		if [ "$SM" != 0 ] && [ "$R_ST" = ok ]; then
			applyc "$c" 40; arc=$?
			if [ "$arc" = 0 ]; then
				APPLIED=1; cbo
				swrite "$(mkst false "$NAME" "" "$c" "$R_MS" "$COMP" "Выбран первый рабочий узел $c (${R_MS} мс). Туннель запущен." "" "$(rtojson < "$ROWS")")"
			else
				uci -q set "$CFG.country=$OLD" && uci -q set "$CFG.enabled=1" && uci -q commit owrt-psiphon
				srestart
				swrite "$(mkst false "$NAME" "" "" null "$COMP" "Узел $c не подтвердился после перезапуска. Восстановлен $OLD." "" "$(rtojson < "$ROWS")")"
			fi
			return 0
		fi
		swrite "$(mkst true "$NAME" "" "$BEST" "$BMS" "$COMP" "Проверено $COMP из $NC" "$REST" "$(rtojson < "$ROWS")")"
	done
	RJ="$(rtojson < "$ROWS")"
	if [ -f "$SF" ] || [ -f "$AF" ]; then swrite "$(mkst false "$NAME" "" "$BEST" "$BMS" "$COMP" 'Подбор остановлен' "$REST" "$RJ")"; return 0; fi
	if [ -n "$BEST" ]; then
		if [ "$WAS" = 1 ]; then
			applyc "$BEST" 40; arc=$?
			if [ "$arc" = 0 ]; then APPLIED=1
				swrite "$(mkst false "$NAME" "" "$BEST" "$BMS" "$COMP" "Лучший узел: $BEST (${BMS} мс). Туннель запущен." "" "$RJ")"
			else
				applyc "$OLD" 30 >/dev/null 2>&1 || true
				swrite "$(mkst false "$NAME" "" "" null "$COMP" "Узел $BEST не поднялся; восстановлен прежний $OLD." "" "$RJ")"
			fi
		else
			uci -q set "$CFG.country=$BEST" && uci -q commit owrt-psiphon; APPLIED=1
			swrite "$(mkst false "$NAME" "" "$BEST" "$BMS" "$COMP" "Лучший узел: $BEST (${BMS} мс). Страна сохранена, туннель остановлен." "" "$RJ")"
		fi
	else
		if [ "$WAS" = 1 ]; then
			applyc "$OLD" 30 >/dev/null 2>&1 || true; APPLIED=1
			swrite "$(mkst false "$NAME" "" "" null "$COMP" "Рабочих узлов не найдено. Восстановлен прежний узел $OLD." "" "$RJ")"
		else
			swrite "$(mkst false "$NAME" "" "" null "$COMP" "Рабочих узлов не найдено. Страна $OLD сохранена." "" "$RJ")"
		fi
	fi
	return 0
}
scanstatus() {
	run=false; mode=""; cur=""; best=""; bms=null; comp=0; msg=""
	if [ -s "$ST" ]; then
		s="$(cat "$ST")"
		run="$(jf "$s" '@.running')"; [ "$run" = true ] || run=false
		mode="$(jf "$s" '@.mode')"; cur="$(jf "$s" '@.current')"; best="$(jf "$s" '@.best')"
		bms="$(jf "$s" '@.best_ms')"; comp="$(jf "$s" '@.completed')"; msg="$(jf "$s" '@.message')"
	fi
	case "$comp" in ''|*[!0-9]*) comp=0 ;; esac
	rows="$(srows)"
	if [ "$run" = true ] && ! scanning; then
		[ -n "$rows" ] && printf '%s\n' "$rows" | hstore
		run=false; msg='Подбор прерван (процесс не активен). Результаты сохранены.'
		swrite "$(mkst false "$mode" "" "$best" "$bms" "$comp" "$msg" "" "$(printf '%s\n' "$rows" | rtojson)")"
	fi
	mg="$( { [ -n "$rows" ] && printf '%s\n' "$rows"; hrows; } | awk -F'|' 'NF>=6 && !seen[$3]++' | sort -t'|' -k1,1n -k2,2n )"
	case "$bms" in ''|*[!0-9]*) bms=null ;; esac
	printf '{"running":%s,"mode":"%s","current":"%s","best":"%s","best_ms":%s,"completed":%s,"total":%s,"message":"%s","results":%s}\n' \
		"$run" "$(esc "$mode")" "$(esc "$cur")" "$(esc "$best")" "$bms" "$comp" "$NC" "$(esc "$msg")" "$(printf '%s\n' "$mg" | rtojson)"
}
status() {
	run=false; pid=""; lst=false; sk=false; geo=false; ec=""; ei=""; lt=""; rc=""
	if p="$(mpid)"; then run=true; pid="$p"; rc="$(rcountry || true)"; fi
	plisten && lst=true
	if [ "$run" = true ] && [ "$lst" = true ] && [ -s "$PB" ]; then
		sk=true
		ec="$(sed -n 's/^PROBE_COUNTRY=//p' "$PB" | tr -d "'" | head -n 1)"
		ei="$(sed -n 's/^PROBE_IP=//p' "$PB" | tr -d "'" | head -n 1)"
		lt="$(sed -n 's/^PROBE_MS=//p' "$PB" | tr -d "'" | head -n 1)"
		[ "$(sed -n 's/^PROBE_MATCH=//p' "$PB" | tr -d "'" | head -n 1)" = 1 ] && geo=true
	fi
	av="$(head -n 1 "$APP/app.version" 2>/dev/null || true)"; [ -n "$av" ] || av="0.6.10"
	wv="$(head -n 1 "$APP/warp.version" 2>/dev/null || true)"; [ -n "$wv" ] || wv="v1.2.6"
	as="$(ug autostart)"; case "$as" in 0|1) ;; *) as=1 ;; esac
	sb="$(ug auto_scan_boot)"; case "$sb" in 0|1) ;; *) sb=0 ;; esac
	wh="$(ug watchdog_hours)"; case "$wh" in 0|1|2|3|6|boot) ;; *) wh=0 ;; esac
	sr=false; scanning && sr=true
	cj=""; for c in $CODES; do cj="${cj}${cj:+,}\"$c\""; done
	sw="$(cat "$SWS" 2>/dev/null || true)"; [ -n "$sw" ] || sw='{"pending":false,"ok":false,"country":"","message":""}'
	wu="$(cat "$WUS" 2>/dev/null || true)"; [ -n "$wu" ] || wu='{"pending":false,"ok":false,"message":""}'
	au="$(cat "$AUS" 2>/dev/null || true)"; [ -n "$au" ] || au='{"pending":false,"ok":false,"message":""}'
	if [ "$(jf "$sw" '@.pending')" = true ] && ! isctl "$(cat "$SWP" 2>/dev/null)"; then sw='{"pending":false,"ok":false,"country":"","message":"Переключение прервано"}'; fi
	if [ "$(jf "$wu" '@.pending')" = true ] && ! isctl "$(cat "$UPP" 2>/dev/null)"; then wu='{"pending":false,"ok":false,"message":"Обновление прервано"}'; fi
	if [ "$(jf "$au" '@.pending')" = true ] && ! isctl "$(cat "$UPP" 2>/dev/null)"; then au='{"pending":false,"ok":false,"message":"Обновление прервано"}'; fi
	printf '{"ok":true,"running":%s,"listening":%s,"socks_ok":%s,"geo_ok":%s,"pid":"%s","country":"%s","running_country":"%s","bind":"%s","port":%s,"app_version":"%s","version":"%s","subscription":"%s","exit_country":"%s","exit_ip":"%s","latency_ms":"%s","autostart":%s,"auto_scan_boot":%s,"watchdog_hours":"%s","scan_running":%s,"countries":[%s],"total":%s,"metric":"http_ttfb","switch":%s,"warp_update":%s,"app_update":%s}\n' \
		"$run" "$lst" "$sk" "$geo" "$pid" "$CTRY" "$(esc "$rc")" "$BIND" "$PORT" "$(esc "$av")" "$(esc "$wv")" \
		"$(esc "socks5://${BIND}:${PORT}#OWRTPsiphon")" "$(esc "$ec")" "$(esc "$ei")" "$(esc "$lt")" \
		"$as" "$sb" "$wh" "$sr" "$cj" "$NC" "$sw" "$wu" "$au"
}
startsvc() {
	scanning && halt 0 'Подбор остановлен для запуска службы' >/dev/null
	rm -f "$SF" "$PB"
	c="$(ug country)"; vc "$c" || c=FI
	[ -x "$BIN" ] || { reply false 'Бинарник warp-plus не найден'; return 0; }
	uci -q set "$CFG.enabled=1" && uci -q commit owrt-psiphon
	stopbg; srestart; bg - _bg_ready "$c"
	reply true "Служба запущена ($c). Готовность SOCKS5 и география проверяются в фоне."
}
stopsvc() {
	: > "$SF"
	stopbg; stopsw
	halt 0 'Остановлено пользователем' >/dev/null
	uci -q set "$CFG.enabled=0" && uci -q commit owrt-psiphon
	sstop
	for p in $(wppids); do twk "$p" iswp 5; done
	rm -f "$PB"; sws false false "" 'Остановлено пользователем'
	reply true 'Служба и все фоновые процессы OWRTPsiphon остановлены'
}
setcountry() {
	c="${1:-}"
	vc "$c" || { reply false 'Неверный код страны'; return 0; }
	scanning && { reply false 'Идёт подбор. Нажмите красную «СТОП» и выберите узел.'; return 0; }
	ltry 7 "$LX" || { reply false 'Переключение уже выполняется'; return 0; }
	stopbg; rm -f "$SF" "$PB"
	uci -q set "$CFG.country=$c" && uci -q set "$CFG.enabled=1" && uci -q commit owrt-psiphon
	sws true false "$c" "Переключение на $c…"
	bg 7 _switch "$c"
	reply true "Переключение на $c запущено. Результат появится в интерфейсе."
}
probe() {
	scanning && { reply false 'Во время подбора основной туннель может быть остановлен'; return 0; }
	pint 1 5; rc=$?
	case "$rc" in
	0) lgood "$(ug country)"; cbo; reply true "SOCKS5 активен: ${P_IP:-—} ($P_CC), ${P_MS} мс (HTTP TTFB)" ;;
	2) reply false "SOCKS5 отвечает, но страна выхода $P_CC вместо запрошенной. Узел рабочим не считается." ;;
	*) reply false 'SOCKS5 не отвечает' ;;
	esac
}
synccron() {
	h="$(ug watchdog_hours)"; case "$h" in 0|1|2|3|6|boot) ;; *) h=0 ;; esac
	cf=/etc/crontabs/root; mkdir -p /etc/crontabs; touch "$cf"
	m="$(awk 'BEGIN{srand(); print int(rand()*60)}')"
	grep -v 'owrt-psiphonctl watchdog' "$cf" > "$cf.tmp" 2>/dev/null || true
	case "$h" in
	1) printf '%s * * * * %s watchdog >/dev/null 2>&1\n' "$m" "$CTL" >> "$cf.tmp" ;;
	2|3|6) printf '%s */%s * * * %s watchdog >/dev/null 2>&1\n' "$m" "$h" "$CTL" >> "$cf.tmp" ;;
	esac
	mv -f "$cf.tmp" "$cf"; /etc/init.d/cron restart >/dev/null 2>&1 || true
}
setauto() {
	a="${1:-1}"; b="${2:-0}"; w="${3:-0}"
	case "$a" in 0|1) ;; *) reply false 'Некорректный автостарт'; return 0 ;; esac
	case "$b" in 0|1) ;; *) reply false 'Некорректный автоподбор'; return 0 ;; esac
	case "$w" in 0|1|2|3|6|boot) ;; *) reply false 'Некорректный интервал'; return 0 ;; esac
	[ "$w" = boot ] && b=1
	uci -q set "$CFG.autostart=$a" && uci -q set "$CFG.auto_scan_boot=$b" &&
	uci -q set "$CFG.watchdog_hours=$w" && uci -q commit owrt-psiphon || { reply false 'Не удалось сохранить настройки UCI'; return 0; }
	if [ "$a" = 1 ]; then /etc/init.d/owrt-psiphon enable >/dev/null 2>&1 || true
	else /etc/init.d/owrt-psiphon disable >/dev/null 2>&1 || true; fi
	synccron; reply true 'Настройки автоматизации сохранены'
}
firstok() {
	wan || return 1
	wready 30 1; rc=$?
	if [ "$rc" = 0 ]; then lgood "$(ug country)"; cbo; return 0; fi
	boact && return 1
	worker 2 || true
	wready 30 1; rc=$?
	if [ "$rc" = 0 ]; then lgood "$(ug country)"; cbo; return 0; fi
	borec; return 1
}
bootcheck() { [ -f "$BD" ] && return 0; : > "$BD"; bg - _boot_wait ""; return 0; }
bootwait() {
	printf '%s\n' "$$" > "$RUN/boot.pid"
	trap 'rm -f "$RUN/boot.pid"; rm -rf "$TD"' EXIT
	trap 'exit 130' INT TERM
	d=$(( $(now) + 300 ))
	while [ "$(now)" -lt "$d" ]; do wan && break; sleep 10; done
	wan || return 0
	sleep 5
	[ -f "$SF" ] && return 0
	ltry 8 "$LW" || return 0
	firstok || true
	lrel 8 "$LW"
}
watchdog() {
	[ "$(ug enabled)" = 1 ] || return 0
	[ -f "$SF" ] && return 0
	scanning && return 0
	ltry 8 "$LW" || return 0
	trap 'lrel 8 "$LW"; rm -rf "$TD"' EXIT
	wan || return 0
	pint 1 5; rc=$?
	if [ "$rc" != 0 ]; then sleep 5; pint 1 5; rc=$?; fi
	if [ "$rc" = 0 ]; then lgood "$(ug country)"; cbo; return 0; fi
	boact && return 0
	cur="$(ug country)"; vc "$cur" || cur=FI
	for c in $(pqueue); do
		[ "$c" = "$cur" ] && continue
		[ -f "$SF" ] && return 0
		applyc "$c" 40 && { lgood "$c"; cbo; return 0; }
	done
	applyc "$cur" 30 >/dev/null 2>&1 || true
	borec; return 0
}
vgt() { awk -v a="${1#v}" -v b="${2#v}" 'BEGIN{n=split(a,x,".");m=split(b,y,".");k=(n>m)?n:m;for(i=1;i<=k;i++){p=x[i]+0;q=y[i]+0;if(p>q)exit 0;if(p<q)exit 1}exit 1}'; }
mkbytes() { f="$1"; shift; fmt=""; for b in "$@"; do fmt="${fmt}\\$(printf '%03o' "$b")"; done; printf "$fmt" > "$f"; }
ddbytes() { dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null > "$TD/.rd"; }
elfok() {
	[ -s "$1" ] || return 1
	ddbytes "$1" 0 4; printf '\177ELF' > "$TD/.ex"; cmp -s "$TD/.rd" "$TD/.ex" || return 1
	ddbytes "$1" 4 1; mkbytes "$TD/.ex" "$2"; cmp -s "$TD/.rd" "$TD/.ex" || return 1
	ddbytes "$1" 5 1; mkbytes "$TD/.ex" "$3"; cmp -s "$TD/.rd" "$TD/.ex" || return 1
	lo=$(( $4 % 256 )); hi=$(( $4 / 256 ))
	if [ "$3" = 1 ]; then mkbytes "$TD/.ex" "$lo" "$hi"; else mkbytes "$TD/.ex" "$hi" "$lo"; fi
	ddbytes "$1" 18 2; cmp -s "$TD/.rd" "$TD/.ex"
}
shend() { ddbytes /bin/sh 5 1; mkbytes "$TD/.ex" 2; if cmp -s "$TD/.rd" "$TD/.ex"; then printf 2; else printf 1; fi; }
archinfo() {
	mm="$(uname -m)"; WA=""; WC=1; WE=1; WM=0
	case "$mm" in
	aarch64|arm64) WA=linux-arm64; WC=2; WM=183 ;;
	armv7*|armhf) WA=linux-armv7; WM=40 ;;
	armv6*|armv5*|arm*) WA=linux-armv6; WM=40 ;;
	mips64el|mips64le) WA=linux-mips64le; WC=2; WM=8 ;;
	mips64) WC=2; WM=8; WE="$(shend)"; [ "$WE" = 1 ] && WA=linux-mips64le || WA=linux-mips64 ;;
	mipsel|mipsle) WA=linux-mipsle; WM=8 ;;
	mips) WM=8; WE="$(shend)"; [ "$WE" = 1 ] && WA=linux-mipsle || WA=linux-mips ;;
	x86_64|amd64) WA=linux-amd64; WC=2; WM=62 ;;
	i386|i486|i586|i686) WA=linux-386; WM=3 ;;
	*) return 1 ;;
	esac
	[ -n "$WA" ]
}
zipget() {
	mm="$(unzip -l "$1" 2>/dev/null | awk '{print $NF}' | grep -E '(^|/)warp-plus$' | head -n 1)"
	if [ -n "$mm" ] && unzip -p "$1" "$mm" > "$2" 2>/dev/null && [ -s "$2" ]; then return 0; fi
	rm -f "$2"; dz="$2.d"; mkdir -p "$dz"
	unzip -o -q "$1" -d "$dz" >/dev/null 2>&1 || { rm -rf "$dz"; return 1; }
	cz="$(find "$dz" -type f -name warp-plus 2>/dev/null | head -n 1)"
	[ -n "$cz" ] && [ -s "$cz" ] && cat "$cz" > "$2"
	rm -rf "$dz"; [ -s "$2" ]
}
wpver() { if command -v timeout >/dev/null 2>&1; then timeout 8 "$1" version 2>&1; else "$1" version 2>&1; fi | grep -Eo 'v?[0-9]+\.[0-9]+\.[0-9]+' | head -n 1; }
checkupd() {
	lv="$(head -n 1 "$APP/app.version" 2>/dev/null || true)"; [ -n "$lv" ] || lv="0.6.10"
	raw="$(cmeta "${REPO_URL}?t=$(now)")"
	[ -n "$raw" ] || { printf '{"ok":false,"has_update":false,"message":"Не удалось связаться с GitHub"}\n'; return 0; }
	rv="$(printf '%s\n' "$raw" | head -n 5 | sed -n 's/^# VERSION=\([0-9][0-9.]*\).*/\1/p' | head -n 1)"
	[ -n "$rv" ] || { printf '{"ok":false,"has_update":false,"message":"Не удалось определить версию на GitHub"}\n'; return 0; }
	if vgt "$rv" "$lv"; then printf '{"ok":true,"has_update":true,"remote_version":"%s","message":"Доступно обновление v%s"}\n' "$rv" "$rv"
	else printf '{"ok":true,"has_update":false,"remote_version":"%s","message":"Установлена актуальная версия"}\n' "$lv"; fi
}
applyupd() {
	scanning && { reply false 'Дождитесь завершения подбора'; return 0; }
	ltry 7 "$LX" || { reply false 'Другая операция уже выполняется'; return 0; }
	aus true false 'Загрузка обновления…'; bg 7 _app_upd ""
	reply true 'Обновление запущено. Страница перезагрузится автоматически.'
}
appupd() {
	printf '%s\n' "$$" > "$UPP"
	trap 'rm -f "$UPP"; rm -rf "$TD"' EXIT
	trap 'exit 130' INT TERM
	aus true false 'Загрузка install.sh с GitHub…'
	cbig "${REPO_URL}?t=$(now)" -o "$TD/install.sh" || { aus false false 'Ошибка загрузки install.sh'; return 0; }
	[ -s "$TD/install.sh" ] || { aus false false 'Загружен пустой файл'; return 0; }
	head -n 5 "$TD/install.sh" | grep -q 'OWRTPSIPHON_ID=tan4ig-owrt-psiphon' || { aus false false 'Файл не похож на установщик OWRTPsiphon'; return 0; }
	rv="$(head -n 5 "$TD/install.sh" | sed -n 's/^# VERSION=\([0-9][0-9.]*\).*/\1/p' | head -n 1)"
	[ -n "$rv" ] || { aus false false 'В файле нет корректной строки # VERSION='; return 0; }
	sh -n "$TD/install.sh" || { aus false false 'Синтаксическая ошибка в загруженном скрипте (обрыв загрузки?)'; return 0; }
	tail -n 3 "$TD/install.sh" | grep -q 'exit 0' || { aus false false 'Файл загружен не полностью'; return 0; }
	aus true false "Установка v${rv}…"
	sh "$TD/install.sh" --upgrade >/dev/null 2>&1 || { aus false false 'Установщик завершился с ошибкой'; return 0; }
	rm -rf /tmp/luci-indexcache /tmp/luci-modulecache 2>/dev/null || true
	aus false true "Обновление установлено (v${rv})"
}
checkwarp() {
	lv="$(head -n 1 "$APP/warp.version" 2>/dev/null || true)"; lv="${lv#v}"; [ -n "$lv" ] || lv="1.2.6"
	rj="$(cmeta "$WARP_API")"
	[ -n "$rj" ] || { printf '{"ok":false,"has_update":false,"message":"Не удалось проверить релизы warp-plus"}\n'; return 0; }
	rv="$(jf "$rj" '@.tag_name')"; rv="${rv#v}"
	case "$rv" in ''|*[!0-9.]*) printf '{"ok":false,"has_update":false,"message":"Не удалось определить версию warp-plus"}\n'; return 0 ;; esac
	if vgt "$rv" "$lv"; then printf '{"ok":true,"has_update":true,"remote_version":"%s","message":"Доступно обновление v%s"}\n' "$rv" "$rv"
	else printf '{"ok":true,"has_update":false,"remote_version":"%s","message":"Установлена актуальная версия"}\n' "$lv"; fi
}
applywarp() {
	scanning && { reply false 'Дождитесь завершения подбора'; return 0; }
	ltry 7 "$LX" || { reply false 'Другая операция уже выполняется'; return 0; }
	wus true false 'Проверка релиза warp-plus…'; bg 7 _warp_upd ""
	reply true 'Обновление warp-plus запущено в фоне. Результат появится в интерфейсе.'
}
warpupd() {
	printf '%s\n' "$$" > "$UPP"
	UZ=0
	trap 'rm -f "$UPP"; rm -rf "$TD"; [ "$UZ" = 0 ] || { if command -v apk >/dev/null 2>&1; then apk del unzip >/dev/null 2>&1 || true; elif command -v opkg >/dev/null 2>&1; then opkg remove unzip >/dev/null 2>&1 || true; fi; }' EXIT
	trap 'exit 130' INT TERM
	archinfo || { wus false false 'Неподдерживаемая архитектура'; return 0; }
	rj="$(cmeta "$WARP_API")"
	ver="$(jf "$rj" '@.tag_name')"; ver="${ver#v}"
	as="warp-plus_${WA}.zip"
	url="$(jf "$rj" '@.assets[*].browser_download_url' | grep -E "/${as}$" | head -n 1)"
	[ -n "$url" ] || { wus false false "В релизе нет архива ${as}"; return 0; }
	wus true false "Загрузка warp-plus ${ver} (${WA})…"
	cbig "$url" -o "$TD/wp.zip" || { wus false false 'Ошибка загрузки архива'; return 0; }
	if ! command -v unzip >/dev/null 2>&1; then
		if command -v apk >/dev/null 2>&1; then apk add unzip >/dev/null 2>&1 && UZ=1
		elif command -v opkg >/dev/null 2>&1; then opkg install unzip >/dev/null 2>&1 && UZ=1; fi
	fi
	command -v unzip >/dev/null 2>&1 || { wus false false 'Не удалось установить unzip'; return 0; }
	zipget "$TD/wp.zip" "$TD/warp.new" || { wus false false 'Ошибка распаковки архива'; return 0; }
	rm -f "$TD/wp.zip"
	elfok "$TD/warp.new" "$WC" "$WE" "$WM" || { wus false false 'Бинарник не прошёл проверку ELF/архитектуры'; return 0; }
	chmod 755 "$TD/warp.new"
	was=0; mpid >/dev/null 2>&1 && was=1
	oldv="$(head -n 1 "$APP/warp.version" 2>/dev/null || true)"
	cp -p "$BIN" "$APP/warp.bak" 2>/dev/null || true
	wus true false 'Замена бинарника и перезапуск…'
	[ "$was" = 1 ] && sstop
	d=$(( $(now) + 8 )); while [ "$(now)" -lt "$d" ]; do mpid >/dev/null 2>&1 || break; nap 200000; done
	mv -f "$TD/warp.new" "$BIN" || { wus false false 'Не удалось заменить бинарник'; return 0; }
	nv="$(wpver "$BIN" || true)"
	if [ -z "$nv" ]; then
		[ -s "$APP/warp.bak" ] && mv -f "$APP/warp.bak" "$BIN"
		wus false false 'Новый бинарник не запускается. Выполнен откат.'
		[ "$was" = 1 ] && sstart
		return 0
	fi
	printf '%s\n' "$nv" > "$APP/warp.version"
	if [ "$was" = 1 ]; then
		sstart
		wready 35 1; rc=$?
		if [ "$rc" = 1 ]; then
			wus true false 'Новая версия не поднялась, выполняется откат…'
			sstop; sleep 1
			[ -s "$APP/warp.bak" ] && mv -f "$APP/warp.bak" "$BIN"
			[ -n "$oldv" ] && printf '%s\n' "$oldv" > "$APP/warp.version"
			sstart; wready 30 0 >/dev/null 2>&1
			wus false false "Новая версия не заработала. Откат на ${oldv:-прежнюю версию} выполнен."
			return 0
		fi
	fi
	rm -f "$APP/warp.bak"
	wus false true "warp-plus обновлён до ${nv} (${WA})"
}
uninstall() {
	: > "$SF"
	stopbg; stopsw
	halt 0 'Остановлено при удалении' >/dev/null
	uci -q set "$CFG.enabled=0" && uci -q commit owrt-psiphon 2>/dev/null || true
	sstop
	for p in $(wppids); do twk "$p" iswp 5; done
	reply true 'Удаление OWRTPsiphon запущено.'
	cat > "$RUN/uninstall.sh" << 'UNINST'
#!/bin/sh
sleep 1
/etc/init.d/owrt-psiphon stop >/dev/null 2>&1 || true
/etc/init.d/owrt-psiphon disable >/dev/null 2>&1 || true
for d in /proc/[0-9]*; do
	p="${d#/proc/}"; [ -r "$d/cmdline" ] || continue
	c="$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)"
	case "$c" in */opt/owrt-psiphon/warp-plus*) kill -TERM "$p" 2>/dev/null || true ;; esac
done
sleep 2
for d in /proc/[0-9]*; do
	p="${d#/proc/}"; [ -r "$d/cmdline" ] || continue
	c="$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)"
	case "$c" in */opt/owrt-psiphon/warp-plus*) kill -KILL "$p" 2>/dev/null || true ;; esac
done
if [ -f /etc/crontabs/root ]; then
	grep -v 'owrt-psiphonctl watchdog' /etc/crontabs/root > /etc/crontabs/root.tmp 2>/dev/null || true
	mv -f /etc/crontabs/root.tmp /etc/crontabs/root
	/etc/init.d/cron restart >/dev/null 2>&1 || true
fi
rm -rf /opt/owrt-psiphon /etc/config/owrt-psiphon /etc/init.d/owrt-psiphon \
	/usr/libexec/owrt-psiphon /usr/libexec/rpcd/owrt-psiphon \
	/usr/share/luci/menu.d/luci-app-owrt-psiphon.json /usr/share/rpcd/acl.d/luci-app-owrt-psiphon.json \
	/www/luci-static/resources/view/owrt-psiphon /etc/rc.d/*owrt-psiphon* \
	/tmp/luci-indexcache /tmp/luci-modulecache /tmp/owrt-psiphon-scan-cache.* /tmp/owrt-psiphon-install.*
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
rm -rf /var/run/owrt-psiphon
UNINST
	chmod 755 "$RUN/uninstall.sh"
	if command -v setsid >/dev/null 2>&1; then setsid sh "$RUN/uninstall.sh" </dev/null >/dev/null 2>&1 &
	else sh "$RUN/uninstall.sh" </dev/null >/dev/null 2>&1 & fi
}
case "${1:-status}" in
status) status ;;
start) startsvc ;;
stop) stopsvc ;;
stop_scan) stopscan ;;
set_country) setcountry "${2:-}" ;;
set_auto) setauto "${2:-1}" "${3:-0}" "${4:-0}" ;;
probe) probe ;;
scan) launch _scan full ;;
scan_first) launch _scan_first first ;;
scan_status) scanstatus ;;
check_update) checkupd ;;
apply_update) applyupd ;;
check_warp_update) checkwarp ;;
apply_warp_update) applywarp ;;
uninstall) uninstall ;;
boot_check) bootcheck ;;
watchdog) watchdog ;;
_scan) worker 0 ;;
_scan_boot) worker 1 ;;
_scan_failover) worker 2 ;;
_scan_first) worker 3 ;;
_bg_ready) bgwatch "${2:-}" ;;
_switch) swwatch "${2:-}" ;;
_boot_wait) bootwait ;;
_app_upd) appupd ;;
_warp_upd) warpupd ;;
*) reply false 'Неизвестная команда' ;;
esac
rm -rf "$TD" 2>/dev/null || true
exit 0
EOF

if [ "$NO_LUCI" -eq 0 ]; then
printf '{"admin/services/owrt-psiphon":{"title":"OWRTPsiphon","order":90,"action":{"type":"view","path":"owrt-psiphon/main"},"depends":{"acl":["luci-app-owrt-psiphon"]}}}\n' > /usr/share/luci/menu.d/luci-app-owrt-psiphon.json
printf '{"luci-app-owrt-psiphon":{"description":"OWRTPsiphon LuCI access","read":{"ubus":{"owrt-psiphon":["status","scan_status","check_update","check_warp_update"]}},"write":{"ubus":{"owrt-psiphon":["start","stop","stop_scan","set_country","set_auto","probe","scan","scan_first","apply_update","apply_warp_update","uninstall"]}}}}\n' > /usr/share/rpcd/acl.d/luci-app-owrt-psiphon.json
cat << 'EOF' > /www/luci-static/resources/view/owrt-psiphon/main.js
'use strict';
'require view';
'require rpc';
'require ui';
var R = {};
['status','scan_status','start','stop','stop_scan','probe','scan','scan_first','check_update','apply_update','check_warp_update','apply_warp_update','uninstall'].forEach(function(m) {
R[m] = rpc.declare({ object: 'owrt-psiphon', method: m, expect: {} });
});
R.set_country = rpc.declare({ object: 'owrt-psiphon', method: 'set_country', params: ['country'], expect: {} });
R.set_auto = rpc.declare({ object: 'owrt-psiphon', method: 'set_auto', params: ['autostart','auto_scan_boot','watchdog_hours'], expect: {} });
var CODES = ['FI','SE','PL','DE','NL','DK','NO','AT','CH','FR','BE','GB','IE','ES','IT','RS','CA','US','IN','SG','JP','AU'];
var NAMES = { FI:'Финляндия', SE:'Швеция', PL:'Польша', DE:'Германия', NL:'Нидерланды', DK:'Дания', NO:'Норвегия',
AT:'Австрия', CH:'Швейцария', FR:'Франция', BE:'Бельгия', GB:'Великобритания', IE:'Ирландия', ES:'Испания',
IT:'Италия', RS:'Сербия', CA:'Канада', US:'США', IN:'Индия', SG:'Сингапур', JP:'Япония', AU:'Австралия' };
return view.extend({
render: function() {
var st = {}, sc = {}, busy = false, act = '', warnAt = 0, timer = null, fastUntil = 0;
var holdUntil = 0, opened = false, pSw = false, pWu = false, pAu = false;
var sub = 'socks5://192.168.1.1:8086#OWRTPsiphon';
var root = E('div', { 'class': 'cbi-map' }), tbl = E('div', { 'class': 'table' }),
live = E('div', { 'class': 'owrt-live-line', 'style': 'display:none' }),
avL = E('span', { 'style': 'font-weight:bold;min-width:65px;display:inline-block' }, 'v0.6.10'),
avS = E('span', { 'style': 'margin-left:8px' }),
wvL = E('span', { 'style': 'font-weight:bold;min-width:65px;display:inline-block' }, 'v1.2.6'),
wvS = E('span', { 'style': 'margin-left:8px' });
var bStart = E('button', { 'class': 'btn cbi-button-positive owrt-act-btn', 'style': 'margin:4px 8px 4px 0' }, 'Запустить'),
bStop = E('button', { 'class': 'btn cbi-button-negative owrt-act-btn', 'style': 'margin:4px 8px 4px 0' }, 'Остановить'),
bProbe = E('button', { 'class': 'btn cbi-button owrt-act-btn', 'style': 'margin:4px 8px 4px 0' }, 'Проверить SOCKS'),
bUninst = E('button', { 'class': 'btn cbi-button-negative owrt-act-btn', 'style': 'margin:4px 8px 4px 0' }, 'Удалить приложение'),
bScan = E('button', { 'class': 'btn cbi-button-positive owrt-act-btn', 'style': 'margin:0' }, 'Автоподбор по задержке'),
bFirst = E('button', { 'class': 'btn cbi-button-action owrt-act-btn', 'style': 'margin:0' }, 'Первый рабочий'),
bCopy = E('button', { 'class': 'btn cbi-button-action owrt-act-btn', 'style': 'margin:0' }, 'Копировать'),
bApp = E('button', { 'class': 'btn cbi-button-action owrt-act-btn', 'style': 'margin:0' }, 'Проверить обновления'),
bWarp = E('button', { 'class': 'btn cbi-button-action owrt-act-btn', 'style': 'margin:0' }, 'Проверить обновления');
var chkAuto = E('input', { 'type': 'checkbox' });
var selWd = E('select', { 'class': 'cbi-input-select', 'style': 'min-width:210px' }, [
E('option', { 'value': '0' }, 'Отключён'), E('option', { 'value': '1' }, 'Раз в 1 час'),
E('option', { 'value': '2' }, 'Раз в 2 часа'), E('option', { 'value': '3' }, 'Раз в 3 часа'),
E('option', { 'value': '6' }, 'Раз в 6 часов'), E('option', { 'value': 'boot' }, 'При загрузке') ]);
var selC = null, wrapC = null;
function note(m, t) {
var n = ui.addNotification(null, E('p', {}, m), t || 'info');
if (n && n.parentNode) window.setTimeout(function() { if (n.parentNode) n.parentNode.removeChild(n); }, 10000);
}
function codes() { return (st.countries && st.countries.length) ? st.countries : CODES; }
function total() { return st.total || codes().length; }
function nm(c) { return NAMES[c] || c; }
function scanOn() { return !!(sc.running && st.scan_running !== false); }
function pending() { return !!((st.switch && st.switch.pending) || (st.warp_update && st.warp_update.pending) || (st.app_update && st.app_update.pending)); }
function isBusy() { return busy || scanOn() || pending() || act !== ''; }
function lock(el, v) {
if (!el) return;
if (v) { el.classList.add('owrt-soft-locked'); el.setAttribute('aria-disabled', 'true'); }
else { el.classList.remove('owrt-soft-locked'); el.removeAttribute('aria-disabled'); }
}
function btn(el, load, text, neg) {
if (!el) return;
el.disabled = false;
if (neg) { el.classList.remove('cbi-button-positive','cbi-button-action'); el.classList.add('cbi-button-negative'); }
if (load) {
el.classList.add('is-loading'); el.textContent = '';
el.appendChild(E('span', { 'class': 'owrt-spinner', 'aria-hidden': 'true' }));
el.appendChild(E('span', {}, text));
} else { el.classList.remove('is-loading'); el.textContent = text; }
}
function style(el, cls) { if (!el) return; el.classList.remove('cbi-button-negative','cbi-button-positive','cbi-button-action'); el.classList.add(cls); }
function kind() {
if (scanOn()) return (sc.mode === 'first') ? 'first' : 'full';
if (act === 'scan') return 'full';
if (act === 'scan_first') return 'first';
return '';
}
function sync() {
var k = kind(), sOn = scanOn() || act === 'scan' || act === 'scan_first', other = isBusy() && !sOn;
btn(bStart, act === 'start', act === 'start' ? 'Запуск…' : 'Запустить'); lock(bStart, sOn || other);
btn(bStop, act === 'stop', act === 'stop' ? 'Остановка…' : 'Остановить'); lock(bStop, act === 'uninstall');
btn(bProbe, act === 'probe', act === 'probe' ? 'Проверка…' : 'Проверить SOCKS'); lock(bProbe, sOn || other);
if (k === 'full') {
style(bScan, 'cbi-button-negative'); btn(bScan, act === 'stop_scan', act === 'stop_scan' ? 'Остановка…' : 'СТОП', true); lock(bScan, false);
style(bFirst, 'cbi-button-action'); btn(bFirst, false, 'Первый рабочий'); lock(bFirst, true);
} else if (k === 'first') {
style(bFirst, 'cbi-button-negative'); btn(bFirst, act === 'stop_scan', act === 'stop_scan' ? 'Остановка…' : 'СТОП', true); lock(bFirst, false);
style(bScan, 'cbi-button-positive'); btn(bScan, false, 'Автоподбор по задержке'); lock(bScan, true);
} else {
style(bScan, 'cbi-button-positive'); btn(bScan, false, 'Автоподбор по задержке'); lock(bScan, other);
style(bFirst, 'cbi-button-action'); btn(bFirst, false, 'Первый рабочий'); lock(bFirst, other);
}
lock(bUninst, sOn || other); lock(bCopy, act === 'uninstall'); lock(bApp, sOn || other); lock(bWarp, sOn || other);
}
function guard() {
if (!isBusy()) return false;
if (Date.now() - warnAt > 2000) {
warnAt = Date.now();
var n = ui.addNotification(null, E('p', {}, 'Дождитесь окончания процесса'), 'warning');
if (n && n.parentNode) window.setTimeout(function() { if (n.parentNode) n.parentNode.removeChild(n); }, 2500);
}
return true;
}
function spin(t) {
return E('span', { 'class': 'owrt-inline-load', 'style': 'color:#2563eb;font-weight:bold' }, [
E('span', { 'class': 'owrt-spinner', 'aria-hidden': 'true' }), E('span', {}, t) ]);
}
function stateTxt(r, cur) {
if (cur) return 'Проверка…';
if (!r) return '—';
if (r.state === 'ok') return (r.latency_ms != null && r.latency_ms !== '') ? (r.latency_ms + ' мс') : 'OK';
if (r.state === 'wrong_country') return r.exit_country ? ('др. страна: ' + r.exit_country) : 'неверная страна';
if (r.state === 'socks_error') return 'Таймаут SOCKS';
if (r.state === 'startup_timeout') return 'Таймаут запуска';
if (r.state === 'error') return 'Ошибка процесса';
return '—';
}
function renderLive() {
live.textContent = '';
var sw = st.switch || {}, wu = st.warp_update || {}, au = st.app_update || {};
function show(t) { live.style.display = 'flex'; live.appendChild(spin(t)); }
if (act === 'stop') return show('Останавливаем службу и процессы…');
if (act === 'stop_scan') return show('Останавливаем подбор, туннель будет восстановлен…');
if (sw.pending) return show(sw.message || 'Переключение страны…');
if (wu.pending) return show(wu.message || 'Обновление warp-plus…');
if (au.pending) return show(au.message || 'Обновление приложения…');
if (act === 'start') return show('Запуск warp-plus, проверка готовности в фоне…');
if (scanOn()) {
var lbl = (sc.mode === 'boot') ? 'Подбор при загрузке: ' : (sc.mode === 'failover' ? 'Аварийный подбор: ' : (sc.mode === 'first' ? 'Первый рабочий: ' : 'Автоподбор: '));
live.style.display = 'flex';
live.appendChild(E('span', { 'class': 'owrt-spinner', 'aria-hidden': 'true' }));
live.appendChild(E('span', {}, lbl + (sc.completed || 0) + '/' + total() + (sc.current ? ' · ' + sc.current + ' — ' + nm(sc.current) : '')));
return;
}
if (st.running && st.socks_ok && st.geo_ok === false) {
live.style.display = 'block';
live.textContent = 'Внимание: SOCKS5 работает, но страна выхода ' + (st.exit_country || '?') + ' не совпадает с выбранной ' + (st.country || '') + '. Узел рабочим не считается.';
return;
}
if (st.running && st.running_country && st.country && st.running_country !== st.country) {
live.style.display = 'block';
live.textContent = 'Процесс запущен со страной ' + st.running_country + ', в настройках ' + st.country + '. Требуется перезапуск.';
return;
}
var msg = (sc.message || sw.message || '').trim();
if (msg) { live.style.display = 'block'; live.textContent = msg; } else live.style.display = 'none';
}
function ordered() {
var map = {}, ok = [], seen = {};
(sc.results || []).forEach(function(r) {
if (!r.country || seen[r.country]) return;
seen[r.country] = true; map[r.country] = r;
if (r.state === 'ok' && typeof r.latency_ms === 'number' && r.latency_ms > 0) ok.push(r);
});
ok.sort(function(a, b) { return a.latency_ms - b.latency_ms; });
var out = [];
ok.forEach(function(r) { out.push(r.country); });
codes().forEach(function(c) { if (out.indexOf(c) === -1) out.push(c); });
return { list: out, map: map };
}
function fill(sel) {
var d = ordered(), cur = st.country || 'FI', prev = sel.value || cur;
sel.textContent = '';
d.list.forEach(function(c) {
var r = d.map[c], isCur = !!(scanOn() && sc.current === c);
var tail = (c === cur && st.running && st.socks_ok && st.geo_ok) ? ' · АКТИВНА' : (c === cur ? ' · выбрана' : '');
sel.appendChild(E('option', { 'value': c }, c + ' — ' + nm(c) + ' · ' + stateTxt(r, isCur) + tail));
});
sel.value = (scanOn() && d.list.indexOf(prev) !== -1) ? prev : cur;
}
function countryCtl() {
if (!selC) {
selC = E('select', {
'class': 'cbi-input-select owrt-psiphon-country-select',
'style': 'font-weight:bold;margin:0;box-sizing:border-box',
'focus': function() { opened = true; holdUntil = Date.now() + 10000; },
'mousedown': function() { opened = true; holdUntil = Date.now() + 10000; },
'keydown': function() { holdUntil = Date.now() + 10000; },
'blur': function() { opened = false; holdUntil = Date.now() + 10000; },
'change': function() {
var c = this.value, self = this;
opened = false; holdUntil = Date.now() + 10000;
if (scanOn()) { note('Идёт подбор. Нажмите красную «СТОП», затем выберите узел.', 'info'); self.value = st.country || 'FI'; return; }
if (!c || c === st.country) return;
if (guard()) { self.value = st.country || 'FI'; return; }
R.set_country(c).then(function(r) {
note((r && r.message) || c, (r && r.ok) ? 'info' : 'error');
if (!r || !r.ok) self.value = st.country || 'FI';
fastUntil = Date.now() + 90000;
return refresh();
}, function(e) { note('Ошибка RPC: ' + e, 'error'); return refresh(); });
}
});
}
if (!opened && Date.now() >= holdUntil) fill(selC);
if (!wrapC) wrapC = E('div', { 'class': 'owrt-psiphon-country-wrap' }, [ selC, bScan, bFirst ]);
return wrapC;
}
function badge(on, det) {
var b = E('span', { 'style': 'color:' + (on ? '#16a34a' : '#dc2626') + ';font-weight:bold' }, on ? 'ON' : 'OFF');
if (!det) return b;
return E('span', { 'style': 'display:inline-flex;align-items:center;gap:6px;flex-wrap:wrap' }, [ b, E('span', { 'style': 'color:#64748b;font-size:12px' }, det) ]);
}
function refresh() {
return Promise.all([ R.status(), R.scan_status() ]).then(function(v) {
st = v[0] || {}; sc = v[1] || {};
sub = st.subscription || sub;
chkAuto.checked = (st.autostart == 1);
var w = String(st.watchdog_hours || '0');
if (w === '0' && st.auto_scan_boot == 1) w = 'boot';
selWd.value = w;
avL.textContent = 'v' + (st.app_version || '0.6.10');
wvL.textContent = st.version || 'v1.2.6';
var sw = st.switch || {}, wu = st.warp_update || {}, au = st.app_update || {};
if (pSw && !sw.pending) { act = ''; busy = false; note(sw.message || 'Переключение завершено', sw.ok ? 'info' : 'error'); fastUntil = Date.now() + 5000; }
if (pWu && !wu.pending) { busy = false; note(wu.message || 'Обновление warp-plus завершено', wu.ok ? 'info' : 'error'); wvS.textContent = wu.message || ''; }
if (pAu && !au.pending) {
busy = false; note(au.message || 'Обновление завершено', au.ok ? 'info' : 'error');
if (au.ok) window.setTimeout(function() { window.location.replace('/cgi-bin/luci/admin/services/owrt-psiphon'); }, 4000);
}
pSw = !!sw.pending; pWu = !!wu.pending; pAu = !!au.pending;
var wp = (act === 'start') ? spin('Запуск…') : badge(!!st.running, st.pid ? ('pid ' + st.pid) : '');
var sk = (sw.pending || act === 'start') ? spin('Ожидание…') : badge(!!(st.socks_ok || (st.running && st.listening)), (st.bind && st.port) ? (st.bind + ':' + st.port) : '');
var ip = (st.running && st.exit_ip) ? (st.exit_ip + (st.exit_country ? ' (' + st.exit_country + ')' : '') + (st.latency_ms ? ' · ' + st.latency_ms + ' мс TTFB' : '')) : '—';
tbl.textContent = '';
[ [ 'warp-plus', wp ], [ 'SOCKS5 прокси', sk ], [ 'Выходной IP', ip ], [ 'Страна выхода', countryCtl() ],
[ 'Ссылка для Steer', E('div', { 'style': 'display:flex;flex-direction:column;gap:4px' }, [
E('div', { 'style': 'display:inline-flex;align-items:center;gap:8px;flex-wrap:wrap' }, [ E('code', { 'style': 'user-select:all' }, sub), bCopy ]),
E('div', { 'style': 'font-size:12px;color:#666' }, 'Вставлять в Steer в поле новой секции «VPN: подписка или свои серверы». Своей маршрутизации у OWRTPsiphon нет.') ]) ]
].forEach(function(r) {
tbl.appendChild(E('div', { 'class': 'tr' }, [
E('div', { 'class': 'td left', 'style': 'font-weight:bold;width:30%' }, r[0]),
E('div', { 'class': 'td left' }, r[1]) ]));
});
sync(); renderLive();
});
}
function schedule() {
if (timer) { window.clearTimeout(timer); timer = null; }
var fast = scanOn() || pending() || act !== '' || Date.now() < fastUntil;
timer = window.setTimeout(tick, fast ? 3000 : 15000);
}
function tick() { refresh().then(schedule, schedule); }
function run(key, fn, okMsg, startMsg) {
if (key !== 'stop' && key !== 'stop_scan' && guard()) return;
if (startMsg) note(startMsg, 'info');
busy = true; act = key; sync(); renderLive();
fn().then(function(r) {
busy = false; act = '';
note((r && r.message) || okMsg, (r && r.ok) ? 'info' : 'error');
fastUntil = Date.now() + 60000;
return refresh();
}, function(e) {
busy = false; act = ''; sync(); renderLive();
note('Ошибка RPC: ' + e, 'error');
}).then(schedule, schedule);
}
bCopy.addEventListener('click', function() {
if (act === 'uninstall') { guard(); return; }
if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(sub).then(function() { note('Скопировано: ' + sub); });
else {
var ta = E('textarea', { 'style': 'position:fixed;opacity:0' }, sub);
document.body.appendChild(ta); ta.select(); document.execCommand('copy'); document.body.removeChild(ta);
note('Скопировано: ' + sub);
}
});
bStart.addEventListener('click', function() { run('start', R.start, 'Запущено', 'Запуск службы…'); });
bStop.addEventListener('click', function() { run('stop', R.stop, 'Остановлено', 'Остановка службы и процессов…'); });
bProbe.addEventListener('click', function() { run('probe', R.probe, 'Проверено', null); });
bScan.addEventListener('click', function() {
if (kind() === 'full') run('stop_scan', R.stop_scan, 'Подбор остановлен', 'Остановка подбора…');
else if (kind() === 'first') guard();
else run('scan', R.scan, 'Автоподбор запущен', 'Запуск автоподбора по задержке…');
});
bFirst.addEventListener('click', function() {
if (kind() === 'first') run('stop_scan', R.stop_scan, 'Подбор остановлен', 'Остановка подбора…');
else if (kind() === 'full') guard();
else run('scan_first', R.scan_first, 'Поиск первого рабочего запущен', 'Поиск первого рабочего узла…');
});
bUninst.addEventListener('click', function() {
if (guard()) return;
if (!confirm('Удалить OWRTPsiphon, бинарник warp-plus, кэш и настройки?')) return;
if (!confirm('Подтвердите полное удаление (Steer и Zapret не пострадают).')) return;
busy = true; act = 'uninstall'; btn(bUninst, true, 'Удаление…'); sync();
R.uninstall().then(function(r) {
note((r && r.message) || 'Удалено', 'warning');
window.setTimeout(function() { window.location.href = '/cgi-bin/luci/'; }, 3000);
}, function(e) {
busy = false; act = ''; btn(bUninst, false, 'Удалить приложение'); sync();
note('Ошибка: ' + e, 'error');
});
});
function saveAuto(revert) {
if (guard()) { if (revert) revert(); return; }
var w = selWd.value || '0';
busy = true; sync();
R.set_auto(chkAuto.checked ? '1' : '0', w === 'boot' ? '1' : '0', w).then(function(r) {
busy = false; note((r && r.message) || 'Сохранено', (r && r.ok) ? 'info' : 'error');
return refresh().then(sync);
}, function(e) { busy = false; sync(); note('Ошибка RPC: ' + e, 'error'); });
}
chkAuto.addEventListener('change', function() { var p = !chkAuto.checked; saveAuto(function() { chkAuto.checked = p; }); });
selWd.addEventListener('change', function() { saveAuto(function() { selWd.value = String(st.watchdog_hours || '0'); }); });
function updCheck(btnEl, outEl, fn, applyFn, isApp) {
if (guard()) return;
busy = true; btn(btnEl, true, 'Проверка…'); sync(); outEl.textContent = 'Проверка GitHub…';
fn().then(function(r) {
busy = false; btn(btnEl, false, 'Проверить обновления'); sync(); outEl.textContent = '';
if (!r || !r.ok) { outEl.textContent = (r && r.message) || 'Ошибка проверки'; return; }
outEl.appendChild(E('span', {}, r.message));
if (!r.has_update) return;
outEl.appendChild(E('button', { 'class': 'btn cbi-button-positive owrt-act-btn', 'style': 'margin-left:8px', 'click': function() {
if (guard()) return;
if (!confirm('Установить v' + r.remote_version + '?' + (isApp ? ' Настройки и состояние службы будут сохранены.' : ' При неудаче будет выполнен откат.'))) return;
applyFn().then(function(res) {
note((res && res.message) || 'Обновление запущено', (res && res.ok) ? 'info' : 'error');
fastUntil = Date.now() + 240000;
return refresh();
}, function(e) { note('Ошибка: ' + e, 'error'); });
} }, 'Установить v' + r.remote_version));
}, function(e) {
busy = false; btn(btnEl, false, 'Проверить обновления'); sync();
outEl.textContent = 'Ошибка запроса: ' + e;
});
}
bApp.addEventListener('click', function() { updCheck(bApp, avS, R.check_update, R.apply_update, true); });
bWarp.addEventListener('click', function() { updCheck(bWarp, wvS, R.check_warp_update, R.apply_warp_update, false); });
root.appendChild(E('style', {},
'.owrt-psiphon-country-wrap{display:flex;align-items:center;gap:8px;flex-wrap:wrap;max-width:100%;}' +
'.owrt-psiphon-country-select{min-width:340px;max-width:100%;width:auto;font-size:14px;}' +
'.owrt-act-btn{display:inline-flex;align-items:center;gap:6px;vertical-align:middle;}' +
'.owrt-soft-locked{opacity:0.55;cursor:not-allowed;}' +
'.owrt-inline-load{display:inline-flex;align-items:center;gap:6px;}' +
'.owrt-live-line{align-items:center;gap:8px;margin:10px 0;padding:8px 12px;border-radius:4px;background:#f8fafc;border-left:3px solid #2563eb;font-size:13px;color:#1e293b;}' +
'.owrt-spinner{display:inline-block;width:13px;height:13px;border:2px solid currentColor;border-right-color:transparent;border-radius:50%;animation:owrtSpin .7s linear infinite;flex-shrink:0;}' +
'@keyframes owrtSpin{to{transform:rotate(360deg);}}' +
'@media(max-width:600px){.owrt-psiphon-country-wrap{flex-direction:column;align-items:stretch;width:100%;}' +
'.owrt-psiphon-country-select{display:block;width:100%;min-width:0;}' +
'.owrt-psiphon-country-wrap .btn{width:100%;margin:0!important;justify-content:center;}}'));
root.appendChild(E('h2', {}, 'OWRTPsiphon'));
root.appendChild(E('p', {}, 'Управление Psiphon (bepass-org/warp-plus --cfon) для Steer без изменения сетевой конфигурации.'));
root.appendChild(tbl);
root.appendChild(live);
root.appendChild(E('div', { 'class': 'cbi-section' }, [
E('h3', {}, 'Автоматизация и контроль узлов'),
E('div', { 'class': 'cbi-value' }, [ E('label', { 'class': 'cbi-value-title' }, 'Автостарт службы при загрузке'), E('div', { 'class': 'cbi-value-field' }, chkAuto) ]),
E('div', { 'class': 'cbi-value' }, [ E('label', { 'class': 'cbi-value-title' }, 'Проверка текущего узла (если упал — ищем первый рабочий)'),
E('div', { 'class': 'cbi-value-field' }, [ selWd, E('div', { 'style': 'font-size:12px;color:#666;margin-top:4px' }, 'Узел считается рабочим только если SOCKS5 отвечает и страна выхода совпадает с выбранной.') ]) ])
]));
root.appendChild(E('div', { 'class': 'cbi-section' }, [
E('h3', {}, 'Управление и обновления'),
E('div', { 'style': 'margin-bottom:10px' }, [ bStart, bStop, bProbe, bUninst ]),
E('div', { 'style': 'font-size:12px;color:#666;margin-bottom:10px' }, 'Задержка измеряется как HTTP TTFB через SOCKS5 (соединение + TLS + первый байт), это не ICMP-пинг.'),
E('div', { 'class': 'table' }, [
E('div', { 'class': 'tr' }, [ E('div', { 'class': 'td left', 'style': 'font-weight:bold;width:30%;vertical-align:middle' }, 'Версия OWRTPsiphon'),
E('div', { 'class': 'td left' }, E('div', { 'style': 'display:inline-flex;align-items:center;gap:8px;flex-wrap:wrap' }, [ avL, bApp, avS ])) ]),
E('div', { 'class': 'tr' }, [ E('div', { 'class': 'td left', 'style': 'font-weight:bold;width:30%;vertical-align:middle' }, 'Версия warp-plus'),
E('div', { 'class': 'td left' }, E('div', { 'style': 'display:inline-flex;align-items:center;gap:8px;flex-wrap:wrap' }, [ wvL, bWarp, wvS ])) ])
])
]));
refresh().then(schedule, schedule);
return root;
},
handleSaveApply: null, handleSave: null, handleReset: null
});
EOF
chmod 644 /usr/share/luci/menu.d/luci-app-owrt-psiphon.json /usr/share/rpcd/acl.d/luci-app-owrt-psiphon.json /www/luci-static/resources/view/owrt-psiphon/main.js
rm -f /www/luci-static/resources/view/owrt-psiphon/main-*.js /www/luci-static/resources/view/owrt-psiphon/main_*.js
fi

WAS=0
if command -v ubus >/dev/null 2>&1; then
	P="$(ubus call service list '{"name":"owrt-psiphon"}' 2>/dev/null | jsonfilter -e "@['owrt-psiphon'].instances.main.pid" 2>/dev/null || true)"
	case "$P" in ''|*[!0-9]*) ;; *) WAS=1 ;; esac
fi
printf '%s\n' "$APP_VER" > "$APP/app.version"
chmod 755 /etc/init.d/owrt-psiphon /usr/libexec/rpcd/owrt-psiphon "$CTLP"
"$CTLP" set_auto "$(uci -q get owrt-psiphon.main.autostart || echo 1)" \
	"$(uci -q get owrt-psiphon.main.auto_scan_boot || echo 1)" \
	"$(uci -q get owrt-psiphon.main.watchdog_hours || echo boot)" >/dev/null 2>&1 || true
if [ "$NO_LUCI" -eq 0 ]; then
	touch /www/luci-static/resources/view/owrt-psiphon/main.js
	rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
fi
rm -rf "$TMP"
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
[ "$NO_LUCI" -eq 0 ] && /etc/init.d/uhttpd restart >/dev/null 2>&1 || true
if [ "$UPGRADE" = 1 ]; then
	if [ "$(uci -q get owrt-psiphon.main.autostart || echo 1)" = 1 ]; then /etc/init.d/owrt-psiphon enable >/dev/null 2>&1 || true
	else /etc/init.d/owrt-psiphon disable >/dev/null 2>&1 || true; fi
	if [ "$WAS" = 1 ] && [ "$NO_START" = 0 ]; then
		"$CTLP" start >/dev/null 2>&1 || true
		log "Обновление до v${APP_VER} завершено. Служба перезапущена, страна и настройки сохранены."
	else
		log "Обновление до v${APP_VER} завершено. Служба осталась остановленной, настройки не изменены."
	fi
elif [ "$NO_START" = 1 ]; then
	log "Установка v${APP_VER} (${WA}) завершена. Запуск пропущен (--no-start)."
else
	uci -q set owrt-psiphon.main.enabled='1' && uci -q commit owrt-psiphon
	/etc/init.d/owrt-psiphon enable >/dev/null 2>&1 || true
	"$CTLP" start >/dev/null 2>&1 || true
	"$CTLP" scan_first >/dev/null 2>&1 || true
	log "Установка OWRTPsiphon v${APP_VER} (${WA}) завершена. Служба запущена, идёт поиск первого рабочего узла."
fi
exit 0