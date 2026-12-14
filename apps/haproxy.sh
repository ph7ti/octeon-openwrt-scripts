#!/bin/sh
# PA-200 Community Script: HAProxy 3.0 Reverse Proxy & L4/L7 Load Balancer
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
opkg install haproxy ca-bundle || {
	sleep 3
	opkg update
	opkg install haproxy ca-bundle
}

mkdir -p /var/lib/haproxy /etc/haproxy
pa200_bind_persist /etc/haproxy haproxy-certs
pa200_bind_file /etc/haproxy.cfg haproxy.cfg
if [ ! -f /etc/haproxy.cfg ]; then
	cat > /etc/haproxy.cfg <<'CFG'
global
    maxconn 2048
    user nobody
    group nogroup
    daemon

defaults
    mode http
    timeout connect 5s
    timeout client  30s
    timeout server  30s

frontend http_in
    bind *:80
    default_backend local_welcome

backend local_welcome
    http-request return status 200 content-type text/html string "<html><body style='font-family:sans-serif;background:#0d1117;color:#e6edf3;padding:2rem;'><h1>PA-200 HAProxy 3.0 Ready</h1><p>Edit <code>/etc/haproxy.cfg</code> and open port <code>:8404</code> for live stats.</p></body></html>"

listen stats
    bind *:8404
    mode http
    stats enable
    stats uri /
    stats refresh 5s
CFG
fi

/etc/init.d/haproxy enable
/etc/init.d/haproxy restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8404" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== HAProxy 3.0 Load Balancer ===
Frontend : http://<container-ip>:80/
Stats UI : http://<container-ip>:8404/
Config   : /etc/haproxy.cfg
Verify   : haproxy -c -f /etc/haproxy.cfg
INFO
cat /root/PA200_APP_INFO.txt
