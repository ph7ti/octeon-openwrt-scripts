#!/bin/sh
# PA-200 Community Script: Cinny Matrix Web Client (Static HTML5/JS SPA)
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
opkg install nginx-ssl curl tar gzip ca-bundle || {
	sleep 3
	opkg update
	opkg install nginx-ssl curl tar gzip ca-bundle
}

mkdir -p /srv/cinny /etc/nginx/conf.d /var/log/nginx
TAR_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/cinnyapp/cinny/releases/latest" \
	| grep -oE 'https://github\.com/cinnyapp/cinny/releases/download/[^"]+/cinny-[^"]+\.tar\.gz' | head -n 1 || true)"
TAR_URL="${TAR_URL:-https://github.com/cinnyapp/cinny/releases/download/v5.0.2/cinny-v5.0.2.tar.gz}"

curl -fsSL "$TAR_URL" -o /srv/cinny.tar.gz
tar -xzf /srv/cinny.tar.gz -C /srv/cinny --strip-components=1
rm -f /srv/cinny.tar.gz
pa200_bind_file /srv/cinny/config.json cinny-config.json
chown -R nobody:nogroup /srv/cinny

cat > /etc/nginx/conf.d/pa200-cinny.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/cinny;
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
=== Cinny Matrix Web Client ===
Web UI  : http://<container-ip>/
WebRoot : /srv/cinny
Config  : /srv/cinny/config.json (customize default homeserver list)
INFO
cat /root/PA200_APP_INFO.txt
