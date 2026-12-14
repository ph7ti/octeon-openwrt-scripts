#!/bin/sh
# PA-200 Community Script: MariaDB 11.4 LTS Server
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
opkg install mariadb-server mariadb-client openssl-util

DATA_ROOT="${PERSIST_DIR:-/srv}"
MYSQL_DIR="${DATA_ROOT}/mysql"
pa200_bind_persist /etc/mysql/ssl mysql-ssl
mkdir -p "$MYSQL_DIR" /srv /var/run/mysql /var/log/mysql /etc/mysql/ssl
if [ -n "$PERSIST_DIR" ] && [ ! -e /srv/mysql ]; then
	ln -s "$MYSQL_DIR" /srv/mysql
fi

# Pre-generate TLS cert/key cleanly via openssl (3s) so MariaDB 11.4 does not stall in auto-keygen on MIPS64
if [ ! -f /etc/mysql/ssl/server-cert.pem ] || [ ! -f /etc/mysql/ssl/server-key.pem ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=mariadb-pa200" \
		-keyout /etc/mysql/ssl/server-key.pem \
		-out /etc/mysql/ssl/server-cert.pem
	chmod 640 /etc/mysql/ssl/server-key.pem
fi

if [ -f /etc/mysql/conf.d/50-server.cnf ]; then
	sed -i "s|^[#[:space:]]*datadir[[:space:]]*=.*|datadir = ${MYSQL_DIR}|" /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*bind-address[[:space:]]*=.*|bind-address = 0.0.0.0|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-cert[[:space:]]*=.*|ssl-cert = /etc/mysql/ssl/server-cert.pem|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-key[[:space:]]*=.*|ssl-key = /etc/mysql/ssl/server-key.pem|' /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*datadir[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf "\ndatadir = %s\n" "$MYSQL_DIR" >> /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*bind-address[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf 'bind-address = 0.0.0.0\n' >> /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*ssl-cert[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf 'ssl-cert = /etc/mysql/ssl/server-cert.pem\n' >> /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*ssl-key[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf 'ssl-key = /etc/mysql/ssl/server-key.pem\n' >> /etc/mysql/conf.d/50-server.cnf
fi

if [ ! -f "$MYSQL_DIR/mysql/tables_priv.MAD" ]; then
	mysql_install_db --force --skip-name-resolve --skip-test-db --basedir=/usr --datadir="$MYSQL_DIR"
fi
VER="$(mysqld --version | sed -n 's|.*Ver[[:blank:]]*\([0-9.]*\)-.*|\1|p')"
[ -n "$VER" ] && echo "$VER" > "$MYSQL_DIR/.version"
chown -R mariadb:mariadb "$MYSQL_DIR" /var/run/mysql /var/log/mysql /etc/mysql/ssl/ 2>/dev/null || true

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

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== MariaDB 11.4 LTS ===
Port     : 3306 (listening on 0.0.0.0, TLS enabled)
Data Dir : /srv/mysql
Socket   : /var/run/mysql/mysql.sock
CLI      : mariadb (or mysql)
INFO
cat /root/PA200_APP_INFO.txt
