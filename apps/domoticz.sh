#!/bin/sh
# PA-200 Community Script: Domoticz Smart Home Automation Server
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
opkg install domoticz

_SEED_DOMOTICZ=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/domoticz" ] && _SEED_DOMOTICZ=0
pa200_bind_persist /etc/domoticz domoticz-etc
pa200_bind_file /etc/config/domoticz etc-config/domoticz
_DOMO_DIR="${PERSIST_DIR:-/var/lib/domoticz}"
[ -n "$PERSIST_DIR" ] && _DOMO_DIR="${PERSIST_DIR}/domoticz"
mkdir -p "$_DOMO_DIR" && chown -R domoticz:domoticz "$_DOMO_DIR" 2>/dev/null || true
if [ "$_SEED_DOMOTICZ" = "1" ]; then
uci -q set domoticz.@domoticz[0].disabled='0'
uci -q set domoticz.@domoticz[0].sslwww='0'
uci -q set domoticz.@domoticz[0].userdata="${_DOMO_DIR}/"
uci -q commit domoticz
fi

mkdir -p /var/lib/domoticz
chown -R domoticz:domoticz /var/lib/domoticz 2>/dev/null || true

/etc/init.d/domoticz enable
/etc/init.d/domoticz restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":8080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Domoticz Home Automation ===
Web UI   : http://<container-ip>:8080/
Data Dir : /var/lib/domoticz/
Plugins  : /etc/domoticz/plugins
Scripts  : /etc/domoticz/scripts (Lua / dzVents / Python)
INFO
cat /root/PA200_APP_INFO.txt
