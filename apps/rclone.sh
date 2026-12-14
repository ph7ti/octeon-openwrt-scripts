#!/bin/sh
# PA-200 Community Script: Rclone Multi-Cloud Sync & React Web UI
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
opkg install rclone rclone-webui-react ca-bundle || {
	sleep 3
	opkg update
	opkg install rclone rclone-webui-react ca-bundle
}

mkdir -p /srv/rclone /etc/rclone
_SEED_RCLONE=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/rclone" ] && _SEED_RCLONE=0
pa200_bind_persist /srv/rclone rclone-data
pa200_bind_persist /etc/rclone rclone-config
pa200_bind_file /etc/config/rclone etc-config/rclone
touch /etc/rclone/rclone.conf

if [ "$_SEED_RCLONE" = "1" ] && [ -f /etc/config/rclone ]; then
	uci -q set rclone.global.enabled='1'
	uci -q set rclone.config.config_path='/etc/rclone/rclone.conf'
	uci -q set rclone.config.addr_type='all'
	uci -q set rclone.config.port='5572'
	uci -q set rclone.config.username='admin'
	uci -q set rclone.config.password='pa200rclone'
	uci -q commit rclone
fi

if [ -x /etc/init.d/rclone ]; then
	if [ -d /www/rclone-webui-react ] && ! grep -q -- '--rc-files=' /etc/init.d/rclone; then
		sed -i 's|--rc-allow-origin=\*"|--rc-allow-origin=*"\n\tprocd_append_param command "--rc-files=/www/rclone-webui-react"|' /etc/init.d/rclone
	fi
	/etc/init.d/rclone enable
	/etc/init.d/rclone restart
else
	cat > /etc/init.d/rclone <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/rclone /etc/rclone
	procd_open_instance
	procd_set_param command /usr/bin/rclone rcd \
		--config /etc/rclone/rclone.conf \
		--rc-web-gui \
		--rc-web-gui-no-open-browser \
		--rc-addr 0.0.0.0:5572 \
		--rc-user admin \
		--rc-pass pa200rclone
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/rclone
	/etc/init.d/rclone enable
	/etc/init.d/rclone restart
fi

for _i in $(seq 1 12); do
	netstat -tln 2>/dev/null | grep -q ":5572" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Rclone Multi-Cloud Sync + Web UI ===
Web UI   : http://<container-ip>:5572/
Login    : admin / pa200rclone  (change in /etc/config/rclone or /etc/init.d/rclone)
Config   : /etc/rclone/rclone.conf
CLI Setup: rclone config --config /etc/rclone/rclone.conf
INFO
cat /root/PA200_APP_INFO.txt
