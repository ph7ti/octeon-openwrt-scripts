#!/bin/sh
# PA-200 Community Script: MiniDLNA Media Streaming Server (DLNA/UPnP)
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
mkdir -p /var/etc
opkg update
opkg install minidlna || {
	sleep 3
	opkg update
	opkg install minidlna
}

if ! grep -q 'mkdir -p /var/etc' /etc/init.d/minidlna; then
	awk '{if ($0 ~ /minidlna_create_config config/) print "\tmkdir -p /var/etc"; print}' /etc/init.d/minidlna > /etc/init.d/minidlna.tmp
	mv /etc/init.d/minidlna.tmp /etc/init.d/minidlna
	chmod 755 /etc/init.d/minidlna
fi

_SEED_MINIDLNA=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/etc-config/minidlna" ] && _SEED_MINIDLNA=0
pa200_bind_persist /srv/media media
pa200_bind_persist /srv/minidlna minidlna-db
pa200_bind_file /etc/config/minidlna etc-config/minidlna
mkdir -p /srv/media/videos /srv/media/music /srv/media/pictures /srv/minidlna
if grep -q '^minidlna:' /etc/passwd 2>/dev/null; then
	chown -R minidlna:minidlna /srv/media/ /srv/minidlna/
fi

if [ "$_SEED_MINIDLNA" = "1" ] && [ -f /etc/config/minidlna ]; then
	uci -q set minidlna.config.enabled='1'
	uci -q set minidlna.config.interface='eth0'
	uci -q set minidlna.config.port='8200'
	uci -q set minidlna.config.friendly_name='PA-200 Media Server'
	uci -q set minidlna.config.db_dir='/srv/minidlna'
	uci -q delete minidlna.config.media_dir || true
	uci -q add_list minidlna.config.media_dir='/srv/media'
	uci -q commit minidlna
fi

/etc/init.d/minidlna stop >/dev/null 2>&1 || true
/etc/init.d/minidlna enable
/etc/init.d/minidlna start

for _i in 1 2 3 4 5 6 7 8; do
	netstat -tln 2>/dev/null | grep -q ":8200" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== MiniDLNA Media Server ===
Status UI : http://<container-ip>:8200/
Media Dir : /srv/media (videos, music, pictures)
Config    : /etc/config/minidlna
INFO
cat /root/PA200_APP_INFO.txt
