#!/bin/sh
# PA-200 Community Script: DDNS-Updater Multi-Provider Daemon & Web UI (mips64 static Go)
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
opkg update || { sleep 3; opkg update; }
PKGS="curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /srv/ddns-updater/data
pa200_bind_persist /srv/ddns-updater/data ddns-updater-data
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/ddns-updater-linux-mips64.tar.gz" -o /tmp/ddnsu.tar.gz
tar -xzf /tmp/ddnsu.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/ddns-updater
rm -f /tmp/ddnsu.tar.gz

if [ ! -f /srv/ddns-updater/data/config.json ]; then
	cat > /srv/ddns-updater/data/config.json <<'JSON'
{
  "settings": []
}
JSON
fi

cat > /etc/init.d/ddns-updater <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/ddns-updater
	procd_set_param env DATADIR=/srv/ddns-updater/data LISTENING_ADDRESS=:8000
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/ddns-updater
/etc/init.d/ddns-updater enable
/etc/init.d/ddns-updater restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8000" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== DDNS-Updater (Multi-Provider + Web UI) ===
Web UI   : http://<container-ip>:8000/
Config   : /srv/ddns-updater/data/config.json
Binary   : /usr/local/bin/ddns-updater
INFO
cat /root/PA200_APP_INFO.txt
