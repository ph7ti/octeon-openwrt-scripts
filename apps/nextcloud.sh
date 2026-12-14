#!/bin/sh
# PA-200 Community Script: Nextcloud Self-Hosted Cloud Drive (Nginx + PHP 8.3 + MariaDB + Redis)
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
PKGS="mariadb-server mariadb-client redis-server redis-cli openssl-util nginx-ssl curl bzip2 tar ca-bundle php8-fpm php8-cli php8-mod-bcmath php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-exif php8-mod-fileinfo php8-mod-filter php8-mod-ftp php8-mod-gd php8-mod-gmp php8-mod-iconv php8-mod-intl php8-mod-mbstring php8-mod-mysqli php8-mod-mysqlnd php8-mod-opcache php8-mod-openssl php8-mod-pcntl php8-mod-pdo php8-mod-pdo-mysql php8-mod-phar php8-mod-session php8-mod-simplexml php8-mod-sodium php8-mod-sysvsem php8-mod-xml php8-mod-xmlreader php8-mod-xmlwriter php8-mod-zip php8-pecl-imagick php8-pecl-redis"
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
/etc/init.d/redis enable 2>/dev/null || true
/etc/init.d/redis restart 2>/dev/null || true

i=0
while [ "$i" -lt 25 ]; do
	if mariadb -e "SELECT 1;" >/dev/null 2>&1; then
		break
	fi
	sleep 1
	i=$((i + 1))
done

mariadb -e "CREATE DATABASE IF NOT EXISTS nextcloud CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'nextcloud'@'127.0.0.1' IDENTIFIED BY 'pa200nc';
CREATE USER IF NOT EXISTS 'nextcloud'@'localhost' IDENTIFIED BY 'pa200nc';
GRANT ALL PRIVILEGES ON nextcloud.* TO 'nextcloud'@'127.0.0.1';
GRANT ALL PRIVILEGES ON nextcloud.* TO 'nextcloud'@'localhost';
FLUSH PRIVILEGES;"

pa200_bind_persist /srv/nextcloud-data nextcloud-data nobody:nogroup
mkdir -p /srv/nextcloud /srv/nextcloud-data /etc/nginx/conf.d /var/log/nginx
curl -fsSL "https://download.nextcloud.com/server/releases/latest-31.tar.bz2" -o /srv/nextcloud.tar.bz2
tar -xjf /srv/nextcloud.tar.bz2 -C /srv/nextcloud --strip-components=1
rm -f /srv/nextcloud.tar.bz2
pa200_bind_persist /srv/nextcloud/config nextcloud-config nobody:nogroup
pa200_bind_persist /srv/nextcloud/apps nextcloud-apps nobody:nogroup
chown -R nobody:nogroup /srv/nextcloud /srv/nextcloud-data
[ -n "$PERSIST_DIR" ] && chown -R nobody:nogroup "${PERSIST_DIR}/nextcloud-data" "${PERSIST_DIR}/nextcloud-config" "${PERSIST_DIR}/nextcloud-apps" 2>/dev/null || true

sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php8-fpm.d/www.conf 2>/dev/null || true
sed -i 's|^doc_root[[:space:]]*=.*|doc_root =|' /etc/php.ini 2>/dev/null || true
sed -i 's|^memory_limit[[:space:]]*=.*|memory_limit = 512M|' /etc/php.ini 2>/dev/null || true
sed -i 's|^upload_max_filesize[[:space:]]*=.*|upload_max_filesize = 512M|' /etc/php.ini 2>/dev/null || true
sed -i 's|^post_max_size[[:space:]]*=.*|post_max_size = 512M|' /etc/php.ini 2>/dev/null || true

ADMIN_PASS="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 14 || echo 'pa200ncadmin')"
[ -n "$ADMIN_PASS" ] || ADMIN_PASS="pa200ncadmin"
CONT_IP="$(ip -4 addr show eth0 2>/dev/null | sed -n 's|.*inet \([0-9.]*\)/.*|\1|p' | head -n 1 || true)"

