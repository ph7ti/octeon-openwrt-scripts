#!/bin/sh
# PA-200 Community Script: Prometheus Server (Official mips64 binary)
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
opkg update || { sleep 3; opkg update; }
PKGS="curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /etc/prometheus /srv/prometheus /tmp/prom_dl
pa200_bind_persist /etc/prometheus prometheus-config
pa200_bind_persist /srv/prometheus prometheus-tsdb
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/prometheus/prometheus/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
VER="${TAG#v}"
case "$VER" in
	[0-9]*) TAR_URL="https://github.com/prometheus/prometheus/releases/download/${TAG}/prometheus-${VER}.linux-mips64.tar.gz" ;;
	*) TAR_URL="https://github.com/prometheus/prometheus/releases/download/v3.16.0/prometheus-3.16.0.linux-mips64.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/prometheus.tar.gz
tar -xzf /tmp/prometheus.tar.gz -C /tmp/prom_dl --strip-components=1
mv /tmp/prom_dl/prometheus /usr/local/bin/prometheus
mv /tmp/prom_dl/promtool /usr/local/bin/promtool
chmod +x /usr/local/bin/prometheus /usr/local/bin/promtool
rm -rf /tmp/prometheus.tar.gz /tmp/prom_dl

if [ ! -f /etc/prometheus/prometheus.yml ]; then
	cat > /etc/prometheus/prometheus.yml <<'YAML'
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: "prometheus"
    static_configs:
      - targets: ["localhost:9090"]
YAML
fi

cat > /etc/init.d/prometheus <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/prometheus \
		--config.file=/etc/prometheus/prometheus.yml \
		--storage.tsdb.path=/srv/prometheus \
		--web.listen-address=0.0.0.0:9090
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/prometheus
/etc/init.d/prometheus enable
/etc/init.d/prometheus restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":9090" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Prometheus Monitoring & TSDB ===
Web UI   : http://<container-ip>:9090/
Config   : /etc/prometheus/prometheus.yml
TSDB Dir : /srv/prometheus
INFO
cat /root/PA200_APP_INFO.txt
