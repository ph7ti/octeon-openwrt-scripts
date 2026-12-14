#!/bin/sh
# PA-200 Community Script: Ntfy HTTP Pub/Sub Push Notification Server (mips64 musl Go)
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

mkdir -p /usr/local/bin /etc/ntfy /srv/ntfy
pa200_bind_persist /etc/ntfy ntfy-config
pa200_bind_persist /srv/ntfy ntfy-data
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/ntfy-linux-mips64.tar.gz" -o /tmp/ntfy.tar.gz
tar -xzf /tmp/ntfy.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/ntfy
rm -f /tmp/ntfy.tar.gz

if [ ! -f /etc/ntfy/server.yml ]; then
	CONT_IP="$(ip -4 addr show eth0 2>/dev/null | sed -n 's|.*inet \([0-9.]*\)/.*|\1|p' | head -n 1 || true)"
	CONT_IP="${CONT_IP:-127.0.0.1}"
	cat > /etc/ntfy/server.yml <<YAML
base-url: "http://${CONT_IP}"
listen-http: ":80"
cache-file: "/srv/ntfy/cache.db"
attachment-cache-dir: "/srv/ntfy/attachments"
auth-file: "/srv/ntfy/user.db"
auth-default-access: "read-write"
behind-proxy: false
enable-login: true
YAML
fi

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

cat > /etc/init.d/ntfy <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/ntfy/attachments
	procd_open_instance
	procd_set_param command /usr/local/bin/ntfy serve --config /etc/ntfy/server.yml
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/ntfy
/etc/init.d/ntfy enable
/etc/init.d/ntfy restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Ntfy Push Notification Server ===
Web / API : http://<container-ip>/
Health    : http://<container-ip>/v1/health
Config    : /etc/ntfy/server.yml
Example   : curl -d "PA-200 Alert!" http://<container-ip>/homelab
INFO
cat /root/PA200_APP_INFO.txt
