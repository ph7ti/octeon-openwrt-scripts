#!/bin/sh
# PA-200 Community Script: ClamAV Antivirus Daemon + Scanner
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
opkg install clamav ca-bundle

mkdir -p /usr/share/clamav /etc/clamav /var/run/clamav
pa200_bind_persist /etc/clamav clamav-config
pa200_bind_persist /usr/share/clamav clamav-db nobody:nogroup
chown -R nobody:nogroup /usr/share/clamav /var/run/clamav 2>/dev/null || true

uci -q set clamav.clamav.TCPAddr='0.0.0.0'
uci -q set clamav.clamav.TCPSocket='3310'
uci -q set clamav.clamav.ExitOnOOM='yes'
uci -q set clamav.clamav.DatabaseDirectory='/usr/share/clamav'
uci -q commit clamav

if [ ! -f /etc/clamav/freshclam.conf ]; then
	cat > /etc/clamav/freshclam.conf <<'FC'
DatabaseDirectory /usr/share/clamav
DatabaseMirror database.clamav.net
DatabaseOwner nobody
FC
fi

# Download official virus definitions cleanly (can take ~60s on first run)
freshclam --config-file=/etc/clamav/freshclam.conf || true

/etc/init.d/clamav enable
/etc/init.d/clamav restart

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":3310" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== ClamAV Antivirus Server ===
TCP Port : 3310/tcp (clamd)
DB Dir   : /usr/share/clamav
Update   : freshclam --config-file=/etc/clamav/freshclam.conf
Scan CLI : clamscan /path/to/dir
INFO
cat /root/PA200_APP_INFO.txt
