#!/bin/sh
# PA-200 Community Script: GoatCounter Privacy-First Web Analytics (mips64 musl Go + SQLite)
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

mkdir -p /usr/local/bin /srv/goatcounter
pa200_bind_persist /srv/goatcounter goatcounter-data
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/goatcounter-linux-mips64.tar.gz" -o /tmp/gc.tar.gz
tar -xzf /tmp/gc.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/goatcounter
rm -f /tmp/gc.tar.gz

cat > /etc/init.d/goatcounter <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/goatcounter
	procd_open_instance
	procd_set_param command /usr/local/bin/goatcounter serve \
		-db "sqlite+/srv/goatcounter/db.sqlite3" \
		-listen ":8080" \
		-tls none \
		-automigrate
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/goatcounter
/etc/init.d/goatcounter enable
/etc/init.d/goatcounter restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== GoatCounter Privacy-First Analytics ===
Web UI   : http://<container-ip>:8080/
Database : /srv/goatcounter/db.sqlite3
Create Admin Site CLI:
  goatcounter db create site -vhost=analytics.example.com -user.email=admin@example.com -db="sqlite+/srv/goatcounter/db.sqlite3"
INFO
cat /root/PA200_APP_INFO.txt
