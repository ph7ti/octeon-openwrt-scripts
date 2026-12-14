#!/bin/sh
# PA-200 Community Script: LinkStack Self-Hosted Link Hub (Nginx + PHP 8.3 + SQLite)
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
PKGS="nginx-ssl curl unzip ca-bundle sqlite3-cli php8-fpm php8-cli php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-fileinfo php8-mod-filter php8-mod-gd php8-mod-iconv php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-sqlite php8-mod-phar php8-mod-session php8-mod-simplexml php8-mod-sqlite3 php8-mod-tokenizer php8-mod-xml php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/linkstack_tmp /etc/nginx/conf.d /var/log/nginx
ZIP_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/LinkStackOrg/LinkStack/releases/latest" \
	| grep -oE 'https://github\.com/LinkStackOrg/LinkStack/releases/download/[^"]+/linkstack\.zip' | head -n 1 || true)"
ZIP_URL="${ZIP_URL:-https://github.com/LinkStackOrg/LinkStack/releases/download/v4.8.8/linkstack.zip}"

curl -fsSL "$ZIP_URL" -o /srv/linkstack.zip
unzip -qo /srv/linkstack.zip -d /srv/linkstack_tmp
rm -f /srv/linkstack.zip
if [ -d /srv/linkstack_tmp/linkstack ]; then
	rm -rf /srv/linkstack
	mv /srv/linkstack_tmp/linkstack /srv/linkstack
	rm -rf /srv/linkstack_tmp
else
	rm -rf /srv/linkstack
	mv /srv/linkstack_tmp /srv/linkstack
fi

pa200_bind_persist /srv/linkstack linkstack-www nobody:nogroup
chown -R nobody:nogroup /srv/linkstack/
chmod -R 775 /srv/linkstack/storage /srv/linkstack/bootstrap/cache 2>/dev/null || true

cat > /etc/nginx/conf.d/pa200-linkstack.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/linkstack;
    index index.php index.html;
    client_max_body_size 64M;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~ ^/(\.env|\.git|storage|database|resources|app|bootstrap|config|routes|vendor)/ {
        deny all;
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
sed -i 's|^memory_limit[[:space:]]*=.*|memory_limit = 256M|' /etc/php.ini 2>/dev/null || true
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

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== LinkStack Self-Hosted Link Hub ===
Web UI   : http://<container-ip>/
WebRoot  : /srv/linkstack
Database : SQLite (default in Web Setup Wizard) or external MySQL
INFO
cat /root/PA200_APP_INFO.txt
