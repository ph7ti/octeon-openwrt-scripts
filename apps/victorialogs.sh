#!/bin/sh
# PA-200 Community Script: VictoriaLogs Fast Log Analytics Server (mips64 static Go)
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

mkdir -p /usr/local/bin /srv/victoria-logs-data
pa200_bind_persist /srv/victoria-logs-data victorialogs-data
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/victorialogs-linux-mips64.tar.gz" -o /tmp/vl.tar.gz
tar -xzf /tmp/vl.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/victorialogs
rm -f /tmp/vl.tar.gz

cat > /etc/init.d/victorialogs <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/victorialogs \
		-storageDataPath=/srv/victoria-logs-data \
		-httpListenAddr=:9428 \
		-syslog.listenAddr.tcp=:5140 \
		-syslog.listenAddr.udp=:5140 \
		-retentionPeriod=30d
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/victorialogs
/etc/init.d/victorialogs enable
/etc/init.d/victorialogs restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":9428" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== VictoriaLogs Log Server ===
Web UI   : http://<container-ip>:9428/select/vmui/
Syslog   : 5140/tcp, 5140/udp
Data Dir : /srv/victoria-logs-data
INFO
cat /root/PA200_APP_INFO.txt
