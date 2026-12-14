#!/bin/sh
# PA-200 Community Script: Tor + Privoxy Privacy Gateway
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
opkg install tor privoxy ca-bundle || {
	sleep 3
	opkg update
	opkg install tor privoxy ca-bundle
}

mkdir -p /etc/tor /var/lib/tor
pa200_bind_persist /etc/tor tor-config
pa200_bind_file /etc/config/privoxy etc-config/privoxy
[ -n "$PERSIST_DIR" ] && mkdir -p "${PERSIST_DIR}/tor-data"
if [ ! -f /etc/tor/torrc ]; then
	cat > /etc/tor/torrc <<'TORRC'
Log notice syslog
DataDirectory /var/lib/tor
User tor
SocksPort 0.0.0.0:9050
SocksPolicy accept 192.168.0.0/16
SocksPolicy accept 10.0.0.0/8
SocksPolicy accept 172.16.0.0/12
SocksPolicy accept 127.0.0.0/8
SocksPolicy reject *
TORRC
fi

if [ -f /etc/config/privoxy ]; then
	uci -q set privoxy.privoxy.listen_address='0.0.0.0:8118'
	uci -q set privoxy.privoxy.forward_socks5t='/ 127.0.0.1:9050 .'
	uci -q commit privoxy
fi

[ -n "$PERSIST_DIR" ] && sed -i "s|DataDirectory /var/lib/tor|DataDirectory ${PERSIST_DIR}/tor-data|" /etc/tor/torrc 2>/dev/null || true
/etc/init.d/tor enable
/etc/init.d/tor restart
/etc/init.d/privoxy enable
/etc/init.d/privoxy restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":9050" && netstat -tln 2>/dev/null | grep -q ":8118" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tor + Privoxy Privacy Gateway ===
HTTP Proxy   : http://<container-ip>:8118
SOCKS5 Proxy : socks5://<container-ip>:9050
INFO
cat /root/PA200_APP_INFO.txt
