#!/bin/sh
# PA-200 Community Script: sing-box Universal Proxy & Tunnel Platform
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
opkg install sing-box ca-bundle || {
	sleep 3
	opkg update
	opkg install sing-box ca-bundle
}

mkdir -p /etc/sing-box /usr/share/sing-box
pa200_bind_persist /etc/sing-box sing-box-config
pa200_bind_file /etc/config/sing-box etc-config/sing-box
if [ ! -f /etc/sing-box/config.json ]; then
	cat > /etc/sing-box/config.json <<'JSON'
{
  "log": {
    "level": "info"
  },
  "inbounds": [
    {
      "type": "mixed",
      "tag": "mixed-in",
      "listen": "0.0.0.0",
      "listen_port": 1080
    }
  ],
  "outbounds": [
    {
      "type": "direct",
      "tag": "direct"
    }
  ],
  "experimental": {
    "clash_api": {
      "external_controller": "0.0.0.0:9090"
    }
  }
}
JSON
fi

if [ -f /etc/config/sing-box ]; then
	uci -q set sing-box.main.enabled='1'
	uci -q set sing-box.main.user='root'
	uci -q set sing-box.main.conffile='/etc/sing-box/config.json'
	uci -q commit sing-box
fi

/etc/init.d/sing-box enable
/etc/init.d/sing-box restart

for _i in $(seq 1 10); do
	netstat -tln 2>/dev/null | grep -q ":1080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== sing-box Universal Proxy ===
Mixed Proxy : http://<container-ip>:1080 & socks5://<container-ip>:1080
Clash API   : http://<container-ip>:9090/
Config      : /etc/sing-box/config.json
Device      : /dev/net/tun enabled for TUN routing rules
INFO
cat /root/PA200_APP_INFO.txt
