#!/bin/sh
# PA-200 Community Script: Fladder Jellyfin / Emby Web Client (Static SPA)
set -eu
opkg update
opkg install nginx-ssl curl unzip ca-bundle || {
	sleep 3
	opkg update
	opkg install nginx-ssl curl unzip ca-bundle
}

mkdir -p /srv/fladder /etc/nginx/conf.d /var/log/nginx
ZIP_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/DonutWare/Fladder/releases/latest" \
	| grep -oE 'https://github\.com/DonutWare/Fladder/releases/download/[^"]+/Fladder-Web-[^"]+\.zip' | head -n 1 || true)"
ZIP_URL="${ZIP_URL:-https://github.com/DonutWare/Fladder/releases/download/v0.12.1/Fladder-Web-0.12.1.zip}"

curl -fsSL "$ZIP_URL" -o /srv/fladder.zip
unzip -qo /srv/fladder.zip -d /srv/fladder
rm -f /srv/fladder.zip
chown -R nobody:nogroup /srv/fladder

cat > /etc/nginx/conf.d/pa200-fladder.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/fladder;
    index index.html;

    location / {
        try_files $uri $uri/ /index.html;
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

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Fladder Jellyfin / Emby Web Client ===
Web UI  : http://<container-ip>/
WebRoot : /srv/fladder
Note    : Connect directly to any Jellyfin or Emby server on your LAN.
INFO
cat /root/PA200_APP_INFO.txt
