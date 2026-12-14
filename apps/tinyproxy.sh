#!/bin/sh
# PA-200 Community Script: Tinyproxy Minimal HTTP/HTTPS Proxy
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
opkg install tinyproxy || {
	sleep 3
	opkg update
	opkg install tinyproxy
}

_SEED_TP=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/tinyproxy" ] && _SEED_TP=0
pa200_bind_file /etc/config/tinyproxy etc-config/tinyproxy
if [ "$_SEED_TP" = "1" ] && [ -f /etc/config/tinyproxy ]; then
	uci -q set tinyproxy.@tinyproxy[0].enabled='1'
	uci -q set tinyproxy.@tinyproxy[0].Port='8888'
	uci -q delete tinyproxy.@tinyproxy[0].Listen || true
	uci -q delete tinyproxy.@tinyproxy[0].Allow || true
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='127.0.0.1'
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='10.0.0.0/8'
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='172.16.0.0/12'
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='192.168.0.0/16'
	uci -q commit tinyproxy
fi

/etc/init.d/tinyproxy enable
/etc/init.d/tinyproxy restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8888" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tinyproxy HTTP/HTTPS Proxy ===
Proxy URL : http://<container-ip>:8888
Allowed   : RFC1918 LAN subnets
Config    : /etc/config/tinyproxy
INFO
cat /root/PA200_APP_INFO.txt
