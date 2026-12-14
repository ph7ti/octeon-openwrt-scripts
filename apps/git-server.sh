#!/bin/sh
# PA-200 Community Script: Self-Hosted Git Server over OpenSSH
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
opkg install git git-http openssh-server

pa200_bind_persist /srv/git git
pa200_bind_persist /root/.ssh ssh
mkdir -p /srv/git /root/.ssh
[ -d /srv/git/sample.git ] || git init --bare /srv/git/sample.git

sed -i 's/^#PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config 2>/dev/null || true
/etc/init.d/dropbear stop 2>/dev/null || true
/etc/init.d/dropbear disable 2>/dev/null || true
/etc/init.d/sshd enable
/etc/init.d/sshd restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Self-Hosted Git Server ===
Repos Directory : /srv/git/
Sample Repo     : git clone ssh://root@<container-ip>/srv/git/sample.git
Create New Repo : git init --bare /srv/git/myproject.git
NOTE: Set a root password ('passwd') or add your SSH key to /root/.ssh/authorized_keys.
INFO
cat /root/PA200_APP_INFO.txt
