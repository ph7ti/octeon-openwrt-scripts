#!/bin/sh
# PA-200 Community Script: Transmission Headless BitTorrent + Web UI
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
opkg install transmission-daemon transmission-web ca-bundle || {
	sleep 3
	opkg update
	opkg install transmission-daemon transmission-web ca-bundle
}

mkdir -p /srv/downloads/complete /srv/downloads/incomplete
chown -R transmission:transmission /srv/downloads/ 2>/dev/null || true
# Let init.d/transmission initialize /srv/transmission/{resume,torrents,blocklists,stats.json}
# with proper transmission:transmission ownership so ujail bind-mounts succeed.
pa200_bind_persist /srv/downloads downloads transmission:transmission
_SEED_TR=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/transmission" ] && _SEED_TR=0
pa200_bind_file /etc/config/transmission etc-config/transmission
if [ -n "$PERSIST_DIR" ]; then
	pa200_bind_persist /srv/transmission transmission-config transmission:transmission
else
	rm -rf /srv/transmission
fi
# OpenWrt's mips64 seccomp filter kills transmission-daemon with SIGSYS (exit 12) inside LXC
if [ -f /etc/seccomp/transmission-daemon.json ]; then
	mv /etc/seccomp/transmission-daemon.json /etc/seccomp/transmission-daemon.json.disabled
fi

if [ "$_SEED_TR" = "1" ] && [ -f /etc/config/transmission ]; then
	uci -q set transmission.@transmission[0].enabled='1'
	uci -q set transmission.@transmission[0].config_dir="${PERSIST_DIR:+${PERSIST_DIR}/transmission-config}"
	[ -n "$PERSIST_DIR" ] || uci -q set transmission.@transmission[0].config_dir='/srv/transmission'
	uci -q set transmission.@transmission[0].download_dir="${PERSIST_DIR:-/srv}/downloads/complete"
	[ -n "$PERSIST_DIR" ] && uci -q set transmission.@transmission[0].download_dir="${PERSIST_DIR}/downloads/complete"
	uci -q set transmission.@transmission[0].incomplete_dir="${PERSIST_DIR:-/srv}/downloads/incomplete"
	[ -n "$PERSIST_DIR" ] && uci -q set transmission.@transmission[0].incomplete_dir="${PERSIST_DIR}/downloads/incomplete"
	uci -q set transmission.@transmission[0].incomplete_dir_enabled='true'
	uci -q set transmission.@transmission[0].mem_percentage='20'
	uci -q set transmission.@transmission[0].rpc_bind_address='0.0.0.0'
	uci -q set transmission.@transmission[0].rpc_whitelist_enabled='false'
	uci -q set transmission.@transmission[0].rpc_host_whitelist_enabled='false'
	uci -q commit transmission
fi

/etc/init.d/transmission enable
/etc/init.d/transmission restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":9091" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Transmission Web ===
Web UI    : http://<container-ip>:9091/transmission/web/
Downloads : /srv/downloads/complete
Config    : /etc/config/transmission
INFO
cat /root/PA200_APP_INFO.txt
