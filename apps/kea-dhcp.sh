#!/bin/sh
# PA-200 Community Script: ISC Kea DHCP4 + Control Agent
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
opkg install kea-dhcp4 kea-ctrl kea-shell kea-lfc kea-hook-lease-cmds

mkdir -p /etc/kea /var/run/kea /var/lib/kea /var/log/kea
pa200_bind_persist /etc/kea kea-config
[ -n "$PERSIST_DIR" ] && mkdir -p "${PERSIST_DIR}/kea-leases"
chmod 750 /var/run/kea

if [ ! -f /etc/kea/kea-dhcp4.conf ]; then
	cat > /etc/kea/kea-dhcp4.conf <<'CONF'
{
  "Dhcp4": {
    "interfaces-config": {
      "interfaces": [ "lo" ],
      "dhcp-socket-type": "udp"
    },
    "control-socket": {
      "socket-type": "unix",
      "socket-name": "/var/run/kea/kea4-ctrl-socket"
    },
    "lease-database": {
      "type": "memfile",
      "persist": true,
      "name": "/var/lib/kea/kea-leases4.csv"
    },
    "valid-lifetime": 3600,
    "subnet4": [
      {
        "id": 1,
        "subnet": "127.0.0.0/24",
        "pools": [ { "pool": "127.0.0.100 - 127.0.0.200" } ]
      }
    ]
  }
}
CONF
fi

if [ ! -f /etc/kea/kea-ctrl-agent.conf ]; then
	cat > /etc/kea/kea-ctrl-agent.conf <<'CONF'
{
  "Control-agent": {
    "http-host": "0.0.0.0",
    "http-port": 8000,
    "control-sockets": {
      "dhcp4": {
        "socket-type": "unix",
        "socket-name": "/var/run/kea/kea4-ctrl-socket"
      }
    }
  }
}
CONF
fi

cat > /etc/init.d/kea-dhcp <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /var/run/kea /var/lib/kea /var/log/kea
	chmod 750 /var/run/kea

	procd_open_instance dhcp4
	procd_set_param command /usr/sbin/kea-dhcp4 -c /etc/kea/kea-dhcp4.conf
	procd_set_param respawn
	procd_set_param stdout 1
	procd_set_param stderr 1
	procd_close_instance

	procd_open_instance ctrl
	procd_set_param command /usr/sbin/kea-ctrl-agent -c /etc/kea/kea-ctrl-agent.conf
	procd_set_param respawn
	procd_set_param stdout 1
	procd_set_param stderr 1
	procd_close_instance
}
INIT
chmod +x /etc/init.d/kea-dhcp

[ -n "$PERSIST_DIR" ] && sed -i "s|/var/lib/kea/kea-leases4.csv|${PERSIST_DIR}/kea-leases/kea-leases4.csv|g" /etc/kea/kea-dhcp4.conf 2>/dev/null || true
kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
/etc/init.d/kea-dhcp enable
/etc/init.d/kea-dhcp restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8000" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== ISC Kea DHCPv4 + Control Agent ===
REST API : http://<container-ip>:8000/ (kea-ctrl-agent)
Config   : /etc/kea/kea-dhcp4.conf
Control  : /etc/kea/kea-ctrl-agent.conf
NOTE: Safe default binds loopback 'lo' to avoid conflicting with LAN DHCP.
      Edit "interfaces" to ["eth0"] and set your LAN subnet4 before enabling on LAN.
INFO
cat /root/PA200_APP_INFO.txt
