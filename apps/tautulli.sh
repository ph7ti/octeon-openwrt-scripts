#!/bin/sh
# PA-200 Community Script: Tautulli (Plex Monitoring & Analytics, Python 3.11)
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
PKGS="python3 python3-pip python3-pkg-resources python3-setuptools python3-markupsafe python3-openssl python3-cryptography python3-requests curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/Tautulli /srv/tautulli-data
pa200_bind_persist /srv/tautulli-data tautulli-data
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/Tautulli/Tautulli/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|[0-9]*) TAR_URL="https://github.com/Tautulli/Tautulli/archive/refs/tags/${TAG}.tar.gz" ;;
	*) TAG="v2.15.3"; TAR_URL="https://github.com/Tautulli/Tautulli/archive/refs/tags/${TAG}.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/tautulli.tar.gz
tar -xzf /tmp/tautulli.tar.gz -C /opt/Tautulli --strip-components=1
rm -f /tmp/tautulli.tar.gz

echo "$TAG" > /opt/Tautulli/version.txt
echo "master" > /opt/Tautulli/branch.txt

cat > /tmp/pa200-pip-c.txt <<'EOF'
cryptography==41.0.7
jaraco.text<4.0
pydantic<2.0
EOF

grep -viE '^(#|$|rumps|pyopenssl|cryptography)' /opt/Tautulli/requirements.txt > /tmp/tautulli_req.txt
pip3 install --no-cache-dir --break-system-packages --only-binary :all: -c /tmp/pa200-pip-c.txt \
	-r /tmp/tautulli_req.txt
rm -f /tmp/pa200-pip-c.txt /tmp/tautulli_req.txt

cat > /etc/init.d/tautulli <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/bin/python3 /opt/Tautulli/Tautulli.py --datadir /srv/tautulli-data --nolaunch --port 8181
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/tautulli
/etc/init.d/tautulli enable
/etc/init.d/tautulli restart

for _i in $(seq 1 90); do
	netstat -tln 2>/dev/null | grep -q ":8181" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tautulli (Plex Analytics & Monitoring) ===
Web UI   : http://<container-ip>:8181/
Data Dir : /srv/tautulli-data
App Dir  : /opt/Tautulli
INFO
cat /root/PA200_APP_INFO.txt
