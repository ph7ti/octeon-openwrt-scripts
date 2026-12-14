#!/bin/sh
# PA-200 Community Script: OpenLDAP Directory Server (LDAP/LDAPS)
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
opkg install openldap-server openldap-utils openssl-util

mkdir -p /var/openldap-data /etc/openldap/ssl /var/run
pa200_bind_persist /etc/openldap openldap-config
[ -n "$PERSIST_DIR" ] && mkdir -p "${PERSIST_DIR}/openldap-data"
if [ ! -f /etc/openldap/ssl/ldap.crt ] || [ ! -f /etc/openldap/ssl/ldap.key ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=ldap.pa200.local" \
		-keyout /etc/openldap/ssl/ldap.key \
		-out /etc/openldap/ssl/ldap.crt
	chmod 600 /etc/openldap/ssl/ldap.key
fi

if [ ! -f /etc/openldap/slapd.conf ]; then
	cat > /etc/openldap/slapd.conf <<'CONF'
include		/etc/openldap/schema/core.schema
include		/etc/openldap/schema/cosine.schema
include		/etc/openldap/schema/inetorgperson.schema
pidfile		/var/run/slapd.pid
argsfile	/var/run/slapd.args

TLSCertificateFile	/etc/openldap/ssl/ldap.crt
TLSCertificateKeyFile	/etc/openldap/ssl/ldap.key

modulepath	/usr/lib/openldap
moduleload	back_mdb.la

database	config
database	mdb
maxsize		16777216
suffix		"dc=pa200,dc=local"
rootdn		"cn=admin,dc=pa200,dc=local"
rootpw		pa200ldap
directory	/var/openldap-data
index		objectClass	eq
database	monitor
CONF
fi
chmod 600 /etc/openldap/slapd.conf

# Allow LAN access in addition to localhost and LDAPS
sed -i 's|ldap://localhost/|ldap:///|' /etc/init.d/ldap 2>/dev/null || true

[ -n "$PERSIST_DIR" ] && sed -i "s|directory[[:space:]]*/var/openldap-data|directory\t${PERSIST_DIR}/openldap-data|" /etc/openldap/slapd.conf 2>/dev/null || true
/etc/init.d/ldap enable
/etc/init.d/ldap restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":389" && break
	sleep 1
done

cat > /tmp/base.ldif <<'LDIF'
dn: dc=pa200,dc=local
objectClass: top
objectClass: dcObject
objectClass: organization
o: PA200 Homelab
dc: pa200

dn: ou=People,dc=pa200,dc=local
objectClass: organizationalUnit
ou: People

dn: ou=Groups,dc=pa200,dc=local
objectClass: organizationalUnit
ou: Groups
LDIF
ldapadd -x -H ldap://127.0.0.1 -D "cn=admin,dc=pa200,dc=local" -w pa200ldap -f /tmp/base.ldif || true
rm -f /tmp/base.ldif

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OpenLDAP Server ===
Ports   : 389/tcp (LDAP), 636/tcp (LDAPS)
Base DN : dc=pa200,dc=local
Bind DN : cn=admin,dc=pa200,dc=local
Password: pa200ldap (change rootpw in /etc/openldap/slapd.conf!)
Data Dir: /var/openldap-data
Test CLI: ldapsearch -x -H ldap://127.0.0.1 -b dc=pa200,dc=local
INFO
cat /root/PA200_APP_INFO.txt
