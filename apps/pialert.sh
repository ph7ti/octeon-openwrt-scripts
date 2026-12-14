#!/bin/sh
# PA-200 Community Script: Pi.Alert LAN Intrusion & Device Monitor (Nginx + PHP 8.3 + SQLite3 + Python 3)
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
opkg update
PKGS="nginx-ssl curl tar ca-bundle sudo sqlite3-cli arp-scan arp-scan-database fping nmap wakeonlan avahi-utils php8-fpm php8-cli php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-fileinfo php8-mod-filter php8-mod-iconv php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session php8-mod-simplexml php8-mod-sqlite3 php8-mod-xml php8-mod-zip python3 python3-requests python3-cryptography python3-aiohttp python3-paho-mqtt python3-pip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

pip3 install --no-cache-dir --break-system-packages mac-vendor-lookup tzlocal || \
	pip3 install --no-cache-dir mac-vendor-lookup tzlocal || true

mkdir -p /opt /srv/www /usr/share/ieee-data /var/lib/ieee-data /etc/nginx/conf.d /var/log/nginx
curl -fsSL "https://github.com/leiweibau/Pi.Alert/raw/main/tar/pialert_latest.tar" -o /tmp/pialert_latest.tar
tar -xf /tmp/pialert_latest.tar -C /opt
rm -f /tmp/pialert_latest.tar
pa200_bind_persist /opt/pialert/db pialert-db nobody:nogroup
pa200_bind_persist /opt/pialert/config pialert-config nobody:nogroup
pa200_bind_persist /opt/pialert/front/reports pialert-reports nobody:nogroup

if [ -f /opt/pialert/back/update_vendors.sh ]; then
	sed -i 's|^sudo aria2c .*|true # skip aria2c in openwrt|' /opt/pialert/back/update_vendors.sh || true
	sed -i 's|^sudo get-oui.*|true|' /opt/pialert/back/update_vendors.sh || true
fi
[ -f /usr/share/arp-scan/ieee-oui.txt ] && ln -sf /usr/share/arp-scan/ieee-oui.txt /usr/share/ieee-data/oui.txt || true

rm -rf /var/lib/ieee-data 2>/dev/null || true
ln -sf /usr/share/ieee-data /var/lib/ieee-data

mkdir -p /opt/pialert/db/temp /opt/pialert/log /opt/pialert/front/reports
touch /opt/pialert/log/pialert.vendors.log /opt/pialert/log/pialert.IP.log \
	/opt/pialert/log/pialert.1.log /opt/pialert/log/pialert.cleanup.log \
	/opt/pialert/log/pialert.webservices.log

for f in pialert.vendors.log pialert.IP.log pialert.1.log pialert.cleanup.log pialert.webservices.log; do
	ln -sf "/opt/pialert/log/$f" "/opt/pialert/front/php/server/$f"
done

sed -i "s#PIALERT_PATH[[:space:]]*=[[:space:]]*'/home/pi/pialert'#PIALERT_PATH           = '/opt/pialert'#g" /opt/pialert/config/pialert.conf 2>/dev/null || true
SUBNET="$(ip -4 route show dev eth0 scope link 2>/dev/null | awk '{print $1}' | head -n 1 || true)"
if [ -n "$SUBNET" ] && [ -f /opt/pialert/config/pialert.conf ]; then
	sed -i "s#192\.168\.1\.0/24#${SUBNET}#g" /opt/pialert/config/pialert.conf || true
fi

chown -R nobody:nogroup /opt/pialert/db/ /opt/pialert/front/reports/ /opt/pialert/config/ /opt/pialert/log
chmod -R 775 /opt/pialert/db /opt/pialert/db/temp /opt/pialert/config /opt/pialert/front/reports

cat > /usr/bin/scan <<'SH'
#!/bin/sh
exec python3 /opt/pialert/back/pialert.py 1
SH
chmod +x /usr/bin/scan

rm -rf /srv/www/*
ln -sf /opt/pialert/front /srv/www/pialert

cat > /etc/nginx/conf.d/pa200-pialert.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/www;
    index index.php index.html;

    location = / {
        return 302 /pialert/;
    }

    location /pialert {
        try_files $uri $uri/ /pialert/index.php?$args;
    }

    location ~ \.php$ {
        try_files $uri =404;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        fastcgi_pass 127.0.0.1:9000;
    }
}
NGINX

if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true

sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php8-fpm.d/www.conf 2>/dev/null || true
sed -i 's|^doc_root[[:space:]]*=.*|doc_root =|' /etc/php.ini 2>/dev/null || true
if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
fi

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/php8-fpm enable
/etc/init.d/php8-fpm restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

python3 /opt/pialert/back/pialert.py internet_IP >/opt/pialert/log/pialert.IP.log 2>&1 || true
python3 /opt/pialert/back/pialert.py 1 >/opt/pialert/log/pialert.1.log 2>&1 || true
chown -R nobody:nogroup /opt/pialert/db /opt/pialert/front/reports /opt/pialert/config /opt/pialert/log
chmod -R 775 /opt/pialert/db /opt/pialert/db/temp /opt/pialert/config /opt/pialert/front/reports

mkdir -p /etc/crontabs
cat > /etc/crontabs/root <<'CRON'
*/3 * * * * python3 /opt/pialert/back/pialert.py internet_IP >/opt/pialert/log/pialert.IP.log 2>&1
*/5 * * * * python3 /opt/pialert/back/pialert.py 1 >/opt/pialert/log/pialert.1.log 2>&1
0 2 */4 * * python3 /opt/pialert/back/pialert.py cleanup >/opt/pialert/log/pialert.cleanup.log 2>&1
CRON
/etc/init.d/cron enable 2>/dev/null || true
/etc/init.d/cron restart 2>/dev/null || true

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Pi.Alert LAN Intrusion & Device Monitor ===
Web UI   : http://<container-ip>/pialert/
Manual   : scan (runs ARP/ICMP discovery)
Config   : /opt/pialert/config/pialert.conf
Database : /opt/pialert/db/pialert.db
INFO
cat /root/PA200_APP_INFO.txt
