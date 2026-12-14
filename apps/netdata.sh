#!/bin/sh
# PA-200 Community Script: Netdata Real-Time Performance Monitor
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
opkg install netdata || {
	sleep 3
	opkg update
	opkg install netdata
}

mkdir -p /etc/netdata
pa200_bind_persist /etc/netdata netdata-config
if [ -f /etc/netdata/netdata.conf ]; then
	sed -i 's/bind socket to IP = .*/bind socket to IP = 0.0.0.0/' /etc/netdata/netdata.conf 2>/dev/null || true
fi

# Stop post-install instance cleanly before starting so the web listener (:19999) finishes binding
/etc/init.d/netdata stop >/dev/null 2>&1 || true
for _i in $(seq 1 15); do
	pidof netdata >/dev/null 2>&1 || break
	sleep 1
done

/etc/init.d/netdata enable
/etc/init.d/netdata start

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":19999" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Netdata Real-Time Monitor ===
Web UI : http://<container-ip>:19999/
Config : /etc/netdata/netdata.conf
INFO
cat /root/PA200_APP_INFO.txt
