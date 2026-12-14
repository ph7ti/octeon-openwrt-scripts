#!/bin/sh
# PA-200 Community Script: LibreSpeed HTML5 LAN/WAN/VPN Speedtest (PHP 8.3)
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
PKGS="nginx-ssl curl tar gzip ca-bundle php8-fpm php8-mod-gd php8-mod-openssl php8-mod-session php8-mod-ctype php8-mod-sqlite3 php8-mod-pdo php8-mod-pdo-sqlite"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

pa200_bind_persist /srv/librespeed librespeed-www nobody:nogroup
mkdir -p /srv/librespeed /etc/nginx/conf.d /var/log/nginx
TAG="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/librespeed/speedtest/releases/latest" \
	| grep -oE '"tag_name":[[:space:]]*"[^"]+"' | head -n 1 | cut -d'"' -f4 || true)"
TAG="${TAG:-v6.3.2}"

curl -fsSL "https://github.com/librespeed/speedtest/archive/refs/tags/${TAG}.tar.gz" -o /srv/librespeed.tar.gz
tar -xzf /srv/librespeed.tar.gz -C /srv/librespeed --strip-components=1
rm -f /srv/librespeed.tar.gz

if [ ! -f /srv/librespeed/index.html ]; then
	for f in example-singleServer-full.html example-singleServer-pretty.html; do
		if [ -f "/srv/librespeed/$f" ]; then
			cp "/srv/librespeed/$f" /srv/librespeed/index.html
			break
		fi
	done
fi
chown -R nobody:nogroup /srv/librespeed/

cat > /etc/nginx/conf.d/pa200-librespeed.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/librespeed;
    index index.html index.php;

    client_max_body_size 64M;

    location / {
        try_files $uri $uri/ =404;
    }

    location ~ \.php$ {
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

/etc/init.d/php8-fpm enable
/etc/init.d/php8-fpm restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<INFO
=== LibreSpeed Speedtest (${TAG}) ===
Web UI : http://<container-ip>/
Root   : /srv/librespeed
Use    : Benchmark LAN, Wi-Fi, and WireGuard/VPN throughput from any browser.
INFO
cat /root/PA200_APP_INFO.txt
