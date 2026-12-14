#!/bin/sh
# PA-200 Community Script: IPFS Kubo Decentralized Storage Node (mips64 static Go)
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

mkdir -p /usr/local/bin /srv/ipfs
pa200_bind_persist /srv/ipfs ipfs-data
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/kubo-linux-mips64.tar.gz" -o /tmp/kubo.tar.gz
tar -xzf /tmp/kubo.tar.gz -C /usr/local/bin
mv /usr/local/bin/kubo /usr/local/bin/ipfs
chmod +x /usr/local/bin/ipfs
rm -f /tmp/kubo.tar.gz

export IPFS_PATH=/srv/ipfs
if [ ! -f /srv/ipfs/config ]; then
	/usr/local/bin/ipfs init --profile=lowpower
	/usr/local/bin/ipfs config Addresses.API /ip4/0.0.0.0/tcp/5001
	/usr/local/bin/ipfs config Addresses.Gateway /ip4/0.0.0.0/tcp/8080
fi

cat > /etc/init.d/kubo <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/ipfs daemon --enable-gc
	procd_set_param env IPFS_PATH=/srv/ipfs
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/kubo
/etc/init.d/kubo enable
/etc/init.d/kubo restart

for _i in 1 2 3 4 5 6 7 8; do
	netstat -tln 2>/dev/null | grep -q ":5001" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== IPFS Kubo Node ===
Web UI   : http://<container-ip>:5001/webui
Gateway  : http://<container-ip>:8080/
API Port : 5001/tcp | Swarm: 4001/tcp+udp
Data Dir : /srv/ipfs
INFO
cat /root/PA200_APP_INFO.txt
