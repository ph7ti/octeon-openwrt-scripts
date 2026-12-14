#!/bin/sh
# PA-200 Community Script: Mylar3 Comic Book PVR Manager (Python 3.11)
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
PKGS="python3 python3-pip python3-pillow python3-markupsafe python3-cryptodome python3-cryptodomex python3-requests python3-cryptography python3-openssl unrar curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/mylar3 /opt/mylar3-data
pa200_bind_persist /opt/mylar3-data mylar3-data
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/mylar3/mylar3/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|[0-9]*) TAR_URL="https://github.com/mylar3/mylar3/archive/refs/tags/${TAG}.tar.gz" ;;
	*) TAR_URL="https://github.com/mylar3/mylar3/archive/refs/heads/master.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/mylar3.tar.gz
tar -xzf /tmp/mylar3.tar.gz -C /opt/mylar3 --strip-components=1
rm -f /tmp/mylar3.tar.gz

cat > /tmp/pa200-pip-c.txt <<'EOF'
cryptography==41.0.7
jaraco.text<4.0
pydantic<2.0
EOF

grep -viE '^(pillow|cryptography|pyopenssl|pycryptodome|pystun|user_agent2|user-agent2)' /opt/mylar3/requirements.txt > /tmp/mylar3_req.txt || cp /opt/mylar3/requirements.txt /tmp/mylar3_req.txt
pip3 install --no-cache-dir --break-system-packages --only-binary :all: -c /tmp/pa200-pip-c.txt \
	-r /tmp/mylar3_req.txt
pip3 install --no-cache-dir --break-system-packages --no-deps "pystun>=0.1.0" "user_agent2>=2021.12.11" "user-agent==0.1.10"
rm -f /tmp/pa200-pip-c.txt /tmp/mylar3_req.txt

cat > /opt/mylar3/webbrowser.py <<'PYWB'
def open(*_a, **_kw):
    return False
def open_new(*_a, **_kw):
    return False
def open_new_tab(*_a, **_kw):
    return False
PYWB

cat > /etc/init.d/mylar3 <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/bin/python3 /opt/mylar3/Mylar.py --nolaunch --datadir=/opt/mylar3-data
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/mylar3
/etc/init.d/mylar3 enable
/etc/init.d/mylar3 restart

for _i in $(seq 1 90); do
	netstat -tln 2>/dev/null | grep -q ":8090" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Mylar3 Comic Book PVR Manager ===
Web UI   : http://<container-ip>:8090/
Data Dir : /opt/mylar3-data
INFO
cat /root/PA200_APP_INFO.txt
