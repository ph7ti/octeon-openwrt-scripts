#!/bin/sh
# PA-200 Community Script: hev-socks5-server Lightweight SOCKS5 Proxy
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
opkg install hev-socks5-server || {
	sleep 3
	opkg update
	opkg install hev-socks5-server
}

mkdir -p /etc/hev-socks5-server
pa200_bind_persist /etc/hev-socks5-server hev-socks5-config
pa200_bind_file /etc/config/hev-socks5-server etc-config/hev-socks5-server
if [ ! -f /etc/hev-socks5-server/main.yml ]; then
	cat > /etc/hev-socks5-server/main.yml <<'YAML'
main:
  workers: 2
  port: 1080
  listen-address: '0.0.0.0'
  listen-ipv6-only: false
YAML
fi

if [ -f /etc/config/hev-socks5-server ]; then
	uci -q set hev-socks5-server.config.enabled='1'
	uci -q set hev-socks5-server.config.conffile='/etc/hev-socks5-server/main.yml'
	uci -q commit hev-socks5-server
fi

/etc/init.d/hev-socks5-server enable
/etc/init.d/hev-socks5-server restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":1080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== hev-socks5-server SOCKS5 Proxy ===
SOCKS5 : socks5://<container-ip>:1080
Config : /etc/hev-socks5-server/main.yml
INFO
cat /root/PA200_APP_INFO.txt
