#!/bin/sh
# PA-200 Community Script: Memcached Distributed In-Memory Cache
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
opkg install memcached || {
	sleep 3
	opkg update
	opkg install memcached
}

_SEED_MEMC=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/memcached" ] && _SEED_MEMC=0
pa200_bind_file /etc/config/memcached etc-config/memcached
if [ "$_SEED_MEMC" = "1" ] && [ -f /etc/config/memcached ]; then
	uci -q set memcached.@memcached[0].listen='0.0.0.0'
	uci -q set memcached.@memcached[0].port='11211'
	uci -q set memcached.@memcached[0].memory='128'
	uci -q commit memcached
fi

/etc/init.d/memcached enable
/etc/init.d/memcached restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":11211" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Memcached In-Memory Object Cache ===
Listen : <container-ip>:11211 (TCP & UDP)
Memory : 128 MB default (/etc/config/memcached)
Test   : printf "stats\r\nquit\r\n" | nc <container-ip> 11211
INFO
cat /root/PA200_APP_INFO.txt
