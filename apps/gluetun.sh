#!/bin/sh
# PA-200 Community Script: Gluetun VPN Client & Proxy Gateway (mips64 static Go)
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
PKGS="curl tar gzip ca-bundle iptables-nft"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /srv/gluetun
pa200_bind_persist /srv/gluetun gluetun-data
pa200_bind_file /etc/gluetun.env gluetun.env
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/gluetun-linux-mips64.tar.gz" -o /tmp/gluetun.tar.gz
tar -xzf /tmp/gluetun.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/gluetun
rm -f /tmp/gluetun.tar.gz

if [ ! -f /etc/gluetun.env ]; then
	cat > /etc/gluetun.env <<'ENV'
# Configure VPN provider & credentials, then run: /etc/init.d/gluetun restart
VPN_SERVICE_PROVIDER=custom
VPN_TYPE=wireguard
HTTPPROXY=on
SHADOWSOCKS=on
ENV
fi
chmod 600 /etc/gluetun.env

cat > /etc/init.d/gluetun <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	[ -e /srv/gluetun/wireguard/wg0.conf ] || [ -e /srv/gluetun/openvpn.conf ] || return 0
	procd_open_instance
	procd_set_param command /bin/sh -c "set -a && . /etc/gluetun.env && set +a && exec /usr/local/bin/gluetun"
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/gluetun
/etc/init.d/gluetun enable

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Gluetun VPN Client & HTTP/Shadowsocks Gateway ===
Config   : /etc/gluetun.env & /srv/gluetun/wireguard/wg0.conf
Binary   : /usr/local/bin/gluetun
Ports    : 8888/tcp (HTTP Proxy), 8388 (Shadowsocks), 8000/tcp (Control API)
INFO
cat /root/PA200_APP_INFO.txt
