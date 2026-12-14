#!/bin/sh
# PA-200 Community Script: Smallstep step-ca Private ACME & PKI CA (mips64 static Go)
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
PKGS="openssl-util curl tar gzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /usr/local/bin /etc/step-ca/certs /etc/step-ca/secrets /etc/step-ca/config /srv/step-ca/db
pa200_bind_persist /etc/step-ca step-ca-config
pa200_bind_persist /srv/step-ca/db step-ca-db
curl -fsSL "https://github.com/ph7ti/octeon-openwrt-scripts/releases/download/bins-wave5/step-ca-linux-mips64.tar.gz" -o /tmp/step-ca.tar.gz
tar -xzf /tmp/step-ca.tar.gz -C /usr/local/bin
chmod +x /usr/local/bin/step-ca
rm -f /tmp/step-ca.tar.gz

if [ ! -f /etc/step-ca/config/ca.json ]; then
	openssl ecparam -name prime256v1 -genkey -noout -out /etc/step-ca/secrets/root_ca_key
	openssl req -x509 -new -key /etc/step-ca/secrets/root_ca_key -days 3650 \
		-subj "/CN=PA200 Homelab Root CA" -out /etc/step-ca/certs/root_ca.crt
	openssl ecparam -name prime256v1 -genkey -noout -out /etc/step-ca/secrets/intermediate_ca_key
	openssl req -new -key /etc/step-ca/secrets/intermediate_ca_key \
		-subj "/CN=PA200 Homelab Intermediate CA" -out /tmp/int.csr
	cat > /tmp/int.ext <<'EXT'
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,digitalSignature,cRLSign,keyCertSign
EXT
	openssl x509 -req -in /tmp/int.csr -CA /etc/step-ca/certs/root_ca.crt -CAkey /etc/step-ca/secrets/root_ca_key \
		-CAcreateserial -out /etc/step-ca/certs/intermediate_ca.crt -days 1825 -extfile /tmp/int.ext
	rm -f /tmp/int.csr /tmp/int.ext
	chmod 600 /etc/step-ca/secrets/*

	CONT_IP="$(ip -4 addr show eth0 2>/dev/null | sed -n 's|.*inet \([0-9.]*\)/.*|\1|p' | head -n 1 || true)"
	CONT_IP="${CONT_IP:-127.0.0.1}"

	cat > /etc/step-ca/config/ca.json <<JSON
{
  "root": "/etc/step-ca/certs/root_ca.crt",
  "federatedRoots": null,
  "crt": "/etc/step-ca/certs/intermediate_ca.crt",
  "key": "/etc/step-ca/secrets/intermediate_ca_key",
  "address": ":8443",
  "dnsNames": ["localhost", "127.0.0.1", "${CONT_IP}", "ca.pa200.local"],
  "logger": {"format": "text"},
  "db": {"type": "badgerv2", "dataSource": "/srv/step-ca/db"},
  "authority": {
    "provisioners": [
      {"type": "ACME", "name": "acme"}
    ]
  },
  "tls": {
    "cipherSuites": [
      "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256",
      "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256"
    ],
    "minVersion": 1.2,
    "maxVersion": 1.3,
    "renegotiation": false
  }
}
JSON
fi

cat > /etc/init.d/step-ca <<'INIT'
#!/bin/sh /etc/rc.common
START=92
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/step-ca/db
	procd_open_instance
	procd_set_param command /usr/local/bin/step-ca /etc/step-ca/config/ca.json
	procd_set_param respawn
	procd_close_instance
}
INIT
chmod +x /etc/init.d/step-ca
/etc/init.d/step-ca enable
/etc/init.d/step-ca restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8443" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Smallstep step-ca Private ACME & PKI CA ===
Health   : https://<container-ip>:8443/health
ACME Dir : https://<container-ip>:8443/acme/acme/directory
Root CA  : /etc/step-ca/certs/root_ca.crt
Config   : /etc/step-ca/config/ca.json
INFO
cat /root/PA200_APP_INFO.txt
