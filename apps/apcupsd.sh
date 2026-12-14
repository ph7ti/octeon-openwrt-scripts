#!/bin/sh
# PA-200 Community Script: apcupsd APC UPS Network Daemon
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
opkg install apcupsd

mkdir -p /var/lock /var/log /var/run

_SEED_APCUPSD=1
[ -n "$PERSIST_DIR" ] && [ -f "${PERSIST_DIR}/apcupsd-config/apcupsd.conf" ] && _SEED_APCUPSD=0
pa200_bind_persist /etc/apcupsd apcupsd-config
if [ "$_SEED_APCUPSD" = "1" ]; then
sed -i 's|^UPSCABLE .*|UPSCABLE simple|' /etc/apcupsd/apcupsd.conf
sed -i 's|^UPSTYPE .*|UPSTYPE dumb|' /etc/apcupsd/apcupsd.conf
sed -i 's|^DEVICE .*|DEVICE /dev/null|' /etc/apcupsd/apcupsd.conf
sed -i 's|^NISIP .*|NISIP 0.0.0.0|' /etc/apcupsd/apcupsd.conf
sed -i 's|^NISPORT .*|NISPORT 3551|' /etc/apcupsd/apcupsd.conf
fi

/etc/init.d/apcupsd enable
/etc/init.d/apcupsd restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":3551" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== apcupsd APC UPS Server ===
NIS Port : 3551/tcp (0.0.0.0)
Config   : /etc/apcupsd/apcupsd.conf (preconfigured in 'dumb' mode; switch UPSTYPE to 'usb' or 'pcnet' for hardware UPS)
Status   : apcaccess status 127.0.0.1:3551
INFO
cat /root/PA200_APP_INFO.txt
