#!/bin/sh
# PA-200 Community Script: NextDNS CLI Encrypted DNS Client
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
opkg install nextdns

_SEED_NEXTDNS=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/nextdns" ] && _SEED_NEXTDNS=0
pa200_bind_file /etc/config/nextdns etc-config/nextdns
if [ "$_SEED_NEXTDNS" = "1" ]; then
uci -q set nextdns.main.enabled='1'
uci -q set nextdns.main.setup_router='1'
uci -q set nextdns.main.report_client_info='1'
uci -q commit nextdns
fi

/etc/init.d/nextdns enable
/etc/init.d/nextdns restart

for _i in 1 2 3 4 5 6; do
	netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== NextDNS CLI (DNS-over-HTTPS) ===
DNS Port : 53/udp, 53/tcp (listening on router/container interfaces)
Control  : /var/run/nextdns.sock
Configure Profile ID:
  uci set nextdns.main.config='YOUR_PROFILE_ID'
  uci commit nextdns && /etc/init.d/nextdns restart
INFO
cat /root/PA200_APP_INFO.txt
