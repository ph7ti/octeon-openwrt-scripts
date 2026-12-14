#!/bin/sh
# PA-200 Community Script: SFTPGo SFTP/FTP/HTTP/WebDAV File Server (mips64 musl Go)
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

mkdir -p /usr/local/bin /usr/share/sftpgo /srv/sftpgo/data /srv/sftpgo/backups /etc/sftpgo
pa200_bind_persist /srv/sftpgo sftpgo-data
pa200_bind_persist /etc/sftpgo sftpgo-config
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/sftpgo-linux-mips64.tar.gz" -o /tmp/sftpgo.tar.gz
tar -xzf /tmp/sftpgo.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/sftpgo
rm -f /tmp/sftpgo.tar.gz

if [ ! -d /usr/share/sftpgo/templates ] || [ ! -d /usr/share/sftpgo/static ]; then
	curl -fsSL "https://github.com/drakkan/sftpgo/archive/refs/tags/v2.8.0.tar.gz" -o /tmp/sftpgo-src.tar.gz
	tar -xzf /tmp/sftpgo-src.tar.gz -C /usr/share/sftpgo --strip-components=1 --wildcards 'sftpgo-*/templates' 'sftpgo-*/static'
	rm -f /tmp/sftpgo-src.tar.gz
fi

if [ ! -f /etc/sftpgo/sftpgo.json ]; then
	cat > /etc/sftpgo/sftpgo.json <<'JSON'
{
  "common": {
    "idle_timeout": 15,
    "data_provider": {
      "driver": "sqlite",
      "name": "/srv/sftpgo/sftpgo.db",
      "backups_path": "/srv/sftpgo/backups"
    }
  },
  "sftpd": {
    "bindings": [
      { "port": 2022, "address": "" }
    ]
  },
  "httpd": {
    "templates_path": "/usr/share/sftpgo/templates",
    "static_files_path": "/usr/share/sftpgo/static",
    "bindings": [
      { "port": 8080, "address": "", "enable_web_admin": true, "enable_web_client": true }
    ]
  },
  "webdavd": {
    "bindings": [
      { "port": 8090, "address": "" }
    ]
  }
}
JSON
fi

cat > /etc/init.d/sftpgo <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/sftpgo/data
	procd_open_instance
	procd_set_param command /usr/local/bin/sftpgo serve -c /etc/sftpgo
	procd_set_param env SFTPGO_DATA_PROVIDER__USERS_BASE_DIR=/srv/sftpgo/data
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/sftpgo
/etc/init.d/sftpgo enable
/etc/init.d/sftpgo restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":8080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== SFTPGo Enterprise File & SFTP Server ===
Admin UI : http://<container-ip>:8080/web/admin
User UI  : http://<container-ip>:8080/web/client
SFTP     : port 2022/tcp
WebDAV   : http://<container-ip>:8090/
Data Dir : /srv/sftpgo
INFO
cat /root/PA200_APP_INFO.txt
