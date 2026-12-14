#!/bin/sh
# PA-200 Community Script: acme.sh TLS Certificate Authority Client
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
opkg install acme acme-acmesh acme-acmesh-dnsapi ca-bundle openssl-util

mkdir -p /etc/ssl/acme
pa200_bind_persist /etc/ssl/acme acme-certs
pa200_bind_file /etc/config/acme etc-config/acme
/etc/init.d/cron enable
/etc/init.d/cron start || true

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== acme.sh Automated TLS Client ===
ACME Binary : /usr/lib/acme/client/acme.sh (or UCI /etc/config/acme)
Cert Output : /etc/ssl/acme/
DNS Plugins : /usr/lib/acme/client/dnsapi/
Cron Auto   : Enabled (/etc/init.d/cron)
Example DNS : acme.sh --issue --dns dns_cf -d gw.example.com
UCI Service : Configure domains in /etc/config/acme, then run: /etc/init.d/acme restart
INFO
cat /root/PA200_APP_INFO.txt
