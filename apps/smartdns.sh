#!/bin/sh
# PA-200 Community Script: SmartDNS Fastest-Route Multi-Upstream Resolver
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
opkg install smartdns ca-bundle || {
	sleep 3
	opkg update
	opkg install smartdns ca-bundle
}

mkdir -p /etc/smartdns/conf.d /etc/smartdns/domain-set
pa200_bind_persist /etc/smartdns smartdns-etc
pa200_bind_file /etc/config/smartdns etc-config/smartdns
touch /etc/smartdns/address.conf /etc/smartdns/blacklist-ip.conf /etc/smartdns/custom.conf \
      /etc/smartdns/domain-forwarding.list /etc/smartdns/domain-block.list

if [ ! -f /etc/config/smartdns ]; then
	cat > /etc/config/smartdns <<'UCI'
config smartdns
	option enabled '1'
	option server_name 'pa200-smartdns'
	option port '53'
	option tcp_server '1'
	option ipv6_server '0'
	option auto_set_dnsmasq '0'
	option resolve_local_hostnames '0'
	option speed_check_mode 'ping,tcp:80,tcp:443'

config server
	option enabled '1'
	option type 'udp'
	option ip '1.1.1.1'
	option port '53'

config server
	option enabled '1'
	option type 'udp'
	option ip '8.8.8.8'
	option port '53'

config server
	option enabled '1'
	option type 'https'
	option ip 'https://cloudflare-dns.com/dns-query'

config domain-rule
UCI
fi

/etc/init.d/smartdns enable
/etc/init.d/smartdns restart

for _i in $(seq 1 10); do
	netstat -uln 2>/dev/null | grep -q ":53" && pidof smartdns >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== SmartDNS Fastest-IP Resolver ===
DNS Port : 53/udp & 53/tcp
Config   : /etc/config/smartdns & /etc/smartdns/custom.conf
Upstreams: 1.1.1.1, 8.8.8.8, Cloudflare DoH (fastest-route ping/TCP selection)
INFO
cat /root/PA200_APP_INFO.txt
