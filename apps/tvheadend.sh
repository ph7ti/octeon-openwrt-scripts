#!/bin/sh
# PA-200 Community Script: Tvheadend IPTV & Streaming Server
set -eu
PERSIST_DIR=""
if [ -n "${PA200_DATA_DIR:-}" ] && [ -d "$PA200_DATA_DIR" ]; then
	PERSIST_DIR="${PA200_DATA_DIR%/}"
elif grep -qE '[[:space:]]/data[[:space:]]' /proc/mounts 2>/dev/null; then
	PERSIST_DIR="/data"
fi
pa200_bind_persist() {
	[ -n "${PERSIST_DIR:-}" ] || return 0
	_local="${1%/}"
	_target="${PERSIST_DIR}/${2#/}"
	mkdir -p "$_target" "$(dirname "$_local")"
	if [ ! -L "$_local" ]; then
		if [ -d "$_local" ]; then
			for _f in "$_local"/* "$_local"/.[!.]* "$_local"/..?*; do
				[ -e "$_f" ] || continue
				_bn="$(basename "$_f")"
				[ -e "${_target}/${_bn}" ] || cp -a "$_f" "${_target}/"
			done
			rm -rf "$_local"
		fi
		ln -s "$_target" "$_local"
	fi
	if [ -n "${3:-}" ]; then
		chown -R "$3" "$_target" 2>/dev/null || true
	fi
}
pa200_bind_file() {
	[ -n "${PERSIST_DIR:-}" ] || return 0
	_local="$1"
	_target="${PERSIST_DIR}/${2#/}"
	mkdir -p "$(dirname "$_target")" "$(dirname "$_local")"
	[ -e "$_target" ] || { [ -e "$_local" ] && [ ! -L "$_local" ] && cp -a "$_local" "$_target"; } || true
	if [ ! -L "$_local" ]; then
		rm -f "$_local"
		ln -s "$_target" "$_local"
	fi
}
opkg update
opkg install tvheadend

mkdir -p /srv/recordings
chown -R tvheadend:dvb /srv/recordings/ /etc/tvheadend/ 2>/dev/null || true

_SEED_TVH=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/tvheadend" ] && _SEED_TVH=0
pa200_bind_persist /srv/recordings recordings tvheadend:dvb
pa200_bind_persist /etc/tvheadend tvheadend-config tvheadend:dvb
pa200_bind_file /etc/config/tvheadend etc-config/tvheadend
if [ "$_SEED_TVH" = "1" ]; then
uci -q set tvheadend.server.ipv6='1'
uci -q set tvheadend.server.bindaddr='0.0.0.0'
uci -q set tvheadend.server.http_port='9981'
uci -q set tvheadend.server.htsp_port='9982'
uci -q set tvheadend.server.noacl='1'
uci -q commit tvheadend
fi

/etc/init.d/tvheadend enable
/etc/init.d/tvheadend restart

# First run generates /etc/tvheadend for ~10s before spawning daemon
for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":9981" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tvheadend IPTV / Streaming Server ===
Web UI     : http://<container-ip>:9981/
HTSP Port  : 9982/tcp (Kodi client)
Config Dir : /etc/tvheadend
Recordings : /srv/recordings
NOTE: Initially started with --noacl for easy first setup; create admin users in Web UI -> Configuration -> Users.
INFO
cat /root/PA200_APP_INFO.txt
