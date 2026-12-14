#!/bin/sh
# PA-200 Community Script: Leantime Project Management (Nginx + PHP 8.3 + MariaDB 11.4)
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
PKGS="mariadb-server mariadb-client openssl-util nginx-ssl curl tar gzip ca-bundle php8-fpm php8-cli php8-mod-bcmath php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-exif php8-mod-fileinfo php8-mod-filter php8-mod-gd php8-mod-iconv php8-mod-intl php8-mod-mbstring php8-mod-mysqli php8-mod-mysqlnd php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-mysql php8-mod-session php8-mod-simplexml php8-mod-tokenizer php8-mod-xml php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

pa200_bind_persist /srv/mysql mysql mariadb:mariadb
pa200_bind_persist /etc/mysql/ssl mysql-ssl
mkdir -p /srv/mysql /var/run/mysql /var/log/mysql /etc/mysql/ssl
if [ ! -f /etc/mysql/ssl/server-cert.pem ] || [ ! -f /etc/mysql/ssl/server-key.pem ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=mariadb-pa200" \
		-keyout /etc/mysql/ssl/server-key.pem \
		-out /etc/mysql/ssl/server-cert.pem
	chmod 640 /etc/mysql/ssl/server-key.pem
fi
if [ -f /etc/mysql/conf.d/50-server.cnf ]; then
	sed -i 's|^[#[:space:]]*datadir[[:space:]]*=.*|datadir = /srv/mysql|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*bind-address[[:space:]]*=.*|bind-address = 127.0.0.1|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-cert[[:space:]]*=.*|ssl-cert = /etc/mysql/ssl/server-cert.pem|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-key[[:space:]]*=.*|ssl-key = /etc/mysql/ssl/server-key.pem|' /etc/mysql/conf.d/50-server.cnf
fi
if [ ! -f /srv/mysql/mysql/tables_priv.MAD ]; then
	mysql_install_db --force --skip-name-resolve --skip-test-db --basedir=/usr --datadir=/srv/mysql
fi
VER="$(mysqld --version | sed -n 's|.*Ver[[:blank:]]*\([0-9.]*\)-.*|\1|p')"
[ -n "$VER" ] && echo "$VER" > /srv/mysql/.version
chown -R mariadb:mariadb /srv/mysql/ /var/run/mysql /var/log/mysql /etc/mysql/ssl/ 2>/dev/null || true

if [ -f /etc/config/mysqld ]; then
	uci -q set mysqld.general.enabled='1'
	uci -q set mysqld.general.options='--skip-name-resolve'
	uci -q commit mysqld
fi
/etc/init.d/mysqld enable
/etc/init.d/mysqld restart

i=0
while [ "$i" -lt 25 ]; do
	mariadb -e "SELECT 1;" >/dev/null 2>&1 && break
	sleep 1
	i=$((i + 1))
done

mariadb -e "CREATE DATABASE IF NOT EXISTS leantime CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'leantime'@'127.0.0.1' IDENTIFIED BY 'pa200leantime';
CREATE USER IF NOT EXISTS 'leantime'@'localhost' IDENTIFIED BY 'pa200leantime';
GRANT ALL PRIVILEGES ON leantime.* TO 'leantime'@'127.0.0.1';
GRANT ALL PRIVILEGES ON leantime.* TO 'leantime'@'localhost';
FLUSH PRIVILEGES;"

mkdir -p /srv/leantime /etc/nginx/conf.d /var/log/nginx
if [ ! -f /srv/leantime/public/index.php ]; then
	TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/Leantime/leantime/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
	case "$TAG" in
		v[0-9]*) ;;
		*) TAG="v3.18.0" ;;
	esac
	curl -fsSL "https://github.com/Leantime/leantime/releases/download/${TAG}/Leantime-${TAG}.tar.gz" -o /tmp/leantime.tar.gz
	tar -xzf /tmp/leantime.tar.gz -C /srv/leantime
	rm -f /tmp/leantime.tar.gz
fi
pa200_bind_persist /srv/leantime/userfiles leantime-userfiles nobody:nogroup
pa200_bind_persist /srv/leantime/storage leantime-storage nobody:nogroup

if [ ! -e /srv/leantime/config/.env ] && [ ! -e "${PERSIST_DIR:-/nonexistent}/leantime-env" ]; then
	SESSION_PASS="$(openssl rand -hex 20)"
	cat > /srv/leantime/config/.env <<ENV
LEAN_APP_URL = ''
LEAN_APP_DIR = ''
LEAN_DEBUG = 0

LEAN_DB_HOST = '127.0.0.1'
LEAN_DB_USER = 'leantime'
LEAN_DB_PASSWORD = 'pa200leantime'
LEAN_DB_DATABASE = 'leantime'
LEAN_DB_PORT = '3306'

LEAN_SESSION_PASSWORD = '${SESSION_PASS}'
LEAN_SESSION_EXPIRATION = 480
ENV
fi
pa200_bind_file /srv/leantime/config/.env leantime-env
chown -R nobody:nogroup /srv/leantime/ /srv/leantime/userfiles/ /srv/leantime/storage/

cat > /etc/nginx/conf.d/pa200-leantime.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/leantime/public;
    index index.php index.html;
    client_max_body_size 64M;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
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
sed -i 's|^upload_max_filesize[[:space:]]*=.*|upload_max_filesize = 64M|' /etc/php.ini 2>/dev/null || true
sed -i 's|^post_max_size[[:space:]]*=.*|post_max_size = 64M|' /etc/php.ini 2>/dev/null || true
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
=== Leantime Project Management ===
Web UI   : http://<container-ip>/
Installer: http://<container-ip>/install
Database : MariaDB 127.0.0.1:3306 | DB: leantime | User: leantime | Pass: pa200leantime
Data Dir : /srv/leantime/userfiles & /srv/leantime/storage
INFO
cat /root/PA200_APP_INFO.txt
