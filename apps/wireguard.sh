#!/bin/sh
# PA-200 Community Script: Isolated WireGuard VPN Concentrator (+ QR Codes)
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
opkg install wireguard-tools qrencode ip-full ca-bundle || {
	sleep 3
	opkg update
	opkg install wireguard-tools qrencode ip-full ca-bundle
}

mkdir -p /etc/wireguard
chmod 700 /etc/wireguard
pa200_bind_persist /etc/wireguard wireguard

if [ ! -f /etc/wireguard/server.key ]; then
	umask 077
	wg genkey | tee /etc/wireguard/server.key | wg pubkey > /etc/wireguard/server.pub
	wg genkey | tee /etc/wireguard/client1.key | wg pubkey > /etc/wireguard/client1.pub
fi

SRV_PRIV="$(cat /etc/wireguard/server.key)"
SRV_PUB="$(cat /etc/wireguard/server.pub)"
CLI_PRIV="$(cat /etc/wireguard/client1.key)"
CLI_PUB="$(cat /etc/wireguard/client1.pub)"
CT_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}' || true)"
CT_IP="${CT_IP:-<container-ip>}"

if [ ! -f /etc/wireguard/wg0.conf ]; then
cat > /etc/wireguard/wg0.conf <<CONF
[Interface]
PrivateKey = ${SRV_PRIV}
ListenPort = 51820

[Peer]
# client1
PublicKey = ${CLI_PUB}
AllowedIPs = 10.66.66.2/32
CONF
chmod 600 /etc/wireguard/wg0.conf

cat > /etc/wireguard/client1.conf <<CONF
[Interface]
PrivateKey = ${CLI_PRIV}
Address = 10.66.66.2/24
DNS = 1.1.1.1

[Peer]
PublicKey = ${SRV_PUB}
Endpoint = ${CT_IP}:51820
AllowedIPs = 10.66.66.0/24, 192.168.1.0/24
PersistentKeepalive = 25
CONF
chmod 600 /etc/wireguard/client1.conf

fi
cat > /etc/init.d/wg-server <<'INIT'
#!/bin/sh /etc/rc.common
START=90
STOP=10

start() {
	[ -f /etc/wireguard/wg0.conf ] || return 1
	ip link del dev wg0 2>/dev/null || true
	ip link add dev wg0 type wireguard
	wg setconf wg0 /etc/wireguard/wg0.conf
	ip address add 10.66.66.1/24 dev wg0
	ip link set mtu 1420 up dev wg0
}

stop() {
	ip link del dev wg0 2>/dev/null || true
}
INIT
chmod 755 /etc/init.d/wg-server
/etc/init.d/wg-server enable
/etc/init.d/wg-server restart

cat > /root/PA200_APP_INFO.txt <<INFO
=== Isolated WireGuard VPN Concentrator ===
Interface  : wg0 (10.66.66.1/24, UDP :51820)
Server Pub : ${SRV_PUB}
Client Cfg : /etc/wireguard/client1.conf
Show QR    : qrencode -t ansiutf8 < /etc/wireguard/client1.conf
Status     : wg show
INFO
cat /root/PA200_APP_INFO.txt
