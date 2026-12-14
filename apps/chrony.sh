#!/bin/sh
# PA-200 Community Script: Chrony Precision Stratum NTP Server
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
opkg install chrony ca-bundle || {
	sleep 3
	opkg update
	opkg install chrony ca-bundle
}

mkdir -p /etc/chrony /var/lib/chrony /var/run/chrony
pa200_bind_persist /etc/chrony chrony-config
pa200_bind_file /etc/config/chrony etc-config/chrony
if [ -f /etc/chrony/chrony.conf ]; then
	if ! grep -q "allow 192.168.0.0/16" /etc/chrony/chrony.conf; then
		cat >> /etc/chrony/chrony.conf <<'CONF'
allow 10.0.0.0/8
allow 172.16.0.0/12
allow 192.168.0.0/16
local stratum 10
CONF
	fi
fi

/etc/init.d/chronyd enable
/etc/init.d/chronyd restart

for _i in $(seq 1 10); do
	pidof chronyd >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Chrony Precision NTP Server ===
NTP Port : 123/udp (allows RFC1918 subnets)
Config   : /etc/chrony/chrony.conf & /etc/config/chrony
CLI      : chronyc tracking ; chronyc sources ; chronyc clients
INFO
cat /root/PA200_APP_INFO.txt
