#!/bin/sh
# PA-200 Community Script: Prometheus Blackbox Exporter (Official mips64 binary)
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

mkdir -p /usr/local/bin /etc/blackbox_exporter /tmp/bb_dl
pa200_bind_persist /etc/blackbox_exporter blackbox-config
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/prometheus/blackbox_exporter/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
VER="${TAG#v}"
case "$VER" in
	[0-9]*) TAR_URL="https://github.com/prometheus/blackbox_exporter/releases/download/${TAG}/blackbox_exporter-${VER}.linux-mips64.tar.gz" ;;
	*) TAR_URL="https://github.com/prometheus/blackbox_exporter/releases/download/v0.30.0/blackbox_exporter-0.30.0.linux-mips64.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/blackbox.tar.gz
tar -xzf /tmp/blackbox.tar.gz -C /tmp/bb_dl --strip-components=1
mv /tmp/bb_dl/blackbox_exporter /usr/local/bin/blackbox_exporter
chmod +x /usr/local/bin/blackbox_exporter
rm -rf /tmp/blackbox.tar.gz /tmp/bb_dl

if [ ! -f /etc/blackbox_exporter/blackbox.yml ]; then
	cat > /etc/blackbox_exporter/blackbox.yml <<'YAML'
modules:
  http_2xx:
    prober: http
    timeout: 5s
  tcp_connect:
    prober: tcp
  icmp:
    prober: icmp
  dns_udp:
    prober: dns
    dns:
      query_name: "example.com"
YAML
fi

cat > /etc/init.d/blackbox_exporter <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/blackbox_exporter \
		--config.file=/etc/blackbox_exporter/blackbox.yml \
		--web.listen-address=:9115
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/blackbox_exporter
/etc/init.d/blackbox_exporter enable
/etc/init.d/blackbox_exporter restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":9115" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Prometheus Blackbox Exporter ===
Web UI   : http://<container-ip>:9115/
Metrics  : http://<container-ip>:9115/metrics
Config   : /etc/blackbox_exporter/blackbox.yml
INFO
cat /root/PA200_APP_INFO.txt
