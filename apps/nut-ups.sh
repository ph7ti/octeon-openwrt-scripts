#!/bin/sh
# PA-200 Community Script: Network UPS Tools (NUT) Server + Dummy Simulator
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
opkg install nut-server nut-driver-dummy-ups nut-upsc nut-upscmd

mkdir -p /etc/nut /var/run/nut /var/etc/nut
pa200_bind_persist /etc/nut nut-config nut:nut
pa200_bind_file /etc/config/nut_server etc-config/nut_server
if [ ! -f /etc/nut/dummy.dev ]; then
	cat > /etc/nut/dummy.dev <<'DEV'
ups.status: OL
battery.charge: 100
battery.runtime: 3600
input.voltage: 127.0
output.voltage: 127.0
ups.load: 18
DEV
fi
chmod 644 /etc/nut/dummy.dev
chown -R nut:nut /etc/nut/ /var/run/nut 2>/dev/null || true

if [ ! -f /etc/config/nut_server ]; then
	cat > /etc/config/nut_server <<'UCI'
config driver_global 'driver_global'
	option user 'nut'

config driver 'ups1'
	option driver 'dummy-ups'
	option port '/etc/nut/dummy.dev'
	option desc 'PA-200 UPS Monitor (switch driver to usbhid-ups for USB UPS)'

config user 'monuser'
	option username 'monuser'
	option password 'pa200ups'
	option upsmon 'master'

config listen_address 'lan'
	option address '0.0.0.0'
	option port '3493'

config upsd 'upsd'
	option maxage '15'
	option statepath '/var/run/nut'
	option maxconn '128'
	option runas 'nut'
UCI
fi

/etc/init.d/nut-server enable
/etc/init.d/nut-server restart

for _i in $(seq 1 12); do
	upsc ups1@127.0.0.1 >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Network UPS Tools (NUT) ===
Port     : 3493/tcp
UPS Name : ups1@<container-ip>
Monitor  : monuser / pa200ups
Test CLI : upsc ups1@127.0.0.1
USB UPS  : Edit /etc/config/nut_server (driver 'usbhid-ups', port 'auto')
INFO
cat /root/PA200_APP_INFO.txt
