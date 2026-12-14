#!/bin/sh
# PA-200 Community Script: Xray-core Multiprotocol Proxy Platform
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
opkg install xray-core ca-bundle || {
	sleep 3
	opkg update
	opkg install xray-core ca-bundle
}

mkdir -p /etc/xray /usr/share/xray
pa200_bind_persist /etc/xray xray-config
pa200_bind_file /etc/config/xray etc-config/xray
if [ ! -f /etc/xray/config.json ]; then
	rm -f /etc/xray/*.json
	cat > /etc/xray/config.json <<'JSON'
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "tag": "socks-in",
      "listen": "0.0.0.0",
      "port": 1080,
      "protocol": "socks",
      "settings": {
        "auth": "noauth",
        "udp": true
      }
    },
    {
      "tag": "http-in",
      "listen": "0.0.0.0",
      "port": 1081,
      "protocol": "http"
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct"
    }
  ]
}
JSON
fi

if [ -f /etc/config/xray ]; then
	uci -q set xray.enabled.enabled='1'
	uci -q delete xray.config.conffiles || true
	uci -q add_list xray.config.conffiles='/etc/xray/config.json'
	uci -q commit xray
fi

/etc/init.d/xray enable
/etc/init.d/xray restart

for _i in $(seq 1 10); do
	netstat -tln 2>/dev/null | grep -q ":1080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Xray-core Proxy ===
SOCKS5 : socks5://<container-ip>:1080
HTTP   : http://<container-ip>:1081
Config : /etc/xray/config.json (add VLESS/REALITY/VMess inbounds/outbounds)
INFO
cat /root/PA200_APP_INFO.txt
