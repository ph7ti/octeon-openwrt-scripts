#!/bin/sh
# PA-200 Community Script: NZBGet 26.3 High-Speed Usenet Downloader (mips64 musl C++)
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
PKGS="libopenssl3 zlib libstdcpp6 ca-bundle curl tar gzip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /usr/share/nzbget /srv/nzbget-data /tmp/nzb_dl
pa200_bind_persist /srv/nzbget-data nzbget-data
pa200_bind_file /etc/nzbget.conf nzbget.conf

curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-waveN/nzbget-26.3-linux-mips64.tar.gz" -o /tmp/nzbget.tar.gz
tar -xzf /tmp/nzbget.tar.gz -C /tmp/nzb_dl
mv /tmp/nzb_dl/nzbget /usr/local/bin/nzbget
chmod +x /usr/local/bin/nzbget
rm -rf /usr/share/nzbget/webui
mv /tmp/nzb_dl/webui /usr/share/nzbget/webui
mv /tmp/nzb_dl/nzbget.conf /usr/share/nzbget/nzbget.conf
rm -rf /tmp/nzbget.tar.gz /tmp/nzb_dl

if [ ! -f /etc/nzbget.conf ]; then
	cp /usr/share/nzbget/nzbget.conf /etc/nzbget.conf
	sed -i 's|^MainDir=.*|MainDir=/srv/nzbget-data|' /etc/nzbget.conf
	sed -i 's|^WebDir=.*|WebDir=/usr/share/nzbget/webui|' /etc/nzbget.conf
	sed -i 's|^ConfigTemplate=.*|ConfigTemplate=/usr/share/nzbget/nzbget.conf|' /etc/nzbget.conf
	sed -i 's|^ControlIP=.*|ControlIP=0.0.0.0|' /etc/nzbget.conf
	sed -i 's|^ControlPort=.*|ControlPort=6789|' /etc/nzbget.conf
	sed -i 's|^ControlUsername=.*|ControlUsername=nzbget|' /etc/nzbget.conf
	sed -i 's|^ControlPassword=.*|ControlPassword=pa200nzbget|' /etc/nzbget.conf
	sed -i 's|^DaemonUsername=.*|DaemonUsername=root|' /etc/nzbget.conf
	sed -i 's|^OutputMode=.*|OutputMode=log|' /etc/nzbget.conf
fi

cat > /etc/init.d/nzbget <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/nzbget-data
	procd_open_instance
	procd_set_param command /bin/sh -c "exec /usr/local/bin/nzbget -s -o OutputMode=log -c /etc/nzbget.conf </dev/null"
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/nzbget
/etc/init.d/nzbget enable
/etc/init.d/nzbget restart

for _i in $(seq 1 12); do
	netstat -tln 2>/dev/null | grep -q ":6789" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== NZBGet 26.3 Usenet Downloader ===
Web UI   : http://<container-ip>:6789/
Login    : nzbget / pa200nzbget
Data Dir : /srv/nzbget-data
Config   : /etc/nzbget.conf
INFO
cat /root/PA200_APP_INFO.txt
