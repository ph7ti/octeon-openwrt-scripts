#!/bin/sh
# PA-200 Community Script: Prometheus Alertmanager (Official mips64 binary)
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

mkdir -p /usr/local/bin /etc/alertmanager /srv/alertmanager /tmp/am_dl
pa200_bind_persist /etc/alertmanager alertmanager-config
pa200_bind_persist /srv/alertmanager alertmanager-data
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/prometheus/alertmanager/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
VER="${TAG#v}"
case "$VER" in
	[0-9]*) TAR_URL="https://github.com/prometheus/alertmanager/releases/download/${TAG}/alertmanager-${VER}.linux-mips64.tar.gz" ;;
	*) TAR_URL="https://github.com/prometheus/alertmanager/releases/download/v0.35.1/alertmanager-0.35.1.linux-mips64.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/alertmanager.tar.gz
tar -xzf /tmp/alertmanager.tar.gz -C /tmp/am_dl --strip-components=1
mv /tmp/am_dl/alertmanager /usr/local/bin/alertmanager
mv /tmp/am_dl/amtool /usr/local/bin/amtool
chmod +x /usr/local/bin/alertmanager /usr/local/bin/amtool
rm -rf /tmp/alertmanager.tar.gz /tmp/am_dl

if [ ! -f /etc/alertmanager/alertmanager.yml ]; then
	cat > /etc/alertmanager/alertmanager.yml <<'YAML'
route:
  group_by: ['alertname']
  group_wait: 30s
  group_interval: 5m
  repeat_interval: 1h
  receiver: 'default'

receivers:
  - name: 'default'
YAML
fi

cat > /etc/init.d/alertmanager <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/local/bin/alertmanager \
		--config.file=/etc/alertmanager/alertmanager.yml \
		--storage.path=/srv/alertmanager \
		--web.listen-address=0.0.0.0:9093
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/alertmanager
/etc/init.d/alertmanager enable
/etc/init.d/alertmanager restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":9093" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Prometheus Alertmanager ===
Web UI   : http://<container-ip>:9093/
Config   : /etc/alertmanager/alertmanager.yml
Storage  : /srv/alertmanager
INFO
cat /root/PA200_APP_INFO.txt
