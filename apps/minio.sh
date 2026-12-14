#!/bin/sh
# PA-200 Community Script: MinIO S3-Compatible Object Storage (mips64 static Go)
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

mkdir -p /usr/local/bin /srv/minio-data
pa200_bind_persist /srv/minio-data minio-data
pa200_bind_file /etc/minio.env minio.env
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/minio-linux-mips64.tar.gz" -o /tmp/minio.tar.gz
tar -xzf /tmp/minio.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/minio
rm -f /tmp/minio.tar.gz

ADMIN_PASS="<preserved in /etc/minio.env>"
if [ ! -f /etc/minio.env ]; then
ADMIN_PASS="$(openssl rand -hex 12 || echo 'pa200minioadmin')"
cat > /etc/minio.env <<ENV
MINIO_ROOT_USER=minioadmin
MINIO_ROOT_PASSWORD=${ADMIN_PASS}
ENV
chmod 600 /etc/minio.env

fi
cat > /etc/init.d/minio <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/minio-data
	procd_open_instance
	procd_set_param command /bin/sh -c "set -a && . /etc/minio.env && set +a && exec /usr/local/bin/minio server /srv/minio-data --address :9000 --console-address :9001"
	procd_set_param env HOME=/root GOMEMLIMIT=700MiB
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/minio
/etc/init.d/minio enable
/etc/init.d/minio restart

for _i in $(seq 1 20); do
	netstat -tln 2>/dev/null | grep -q ":9001" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<INFO
=== MinIO S3 Object Storage ===
Console  : http://<container-ip>:9001/
S3 API   : http://<container-ip>:9000/
Login    : minioadmin / ${ADMIN_PASS}
Data Dir : /srv/minio-data
INFO
cat /root/PA200_APP_INFO.txt
