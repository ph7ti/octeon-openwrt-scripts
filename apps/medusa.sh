#!/bin/sh
# PA-200 Community Script: Medusa Automatic Video Library Manager (Python 3.11)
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
PKGS="python3 python3-yaml python3-requests python3-openssl python3-cryptography python3-lxml unrar curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/medusa /srv/medusa-data
pa200_bind_persist /srv/medusa-data medusa-data
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/pymedusa/Medusa/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|[0-9]*) TAR_URL="https://github.com/pymedusa/Medusa/archive/refs/tags/${TAG}.tar.gz" ;;
	*) TAR_URL="https://github.com/pymedusa/Medusa/archive/refs/heads/master.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/medusa.tar.gz
tar -xzf /tmp/medusa.tar.gz -C /opt/medusa --strip-components=1
rm -f /tmp/medusa.tar.gz

cat > /etc/init.d/medusa <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/bin/python3 /opt/medusa/start.py -q --nolaunch --datadir=/srv/medusa-data
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/medusa
/etc/init.d/medusa enable
/etc/init.d/medusa restart

for _i in $(seq 1 90); do
	netstat -tln 2>/dev/null | grep -q ":8081" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Medusa Automatic TV Show Manager ===
Web UI   : http://<container-ip>:8081/
Data Dir : /srv/medusa-data
INFO
cat /root/PA200_APP_INFO.txt