(
	cd /srv/nextcloud
if [ ! -f /srv/nextcloud/config/config.php ]; then
	php-cli -d memory_limit=512M occ maintenance:install \
		--database mysql \
		--database-host 127.0.0.1 \
		--database-name nextcloud \
		--database-user nextcloud \
		--database-pass pa200nc \
		--admin-user admin \
		--admin-pass "${ADMIN_PASS}" \
		--data-dir /srv/nextcloud-data >/tmp/nextcloud_occ.log 2>&1 || true
fi
	if [ -f /srv/nextcloud/config/config.php ]; then
		php-cli -d memory_limit=512M occ config:system:set trusted_domains 0 --value="localhost" >/dev/null 2>&1 || true
		[ -n "$CONT_IP" ] && php-cli -d memory_limit=512M occ config:system:set trusted_domains 1 --value="$CONT_IP" >/dev/null 2>&1 || true
		php-cli -d memory_limit=512M occ config:system:set trusted_domains 2 --value="*" >/dev/null 2>&1 || true
		php-cli -d memory_limit=512M occ config:system:set memcache.local --value="\\OC\\Memcache\\Redis" >/dev/null 2>&1 || true
		php-cli -d memory_limit=512M occ config:system:set memcache.locking --value="\\OC\\Memcache\\Redis" >/dev/null 2>&1 || true
		php-cli -d memory_limit=512M occ config:system:set redis host --value="127.0.0.1" >/dev/null 2>&1 || true
		php-cli -d memory_limit=512M occ config:system:set redis port --value=6379 --type=integer >/dev/null 2>&1 || true
	fi
)
chown -R nobody:nogroup /srv/nextcloud /srv/nextcloud-data

cat > /etc/nginx/conf.d/pa200-nextcloud.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/nextcloud;
    index index.php index.html /index.php$request_uri;
    client_max_body_size 512M;
    fastcgi_buffers 64 4K;

    location = /robots.txt {
        allow all;
        log_not_found off;
        access_log off;
    }

    location ^~ /.well-known {
        location = /.well-known/carddav { return 301 /remote.php/dav/; }
        location = /.well-known/caldav  { return 301 /remote.php/dav/; }
        return 301 /index.php$request_uri;
    }

    location ~ ^/(?:build|tests|config|lib|3rdparty|templates|data)(?:$|/) { return 404; }
    location ~ ^/(?:\.|autotest|occ|issue|indie|db_|console)              { return 404; }

    location ~ \.php(?:$|/) {
        rewrite ^/(?!index|remote|public|cron|core\/ajax\/update|status|ocs\/v[12]|updater\/.+|ocs-provider\/.+|.+\/richdocumentscode(_arm64)?\/proxy) /index.php$request_uri;
        fastcgi_split_path_info ^(.+?\.php)(/.*)$;
        set $path_info $fastcgi_path_info;
        try_files $fastcgi_script_name =404;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        fastcgi_param PATH_INFO $path_info;
        fastcgi_param front_controller_active true;
        fastcgi_pass 127.0.0.1:9000;
        fastcgi_intercept_errors on;
        fastcgi_request_buffering off;
    }

    location ~ \.(?:css|js|mjs|svg|gif|png|jpg|ico|wasm|tflite|map|ogg|flac)$ {
        try_files $uri /index.php$request_uri;
        access_log off;
    }

    location / {
        try_files $uri $uri/ /index.php$request_uri;
    }
}
NGINX

if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true

sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php8-fpm.d/www.conf 2>/dev/null || true
sed -i 's|^doc_root[[:space:]]*=.*|doc_root =|' /etc/php.ini 2>/dev/null || true
sed -i 's|^memory_limit[[:space:]]*=.*|memory_limit = 512M|' /etc/php.ini 2>/dev/null || true
sed -i 's|^upload_max_filesize[[:space:]]*=.*|upload_max_filesize = 512M|' /etc/php.ini 2>/dev/null || true
sed -i 's|^post_max_size[[:space:]]*=.*|post_max_size = 512M|' /etc/php.ini 2>/dev/null || true
if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
fi

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

mkdir -p /etc/crontabs
grep -q "nextcloud/cron.php" /etc/crontabs/root 2>/dev/null || \
	echo "*/5 * * * * php-cli -f /srv/nextcloud/cron.php >/dev/null 2>&1" >> /etc/crontabs/root
/etc/init.d/cron enable 2>/dev/null || true
/etc/init.d/cron restart 2>/dev/null || true

/etc/init.d/php8-fpm enable
/etc/init.d/php8-fpm restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<INFO
=== Nextcloud Self-Hosted Cloud ===
Web UI   : http://<container-ip>/
Admin    : admin / ${ADMIN_PASS}
DB Host  : 127.0.0.1 (MariaDB + Redis caching)
DB Name  : nextcloud (nextcloud / pa200nc)
Data Dir : /srv/nextcloud-data
INFO
cat /root/PA200_APP_INFO.txt
