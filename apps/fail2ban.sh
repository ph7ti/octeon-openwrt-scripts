#!/bin/sh
# PA-200 Community Script: Fail2Ban Intrusion Prevention Daemon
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
opkg install fail2ban || {
	sleep 3
	opkg update
	opkg install fail2ban
}

mkdir -p /var/log /var/lib/fail2ban /etc/fail2ban/jail.d
pa200_bind_persist /etc/fail2ban fail2ban-config
if [ -n "$PERSIST_DIR" ] && [ ! -f /etc/fail2ban/fail2ban.local ]; then
	mkdir -p "${PERSIST_DIR}/fail2ban-data"
	printf "[Definition]\ndbfile = %s/fail2ban-data/fail2ban.sqlite3\n" "$PERSIST_DIR" > /etc/fail2ban/fail2ban.local
fi
touch /var/log/auth.log

if [ ! -f /etc/fail2ban/jail.d/pa200.local ]; then
	cat > /etc/fail2ban/jail.d/pa200.local <<'INI'
[DEFAULT]
backend = polling
bantime = 1h
findtime = 10m
maxretry = 5

[dropbear]
enabled = true
port = ssh
filter = dropbear
logpath = /var/log/auth.log
INI
fi

/etc/init.d/fail2ban enable
/etc/init.d/fail2ban restart

for _i in $(seq 1 10); do
	fail2ban-client ping >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Fail2Ban Intrusion Prevention ===
Status : fail2ban-client status ; fail2ban-client ping
Jails  : /etc/fail2ban/jail.d/pa200.local
Log In : /var/log/auth.log (mount or forward syslog to inspect remote hosts)
INFO
cat /root/PA200_APP_INFO.txt
