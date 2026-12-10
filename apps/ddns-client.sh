#!/bin/sh
# PA-200 Community Script: Dynamic DNS Client (OpenWrt ddns-scripts replacing ddclient)
set -eu
opkg update
PKGS="ddns-scripts ddns-scripts-services ddns-scripts-cloudflare ddns-scripts-noip ddns-scripts-freedns ddns-scripts-porkbun ddns-scripts-godaddy ddns-scripts-digitalocean ddns-scripts-nsupdate curl ca-bundle bind-host"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /var/log/ddns /var/run/ddns
if [ ! -f /etc/config/ddns ]; then
	cat > /etc/config/ddns <<'CFG'
config ddns 'global'
	option ddns_dateformat '%F %R'
	option ddns_loglines '250'
	option upd_privateip '0'

config service 'example_ipv4'
	option service_name 'cloudflare.com-v4'
	option lookup_host 'home.example.com'
	option domain 'home@example.com'
	option username 'Bearer'
	option password 'replace-with-api-token'
	option ip_source 'web'
	option ip_url 'https://checkip.amazonaws.com/'
	option interface 'wan'
	option use_https '1'
	option cacert '/etc/ssl/certs/ca-certificates.crt'
	option enabled '0'
CFG
fi

/etc/init.d/ddns enable
/etc/init.d/ddns restart || true

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Dynamic DNS Client (OpenWrt ddns-scripts) ===
Config    : /etc/config/ddns
Providers : Cloudflare, DuckDNS, No-IP, FreeDNS, Porkbun, GoDaddy, DigitalOcean, RFC2136 nsupdate
Logs      : /var/log/ddns/
CLI Usage :
  1. Edit /etc/config/ddns (set enabled '1' and your domain/token)
  2. /etc/init.d/ddns restart
  3. Status check: /usr/lib/ddns/dynamic_dns_lucihelper.sh --help
INFO
cat /root/PA200_APP_INFO.txt
