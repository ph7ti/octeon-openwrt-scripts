#!/bin/sh
# PA-200 Community Script: Kapowarr Comic Book Downloader (Python 3.11)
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
PKGS="python3 python3-pip python3-markupsafe python3-jinja2 python3-aiohttp python3-requests python3-cryptography python3-openssl curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/kapowarr /srv/kapowarr-db
pa200_bind_persist /srv/kapowarr-db kapowarr-db
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/Casvt/Kapowarr/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|V*|[0-9]*) TAR_URL="https://github.com/Casvt/Kapowarr/archive/refs/tags/${TAG}.tar.gz" ;;
	*) TAR_URL="https://github.com/Casvt/Kapowarr/archive/refs/heads/main.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/kapowarr.tar.gz
tar -xzf /tmp/kapowarr.tar.gz -C /opt/kapowarr --strip-components=1
rm -f /tmp/kapowarr.tar.gz

cat > /tmp/pa200-pip-c.txt <<'EOF'
cryptography==41.0.7
jaraco.text<4.0
pydantic<2.0
EOF

grep -viE '^(cryptography|aiohttp)' /opt/kapowarr/requirements.txt > /tmp/kapowarr_req.txt
pip3 install --no-cache-dir --break-system-packages --only-binary :all: -c /tmp/pa200-pip-c.txt \
	-r /tmp/kapowarr_req.txt
rm -f /tmp/pa200-pip-c.txt /tmp/kapowarr_req.txt

cat > /etc/init.d/kapowarr <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/bin/python3 /opt/kapowarr/Kapowarr.py -d /srv/kapowarr-db
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/kapowarr
/etc/init.d/kapowarr enable
/etc/init.d/kapowarr restart

for _i in $(seq 1 45); do
	netstat -tln 2>/dev/null | grep -q ":5656" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Kapowarr Comic Downloader ===
Web UI   : http://<container-ip>:5656/
DB Dir   : /srv/kapowarr-db
INFO
cat /root/PA200_APP_INFO.txt
