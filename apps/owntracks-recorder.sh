#!/bin/sh
# PA-200 Community Script: OwnTracks Recorder Location History & HTTP/MQTT Server (mips64 musl C)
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
PKGS="libcurl4 libopenssl3 zlib ca-bundle curl tar gzip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /usr/share/owntracks /srv/owntracks/store /etc/default /tmp/otr_dl
pa200_bind_persist /srv/owntracks owntracks-store
pa200_bind_file /etc/default/ot-recorder ot-recorder.conf

curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-waveN/owntracks-recorder-1.0.7-linux-mips64.tar.gz" -o /tmp/otr.tar.gz
tar -xzf /tmp/otr.tar.gz -C /tmp/otr_dl
mv /tmp/otr_dl/bin/ot-recorder /tmp/otr_dl/bin/ocat /usr/local/bin/
chmod +x /usr/local/bin/ot-recorder /usr/local/bin/ocat
rm -rf /usr/share/owntracks/htdocs
mv /tmp/otr_dl/htdocs /usr/share/owntracks/htdocs
rm -rf /tmp/otr.tar.gz /tmp/otr_dl

if [ ! -f /etc/default/ot-recorder ]; then
	cat > /etc/default/ot-recorder <<'CONF'
OTR_STORAGEDIR="/srv/owntracks/store"
OTR_HTTPHOST="0.0.0.0"
OTR_HTTPPORT=8083
OTR_PORT=0
CONF
fi

cat > /etc/init.d/owntracks-recorder <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/owntracks/store
	procd_open_instance
	procd_set_param command /bin/sh -c "set -a && [ -f /etc/default/ot-recorder ] && . /etc/default/ot-recorder && set +a && exec /usr/local/bin/ot-recorder --http-host \"\${OTR_HTTPHOST:-0.0.0.0}\" --http-port \"\${OTR_HTTPPORT:-8083}\" --port \"\${OTR_PORT:-0}\" --doc-root /usr/share/owntracks/htdocs -S \"\${OTR_STORAGEDIR:-/srv/owntracks/store}\""
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/owntracks-recorder
/etc/init.d/owntracks-recorder enable
/etc/init.d/owntracks-recorder restart

for _i in $(seq 1 10); do
	netstat -tln 2>/dev/null | grep -q ":8083" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OwnTracks Recorder ===
Web UI   : http://<container-ip>:8083/
HTTP Pub : http://<container-ip>:8083/pub
Store    : /srv/owntracks/store (LMDB)
Config   : /etc/default/ot-recorder (set OTR_HOST/OTR_PORT for MQTT broker)
INFO
cat /root/PA200_APP_INFO.txt
