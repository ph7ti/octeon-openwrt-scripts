#!/bin/sh
# PA-200 Community Script: Syncthing P2P File Synchronization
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
opkg install syncthing ca-bundle || {
	sleep 3
	opkg update
	opkg install syncthing ca-bundle
}

mkdir -p /srv/syncthing /var/run/syncthing
_SEED_ST=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/syncthing" ] && _SEED_ST=0
pa200_bind_persist /srv/syncthing syncthing-data syncthing:syncthing
pa200_bind_file /etc/config/syncthing etc-config/syncthing
chown -R syncthing:syncthing /srv/syncthing/ /var/run/syncthing 2>/dev/null || true

# Go os.UserHomeDir() needs HOME set under procd when running as non-root user 'syncthing'
if [ -f /etc/init.d/syncthing ] && ! grep -q 'HOME=' /etc/init.d/syncthing; then
	sed -i 's|STNOUPGRADE=1|STNOUPGRADE=1 HOME="$home"|' /etc/init.d/syncthing
fi

if [ "$_SEED_ST" = "1" ] && [ -f /etc/config/syncthing ]; then
	uci -q set syncthing.syncthing.enabled='1'
	uci -q set syncthing.syncthing.gui_address='http://0.0.0.0:8384'
	uci -q set syncthing.syncthing.home='/srv/syncthing'
	uci -q set syncthing.syncthing.logfile='/srv/syncthing/syncthing.log'
	uci -q commit syncthing
fi

/etc/init.d/syncthing enable
/etc/init.d/syncthing restart

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":8384" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Syncthing File Sync ===
Web UI   : http://<container-ip>:8384/
Sync Dir : /srv/syncthing
Ports    : 8384 (GUI), 22000 (TCP/UDP Sync)
INFO
cat /root/PA200_APP_INFO.txt
