#!/bin/sh
# PA-200 Community Script: OwnTone DAAP/AirPlay/Chromecast Media Server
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
opkg install owntone dbus avahi-daemon

mkdir -p /srv/media /var/cache/owntone /var/log
pa200_bind_persist /srv/media media nobody:nogroup
pa200_bind_file /etc/owntone.conf owntone.conf
[ -n "$PERSIST_DIR" ] && mkdir -p "${PERSIST_DIR}/owntone-db" && chown -R nobody:nogroup "${PERSIST_DIR}/owntone-db"
chown -R nobody:nogroup /srv/media/ /var/cache/owntone
if [ -f /etc/owntone.conf ]; then
	sed -i 's|^[#[:space:]]*uid[[:space:]]*=.*|\tuid = "nobody"|' /etc/owntone.conf 2>/dev/null || true
	sed -i 's|^[#[:space:]]*directories[[:space:]]*=.*|\tdirectories = { "/srv/media" }|' /etc/owntone.conf 2>/dev/null || true
	sed -i 's|^[#[:space:]]*db_path[[:space:]]*=.*|\tdb_path = "${PERSIST_DIR:-/var/cache/owntone}/songs3.db"|' /etc/owntone.conf 2>/dev/null || true
fi

/etc/init.d/dbus enable
/etc/init.d/dbus restart
/etc/init.d/avahi-daemon enable
/etc/init.d/avahi-daemon restart
/etc/init.d/owntone enable
/etc/init.d/owntone restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":3689" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OwnTone Media Server ===
Web UI    : http://<container-ip>:3689/
Media Dir : /srv/media
Config    : /etc/owntone.conf
INFO
cat /root/PA200_APP_INFO.txt
