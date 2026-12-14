#!/bin/sh
# PA-200 Community Script: Lidify (Music Discovery for Lidarr, Python 3.11 + Gunicorn/Gevent)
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
PKGS="python3 python3-pip python3-flask python3-markupsafe python3-jinja2 python3-packaging python3-gevent python3-greenlet python3-requests python3-cryptography python3-openssl curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/lidify /opt/lidify/config
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/TheWicklowWolf/Lidify/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|[0-9]*) TAR_URL="https://github.com/TheWicklowWolf/Lidify/archive/refs/tags/${TAG}.tar.gz" ;;
	*) TAG="latest"; TAR_URL="https://github.com/TheWicklowWolf/Lidify/archive/refs/heads/main.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/lidify.tar.gz
tar -xzf /tmp/lidify.tar.gz -C /opt/lidify --strip-components=1
rm -f /tmp/lidify.tar.gz

cat > /tmp/pa200-pip-c.txt <<'EOF'
cryptography==41.0.7
jaraco.text<4.0
pydantic<2.0
EOF

# Remove pinned gevent/flask/requests (from opkg) & thefuzz (needs rapidfuzz C++ >=0.20)
grep -viE '^(gevent|flask|requests|thefuzz)(==|~=|$)' /opt/lidify/requirements.txt > /tmp/lidify_req.txt
printf 'thefuzz==0.19.0\n' >> /tmp/lidify_req.txt
pip3 install --no-cache-dir --break-system-packages --only-binary :all: -c /tmp/pa200-pip-c.txt \
	-r /tmp/lidify_req.txt
rm -f /tmp/pa200-pip-c.txt /tmp/lidify_req.txt

cat > /opt/lidify/webbrowser.py <<'PYWB'
def open(*_a, **_kw):
    return False
def open_new(*_a, **_kw):
    return False
def open_new_tab(*_a, **_kw):
    return False
PYWB

pa200_bind_persist /opt/lidify/config lidify-config
pa200_bind_file /opt/lidify/.env lidify.env
[ -f /opt/lidify/.env ] || printf 'RELEASE_VERSION=%s\n' "${TAG}" > /opt/lidify/.env

cat > /etc/init.d/lidify <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /bin/sh -c "cd /opt/lidify && set -a && . /opt/lidify/.env && set +a && exec gunicorn src.Lidify:app -c gunicorn_config.py"
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/lidify
/etc/init.d/lidify enable
/etc/init.d/lidify restart

for _i in $(seq 1 120); do
	code="$(curl -s -m 4 -o /dev/null -w '%{http_code}' "http://127.0.0.1:5000/" 2>/dev/null || true)"
	[ "$code" = "200" ] || [ "$code" = "302" ] && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Lidify (Music Discovery for Lidarr) ===
Web UI   : http://<container-ip>:5000/
Config   : /opt/lidify/config
INFO
cat /root/PA200_APP_INFO.txt
