#!/bin/sh
# PA-200 Community Script: Redis 6 Server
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
opkg install redis-server redis-cli

DATA_ROOT="${PERSIST_DIR:-/srv}"
REDIS_DIR="${DATA_ROOT}/redis"
mkdir -p "$REDIS_DIR"
pa200_bind_file /etc/redis.conf redis.conf
sed -i 's/^bind .*/bind 0.0.0.0/' /etc/redis.conf 2>/dev/null || true
sed -i 's/^protected-mode yes/protected-mode no/' /etc/redis.conf 2>/dev/null || true
sed -i "s|^dir .*|dir ${REDIS_DIR}|" /etc/redis.conf 2>/dev/null || true

/etc/init.d/redis enable
/etc/init.d/redis restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Redis 6 ===
Port     : 6379
Data Dir : /srv/redis
Test     : redis-cli ping
NOTE: Set 'requirepass' in /etc/redis.conf if exposed beyond a trusted LAN.
INFO
cat /root/PA200_APP_INFO.txt
