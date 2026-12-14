#!/bin/sh
# PA-200 Community Script: Telegraf Telemetry & Metrics Agent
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
opkg install telegraf-full

pa200_bind_file /etc/telegraf.conf telegraf.conf
if [ ! -f /etc/telegraf.conf ]; then
	cat > /etc/telegraf.conf <<'CONF'
[agent]
  interval = "5s"
  round_interval = true
  metric_batch_size = 1000
  metric_buffer_limit = 10000
  flush_interval = "5s"
  hostname = "pa200-telegraf"

[[inputs.cpu]]
  percpu = true
  totalcpu = true

[[inputs.mem]]

[[inputs.disk]]
  ignore_fs = ["tmpfs", "devtmpfs", "devfs", "overlay"]

[[inputs.net]]

[[inputs.system]]

[[outputs.prometheus_client]]
  listen = ":9273"
  path = "/metrics"
CONF
fi

/etc/init.d/telegraf enable
/etc/init.d/telegraf restart

for _i in $(seq 1 12); do
	netstat -tln 2>/dev/null | grep -q ":9273" && break
	sleep 1
done
sleep 6

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Telegraf Telemetry Agent ===
Metrics HTTP : http://<container-ip>:9273/metrics (Prometheus endpoint)
Config       : /etc/telegraf.conf
NOTE: Add [[outputs.influxdb_v2]] in /etc/telegraf.conf to push to InfluxDB.
INFO
cat /root/PA200_APP_INFO.txt
