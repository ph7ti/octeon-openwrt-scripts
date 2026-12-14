#!/bin/sh
# PA-200 Community Script: Cypht Webmail (Nginx + PHP 8.3 + MariaDB 11.4)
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
PKGS="mariadb-server mariadb-client openssl-util nginx-ssl curl tar gzip ca-bundle php8-fpm php8-cli php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-fileinfo php8-mod-filter php8-mod-gd php8-mod-iconv php8-mod-mbstring php8-mod-mysqli php8-mod-mysqlnd php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-mysql php8-mod-session php8-mod-simplexml php8-mod-soap php8-mod-xml php8-mod-xmlwriter php8-mod-zip"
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

mariadb -e "CREATE DATABASE IF NOT EXISTS cypht CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'cypht'@'127.0.0.1' IDENTIFIED BY 'pa200cypht';
CREATE USER IF NOT EXISTS 'cypht'@'localhost' IDENTIFIED BY 'pa200cypht';
GRANT ALL PRIVILEGES ON cypht.* TO 'cypht'@'127.0.0.1';
GRANT ALL PRIVILEGES ON cypht.* TO 'cypht'@'localhost';
FLUSH PRIVILEGES;"

mkdir -p /srv/cypht /srv/cypht-data/users /srv/cypht-data/attachments /srv/cypht-data/app_data /etc/nginx/conf.d /var/log/nginx
pa200_bind_persist /srv/cypht-data cypht-data nobody:nogroup

if [ ! -f /srv/cypht/index.php ]; then
	TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/cypht-org/cypht/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
	case "$TAG" in
		v[0-9]*) ;;
		*) TAG="v2.15.0" ;;
	esac
	curl -fsSL "https://github.com/cypht-org/cypht/releases/download/${TAG}/cypht.tar.gz" -o /tmp/cypht.tar.gz
	tar -xzf /tmp/cypht.tar.gz -C /srv/cypht
	rm -f /tmp/cypht.tar.gz
fi

if [ ! -e /srv/cypht/.env ] && [ ! -e "${PERSIST_DIR:-/nonexistent}/cypht-env" ]; then
	cat > /srv/cypht/.env <<'ENV'
APP_NAME=Cypht
ENABLE_DEBUG=false
LOG_LEVEL=WARNING
LOG_FILE=

DB_CONNECTION_TYPE=host
DB_DRIVER=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_NAME=cypht
DB_USER=cypht
DB_PASS=pa200cypht

SESSION_TYPE=PHP
AUTH_TYPE=DB
USER_CONFIG_TYPE=file
USER_SETTINGS_DIR=/srv/cypht-data/users
ATTACHMENT_DIR=/srv/cypht-data/attachments
ADMIN_USERS=admin
ENV
fi
pa200_bind_file /srv/cypht/.env cypht-env
pa200_bind_persist /srv/cypht/config cypht-config nobody:nogroup

chown -R nobody:nogroup /srv/cypht/ /srv/cypht-data/
cd /srv/cypht
php-cli scripts/setup_database.php || true
if [ "$(mariadb -Nse 'SELECT COUNT(*) FROM cypht.hm_user;' 2>/dev/null || echo 0)" = "0" ]; then
	php-cli scripts/create_account.php admin pa200admin || true
fi
chown -R nobody:nogroup /srv/cypht/ /srv/cypht-data/

cat > /etc/nginx/conf.d/pa200-cypht.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/cypht;
    index index.php;
    client_max_body_size 50M;

    location / {
        try_files $uri $uri/ /index.php?$args;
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
sed -i 's|^upload_max_filesize[[:space:]]*=.*|upload_max_filesize = 50M|' /etc/php.ini 2>/dev/null || true
sed -i 's|^post_max_size[[:space:]]*=.*|post_max_size = 60M|' /etc/php.ini 2>/dev/null || true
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
=== Cypht Webmail ===
Web UI   : http://<container-ip>/
Login    : admin / pa200admin
Database : MariaDB 127.0.0.1:3306 | DB: cypht | User: cypht | Pass: pa200cypht
Data Dir : /srv/cypht-data
INFO
cat /root/PA200_APP_INFO.txt
