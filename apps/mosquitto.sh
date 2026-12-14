#!/bin/sh
# PA-200 Community Script: Eclipse Mosquitto MQTT Broker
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
opkg install mosquitto-ssl mosquitto-client-ssl

mkdir -p /etc/mosquitto/conf.d /srv/mosquitto
pa200_bind_persist /etc/mosquitto mosquitto-config
pa200_bind_persist /srv/mosquitto mosquitto-data mosquitto:mosquitto
pa200_bind_file /etc/config/mosquitto etc-config/mosquitto
chown -R mosquitto:mosquitto /srv/mosquitto/ 2>/dev/null || true
if [ ! -f /etc/mosquitto/mosquitto.conf ]; then
	cat > /etc/mosquitto/mosquitto.conf <<'CONF'
persistence true
persistence_location /srv/mosquitto/
listener 1883 0.0.0.0
allow_anonymous true
include_dir /etc/mosquitto/conf.d
CONF
fi

if [ -f /etc/config/mosquitto ]; then
	uci -q set mosquitto.owrt.use_uci='0'
	uci -q commit mosquitto
fi

/etc/init.d/mosquitto enable
/etc/init.d/mosquitto restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Eclipse Mosquitto MQTT Broker ===
Broker Port : 1883 (TCP, LAN)
Config      : /etc/mosquitto/mosquitto.conf
Data Dir    : /srv/mosquitto/
Test Pub    : mosquitto_pub -h 127.0.0.1 -t test/pa200 -m "hello"
INFO
cat /root/PA200_APP_INFO.txt
