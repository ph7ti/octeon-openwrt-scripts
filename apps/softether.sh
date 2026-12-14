#!/bin/sh
# PA-200 Community Script: SoftEther VPN 5 Multi-Protocol Server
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
opkg install softethervpn5-server ca-bundle || {
	sleep 3
	opkg update
	opkg install softethervpn5-server ca-bundle
}

if [ -n "$PERSIST_DIR" ]; then
	mkdir -p "${PERSIST_DIR}/softethervpn"
	if [ -f /var/softethervpn/vpn_server.config ] && [ ! -f "${PERSIST_DIR}/softethervpn/vpn_server.config" ]; then
		cp -a /var/softethervpn/. "${PERSIST_DIR}/softethervpn/"
	fi
	rm -rf /var/softethervpn && ln -s "${PERSIST_DIR}/softethervpn" /var/softethervpn
	if [ -f /etc/init.d/softethervpnserver ] && ! grep -q "${PERSIST_DIR}/softethervpn" /etc/init.d/softethervpnserver; then
		sed -i "s|start_service() {|start_service() {\n\t[ -d ${PERSIST_DIR}/softethervpn ] \&\& { rm -rf /var/softethervpn; ln -s ${PERSIST_DIR}/softethervpn /var/softethervpn; }|" /etc/init.d/softethervpnserver 2>/dev/null || true
	fi
fi
/etc/init.d/softethervpnserver enable
/etc/init.d/softethervpnserver restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -qE ":443|:5555" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== SoftEther VPN 5 Server ===
Ports  : 443/tcp (SSL-VPN), 992/tcp, 1194/udp (OpenVPN), 5555/tcp (Admin)
CLI    : /usr/bin/vpncmd localhost:5555 /SERVER /CMD ServerPasswordSet <PASS>
Config : /var/softethervpn/vpn_server.config
Device : /dev/net/tun pass-through enabled automatically
INFO
cat /root/PA200_APP_INFO.txt
