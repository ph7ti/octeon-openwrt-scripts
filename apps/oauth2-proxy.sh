#!/bin/sh
# PA-200 Community Script: OAuth2-Proxy Authentication Gateway (mips64 static Go)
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
PKGS="openssl-util curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /etc/oauth2-proxy
pa200_bind_persist /etc/oauth2-proxy oauth2-proxy-config
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/oauth2-proxy-linux-mips64.tar.gz" -o /tmp/oauth2-proxy.tar.gz
tar -xzf /tmp/oauth2-proxy.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/oauth2-proxy
rm -f /tmp/oauth2-proxy.tar.gz

if [ ! -f /etc/oauth2-proxy/oauth2-proxy.cfg ]; then
SECRET="$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=' | head -c 32)"
cat > /etc/oauth2-proxy/oauth2-proxy.cfg <<CFG
http_address = "0.0.0.0:4180"
provider = "oidc"
client_id = "replace-with-client-id"
client_secret = "replace-with-client-secret"
cookie_secret = "${SECRET}"
email_domains = [ "*" ]
upstreams = [ "http://127.0.0.1:8080/" ]
skip_provider_button = true
CFG

fi
cat > /etc/init.d/oauth2-proxy <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	grep -q "replace-with-client-id" /etc/oauth2-proxy/oauth2-proxy.cfg 2>/dev/null && return 0
	procd_open_instance
	procd_set_param command /usr/local/bin/oauth2-proxy --config /etc/oauth2-proxy/oauth2-proxy.cfg
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/oauth2-proxy
/etc/init.d/oauth2-proxy enable

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OAuth2-Proxy Authentication Gateway ===
Listen   : 0.0.0.0:4180
Config   : /etc/oauth2-proxy/oauth2-proxy.cfg
Binary   : /usr/local/bin/oauth2-proxy
Activate : Configure OIDC/GitHub/Google client_id, client_secret & issuer URL, then run /etc/init.d/oauth2-proxy restart
INFO
cat /root/PA200_APP_INFO.txt
