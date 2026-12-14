#!/bin/sh
# PA-200 Community Script: go2rtc Ultimate Camera Streaming Gateway (RTSP/WebRTC/HomeKit)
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
opkg install go2rtc ca-bundle || {
	sleep 3
	opkg update
	opkg install go2rtc ca-bundle
}

mkdir -p /etc/go2rtc /srv/go2rtc
pa200_bind_persist /etc/go2rtc go2rtc-config
pa200_bind_persist /srv/go2rtc go2rtc-data
pa200_bind_file /etc/config/go2rtc etc-config/go2rtc
if [ ! -f /etc/go2rtc/go2rtc.yaml ]; then
	cat > /etc/go2rtc/go2rtc.yaml <<'YAML'
api:
  listen: ":1984"

rtsp:
  listen: ":8554"

webrtc:
  listen: ":8555"

streams: {}
YAML
fi

if [ ! -x /etc/init.d/go2rtc ]; then
	cat > /etc/init.d/go2rtc <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/bin/go2rtc -config /etc/go2rtc/go2rtc.yaml
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/go2rtc
fi

if [ -f /etc/config/go2rtc ]; then
	uci -q set go2rtc.config.enabled='1'
	uci -q commit go2rtc
fi

/etc/init.d/go2rtc enable
/etc/init.d/go2rtc restart

for _i in 1 2 3 4 5 6 7 8; do
	netstat -tln 2>/dev/null | grep -q ":1984" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== go2rtc Camera Streaming Gateway ===
Web UI : http://<container-ip>:1984/
RTSP   : rtsp://<container-ip>:8554/<stream>
WebRTC : 8555/tcp & udp
Config : /etc/go2rtc/go2rtc.yaml (or /etc/config/go2rtc)
INFO
cat /root/PA200_APP_INFO.txt
