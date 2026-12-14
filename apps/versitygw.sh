#!/bin/sh
# PA-200 Community Script: VersityGW Lightweight S3 Gateway (mips64 static Go)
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
PKGS="openssl-util curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /srv/versitygw-data
pa200_bind_persist /srv/versitygw-data versitygw-data
pa200_bind_file /etc/versitygw.env versitygw.env
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/versitygw-linux-mips64.tar.gz" -o /tmp/vgw.tar.gz
tar -xzf /tmp/vgw.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/versitygw
rm -f /tmp/vgw.tar.gz

SECRET="<preserved in /etc/versitygw.env>"
if [ ! -f /etc/versitygw.env ]; then
SECRET="$(openssl rand -hex 16 || echo 'pa200versitysecret')"
cat > /etc/versitygw.env <<ENV
ROOT_ACCESS_KEY_ID=pa200admin
ROOT_SECRET_ACCESS_KEY=${SECRET}
VGW_PORT=:7070
ENV
chmod 600 /etc/versitygw.env

fi
cat > /etc/init.d/versitygw <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/versitygw-data
	procd_open_instance
	procd_set_param command /bin/sh -c "set -a && . /etc/versitygw.env && set +a && exec /usr/local/bin/versitygw --port \${VGW_PORT:-:7070} posix /srv/versitygw-data"
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/versitygw
/etc/init.d/versitygw enable
/etc/init.d/versitygw restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":7070" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<INFO
=== VersityGW High-Speed S3 Gateway ===
S3 API   : http://<container-ip>:7070/
Key ID   : pa200admin
Secret   : ${SECRET}
Backend  : POSIX /srv/versitygw-data
INFO
cat /root/PA200_APP_INFO.txt
