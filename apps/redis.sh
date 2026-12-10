#!/bin/sh
# PA-200 Community Script: Redis 6 Server
set -eu
opkg update
opkg install redis-server redis-cli

DATA_ROOT="/srv"
[ -n "${PA200_DATA_DIR:-}" ] && [ -d "${PA200_DATA_DIR}" ] && DATA_ROOT="${PA200_DATA_DIR}"
REDIS_DIR="${DATA_ROOT}/redis"
mkdir -p "$REDIS_DIR"
sed -i 's/^bind .*/bind 0.0.0.0/' /etc/redis.conf 2>/dev/null || true
sed -i 's/^protected-mode yes/protected-mode no/' /etc/redis.conf 2>/dev/null || true
sed -i "s|^dir .*|dir ${REDIS_DIR}|" /etc/redis.conf 2>/dev/null || true

/etc/init.d/redis enable
/etc/init.d/redis restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Redis 6 ===
Port     : 6379
Data Dir : /srv/redis
Test     : redis-cli ping
NOTE: Set 'requirepass' in /etc/redis.conf if exposed beyond a trusted LAN.
INFO
cat /root/PA200_APP_INFO.txt
