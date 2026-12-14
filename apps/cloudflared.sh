#!/bin/sh
# PA-200 Community Script: Cloudflare Zero-Trust Tunnel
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
opkg install cloudflared ca-bundle

pa200_bind_file /etc/config/cloudflared etc-config/cloudflared
/etc/init.d/cloudflared enable 2>/dev/null || true

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Cloudflare Tunnel (cloudflared) ===
Quick Start (with Zero-Trust token from Cloudflare Dashboard):
  uci set cloudflared.config.enabled='1'
  uci set cloudflared.config.token='<YOUR_TUNNEL_TOKEN>'
  uci commit cloudflared
  /etc/init.d/cloudflared restart
Or test ephemeral tunnel:
  cloudflared tunnel --url http://192.168.1.1:80
INFO
cat /root/PA200_APP_INFO.txt
