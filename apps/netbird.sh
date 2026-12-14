#!/bin/sh
# PA-200 Community Script: NetBird Zero-Trust WireGuard Mesh VPN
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
opkg install netbird ca-bundle || {
	sleep 3
	opkg update
	opkg install netbird ca-bundle
}

mkdir -p /etc/netbird /var/lib/netbird /var/log/netbird

pa200_bind_persist /etc/netbird netbird-config
if [ -n "$PERSIST_DIR" ]; then
	mkdir -p "${PERSIST_DIR}/netbird-state"
	rm -rf /var/lib/netbird && ln -s "${PERSIST_DIR}/netbird-state" /var/lib/netbird
fi

if [ ! -x /etc/init.d/netbird ]; then
	cat > /etc/init.d/netbird <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /etc/netbird /var/log/netbird
	[ -d /data/netbird-state ] && { rm -rf /var/lib/netbird && ln -s /data/netbird-state /var/lib/netbird; } || mkdir -p /var/lib/netbird
	procd_open_instance
	procd_set_param command /usr/bin/netbird service run --config /etc/netbird/config.json --log-level info --log-file /var/log/netbird/client.log
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/netbird
fi

/etc/init.d/netbird enable
/etc/init.d/netbird restart

for _i in 1 2 3 4 5 6; do
	pidof netbird >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== NetBird Zero-Trust VPN Node ===
Status : netbird status
Enroll : netbird up --setup-key <YOUR-SETUP-KEY>
Self-Hosted Management:
         netbird up --management-url https://your-netbird-server --setup-key <KEY>
Device : /dev/net/tun pass-through enabled automatically
INFO
cat /root/PA200_APP_INFO.txt
