#!/bin/sh
# PA-200 Community Script: CoreDNS Fast Plugin DNS Server (mips64 static Go)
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
PKGS="curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /etc/coredns
pa200_bind_persist /etc/coredns coredns-config
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/coredns-linux-mips64.tar.gz" -o /tmp/coredns.tar.gz
tar -xzf /tmp/coredns.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/coredns
rm -f /tmp/coredns.tar.gz

if [ ! -f /etc/coredns/Corefile ]; then
	cat > /etc/coredns/Corefile <<'CORE'
.:53 {
    forward . 1.1.1.1 8.8.8.8 9.9.9.9
    cache 300
    loop
    reload
    errors
}
CORE
fi

cat > /etc/init.d/coredns <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/coredns -conf /etc/coredns/Corefile
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/coredns
/etc/init.d/coredns enable
/etc/init.d/coredns restart

for _i in 1 2 3 4 5 6; do
	netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== CoreDNS Plugin DNS Server ===
DNS Port : 53/udp, 53/tcp
Config   : /etc/coredns/Corefile
Binary   : /usr/local/bin/coredns
INFO
cat /root/PA200_APP_INFO.txt
