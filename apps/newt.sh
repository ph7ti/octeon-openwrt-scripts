#!/bin/sh
# PA-200 Community Script: Newt (Pangolin WireGuard Reverse Tunnel Client, mips64 static Go)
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

mkdir -p /usr/local/bin
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/newt-linux-mips64.tar.gz" -o /tmp/newt.tar.gz
tar -xzf /tmp/newt.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/newt
rm -f /tmp/newt.tar.gz

pa200_bind_file /etc/newt.env newt.env
if [ ! -f /etc/newt.env ]; then
	cat > /etc/newt.env <<'ENV'
# Set your Pangolin site credentials, then run: /etc/init.d/newt restart
PANGOLIN_ENDPOINT=https://pangolin.example.com
NEWT_ID=replace-with-newt-id
NEWT_SECRET=replace-with-newt-secret
ENV
fi
chmod 600 /etc/newt.env

cat > /etc/init.d/newt <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	grep -q "replace-with-newt" /etc/newt.env 2>/dev/null && return 0
	procd_open_instance
	procd_set_param command /bin/sh -c "set -a && . /etc/newt.env && set +a && exec /usr/local/bin/newt"
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/newt
/etc/init.d/newt enable

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Newt (Pangolin WireGuard Tunnel Client) ===
Config   : /etc/newt.env
Binary   : /usr/local/bin/newt
Activate :
  1. Edit /etc/newt.env with PANGOLIN_ENDPOINT, NEWT_ID and NEWT_SECRET
  2. Run /etc/init.d/newt restart
INFO
cat /root/PA200_APP_INFO.txt
