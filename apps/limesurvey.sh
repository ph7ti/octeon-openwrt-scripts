#!/bin/sh
# PA-200 Community Script: LimeSurvey Open-Source Survey Platform (Nginx + PHP 8.3 + MariaDB 11.4)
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
PKGS="mariadb-server mariadb-client openssl-util nginx-ssl curl unzip ca-bundle php8-fpm php8-cli php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-fileinfo php8-mod-filter php8-mod-gd php8-mod-iconv php8-mod-imap php8-mod-intl php8-mod-ldap php8-mod-mbstring php8-mod-mysqli php8-mod-mysqlnd php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-mysql php8-mod-session php8-mod-simplexml php8-mod-sodium php8-mod-xml php8-mod-zip"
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
chown -Rh mariadb:mariadb /srv/mysql /var/run/mysql /var/log/mysql /etc/mysql/ssl 2>/dev/null || true
[ -n "$PERSIST_DIR" ] && chown -R mariadb:mariadb "${PERSIST_DIR}/mysql" 2>/dev/null || true

if [ -f /etc/config/mysqld ]; then
	uci -q set mysqld.general.enabled='1'
	uci -q set mysqld.general.options='--skip-name-resolve'
	uci -q commit mysqld
fi

/etc/init.d/mysqld enable
/etc/init.d/mysqld restart

i=0
while [ "$i" -lt 25 ]; do
	if mariadb -e "SELECT 1;" >/dev/null 2>&1; then
		break
	fi
	sleep 1
	i=$((i + 1))
done

mariadb -e "CREATE DATABASE IF NOT EXISTS limesurvey CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'limesurvey'@'127.0.0.1' IDENTIFIED BY 'pa200lime';
CREATE USER IF NOT EXISTS 'limesurvey'@'localhost' IDENTIFIED BY 'pa200lime';
GRANT ALL PRIVILEGES ON limesurvey.* TO 'limesurvey'@'127.0.0.1';
GRANT ALL PRIVILEGES ON limesurvey.* TO 'limesurvey'@'localhost';
FLUSH PRIVILEGES;"

mkdir -p /srv/limesurvey /srv/lime_tmp /etc/nginx/conf.d /var/log/nginx
ZIP_URL="$(curl -fsSL -H 'User-Agent: Mozilla/5.0' "https://community.limesurvey.org/downloads/" \
	| grep -oE 'https://download\.limesurvey\.org/latest-v6\.x/limesurvey[^"]+\.zip' | head -n 1 || true)"
[ -n "$ZIP_URL" ] || ZIP_URL="$(curl -fsSL -H 'User-Agent: Mozilla/5.0' "https://community.limesurvey.org/downloads/" \
	| grep -oE 'https://download\.limesurvey\.org/latest-master/limesurvey[^"]+\.zip' | head -n 1 || true)"
ZIP_URL="${ZIP_URL:-https://download.limesurvey.org/latest-v6.x/limesurvey6.17.19+260832.zip}"

curl -fsSL "$ZIP_URL" -o /srv/limesurvey.zip
unzip -qo /srv/limesurvey.zip -d /srv/lime_tmp
rm -f /srv/limesurvey.zip
if [ -d /srv/lime_tmp/limesurvey ]; then
	rm -rf /srv/limesurvey
	mv /srv/lime_tmp/limesurvey /srv/limesurvey
	rm -rf /srv/lime_tmp
else
	rm -rf /srv/limesurvey
	mv /srv/lime_tmp /srv/limesurvey
fi
chown -R nobody:nogroup /srv/limesurvey
pa200_bind_persist /srv/limesurvey/application/config limesurvey-config nobody:nogroup
pa200_bind_persist /srv/limesurvey/upload limesurvey-upload nobody:nogroup
chmod -R 755 /srv/limesurvey/tmp /srv/limesurvey/upload /srv/limesurvey/application/config 2>/dev/null || true

cat > /etc/nginx/conf.d/pa200-limesurvey.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/limesurvey;
    index index.php index.html;
    client_max_body_size 64M;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

    location ~ ^(.+\.php)(/.*)?$ {
        fastcgi_split_path_info ^(.+\.php)(/.*)$;
        try_files $fastcgi_script_name =404;
        include fastcgi_params;
        fastcgi_param PATH_INFO $fastcgi_path_info;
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
=== LimeSurvey Open-Source Survey Platform ===
Web UI   : http://<container-ip>/
Installer: http://<container-ip>/index.php/installer
DB Host  : 127.0.0.1
DB Name  : limesurvey
DB User  : limesurvey / pa200lime
WebRoot  : /srv/limesurvey
INFO
cat /root/PA200_APP_INFO.txt
