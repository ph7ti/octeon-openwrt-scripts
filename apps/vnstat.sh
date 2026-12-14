#!/bin/sh
# PA-200 Community Script: vnStat 2 Network Traffic Monitor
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
opkg install vnstat2

mkdir -p /var/lib/vnstat
pa200_bind_file /etc/config/vnstat etc-config/vnstat
if [ -n "$PERSIST_DIR" ]; then
	mkdir -p "${PERSIST_DIR}/vnstat"
	if [ -f /etc/vnstat.conf ]; then
		pa200_bind_file /etc/vnstat.conf vnstat.conf
		sed -i "s|^[#;[:space:]]*DatabaseDir.*|DatabaseDir \"${PERSIST_DIR}/vnstat\"|" /etc/vnstat.conf 2>/dev/null || true
	fi
fi
if ! uci -q get vnstat.@vnstat[0].interface 2>/dev/null | grep -qw "eth0"; then
	uci -q add_list vnstat.@vnstat[0].interface='eth0'
	uci -q commit vnstat
fi

/etc/init.d/vnstat enable
/etc/init.d/vnstat restart

for _i in 1 2 3 4 5; do
	pidof vnstatd >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== vnStat 2 Network Traffic Monitor ===
Monitored : eth0 (configurable in /etc/config/vnstat)
Database  : /var/lib/vnstat/
CLI Stats : vnstat -i eth0        (summary)
            vnstat -h             (hourly)
            vnstat -d             (daily)
            vnstat --json         (JSON export)
INFO
cat /root/PA200_APP_INFO.txt
