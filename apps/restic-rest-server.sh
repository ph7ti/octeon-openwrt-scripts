#!/bin/sh
# PA-200 Community Script: Restic REST Backup Server (Append-Only HTTP/Prometheus)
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
opkg install restic restic-rest-server ca-bundle || {
	sleep 3
	opkg update
	opkg install restic restic-rest-server ca-bundle
}

mkdir -p /srv/restic
_SEED_RESTIC=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/restic-rest-server" ] && _SEED_RESTIC=0
pa200_bind_persist /srv/restic restic-repo
pa200_bind_file /etc/config/restic-rest-server etc-config/restic-rest-server
if [ "$_SEED_RESTIC" = "1" ] && [ -f /etc/config/restic-rest-server ]; then
	uci -q set restic-rest-server.@rest-server[0].enabled='1'
	uci -q set restic-rest-server.@rest-server[0].path='/srv/restic'
	uci -q set restic-rest-server.@rest-server[0].listen=':8000'
	uci -q set restic-rest-server.@rest-server[0].no_auth='1'
	uci -q set restic-rest-server.@rest-server[0].prometheus='1'
	uci -q set restic-rest-server.@rest-server[0].prometheus_no_auth='1'
	uci -q commit restic-rest-server
fi

/etc/init.d/restic-rest-server enable
/etc/init.d/restic-rest-server restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8000" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Restic REST Backup Server ===
Repo URL : rest:http://<container-ip>:8000/
Metrics  : http://<container-ip>:8000/metrics
Data Dir : /srv/restic
Config   : /etc/config/restic-rest-server
Security : Enable auth (.htpasswd) & append_only='1' before production use!
INFO
cat /root/PA200_APP_INFO.txt
