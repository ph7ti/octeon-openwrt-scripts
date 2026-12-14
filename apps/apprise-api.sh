#!/bin/sh
# PA-200 Community Script: Apprise-API Push Notification Gateway (Python 3.11 + Django + Gunicorn + Nginx)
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
PKGS="nginx-ssl python3 python3-pip python3-requests python3-cryptography python3-gevent python3-greenlet python3-paho-mqtt python3-yaml python3-packaging curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/apprise /config/store /attach /plugin /etc/nginx/conf.d /var/log/nginx
pa200_bind_persist /config apprise-config
pa200_bind_persist /attach apprise-attach
pa200_bind_persist /plugin apprise-plugin
curl -fsSL "https://github.com/caronc/apprise-api/archive/refs/tags/v2.0.2.tar.gz" -o /tmp/apprise.tar.gz
tar -xzf /tmp/apprise.tar.gz -C /opt/apprise --strip-components=1
rm -f /tmp/apprise.tar.gz

cat > /tmp/pa200-pip-c.txt <<'EOF'
cryptography==41.0.7
django<6.0
pydantic<2.0
EOF

grep -viE '^(cryptography|paho-mqtt|gevent|pyyaml|slixmpp|pgpy)' /opt/apprise/requirements.txt > /tmp/apprise_req.txt
pip3 install --no-cache-dir --break-system-packages --only-binary :all: -c /tmp/pa200-pip-c.txt \
	-r /tmp/apprise_req.txt gunicorn
rm -f /tmp/pa200-pip-c.txt /tmp/apprise_req.txt

cat > /etc/nginx/conf.d/pa200-apprise.conf <<'NGINX'
server {
    listen 8000 default_server;
    listen [::]:8000 default_server;
    server_name _;

    location /s/ {
        alias /opt/apprise/apprise_api/static/;
    }

    location / {
        proxy_pass http://127.0.0.1:8088;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
NGINX

if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true
if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
fi

cat > /etc/init.d/apprise-api <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /bin/sh -c "cd /opt/apprise/apprise_api && exec gunicorn --bind 127.0.0.1:8088 --worker-class gevent --workers 1 --timeout 120 core.wsgi:application"
	procd_set_param env APPRISE_CONFIG_DIR=/config APPRISE_ATTACH_DIR=/attach APPRISE_PLUGIN_PATHS=/plugin
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/apprise-api
/etc/init.d/apprise-api enable
/etc/init.d/apprise-api restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in $(seq 1 90); do
	code="$(curl -s -m 3 -o /dev/null -w '%{http_code}' "http://127.0.0.1:8000/" 2>/dev/null || true)"
	[ "$code" = "200" ] || [ "$code" = "302" ] && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Apprise-API Notification Gateway ===
Web UI   : http://<container-ip>:8000/
API Root : http://<container-ip>:8000/notify/
Config   : /config
INFO
cat /root/PA200_APP_INFO.txt
