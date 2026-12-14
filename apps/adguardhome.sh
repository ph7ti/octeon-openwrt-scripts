#!/bin/sh
# PA-200 Community Script: AdGuard Home (Native OpenWrt 24.10 mips64)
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
echo "[AdGuard Home] Updating opkg package lists..."
opkg update
echo "[AdGuard Home] Installing adguardhome + ca-bundle..."
opkg install adguardhome ca-bundle

# Disable dnsmasq on port 53 if present so AdGuard Home can bind :53 cleanly
if [ -x /etc/init.d/dnsmasq ]; then
	/etc/init.d/dnsmasq stop 2>/dev/null || true
	/etc/init.d/dnsmasq disable 2>/dev/null || true
fi

pa200_bind_file /etc/adguardhome.yaml adguardhome.yaml
/etc/init.d/adguardhome enable
/etc/init.d/adguardhome restart || /etc/init.d/adguardhome start

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== AdGuard Home ===
Setup Web UI : http://<container-ip>:3000  (moves to :80 after wizard)
DNS Port     : 53 (UDP/TCP)
Config File  : /etc/adguardhome.yaml
Service      : /etc/init.d/adguardhome {start|stop|restart}
INFO
cat /root/PA200_APP_INFO.txt
