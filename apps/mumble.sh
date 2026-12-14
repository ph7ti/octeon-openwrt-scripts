#!/bin/sh
# PA-200 Community Script: uMurmur (Mumble VoIP Server)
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
opkg install umurmur-openssl openssl-util

mkdir -p /etc/umurmur
pa200_bind_persist /etc/umurmur umurmur-config
if [ ! -f /etc/umurmur/cert.crt ] || [ ! -f /etc/umurmur/key.key ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=mumble.pa200.local" \
		-keyout /etc/umurmur/key.key \
		-out /etc/umurmur/cert.crt
	chmod 600 /etc/umurmur/key.key
fi

/etc/init.d/umurmur enable
/etc/init.d/umurmur restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":64738" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== uMurmur (Mumble VoIP Server) ===
Port    : 64738/tcp & 64738/udp
Config  : /etc/umurmur/umurmur.conf
TLS Cert: /etc/umurmur/cert.crt
INFO
cat /root/PA200_APP_INFO.txt
