#!/bin/sh
# PA-200 Community Script: FRP Fast Reverse Proxy (Server + Client)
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
mkdir -p /var/etc
opkg update
opkg install frps frpc ca-bundle || {
	sleep 3
	opkg update
	opkg install frps frpc ca-bundle
}

# OpenWrt slim base cleans /var (/tmp) on reboot; ensure init recreates /var/etc cleanly
if ! grep -q 'mkdir -p /var/etc' /etc/init.d/frps; then
	awk '{if ($0 ~ /> "\$conf_file"/) print "\tmkdir -p /var/etc"; print}' /etc/init.d/frps > /etc/init.d/frps.tmp
	mv /etc/init.d/frps.tmp /etc/init.d/frps
	chmod 755 /etc/init.d/frps
fi

_SEED_FRP=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/frps" ] && _SEED_FRP=0
pa200_bind_file /etc/config/frps etc-config/frps
if [ "$_SEED_FRP" = "1" ] && [ -f /etc/config/frps ]; then
	uci -q set frps.common.bind_port='7000'
	uci -q set frps.common.dashboard_addr='0.0.0.0'
	uci -q set frps.common.dashboard_port='7500'
	uci -q set frps.common.dashboard_user='admin'
	uci -q set frps.common.dashboard_pwd='pa200frp'
	uci -q set frps.common.token='pa200-frp-token'
	uci -q commit frps
fi

/etc/init.d/frpc stop >/dev/null 2>&1 || true
/etc/init.d/frpc disable 2>/dev/null || true
/etc/init.d/frps stop >/dev/null 2>&1 || true
sleep 1
/etc/init.d/frps enable
/etc/init.d/frps start

for _i in $(seq 1 12); do
	netstat -tln 2>/dev/null | grep -q ":7500" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== FRP Fast Reverse Proxy (frps) ===
Tunnel Port : 7000/tcp
Dashboard   : http://<container-ip>:7500/
Login       : admin / pa200frp
Auth Token  : pa200-frp-token  (edit in /etc/config/frps)
Client Bin  : /usr/bin/frpc also pre-installed
INFO
cat /root/PA200_APP_INFO.txt
