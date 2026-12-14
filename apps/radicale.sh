#!/bin/sh
# PA-200 Community Script: Radicale 3 CalDAV / CardDAV Server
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
opkg install radicale3 || {
	sleep 3
	opkg update
	opkg install radicale3
}

mkdir -p /srv/radicale/collections /etc/radicale3
pa200_bind_persist /srv/radicale/collections radicale-collections
pa200_bind_persist /etc/radicale3 radicale-config

if [ ! -f /etc/radicale3/config ]; then
	cat > /etc/radicale3/config <<'CONF'
[server]
hosts = 0.0.0.0:5232

[auth]
type = none

[storage]
filesystem_folder = /srv/radicale/collections

[web]
type = internal
CONF
fi

if [ -f /etc/config/radicale3 ]; then
	uci -q set radicale3.server.hosts='0.0.0.0:5232' || true
	uci -q set radicale3.storage.filesystem_folder='/srv/radicale/collections' || true
	uci -q set radicale3.auth.type='none' || true
	uci -q commit radicale3 || true
fi

if grep -q '^radicale3:' /etc/passwd 2>/dev/null; then
	chown -R radicale3:radicale3 /srv/radicale/ /srv/radicale/collections/
elif grep -q '^radicale:' /etc/passwd 2>/dev/null; then
	chown -R radicale:radicale /srv/radicale/ /srv/radicale/collections/
fi

if [ ! -x /etc/init.d/radicale3 ] && [ ! -x /etc/init.d/radicale ]; then
	cat > /etc/init.d/radicale3 <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/radicale/collections
	procd_open_instance
	procd_set_param command /usr/bin/python3 -m radicale --config /etc/radicale3/config
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/radicale3
fi

if [ -x /etc/init.d/radicale3 ]; then
	/etc/init.d/radicale3 enable
	/etc/init.d/radicale3 restart
else
	/etc/init.d/radicale enable
	/etc/init.d/radicale restart
fi

for _i in 1 2 3 4 5 6 7 8 9 10; do
	netstat -tln 2>/dev/null | grep -q ":5232" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Radicale 3 (CalDAV / CardDAV) ===
Web UI  : http://<container-ip>:5232/
Data Dir: /srv/radicale/collections
Config  : /etc/radicale3/config (or /etc/config/radicale3)
Security: Default auth=none for LAN quick-start; switch to htpasswd before exposing externally.
INFO
cat /root/PA200_APP_INFO.txt
