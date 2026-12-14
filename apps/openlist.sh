#!/bin/sh
# PA-200 Community Script: OpenList Unified File & Cloud Storage Portal (AList Fork)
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
opkg install openlist ca-bundle || {
	sleep 3
	opkg update
	opkg install openlist ca-bundle
}

mkdir -p /srv/openlist
pa200_bind_persist /srv/openlist openlist-data
pa200_bind_persist /etc/openlist openlist-etc
pa200_bind_file /etc/config/openlist etc-config/openlist

if [ -f /etc/config/openlist ]; then
	uci -q set openlist.@openlist[0].enabled='1'
	uci -q set openlist.@openlist[0].data_dir='/srv/openlist'
	uci -q set openlist.@openlist[0].port='5244'
	uci -q commit openlist
fi

if [ ! -x /etc/init.d/openlist ]; then
	cat > /etc/init.d/openlist <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/openlist
	procd_open_instance
	procd_set_param command /usr/bin/openlist server --data /srv/openlist
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/openlist
fi

/etc/init.d/openlist enable
/etc/init.d/openlist restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":5244" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OpenList File & Cloud Portal ===
Web UI   : http://<container-ip>:5244/
Data Dir : /etc/openlist
Admin PW : Run inside container -> openlist admin set <NEW_PASSWORD> --data /etc/openlist
INFO
cat /root/PA200_APP_INFO.txt
