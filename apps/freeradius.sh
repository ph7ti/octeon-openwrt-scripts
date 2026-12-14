#!/bin/sh
# PA-200 Community Script: FreeRADIUS 3 AAA Server (802.1X / VPN)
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
PKGS="libopenssl-legacy freeradius3 freeradius3-default freeradius3-democerts freeradius3-utils freeradius3-mod-files freeradius3-mod-eap freeradius3-mod-eap-md5 freeradius3-mod-eap-tls freeradius3-mod-eap-ttls freeradius3-mod-eap-peap freeradius3-mod-eap-mschapv2 freeradius3-mod-mschap freeradius3-mod-pap freeradius3-mod-chap"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

pa200_bind_persist /etc/freeradius3 freeradius3-config
/etc/init.d/radiusd enable
/etc/init.d/radiusd restart

for _i in $(seq 1 15); do
	netstat -uln 2>/dev/null | grep -q ":1812" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== FreeRADIUS 3 Server ===
Ports   : 1812/udp (Auth), 1813/udp (Accounting)
Clients : /etc/freeradius3/clients.conf
Users   : /etc/freeradius3/mods-config/files/authorize
Test    : radtest testing password 127.0.0.1 0 testing123
INFO
cat /root/PA200_APP_INFO.txt
