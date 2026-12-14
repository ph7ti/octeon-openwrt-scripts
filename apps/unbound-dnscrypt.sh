#!/bin/sh
# PA-200 Community Script: Unbound + DNSCrypt-Proxy2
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
opkg install unbound-daemon dnscrypt-proxy2 ca-bundle

if [ -x /etc/init.d/dnsmasq ]; then
	/etc/init.d/dnsmasq stop 2>/dev/null || true
	/etc/init.d/dnsmasq disable 2>/dev/null || true
fi

_SEED_UB=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/unbound" ] && _SEED_UB=0
pa200_bind_persist /etc/dnscrypt-proxy2 dnscrypt-proxy2-config
pa200_bind_file /etc/config/unbound etc-config/unbound
if [ "$_SEED_UB" = "1" ] && [ -f /etc/config/unbound ]; then
	uci -q set unbound.ub_main.enabled='1'
	uci -q set unbound.ub_main.listen_port='53'
	uci -q set unbound.ub_main.validator='1'
	uci -q commit unbound
fi

/etc/init.d/dnscrypt-proxy enable 2>/dev/null || true
/etc/init.d/dnscrypt-proxy restart 2>/dev/null || true
/etc/init.d/unbound enable
/etc/init.d/unbound restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Unbound + DNSCrypt-Proxy2 ===
DNS Port : 53 (UDP/TCP)
Config   : /etc/config/unbound & /etc/dnscrypt-proxy2/dnscrypt-proxy.toml
INFO
cat /root/PA200_APP_INFO.txt
