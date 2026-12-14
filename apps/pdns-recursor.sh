#!/bin/sh
# PA-200 Community Script: PowerDNS Recursor Recursive DNS Server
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
opkg install pdns-recursor ca-bundle || {
	sleep 3
	opkg update
	opkg install pdns-recursor ca-bundle
}

mkdir -p /etc/powerdns /var/run/pdns-recursor
pa200_bind_persist /etc/powerdns powerdns-config
if [ ! -f /etc/powerdns/recursor.conf ]; then
	cat > /etc/powerdns/recursor.conf <<'CONF'
local-address=0.0.0.0
local-port=53
allow-from=127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16
webserver=yes
webserver-address=0.0.0.0
webserver-port=8082
webserver-allow-from=127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16
api-key=pa200-recursor-api
dnssec=process-no-validate
quiet=yes
CONF
fi

/etc/init.d/pdns-recursor enable
/etc/init.d/pdns-recursor restart

for _i in $(seq 1 10); do
	netstat -tln 2>/dev/null | grep -q ":8082" && netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== PowerDNS Recursor ===
DNS Port : 53/udp & 53/tcp
Web/API  : http://<container-ip>:8082/
API Key  : pa200-recursor-api
Config   : /etc/powerdns/recursor.conf
CLI      : rec_control ping
INFO
cat /root/PA200_APP_INFO.txt
