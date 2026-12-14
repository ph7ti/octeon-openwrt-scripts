#!/bin/sh
# PA-200 Community Script: ISC BIND 9 DNS Server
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
opkg install bind-server bind-tools ca-bundle || {
	sleep 3
	opkg update
	opkg install bind-server bind-tools ca-bundle
}

mkdir -p /etc/bind /var/cache/bind /var/lib/bind /var/log/named
pa200_bind_persist /etc/bind bind-config
[ -n "$PERSIST_DIR" ] && mkdir -p "${PERSIST_DIR}/bind-data"
if [ ! -f /etc/bind/named.conf ]; then
	cat > /etc/bind/named.conf <<'CONF'
options {
    directory "/tmp/bind";
    listen-on { any; };
    listen-on-v6 { any; };
    allow-query { localhost; 10.0.0.0/8; 172.16.0.0/12; 192.168.0.0/16; };
    allow-recursion { localhost; 10.0.0.0/8; 172.16.0.0/12; 192.168.0.0/16; };
    recursion yes;
    dnssec-validation auto;
    pid-file "/var/run/named/named.pid";
};

include "/etc/bind/named-rndc.conf";
CONF
fi

[ -n "$PERSIST_DIR" ] && sed -i "s|directory \"/var/lib/bind\";|directory \"${PERSIST_DIR}/bind-data\";|" /etc/bind/named.conf 2>/dev/null || true
/etc/init.d/named enable
/etc/init.d/named restart

for _i in $(seq 1 12); do
	netstat -uln 2>/dev/null | grep -q ":53" && pidof named >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== ISC BIND 9 DNS Server ===
DNS Port : 53/udp & 53/tcp
Config   : /etc/bind/named.conf
CLI      : rndc status ; dig @127.0.0.1 openwrt.org
INFO
cat /root/PA200_APP_INFO.txt
