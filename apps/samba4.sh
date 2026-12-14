#!/bin/sh
# PA-200 Community Script: Samba 4 SMB/CIFS File Server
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
opkg install samba4-server samba4-utils

mkdir -p /srv/share
_SEED_SAMBA=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/samba4" ] && _SEED_SAMBA=0
pa200_bind_persist /srv/share share
pa200_bind_file /etc/config/samba4 etc-config/samba4
chmod 0777 /srv/share

if [ "$_SEED_SAMBA" = "1" ]; then
uci -q set samba4.@samba[0].workgroup='WORKGROUP'
uci -q set samba4.@samba[0].description='PA-200 File Server'
uci -q set samba4.@samba[0].interface='lan'

if ! uci -q get samba4.pa200share >/dev/null 2>&1; then
	uci set samba4.pa200share=sambashare
fi
uci -q set samba4.pa200share.name='share'
uci -q set samba4.pa200share.path='/srv/share'
uci -q set samba4.pa200share.read_only='no'
uci -q set samba4.pa200share.guest_ok='yes'
uci -q set samba4.pa200share.force_root='1'
uci -q set samba4.pa200share.create_mask='0664'
uci -q set samba4.pa200share.dir_mask='0775'
uci -q commit samba4
fi

/etc/init.d/samba4 enable
/etc/init.d/samba4 restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":445" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Samba 4 SMB/CIFS File Server ===
Ports      : 445/tcp, 139/tcp
Share URL  : \\<container-ip>\share  (or smb://<container-ip>/share)
Share Path : /srv/share (Guest read/write enabled)
Config     : /etc/config/samba4
Add User   : smbpasswd -a <username>
INFO
cat /root/PA200_APP_INFO.txt
