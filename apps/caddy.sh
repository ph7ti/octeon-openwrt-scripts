#!/bin/sh
# PA-200 Community Script: Caddy 2 Reverse Proxy & Web Server (mips64 static Go)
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

mkdir -p /usr/local/bin /etc/caddy /srv/www /var/log/caddy
pa200_bind_persist /etc/caddy caddy-config
pa200_bind_persist /srv/www caddy-www
pa200_bind_persist /root/.local/share/caddy caddy-tls
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/caddy-linux-mips64.tar.gz" -o /tmp/caddy.tar.gz
tar -xzf /tmp/caddy.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/caddy
rm -f /tmp/caddy.tar.gz

if [ ! -f /srv/www/index.html ]; then
	cat > /srv/www/index.html <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><title>Caddy on PA-200</title></head>
<body style="font-family:sans-serif;max-width:640px;margin:3rem auto;">
<h1>Caddy 2 Web &amp; Reverse Proxy Server</h1>
<p>Running natively on OpenWrt Lite (<code>mips64_octeonplus</code>).</p>
<p>Edit <code>/etc/caddy/Caddyfile</code> and run <code>/etc/init.d/caddy reload</code>.</p>
</body></html>
HTML
fi

if [ ! -f /etc/caddy/Caddyfile ]; then
	cat > /etc/caddy/Caddyfile <<'CADDY'
:80 {
	root * /srv/www
	file_server
}
CADDY
fi

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

cat > /etc/init.d/caddy <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/caddy run --config /etc/caddy/Caddyfile --adapter caddyfile
	procd_set_param env HOME=/root XDG_DATA_HOME=/etc/caddy/data XDG_CONFIG_HOME=/etc/caddy/config
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/caddy
/etc/init.d/caddy enable
/etc/init.d/caddy restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Caddy 2 Reverse Proxy & Web Server ===
Web UI   : http://<container-ip>/
Config   : /etc/caddy/Caddyfile
Binary   : /usr/local/bin/caddy
INFO
cat /root/PA200_APP_INFO.txt
