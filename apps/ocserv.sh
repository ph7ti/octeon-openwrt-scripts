#!/bin/sh
# PA-200 Community Script: OpenConnect SSL-VPN Server (ocserv)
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
opkg install ocserv ca-bundle || {
	sleep 3
	opkg update
	opkg install ocserv ca-bundle
}

mkdir -p /etc/ocserv /var/lib/ocserv
_SEED_OCSERV=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/ocserv" ] && _SEED_OCSERV=0
pa200_bind_persist /etc/ocserv ocserv-config
pa200_bind_file /etc/config/ocserv etc-config/ocserv

# Pre-hash default VPN user password for /etc/config/ocserv plain auth table
PASS_HASH="$(printf 'pa200vpn\npa200vpn\n' | ocpasswd -c /tmp/.ocp_init vpnuser && cut -d: -f3 /tmp/.ocp_init || echo 'pa200vpn')"
rm -f /tmp/.ocp_init

if [ "$_SEED_OCSERV" = "1" ] && [ -f /etc/config/ocserv ]; then
	uci -q set ocserv.config.enable='1'
	uci -q set ocserv.config.port='4443'
	uci -q set ocserv.config.udp='1'
	uci -q set ocserv.config.cisco_compat='1'
	uci -q set ocserv.config.auth='plain'
	uci -q set ocserv.config.ipaddr='10.68.68.0'
	uci -q set ocserv.config.netmask='255.255.255.0'
	uci -q set ocserv.config.default_domain='pa200.local'
	if uci -q get ocserv.@ocservusers[0] >/dev/null 2>&1; then
		uci -q set ocserv.@ocservusers[0].name='vpnuser'
		uci -q set ocserv.@ocservusers[0].group='*'
		uci -q set ocserv.@ocservusers[0].password="$PASS_HASH"
	fi
	uci -q commit ocserv
fi

/etc/init.d/ocserv enable
/etc/init.d/ocserv restart

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":4443" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OpenConnect SSL-VPN Server (ocserv) ===
Endpoint  : https://<container-ip>:4443 (TCP + DTLS UDP 4443)
Compatible: AnyConnect / OpenConnect clients
VPN Pool  : 10.68.68.0/24
Test User : vpnuser / pa200vpn  (change via /etc/config/ocserv)
INFO
cat /root/PA200_APP_INFO.txt
