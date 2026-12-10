#!/bin/sh
# PA-200 Community Script: ESPConnect ESP32 Flasher & Manager (Static SPA)
set -eu
opkg update
opkg install nginx-ssl openssl-util curl unzip ca-bundle || {
	sleep 3
	opkg update
	opkg install nginx-ssl openssl-util curl unzip ca-bundle
}

mkdir -p /srv/espconnect /srv/esp_tmp /etc/nginx/conf.d /etc/nginx/ssl /var/log/nginx
ZIP_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/thelastoutpostworkshop/ESPConnect/releases/latest" \
	| grep -oE 'https://github\.com/thelastoutpostworkshop/ESPConnect/releases/download/[^"]+/dist\.zip' | head -n 1 || true)"
ZIP_URL="${ZIP_URL:-https://github.com/thelastoutpostworkshop/ESPConnect/releases/download/v1.1.25/dist.zip}"

curl -fsSL "$ZIP_URL" -o /srv/espconnect.zip
unzip -qo /srv/espconnect.zip -d /srv/esp_tmp
if [ -d /srv/esp_tmp/dist ]; then
	cp -a /srv/esp_tmp/dist/. /srv/espconnect/
else
	cp -a /srv/esp_tmp/. /srv/espconnect/
fi
rm -rf /srv/esp_tmp /srv/espconnect.zip
chown -R nobody:nogroup /srv/espconnect

if [ ! -f /etc/nginx/ssl/espconnect.crt ] || [ ! -f /etc/nginx/ssl/espconnect.key ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=espconnect.pa200.local" \
		-keyout /etc/nginx/ssl/espconnect.key \
		-out /etc/nginx/ssl/espconnect.crt
fi

cat > /etc/nginx/conf.d/pa200-espconnect.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    listen 443 ssl default_server;
    listen [::]:443 ssl default_server;
    server_name _;

    ssl_certificate /etc/nginx/ssl/espconnect.crt;
    ssl_certificate_key /etc/nginx/ssl/espconnect.key;
    ssl_protocols TLSv1.2 TLSv1.3;

    root /srv/espconnect;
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
=== ESPConnect (ESP32 WebSerial & NVS Toolkit) ===
HTTP UI  : http://<container-ip>/
HTTPS UI : https://<container-ip>/ (recommended for Chromium WebSerial API)
WebRoot  : /srv/espconnect
INFO
cat /root/PA200_APP_INFO.txt
