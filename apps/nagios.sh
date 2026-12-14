#!/bin/sh
# PA-200 Community Script: Nagios Core 4.5.15 + Nagios Plugins (Lighttpd CGI + PHP 8.3)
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
PKGS="lighttpd lighttpd-mod-cgi lighttpd-mod-fastcgi lighttpd-mod-alias lighttpd-mod-redirect lighttpd-mod-auth lighttpd-mod-authn_file php8-fpm php8-cli openssl-util curl tar gzip ca-bundle libltdl7 libgd libpng libjpeg-turbo libopenssl3 zlib iputils-ping"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

# Ensure nagios & http users exist cleanly
grep -q '^http:' /etc/group || echo 'http:x:80:' >> /etc/group
grep -q '^http:' /etc/passwd || echo 'http:x:80:80:http:/var/lib/lighttpd:/bin/false' >> /etc/passwd
grep -q '^nagios:' /etc/group || echo 'nagios:x:450:http,nobody' >> /etc/group
grep -q '^nagios:' /etc/passwd || echo 'nagios:x:450:450:nagios:/opt/nagios:/bin/false' >> /etc/passwd

mkdir -p /opt /var/log/lighttpd /var/lib/lighttpd /var/cache/lighttpd
TAR_URL="https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave4/nagios-4.5.15-mips64-openwrt24.tar.gz"
curl -fsSL "$TAR_URL" -o /tmp/nagios-mips64.tar.gz
tar -xzf /tmp/nagios-mips64.tar.gz -C /opt
rm -f /tmp/nagios-mips64.tar.gz
pa200_bind_persist /opt/nagios/etc nagios-etc nagios:nagios
pa200_bind_persist /opt/nagios/var nagios-var nagios:nagios

mkdir -p /opt/nagios/var/rw /opt/nagios/var/spool/checkresults /opt/nagios/var/archives
chown -R nagios:nagios /opt/nagios /opt/nagios/etc/ /opt/nagios/var/
chmod 2775 /opt/nagios/var/rw
chmod +x /opt/nagios/bin/nagios /opt/nagios/bin/nagiostats /opt/nagios/sbin/*.cgi /opt/nagios/libexec/* 2>/dev/null || true

if [ ! -f /opt/nagios/etc/htpasswd.users ]; then
NAGIOS_PASS="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 14 || echo 'pa200nagios')"
[ -n "$NAGIOS_PASS" ] || NAGIOS_PASS="pa200nagios"
HASH="$(openssl passwd -apr1 "$NAGIOS_PASS")"
printf 'nagiosadmin:%s\n' "$HASH" > /opt/nagios/etc/htpasswd.users
chown root:www-data /opt/nagios/etc/htpasswd.users
chmod 640 /opt/nagios/etc/htpasswd.users

else
	NAGIOS_PASS="<preserved from /data>"
fi
# Validate Nagios config
/opt/nagios/bin/nagios -v /opt/nagios/etc/nagios.cfg

cat > /etc/init.d/nagios <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /opt/nagios/var/rw /opt/nagios/var/spool/checkresults
	chown -R nagios:nagios /opt/nagios/var
	procd_open_instance
	procd_set_param command /opt/nagios/bin/nagios /opt/nagios/etc/nagios.cfg
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/nagios

sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php8-fpm.d/www.conf 2>/dev/null || true
sed -i 's|^doc_root[[:space:]]*=.*|doc_root =|' /etc/php.ini 2>/dev/null || true

chown -R http:www-data /var/log/lighttpd /var/lib/lighttpd /var/cache/lighttpd

cat > /etc/lighttpd/lighttpd.conf <<'CONF'
server.modules = (
	"mod_access",
	"mod_alias",
	"mod_redirect",
	"mod_auth",
	"mod_authn_file",
	"mod_cgi",
	"mod_fastcgi"
)
server.document-root = "/opt/nagios/share"
server.port = 80
server.bind = "0.0.0.0"
server.username = "http"
server.groupname = "www-data"
server.errorlog = "/var/log/lighttpd/error.log"
server.pid-file = "/var/run/lighttpd.pid"
index-file.names = ( "index.php", "index.html" )
mimetype.assign = (
	".html" => "text/html",
	".css"  => "text/css",
	".js"   => "application/javascript",
	".json" => "application/json",
	".png"  => "image/png",
	".gif"  => "image/gif",
	".jpg"  => "image/jpeg",
	".svg"  => "image/svg+xml",
	".ico"  => "image/x-icon"
)
url.redirect = ( "^/$" => "/nagios/" )
alias.url = (
	"/nagios/cgi-bin" => "/opt/nagios/sbin",
	"/nagios"         => "/opt/nagios/share"
)
$HTTP["url"] =~ "^/nagios/cgi-bin/" {
	cgi.assign = ( ".cgi" => "" )
}
$HTTP["url"] =~ "^/nagios" {
	auth.backend = "htpasswd"
	auth.backend.htpasswd.userfile = "/opt/nagios/etc/htpasswd.users"
	auth.require = ( "" => (
		"method"  => "basic",
		"realm"   => "Nagios Access",
		"require" => "valid-user"
	))
}
fastcgi.server = (
	".php" => ((
		"host" => "127.0.0.1",
		"port" => 9000,
		"broken-scriptfilename" => "enable"
	))
)
CONF

lighttpd -tt -f /etc/lighttpd/lighttpd.conf

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/nagios enable
/etc/init.d/nagios restart
/etc/init.d/php8-fpm enable
/etc/init.d/php8-fpm restart
/etc/init.d/lighttpd enable
/etc/init.d/lighttpd restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<INFO
=== Nagios Core 4.5.15 + Nagios Plugins 2.5 ===
Web UI   : http://<container-ip>/nagios/
Username : nagiosadmin
Password : ${NAGIOS_PASS}
Config   : /opt/nagios/etc/nagios.cfg
Plugins  : /opt/nagios/libexec/
INFO
cat /root/PA200_APP_INFO.txt
