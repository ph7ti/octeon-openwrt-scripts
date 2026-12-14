#!/bin/sh
# PA-200 Community Script: Sonobarr (AI/Music Discovery Web UI for Lidarr, Python 3.11)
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
PKGS="python3 python3-pip python3-flask python3-flask-login python3-sqlalchemy python3-gevent python3-greenlet python3-yaml python3-markupsafe python3-jinja2 python3-cffi python3-rpds-py python3-packaging python3-requests python3-cryptography python3-openssl openssl-util curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /opt/sonobarr /etc/sonobarr
pa200_bind_persist /etc/sonobarr sonobarr-config
TAG="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/Dodelidoo-Labs/sonobarr/releases/latest" 2>/dev/null | awk -F/ '{print $NF}' || true)"
case "$TAG" in
	v*|[0-9]*) TAR_URL="https://github.com/Dodelidoo-Labs/sonobarr/archive/refs/tags/${TAG}.tar.gz" ;;
	*) TAG="latest"; TAR_URL="https://github.com/Dodelidoo-Labs/sonobarr/archive/refs/heads/main.tar.gz" ;;
esac

curl -fsSL "$TAR_URL" -o /tmp/sonobarr.tar.gz
tar -xzf /tmp/sonobarr.tar.gz -C /opt/sonobarr --strip-components=1
rm -f /tmp/sonobarr.tar.gz

cat > /tmp/pa200-pip-c.txt <<'EOF'
cryptography==41.0.7
jaraco.text<4.0
pydantic<2.0
EOF

grep -viE '^(gevent|pyyaml|cryptography|greenlet|openai|thefuzz)([=~<>]|$)' /opt/sonobarr/requirements.txt > /tmp/sonobarr_req.txt
printf 'thefuzz==0.19.0\n' >> /tmp/sonobarr_req.txt
pip3 install --no-cache-dir --break-system-packages --only-binary :all: -c /tmp/pa200-pip-c.txt \
	-r /tmp/sonobarr_req.txt
rm -f /tmp/pa200-pip-c.txt /tmp/sonobarr_req.txt
sed -i 's|from flask.json import JSONEncoder|from json import JSONEncoder|g' /usr/lib/python3.11/site-packages/flasgger/*.py 2>/dev/null || true

cat > /opt/sonobarr/src/openai.py <<'PYOPENAI'
import types
import requests

class OpenAIError(Exception):
    pass

class OpenAI:
    def __init__(self, api_key=None, base_url=None, timeout=60.0, default_headers=None, **_kwargs):
        self.api_key = api_key or ""
        self.base_url = (base_url or "https://api.openai.com/v1").rstrip("/")
        self.timeout = timeout or 60.0
        self.default_headers = dict(default_headers or {})
        self.chat = types.SimpleNamespace(completions=types.SimpleNamespace(create=self._create))

    def _create(self, **payload):
        headers = {"Content-Type": "application/json", **self.default_headers}
        if self.api_key:
            headers["Authorization"] = f"Bearer {self.api_key}"
        try:
            resp = requests.post(f"{self.base_url}/chat/completions", json=payload, headers=headers, timeout=self.timeout)
            resp.raise_for_status()
            data = resp.json()
            text = data["choices"][0]["message"]["content"]
            return types.SimpleNamespace(choices=[types.SimpleNamespace(message=types.SimpleNamespace(content=text))])
        except Exception as exc:
            raise OpenAIError(str(exc)) from exc
PYOPENAI

if [ -f /opt/sonobarr/.sample-env ] && [ ! -f /etc/sonobarr/.env ]; then
	cp /opt/sonobarr/.sample-env /etc/sonobarr/.env
	SEC="$(openssl rand -hex 16)"
	ADM="$(openssl rand -hex 12)"
	sed -i "s|^secret_key=.*|secret_key=${SEC}|" /etc/sonobarr/.env
	sed -i "s|^sonobarr_superadmin_password=.*|sonobarr_superadmin_password=${ADM}|" /etc/sonobarr/.env
	sed -i 's|^sonobarr_superadmin_display_name=Super Admin$|sonobarr_superadmin_display_name="Super Admin"|' /etc/sonobarr/.env
	printf '\nrelease_version=%s\nsonobarr_config_dir=/etc/sonobarr\n' "${TAG}" >> /etc/sonobarr/.env
fi

cat > /etc/init.d/sonobarr <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	procd_open_instance
	procd_set_param command /bin/sh -c "cd /opt/sonobarr/src && set -a && [ -f /etc/sonobarr/.env ] && . /etc/sonobarr/.env && set +a && exec gunicorn Sonobarr:app -c ../gunicorn_config.py"
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/sonobarr
/etc/init.d/sonobarr enable
/etc/init.d/sonobarr restart

for _i in $(seq 1 90); do
	curl -fsS -m 3 "http://127.0.0.1:5000/" >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Sonobarr (Lidarr Discovery & Library Manager) ===
Web UI   : http://<container-ip>:5000/
Env/Cred : /etc/sonobarr/.env
INFO
cat /root/PA200_APP_INFO.txt
