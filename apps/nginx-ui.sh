#!/bin/sh
# PA-200 Community Script: Nginx-UI Web Management Console (Official mips64 binary + Nginx)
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
PKGS="nginx-ssl curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /etc/nginx-ui /srv/nginx-ui /etc/nginx/conf.d /var/log/nginx
pa200_bind_persist /etc/nginx-ui nginx-ui-config
pa200_bind_persist /srv/nginx-ui nginx-ui-data
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/0xJacky/nginx-ui/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|[0-9]*) TAR_URL="https://github.com/0xJacky/nginx-ui/releases/download/${TAG}/nginx-ui-linux-mips64.tar.gz" ;;
	*) TAR_URL="https://github.com/0xJacky/nginx-ui/releases/download/v3.1.0/nginx-ui-linux-mips64.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/nginx-ui.tar.gz
tar -xzf /tmp/nginx-ui.tar.gz -C /usr/local/bin nginx-ui
chmod +x /usr/local/bin/nginx-ui
rm -f /tmp/nginx-ui.tar.gz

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

if [ ! -f /etc/nginx-ui/app.ini ]; then
	cat > /etc/nginx-ui/app.ini <<'INI'
[app]
PageSize = 10

[server]
Host = 0.0.0.0
Port = 9000
RunMode = release

[nginx]
AccessLogPath = /var/log/nginx/access.log
ErrorLogPath = /var/log/nginx/error.log
ConfigDir = /etc/nginx
PIDPath = /var/run/nginx.pid
INI
fi

cat > /etc/init.d/nginx-ui <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/nginx-ui -config /etc/nginx-ui/app.ini
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/nginx-ui
/etc/init.d/nginx-ui enable
/etc/init.d/nginx-ui restart

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":9000" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Nginx-UI Management Console ===
Web UI   : http://<container-ip>:9000/
Config   : /etc/nginx-ui/app.ini
NginxDir : /etc/nginx
INFO
cat /root/PA200_APP_INFO.txt
