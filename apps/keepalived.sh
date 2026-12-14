#!/bin/sh
# PA-200 Community Script: Keepalived VRRP High-Availability Failover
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
opkg install keepalived

mkdir -p /etc/keepalived
pa200_bind_persist /etc/keepalived keepalived-config
pa200_bind_file /etc/config/keepalived etc-config/keepalived
if [ ! -f /etc/keepalived/keepalived.conf ]; then
	cat > /etc/keepalived/keepalived.conf <<'CONF'
global_defs {
    router_id PA200_HA
}

vrrp_instance VI_PA200 {
    state MASTER
    interface vrrp0
    virtual_router_id 51
    priority 100
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass pa200ha
    }
    virtual_ipaddress {
        169.254.250.1/24
    }
}
CONF
fi

if ! grep -q "vrrp0" /etc/init.d/keepalived; then
	awk '/^start_service\(\)/ { print; print "\tip link show vrrp0 >/dev/null 2>&1 || { ip link add vrrp0 type veth peer name vrrp1 >/dev/null 2>&1 || true; ip link set vrrp0 up >/dev/null 2>&1 || true; ip link set vrrp1 up >/dev/null 2>&1 || true; }"; next } { print }' /etc/init.d/keepalived > /etc/init.d/keepalived.tmp
	mv /etc/init.d/keepalived.tmp /etc/init.d/keepalived
	chmod 755 /etc/init.d/keepalived
fi

uci -q set keepalived.globals.alt_config_file='/etc/keepalived/keepalived.conf'
uci -q commit keepalived

/etc/init.d/keepalived enable
/etc/init.d/keepalived restart

for _i in 1 2 3 4 5; do
	pidof keepalived >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Keepalived VRRP High Availability ===
Config : /etc/keepalived/keepalived.conf
NOTE: Safe sandbox VRRP instance binds isolated veth 'vrrp0' (169.254.250.1/24).
      Change 'interface vrrp0' to 'eth0' and set your LAN virtual_ipaddress for failover.
INFO
cat /root/PA200_APP_INFO.txt
