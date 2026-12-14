#!/bin/sh
# PA-200 Community Script: ZeroTier One L2 Mesh / SD-WAN VPN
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
opkg install zerotier ca-bundle || {
	sleep 3
	opkg update
	opkg install zerotier ca-bundle
}

_SEED_ZT=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/zerotier" ] && _SEED_ZT=0
pa200_bind_file /etc/config/zerotier etc-config/zerotier
if [ -n "$PERSIST_DIR" ]; then
	mkdir -p "${PERSIST_DIR}/zerotier-one"
	rm -rf /var/lib/zerotier-one && ln -s "${PERSIST_DIR}/zerotier-one" /var/lib/zerotier-one
	if [ -f /etc/init.d/zerotier ] && ! grep -q "${PERSIST_DIR}/zerotier-one" /etc/init.d/zerotier; then
		sed -i "s|start_service() {|start_service() {\n\t[ -d ${PERSIST_DIR}/zerotier-one ] \&\& { rm -rf /var/lib/zerotier-one; ln -s ${PERSIST_DIR}/zerotier-one /var/lib/zerotier-one; }|" /etc/init.d/zerotier 2>/dev/null || true
	fi
fi
if [ "$_SEED_ZT" = "1" ] && [ -f /etc/config/zerotier ]; then
	uci -q set zerotier.global.enabled='1'
	uci -q set zerotier.global.port='9993'
	# Remove upstream sample public 'earth' network so user only joins intended networks
	uci -q delete zerotier.earth || true
	uci -q commit zerotier
fi

/etc/init.d/zerotier enable
/etc/init.d/zerotier restart

for _i in $(seq 1 15); do
	pidof zerotier-one >/dev/null 2>&1 && [ -f /var/lib/zerotier-one/identity.public ] && break
	sleep 1
done

NODE_ID="$(cut -d: -f1 /var/lib/zerotier-one/identity.public 2>/dev/null || echo pending)"

cat > /root/PA200_APP_INFO.txt <<INFO
=== ZeroTier One Mesh Node ===
Node ID  : ${NODE_ID}
CLI Info : zerotier-cli info
Join Net : zerotier-cli join <16-HEX-NETWORK-ID>
UCI Join : uci add zerotier network && uci set zerotier.@network[-1].id='<NET_ID>' && uci commit zerotier
Device   : /dev/net/tun pass-through enabled automatically
INFO
cat /root/PA200_APP_INFO.txt
