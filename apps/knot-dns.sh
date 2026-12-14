#!/bin/sh
# PA-200 Community Script: Knot DNS Authoritative Server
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
opkg install knot knot-dig

mkdir -p /etc/knot /var/lib/knot /var/run/knot
pa200_bind_persist /etc/knot knot-config
[ -n "$PERSIST_DIR" ] && mkdir -p "${PERSIST_DIR}/knot-zones"

if [ ! -f /etc/knot/knot.conf ]; then
	cat > /etc/knot/knot.conf <<'CONF'
server:
    rundir: "/var/run/knot"
    user: knot:knot
    automatic-acl: on
    listen: [ 0.0.0.0@53, ::@53 ]

log:
  - target: syslog
    any: info

database:
    storage: "/var/lib/knot"
    journal-db-max-size: 20M
    timer-db-max-size: 5M

template:
  - id: default
    storage: "/var/lib/knot"
    file: "%s.zone"

zone:
  - domain: pa200.local
CONF
fi

if [ ! -f /var/lib/knot/pa200.local.zone ]; then
	cat > /var/lib/knot/pa200.local.zone <<'ZONE'
$ORIGIN pa200.local.
$TTL 3600
@       IN SOA  ns1.pa200.local. hostmaster.pa200.local. (
                2026120901 ; serial
                3600       ; refresh
                900        ; retry
                604800     ; expire
                300 )      ; minimum
        IN NS   ns1.pa200.local.
ns1     IN A    127.0.0.1
gateway IN A    192.168.1.1
ZONE
fi

if [ -n "$PERSIST_DIR" ]; then
	[ -e "${PERSIST_DIR}/knot-zones/pa200.local.zone" ] || cp -a /var/lib/knot/*.zone "${PERSIST_DIR}/knot-zones/" 2>/dev/null || true
	sed -i "s|storage: \"/var/lib/knot\"|storage: \"${PERSIST_DIR}/knot-zones\"|g" /etc/knot/knot.conf 2>/dev/null || true
fi
knotc conf-check
/etc/init.d/knotd enable
/etc/init.d/knotd restart

for _i in 1 2 3 4 5 6; do
	netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Knot DNS Authoritative Server ===
Port   : 53/udp, 53/tcp
Config : /etc/knot/knot.conf
Zones  : /var/lib/knot/ (sample zone: pa200.local)
CLI    : knotc status | knotc zone-reload
Test   : kdig @127.0.0.1 gateway.pa200.local A
INFO
cat /root/PA200_APP_INFO.txt
