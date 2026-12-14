#!/bin/sh
# PA-200 Community Script: PostgreSQL 15 Server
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
opkg install pgsql-server pgsql-cli pgsql-cli-extra sudo

DATA_ROOT="${PERSIST_DIR:-/srv}"
PGDATA="${DATA_ROOT}/pgsql/data"
mkdir -p "$PGDATA" /srv /var/run/postgresql
if [ -n "$PERSIST_DIR" ] && [ ! -e /srv/pgsql ]; then
	ln -s "${DATA_ROOT}/pgsql" /srv/pgsql
fi
chown -R postgres:postgres "${DATA_ROOT}/pgsql" /var/run/postgresql
cd /

if [ ! -f "$PGDATA/PG_VERSION" ]; then
	sudo -u postgres /usr/bin/initdb -D "$PGDATA" --encoding=UTF8
fi

sed -i "s|^[#[:space:]]*listen_addresses[[:space:]]*=.*|listen_addresses = '*'|" "$PGDATA/postgresql.conf" 2>/dev/null || true
grep -qE "^[[:space:]]*listen_addresses[[:space:]]*=" "$PGDATA/postgresql.conf" || echo "listen_addresses = '*'" >> "$PGDATA/postgresql.conf"
grep -q "192.168.0.0/16" "$PGDATA/pg_hba.conf" || echo "host all all 192.168.0.0/16 scram-sha-256" >> "$PGDATA/pg_hba.conf"

if [ -f /etc/config/postgresql ]; then
	uci -q set postgresql.config.PGDATA="$PGDATA"
	uci -q commit postgresql
fi

/etc/init.d/postgresql enable
/etc/init.d/postgresql restart

# Wait up to 30s for PostgreSQL Unix socket /var/run/postgresql/.s.PGSQL.5432
i=0
while [ "$i" -lt 30 ]; do
	if sudo -u postgres psql -h /var/run/postgresql -tAc "SELECT 1;" >/dev/null 2>&1; then
		break
	fi
	sleep 1
	i=$((i + 1))
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== PostgreSQL 15 ===
Port     : 5432 (listening on 0.0.0.0)
Data Dir : /srv/pgsql/data
Socket   : /var/run/postgresql
CLI      : cd / && sudo -u postgres psql -h /var/run/postgresql
NOTE: Set a password for 'postgres' to log in from LAN: ALTER USER postgres WITH PASSWORD 'yourpass';
INFO
cat /root/PA200_APP_INFO.txt
