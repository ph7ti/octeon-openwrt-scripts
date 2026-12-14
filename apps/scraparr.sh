#!/bin/sh
# PA-200 Community Script: Scraparr (*arr Prometheus Metrics Exporter, Python 3.11)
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
PKGS="python3 python3-pip python3-requests python3-yaml curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/scraparr /scraparr/config
pa200_bind_persist /scraparr/config scraparr-config
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/thecfu/scraparr/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|V*|[0-9]*) TAR_URL="https://github.com/thecfu/scraparr/archive/refs/tags/${TAG}.tar.gz" ;;
	*) TAR_URL="https://github.com/thecfu/scraparr/archive/refs/heads/master.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/scraparr.tar.gz
tar -xzf /tmp/scraparr.tar.gz -C /opt/scraparr --strip-components=1
rm -f /tmp/scraparr.tar.gz

pip3 install --no-cache-dir --break-system-packages --only-binary :all: \
	-r /opt/scraparr/src/scraparr/requirements.txt

# Provide valid starter target so HTTP /metrics starts listening on :7100 immediately
if [ ! -f /scraparr/config/config.yaml ]; then
	cat > /scraparr/config/config.yaml <<'YAML'
general:
  port: 7100
  log_level: INFO

sonarr:
  - url: http://127.0.0.1:8989
    api_key: replace-with-sonarr-api-key
    alias: sonarr-local
YAML
fi

cat > /etc/init.d/scraparr <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /usr/bin/python3 -m scraparr.scraparr
	procd_set_param env PYTHONPATH=/opt/scraparr/src
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/scraparr
/etc/init.d/scraparr enable
/etc/init.d/scraparr restart

for _i in 1 2 3 4 5 6 7 8 9 10; do
	netstat -tln 2>/dev/null | grep -q ":7100" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Scraparr (*arr Prometheus Exporter) ===
Metrics  : http://<container-ip>:7100/metrics
Config   : /scraparr/config/config.yaml
Ref Ex   : /opt/scraparr/config.yaml
INFO
cat /root/PA200_APP_INFO.txt
