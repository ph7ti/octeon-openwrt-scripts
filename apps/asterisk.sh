#!/bin/sh
# PA-200 Community Script: Asterisk IP-PBX VoIP Server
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
opkg install asterisk asterisk-pjsip asterisk-res-rtp-asterisk asterisk-util-astdb2sqlite3

mkdir -p /var/lib/asterisk/astdb /var/log/asterisk/cdr-csv /var/run/asterisk /var/spool/asterisk
chown -R asterisk:asterisk /var/lib/asterisk /var/log/asterisk /var/run/asterisk /var/spool/asterisk

pa200_bind_persist /etc/asterisk asterisk-config asterisk:asterisk
if [ -n "$PERSIST_DIR" ] && [ -f /etc/asterisk/asterisk.conf ]; then
	mkdir -p "${PERSIST_DIR}/asterisk-astdb"
	chown -R asterisk:asterisk "${PERSIST_DIR}/asterisk-astdb"
	sed -i "s|^astdbdir =>.*|astdbdir => ${PERSIST_DIR}/asterisk-astdb|" /etc/asterisk/asterisk.conf || true
	grep -qE '^astdbdir[[:space:]]*=>' /etc/asterisk/asterisk.conf || printf 'astdbdir => %s/asterisk-astdb\n' "$PERSIST_DIR" >> /etc/asterisk/asterisk.conf
fi
if [ -f /etc/asterisk/pjsip.conf ] && ! grep -q '^\[transport-udp\]' /etc/asterisk/pjsip.conf; then
	cat >> /etc/asterisk/pjsip.conf <<'PJSIP'

[transport-udp]
type=transport
protocol=udp
bind=0.0.0.0:5060
PJSIP
fi

uci -q set asterisk.general.enabled='1'
uci -q commit asterisk

/etc/init.d/asterisk enable
/etc/init.d/asterisk restart

for _i in 1 2 3 4 5 6; do
	[ -S /var/run/asterisk/asterisk.ctl ] && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Asterisk 20 IP-PBX ===
SIP Port : 5060/udp, 5060/tcp
RTP Ports: 10000-20000/udp
Config   : /etc/asterisk/ (pjsip.conf, extensions.conf)
CLI      : asterisk -rvvv
INFO
cat /root/PA200_APP_INFO.txt
