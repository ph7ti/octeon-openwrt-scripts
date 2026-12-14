#!/bin/sh
# PA-200 Community Script: Homer Lightweight Homelab Dashboard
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
opkg install nginx-ssl curl unzip ca-bundle || {
	sleep 3
	opkg update
	opkg install nginx-ssl curl unzip ca-bundle
}

mkdir -p /srv/www /etc/nginx/conf.d /var/log/nginx
curl -fsSL "https://github.com/homer-dashboard/homer/releases/latest/download/homer.zip" -o /srv/homer.zip
unzip -qo /srv/homer.zip -d /srv/www
rm -f /srv/homer.zip

pa200_bind_persist /srv/www/assets homer-assets
if [ ! -f /srv/www/assets/config.yml ]; then
	cat > /srv/www/assets/config.yml <<'YAML'
---
title: "PA-200 Homelab"
subtitle: "OpenWrt LXC Services Dashboard"
header: true
footer: '<p>Powered by <strong>Homer</strong> on Palo Alto PA-200 (OpenWrt 24.10 MIPS64)</p>'
columns: "3"
theme: default
colors:
  light:
    highlight-primary: "#3367d6"
    highlight-secondary: "#4285f4"
    highlight-hover: "#5a95f5"
    background: "#f5f5f5"
    card-background: "#ffffff"
    text: "#363636"
    text-header: "#ffffff"
    text-title: "#303030"
    text-subtitle: "#424242"
    card-shadow: rgba(0, 0, 0, 0.1)
    link: "#3273dc"
    link-hover: "#363636"
  dark:
    highlight-primary: "#3367d6"
    highlight-secondary: "#4285f4"
    highlight-hover: "#5a95f5"
    background: "#131313"
    card-background: "#2b2b2b"
    text: "#eaeaea"
    text-header: "#ffffff"
    text-title: "#fafafa"
    text-subtitle: "#f5f5f5"
    card-shadow: rgba(0, 0, 0, 0.4)
    link: "#3273dc"
    link-hover: "#ffdd57"

services:
  - name: "PA-200 Appliance"
    icon: "fas fa-shield-alt"
    items:
      - name: "LuCI Firewall & NGFW"
        subtitle: "PA-200 Host Management"
        url: "https://192.168.1.1/"
        target: "_blank"
      - name: "LXC App Store"
        subtitle: "Deploy & Manage Containers"
        url: "https://192.168.1.1/cgi-bin/luci/admin/containers/apps"
        target: "_blank"
YAML
fi

cat > /etc/nginx/conf.d/pa200-homer.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/www;
    index index.html;

    location / {
        try_files $uri $uri/ /index.html;
    }
}
NGINX

if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true

if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
fi

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Homer Dashboard ===
Web UI : http://<container-ip>/
Config : /srv/www/assets/config.yml
WebRoot: /srv/www/
INFO
cat /root/PA200_APP_INFO.txt
