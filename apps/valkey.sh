#!/bin/sh
# PA-200 Community Script: Valkey 9.2 High-Performance Key-Value Store (mips64 musl C)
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

mkdir -p /usr/local/bin /srv/valkey
pa200_bind_persist /srv/valkey valkey-data
pa200_bind_file /etc/valkey.conf valkey.conf

curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-waveN/valkey-9.2.2-linux-mips64.tar.gz" -o /tmp/valkey.tar.gz
tar -xzf /tmp/valkey.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/valkey-server /usr/local/bin/valkey-cli
ln -sf /usr/local/bin/valkey-server /usr/bin/valkey-server
ln -sf /usr/local/bin/valkey-cli /usr/bin/valkey-cli
rm -f /tmp/valkey.tar.gz

if [ ! -f /etc/valkey.conf ]; then
	cat > /etc/valkey.conf <<'CONF'
bind 0.0.0.0
protected-mode no
port 6379
daemonize no
dir /srv/valkey
appendonly yes
save 900 1
save 300 10
CONF
fi

cat > /etc/init.d/valkey <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/valkey
	procd_open_instance
	procd_set_param command /usr/local/bin/valkey-server /etc/valkey.conf
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/valkey
/etc/init.d/valkey enable
/etc/init.d/valkey restart

for _i in 1 2 3 4 5 6; do
	/usr/local/bin/valkey-cli ping >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Valkey 9.2 Key-Value Store ===
Port     : 6379/tcp
Data Dir : /srv/valkey (AOF + RDB enabled)
Config   : /etc/valkey.conf
Test CLI : valkey-cli ping
NOTE: Add 'requirepass <PASS>' in /etc/valkey.conf if exposed beyond a trusted LAN.
INFO
cat /root/PA200_APP_INFO.txt
