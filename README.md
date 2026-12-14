<div align="center">
  <img src="assets/logo.png" alt="octeon-openwrt-scripts logo" width="220" />
  <h1>octeon-openwrt-scripts</h1>
  <p><strong>1-Click LXC Community Scripts &amp; Self-Hosted Services for <code>mips64_octeonplus</code> on OpenWrt Lite</strong></p>
  <p>
    <a href="https://github.com/ph7ti/port_openwrt_to_pa200"><img src="https://img.shields.io/badge/Parent%20Project-PA--200%20OpenWrt-00a8e8?style=flat-square" alt="Parent Project" /></a>
    <img src="https://img.shields.io/badge/Arch-mips64__octeonplus%20(BE)-10b981?style=flat-square" alt="MIPS64 OcteonPlus" />
    <img src="https://img.shields.io/badge/Base%20OS-OpenWrt%2024.10%20Lite-0ea5e9?style=flat-square" alt="OpenWrt Lite" />
    <img src="https://img.shields.io/badge/Verified%20Apps-136-22c55e?style=flat-square" alt="Verified Apps" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
</div>

---

## About This Project

**`octeon-openwrt-scripts`** is an independent, hardware-agnostic catalog of **LXC container provisioning scripts** built to run modern self-hosted services on **Cavium OcteonPlus (`mips64_octeonplus` Big-Endian)** appliances using **OpenWrt Lite** as the container base OS.

### Why It Exists (Parent Project)
This catalog was born from our parent project — [**`ph7ti/port_openwrt_to_pa200`**](https://github.com/ph7ti/port_openwrt_to_pa200) — whose goal is to **repurpose retired Palo Alto PA-200 enterprise firewalls** into capable, low-power OpenWrt 24.10 homelab routers and container hosts instead of letting solid enterprise hardware become e-waste.

Because the **`mips64_octeonplus`** SoC family powers many other routers and network appliances (such as **Ubiquiti EdgeRouter Lite / Pro / ER-4 / USG**, **Cisco vEdge 1000**, **Itus Shield**, and other Cavium Octeon II/III devices), we decoupled this script catalog from the PA-200 firmware so:
1. **Firmware/kernel updates and app recipes evolve independently** — devices fetch the latest [`catalog.json`](catalog.json) and download recipes on demand without requiring a firmware reflash.
2. **Any `mips64_octeonplus` OpenWrt LXC host** can reuse these recipes out of the box.

---

## OpenWrt Lite — Custom Slim Server Base OS

Standard OpenWrt router images ship with router-oriented daemons (`uhttpd`, `dnsmasq`, `firewall4`, `odhcpd`, `rpcd`, `luci`) that conflict with container ports (`:80`, `:443`, `:53`) and waste RAM/flash.

All scripts in this repository target **OpenWrt Lite** — our auto-stripped **~2.2 MB OpenWrt 24.10 Slim Server rootfs** (`mips64_octeonplus`):
- Zero router bloat: `:53`, `:80`, and `:443` are completely free for containerized services.
- Native `opkg` package access to the official OpenWrt 24.10 `mips64_octeonplus` feeds (`PHP 8.3`, `Python 3.11`, `MariaDB 11.4`, `PostgreSQL 15`, `Nginx`, `Go` binaries, etc.).
- Includes `vi`/`vim` and `procd` service management out of the box.

---

## Credits & Inspiration — Proxmox VE Community Scripts

This project is directly inspired by and adapted from the incredible work of [**Proxmox VE Helper-Scripts (`community-scripts.org`)**](https://community-scripts.org/) ([`community-scripts/ProxmoxVE`](https://github.com/community-scripts/ProxmoxVE)).

Many recipes here adapt concepts, configurations, and application choices from `community-scripts/ProxmoxVE` for the unique constraints of **MIPS64 Big-Endian + musl libc + OpenWrt `procd` + 2 GB RAM** appliances. Full credit goes to the Proxmox VE Community Scripts maintainers and upstream open-source authors.

---

## How It Works (On-Demand Architecture)

- **Internet access required:** Hosts sync only the lightweight [`catalog.json`](catalog.json) (`~39 KB`, `< 2s`), and download the individual `apps/<app-id>.sh` script **on demand** when the user selects an app to deploy.
- **PA-200 Integration:** On PA-200 firmware `v5.2.0+`, simply open **Containers (LXC) → App Store / Scripts** in LuCI or run:
  ```sh
  pa200-app-deploy sync
  pa200-app-deploy list
  pa200-app-deploy install <app-id> --name <container> --ip dhcp
  ```
- **Standalone / Other OcteonPlus LXC Hosts:** You can run any script directly inside an OpenWrt 24.10 `mips64_octeonplus` LXC container:
  ```sh
  lxc-attach -n my-ct -- sh -c "$(curl -fsSL https://raw.githubusercontent.com/ph7ti/octeon-openwrt-scripts/main/apps/homer.sh)"
  ```

---

## Persistent Data Dir (`--data-dir` / `/data`)

All **129 stateful recipes** support the optional **Persistent Data Dir** feature (`--data-dir /srv/lxc-data/<name>` → bind-mounted at `/data` inside the container with `PA200_DATA_DIR=/data`):
- **Opt-in & non-breaking:** When `--data-dir` is omitted, recipes ignore `/data` and keep their traditional container-local paths (`/srv/...`, `/etc/...`, `/var/...`).
- **Survives destroy & reprovision:** When `--data-dir` is set, databases (`MariaDB`, `PostgreSQL`, `SQLite`, `Valkey`/`Redis`, `Prometheus`, `VictoriaMetrics`, `VictoriaLogs`), uploads, PKI/TLS keys, and user-edited configurations are stored in `/data` and linked cleanly. Reprovisioning against an existing `--data-dir` **never overwrites** pre-existing databases, secrets, `.env` files, or customized configs.
- **OpenWrt `/var` tmpfs safety:** Daemons storing state under `/var` (`ZeroTier`, `SoftEther`, `NetBird`, `OpenLDAP`, `Domoticz`, `BIND9`, `Knot DNS`, `Kea DHCP`, `vnStat`, `OwnTone`) point state directly to `/data/...` or re-bind on service startup so data survives both container reboots and full rebuilds.
- **Stateless apps (7):** `adminer`, `cyberchef`, `espconnect`, `fladder`, `it-tools`, `prometheus-exporter`, and `tor-snowflake` store no persistent runtime state.

Example deploy with persistent storage:
```sh
pa200-app-deploy install mariadb --name my-db --ip dhcp --data-dir /srv/lxc-data/my-db
```

---

## Verified Catalog (136 Apps Across 10 Categories)

Every recipe below has been **E2E-tested on real `mips64_octeonplus` hardware** (Palo Alto PA-200, Cavium Octeon II CN6320, OpenWrt 24.10):

| Category | App ID | Service | Default RAM | Ports / Web UI | Description |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Auth & Security** | `acme-ca` | acme.sh Auto TLS Client | 128M | - | Automated Let's Encrypt / ZeroSSL ACME client with 100+ DNS-01 provider plugins and cron renewal. |
| **Auth & Security** | `clamav` | ClamAV Antivirus Engine | 1024M | `3310/tcp` | Open-source antivirus daemon (clamd :3310) and freshclam signature updater for scanning NAS files and mail relays. |
| **Auth & Security** | `fail2ban` | Fail2Ban Intrusion Guard | 256M | - | Log-monitoring brute-force protection daemon (fail2ban-server + fail2ban-client) guarding SSH, Nginx, and services. |
| **Auth & Security** | `freeradius` | FreeRADIUS 3 Server | 256M | `1812/udp`, `1813/udp` | Enterprise 802.1X Wi-Fi (WPA2/WPA3-Enterprise) and VPN RADIUS AAA authentication server. |
| **Auth & Security** | `oauth2-proxy` | OAuth2-Proxy | 128M | `4180/tcp` | Reverse proxy authentication gateway adding OIDC, GitHub, Google, and Keycloak SSO in front of web apps. |
| **Auth & Security** | `openldap` | OpenLDAP Directory Server | 256M | `389/tcp`, `636/tcp` | Centralized LDAP/LDAPS enterprise identity directory pre-seeded with dc=pa200,dc=local and TLS certs. |
| **Auth & Security** | `ots` | OTS (One-Time Secret) | 128M | `8080/tcp` (Web `:8080/`) | End-to-end encrypted one-time secret and password sharing web service that burns secrets on first read. |
| **Auth & Security** | `step-ca` | Smallstep step-ca PKI | 256M | `8443/tcp` (HTTPS `:8443/health`) | Automated internal ACME & X.509 Certificate Authority issuing short-lived TLS certs to your LAN services. |
| **Automation & Scheduling** | `domoticz` | Domoticz Home Automation | 512M | `8080/tcp` (Web `:8080/`) | Lightweight C++ smart-home automation hub with MQTT, Lua/dzVents/Python rules, and full Web UI on port 8080. |
| **Automation & Scheduling** | `mosquitto` | Eclipse Mosquitto MQTT | 256M | `1883/tcp`, `9001/tcp` | Lightweight MQTT v5/v3.1.1 broker for Home Assistant, ESP32, Tasmota, Zigbee, and IoT sensors. |
| **Automation & Scheduling** | `espconnect` | ESPConnect | 128M | `80/tcp`, `443/tcp` (Web `:80/`) | Zero-install browser toolkit for ESP32 flash backup, LittleFS/NVS editing, and partition inspection via WebSerial. |
| **Automation & Scheduling** | `go2rtc` | go2rtc Camera Gateway | 256M | `1984/tcp`, `8554/tcp`, `8555/tcp`, `8555/udp` (Web `:1984/`) | Ultra-low-latency IP camera streaming gateway (RTSP, WebRTC, MSE, HLS, HomeKit, ONVIF) with zero transcode overhead. |
| **Automation & Scheduling** | `python3-box` | Python 3.11 Automation Box | 512M | `22/tcp` | Isolated Python 3.11 + pip + OpenSSH + curl environment for homelab bots, webhooks, and cron jobs. |
| **Automation & Scheduling** | `tasmoadmin` | TasmoAdmin IoT Console | 256M | `80/tcp` (Web `:80/`) | Centralized Web dashboard to discover, control, back up, and OTA-update all Tasmota ESP8266/ESP32 smart devices. |
| **DNS & Privacy** | `adguardhome` | AdGuard Home | 512M | `53/udp`, `53/tcp`, `3000/tcp`, `80/tcp` (Web `:3000/`) | Network-wide DNS ad & tracker blocker with DoH/DoT, parental controls, and real-time query log Web UI. |
| **DNS & Privacy** | `coredns` | CoreDNS | 128M | `53/udp`, `53/tcp` | Extensible plugin-driven authoritative and caching DNS server written in Go. |
| **DNS & Privacy** | `bind9` | ISC BIND 9 DNS | 256M | `53/udp`, `53/tcp`, `953/tcp` | Classic ISC BIND 9 authoritative & recursive DNS server with rndc management and DNSSEC validation. |
| **DNS & Privacy** | `knot-dns` | Knot DNS Authoritative | 256M | `53/udp`, `53/tcp` | High-performance CZ.NIC authoritative DNS server with automatic DNSSEC signing and zone control via knotc. |
| **DNS & Privacy** | `nextdns` | NextDNS Encrypted CLI | 128M | `53/udp`, `53/tcp` | Official NextDNS DNS-over-HTTPS proxy with per-MAC/subnet profile routing and LAN client telemetry. |
| **DNS & Privacy** | `powerdns` | PowerDNS Authoritative | 256M | `53/udp`, `53/tcp`, `8081/tcp` (Web `:8081/`) | Enterprise authoritative DNS server backed by SQLite3 with built-in HTTP stats dashboard and REST API. |
| **DNS & Privacy** | `pdns-recursor` | PowerDNS Recursor | 256M | `53/udp`, `53/tcp`, `8082/tcp` (Web `:8082/`) | Carrier-grade recursive DNS resolver with built-in HTTP webserver/metrics dashboard on port 8082. |
| **DNS & Privacy** | `smartdns` | SmartDNS Dual-Stack | 128M | `53/udp`, `53/tcp` | Multi-upstream DNS forwarder querying Cloudflare, Google, and Quad9 concurrently and returning the lowest-RTT IP. |
| **DNS & Privacy** | `tor-snowflake` | Tor Snowflake Proxy | 128M | - | Standalone WebRTC Tor anti-censorship volunteer bridge helping filtered users reach the Tor network. |
| **DNS & Privacy** | `unbound-dnscrypt` | Unbound + DNSCrypt-Proxy2 | 256M | `53/udp`, `53/tcp` | Dedicated recursive validating DNSSEC resolver backed by encrypted DNSCrypt / DoH upstreams. |
| **Databases** | `adminer` | Adminer DB Web Manager | 128M | `80/tcp` (Web `:80/`) | Single-file PHP 8.3 Web UI to administer remote MariaDB/MySQL, PostgreSQL, and SQLite databases. |
| **Databases** | `mariadb` | MariaDB 11.4 LTS | 1024M | `3306/tcp` | Production MariaDB 11.4 LTS MySQL-compatible database server initialized on /srv/mysql. |
| **Databases** | `memcached` | Memcached In-Memory Cache | 256M | `11211/tcp`, `11211/udp` | High-speed distributed memory object cache accelerating PHP, Python, WordPress, and web apps on port 11211. |
| **Databases** | `phpmyadmin` | phpMyAdmin Web UI | 256M | `80/tcp` (Web `:80/`) | Official full-featured MariaDB & MySQL administration Web UI supporting remote database hosts out-of-the-box. |
| **Databases** | `postgresql` | PostgreSQL 15 | 1024M | `5432/tcp` | Full PostgreSQL 15 relational database server initialized on /srv/pgsql with LAN access ready. |
| **Databases** | `redis` | Redis 6 | 512M | `6379/tcp` | Fast in-memory key-value store, cache, and pub/sub broker configured with persistence enabled. |
| **Databases** | `victoriametrics` | VictoriaMetrics TSDB | 512M | `8428/tcp` (Web `:8428/vmui/`) | High-performance, low-RAM Prometheus-compatible time-series database with built-in VMUI explorer. |
| **Files & Media** | `aria2` | Aria2 + AriaNg Web UI | 256M | `80/tcp`, `6800/tcp` (Web `:80/`) | Multi-protocol HTTP/HTTPS/FTP/BitTorrent download manager paired with the modern AriaNg HTML5 Web UI. |
| **Files & Media** | `borgbackup` | BorgBackup SSH Repository | 256M | `22/tcp` | Deduplicating, compressed, authenticated backup target using BorgBackup 1.4 over OpenSSH (/srv/borg). |
| **Files & Media** | `fladder` | Fladder (Jellyfin Web) | 128M | `80/tcp` (Web `:80/`) | Modern Flutter-built web client SPA for Jellyfin and Emby media servers served over Nginx. |
| **Files & Media** | `kubo` | IPFS Kubo Node | 512M | `5001/tcp`, `8080/tcp`, `4001/tcp`, `4001/udp` (Web `:5001/webui`) | Reference Go IPFS node exposing decentralized content-addressed HTTP gateway (:8080) and WebUI (:5001). |
| **Files & Media** | `kapowarr` | Kapowarr | 256M | `5656/tcp` (Web `:5656/`) | Automated comic & manga volume downloader and library organizer with Web UI on port 5656. |
| **Files & Media** | `lidify` | Lidify | 512M | `5000/tcp` (Web `:5000/`) | Music discovery & artist recommendation companion for Lidarr powered by Spotify/MusicBrainz APIs. |
| **Files & Media** | `medusa` | Medusa | 512M | `8081/tcp` (Web `:8081/`) | Automatic TV series library manager, episode scheduler, and Usenet/BitTorrent indexer integrator. |
| **Files & Media** | `minidlna` | MiniDLNA UPnP Media | 256M | `8200/tcp`, `1900/udp` (Web `:8200/`) | Lightweight DLNA/UPnP media streaming server for Smart TVs, PS5, and media players with status UI (:8200). |
| **Files & Media** | `minio` | MinIO S3 Storage | 1024M | `9000/tcp`, `9001/tcp` (Web `:9001/`) | S3-compatible enterprise object storage server with bucket Console Web UI (:9001) and API (:9000). |
| **Files & Media** | `mylar3` | Mylar3 | 512M | `8090/tcp` (Web `:8090/`) | Automated comic book PVR download and metadata manager supporting NZB, torrent clients, and CBZ/CBR. |
| **Files & Media** | `nextcloud` | Nextcloud | 1024M | `80/tcp` (Web `:80/`) | Complete self-hosted file sync, drive, calendar and contacts platform pre-configured with MariaDB, Redis, and PHP 8.3. |
| **Files & Media** | `openlist` | OpenList File Portal | 256M | `5244/tcp` (Web `:5244/`) | Unified web file manager & WebDAV portal (AList community fork) bridging local storage, SMB, SFTP, S3, and cloud drives. |
| **Files & Media** | `owntone` | OwnTone DAAP/AirPlay | 256M | `3689/tcp` (Web `:3689/`) | Multi-room audio & podcast server supporting AirPlay, Chromecast, Apple Remote, MPD, and Web UI (:3689). |
| **Files & Media** | `rclone` | Rclone Sync + Web UI | 256M | `5572/tcp` (Web `:5572/`) | Multi-cloud sync and backup engine (70+ providers: S3, B2, Google Drive, OneDrive) with React Web UI. |
| **Files & Media** | `restic-rest-server` | Restic REST Backup Server | 256M | `8000/tcp` (Web `:8000/metrics`) | Fast append-only HTTP REST backend for Restic encrypted backups with Prometheus metrics on port 8000. |
| **Files & Media** | `samba4` | Samba 4 SMB/CIFS NAS | 256M | `445/tcp`, `139/tcp` | Windows/macOS/Linux SMB3 file sharing server exposing /srv/share over the LAN. |
| **Files & Media** | `sftpgo` | SFTPGo File Server | 256M | `8080/tcp`, `2022/tcp`, `8090/tcp` (Web `:8080/web/admin`) | Full-featured SFTP, HTTP/S WebClient, and WebDAV file sharing server with SQLite backend and Web Admin UI. |
| **Files & Media** | `sonobarr` | Sonobarr | 512M | `5000/tcp` (Web `:5000/`) | Self-hosted Lidarr music discovery Web UI with recommendation engine and playlist matching. |
| **Files & Media** | `syncthing` | Syncthing File Sync | 512M | `8384/tcp`, `22000/tcp`, `22000/udp` (Web `:8384/`) | Continuous decentralized P2P encrypted file synchronization with LAN Web UI on port 8384. |
| **Files & Media** | `tautulli` | Tautulli | 512M | `8181/tcp` (Web `:8181/`) | Python-based web monitoring, analytics, and notifications dashboard for Plex Media Server. |
| **Files & Media** | `transmission` | Transmission Web | 512M | `9091/tcp`, `51413/tcp`, `51413/udp` (Web `:9091/transmission/web/`) | Lightweight headless BitTorrent daemon with responsive Web UI on port 9091. |
| **Files & Media** | `tvheadend` | Tvheadend IPTV & DVR | 512M | `9981/tcp`, `9982/tcp` (Web `:9981/`) | IPTV, SAT>IP, and DVB-T/C/S TV streaming server and PVR recorder with Web UI (:9981) and HTSP (:9982). |
| **Files & Media** | `upgopher` | Upgopher LAN Share | 128M | `9090/tcp` (Web `:9090/`) | Lightweight browser-based file upload and download server for instant LAN file sharing on port 9090. |
| **Files & Media** | `versitygw` | VersityGW S3 Gateway | 256M | `7070/tcp` | Ultra-fast S3 API gateway mapping directly onto local POSIX storage (/srv/versitygw-data) on port 7070. |
| **Monitoring & Alerts** | `apcupsd` | apcupsd APC UPS Daemon | 128M | `3551/tcp` | APC Back-UPS / Smart-UPS network daemon exposing NIS telemetry on TCP 3551 for LAN clients and dashboards. |
| **Monitoring & Alerts** | `apprise-api` | Apprise-API | 512M | `8000/tcp` (Web `:8000/`) | Universal push notification REST gateway supporting 90+ services (Telegram, Discord, Slack, Ntfy, Email) via Gunicorn + Nginx. |
| **Monitoring & Alerts** | `asterisk` | Asterisk 20 IP-PBX VoIP | 256M | `5060/udp`, `5060/tcp` | Full Asterisk 20 SIP/PJSIP IP-PBX telephony server with RTP media engine for homelab & corporate VoIP. |
| **Monitoring & Alerts** | `prometheus-blackbox-exporter` | Blackbox Exporter | 128M | `9115/tcp` (Web `:9115/`) | Synthetic network prober monitoring external/LAN HTTP, HTTPS TLS certs, DNS, TCP, and ICMP endpoints. |
| **Monitoring & Alerts** | `nagios` | Nagios Core 4.5 | 512M | `80/tcp` (Web `:80/nagios/`) | Classic enterprise infrastructure and host/service monitor (native mips64 Nagios Core 4.5.15 + Nagios Plugins + Lighttpd CGI). |
| **Monitoring & Alerts** | `netdata` | Netdata Real-Time Monitor | 512M | `19999/tcp` (Web `:19999/`) | Per-second interactive telemetry and real-time performance dashboard accessible on port 19999. |
| **Monitoring & Alerts** | `ntfy` | Ntfy Push Notifications | 256M | `80/tcp` (Web `:80/`) | Simple HTTP pub/sub notification server for curl scripts, cron alerts, and Android/iOS push clients. |
| **Monitoring & Alerts** | `nut-ups` | NUT UPS Monitor Server | 128M | `3493/tcp` | Network UPS Tools server (preconfigured with dummy-ups simulator; switch driver to usbhid-ups for USB UPS hardware). |
| **Monitoring & Alerts** | `pialert` | Pi.Alert LAN Scanner | 512M | `80/tcp` (Web `:80/pialert/`) | LAN ARP/ICMP device presence monitor and unknown host alert dashboard with arp-scan, fping, nmap, and Python 3. |
| **Monitoring & Alerts** | `prometheus-alertmanager` | Prometheus Alertmanager | 256M | `9093/tcp` (Web `:9093/`) | Alert deduplication, grouping, silencing, and notification router for Prometheus metrics. |
| **Monitoring & Alerts** | `prometheus-exporter` | Prometheus Node Exporter | 128M | `9100/tcp` (Web `:9100/metrics`) | Native OpenWrt Lua/uhttpd Prometheus metrics exporter (sys, hwmon, netstat) ready for Grafana scraping on :9100. |
| **Monitoring & Alerts** | `prometheus` | Prometheus Server | 512M | `9090/tcp` (Web `:9090/`) | Industry-standard time-series monitoring engine, PromQL query console, and scrape target manager. |
| **Monitoring & Alerts** | `scraparr` | Scraparr (*arr Exporter) | 256M | `7100/tcp` (Web `:7100/metrics`) | Prometheus metrics exporter for Sonarr, Radarr, Lidarr, Readarr, and Prowlarr exposing /metrics on port 7100. |
| **Monitoring & Alerts** | `telegraf` | Telegraf Metrics Agent | 256M | `9273/tcp` (Web `:9273/metrics`) | Plugin-driven telemetry collector exposing CPU/RAM/Disk/Net stats on Prometheus /metrics (:9273) or InfluxDB. |
| **Monitoring & Alerts** | `mumble` | uMurmur (Mumble VoIP) | 128M | `64738/tcp`, `64738/udp` | Low-latency encrypted Mumble voice chat server with auto-generated TLS certificate on port 64738. |
| **Monitoring & Alerts** | `victorialogs` | VictoriaLogs Server | 512M | `9428/tcp`, `5140/tcp`, `5140/udp` (Web `:9428/select/vmui/`) | Fast, compressed self-hosted log management and Syslog/JSON collector with built-in VMUI query dashboard. |
| **Monitoring & Alerts** | `vnstat` | vnStat 2 Bandwidth Monitor | 128M | - | Persistent SQLite hourly/daily/monthly network traffic & bandwidth logger with CLI and JSON export. |
| **Productivity & Tools** | `baikal` | Baikal CalDAV/CardDAV | 256M | `80/tcp` (Web `:80/admin/`) | Lightweight SabreDAV CalDAV & CardDAV server (PHP 8.3 + SQLite) with web admin console for Apple/Android sync. |
| **Productivity & Tools** | `cinny` | Cinny (Matrix Web) | 128M | `80/tcp` (Web `:80/`) | Minimalist, fast and sleek Matrix web client SPA served directly via Nginx (connects to any Matrix homeserver). |
| **Productivity & Tools** | `cyberchef` | CyberChef (GCHQ) | 128M | `80/tcp` (Web `:80/`) | Offline GCHQ Cyber Swiss Army Knife for crypto, TLS/ASN.1, CIDR/IP, regex, Base64, hex, and log analysis. |
| **Productivity & Tools** | `dokuwiki` | DokuWiki | 256M | `80/tcp` (Web `:80/install.php`) | Zero-database flat-file technical wiki (PHP 8.3) ideal for network documentation, topologies, and runbooks. |
| **Productivity & Tools** | `dolibarr` | Dolibarr ERP & CRM | 512M | `80/tcp` (Web `:80/`) | Complete open-source business ERP & CRM (invoicing, inventory, tickets, HR, accounting) with embedded MariaDB 11.4. |
| **Productivity & Tools** | `freshrss` | FreshRSS Aggregator | 256M | `80/tcp` (Web `:80/`) | Fast self-hosted RSS/Atom news aggregator (PHP 8.3 + SQLite) with mobile app API support. |
| **Productivity & Tools** | `glance` | Glance Dashboard | 128M | `8080/tcp` (Web `:8080/`) | Sleek YAML-configured self-hosted homelab dashboard aggregating bookmarks, RSS, DNS stats, and widgets. |
| **Productivity & Tools** | `glpi` | GLPI 12 (ITSM & Assets) | 1024M | `80/tcp` (Web `:80/`) | Enterprise IT Service Management (ITSM), ITIL helpdesk, and hardware/software CMDB asset inventory (Nginx + PHP 8.3 + MariaDB). |
| **Productivity & Tools** | `grav` | Grav Flat-File CMS | 256M | `80/tcp` (Web `:80/`) | Fast Markdown flat-file website & knowledge CMS bundled with the Grav Admin Dashboard plugin. |
| **Productivity & Tools** | `grocy` | Grocy Household ERP | 256M | `80/tcp` (Web `:80/`) | Self-hosted pantry, inventory, chore, equipment manual, and barcode/shopping-list ERP (PHP 8.3 + SQLite). |
| **Productivity & Tools** | `homer` | Homer Dashboard | 128M | `80/tcp` (Web `:80/`) | Ultra-lightweight YAML homelab startpage and dashboard to organize all PA-200 services and network devices. |
| **Productivity & Tools** | `it-tools` | IT-Tools Swiss Knife | 128M | `80/tcp` (Web `:80/`) | 80+ offline developer & network engineer tools (CIDR calculator, JWT/Bcrypt/Hash, JSON/YAML/TOML, Docker Run-to-Compose). |
| **Productivity & Tools** | `itsm-ng` | ITSM-NG | 1024M | `80/tcp` (Web `:80/`) | Open-source IT asset management and ticketing service desk pre-wired with MariaDB and PHP 8.3 FPM. |
| **Productivity & Tools** | `librespeed` | LibreSpeed Speedtest | 128M | `80/tcp` (Web `:80/`) | Zero-telemetry HTML5 speedtest server (Download, Upload, Ping, Jitter) ideal for testing LAN/Wi-Fi/VPN throughput. |
| **Productivity & Tools** | `limesurvey` | LimeSurvey | 512M | `80/tcp` (Web `:80/index.php/installer`) | Self-hosted statistical survey and online form builder backed by MariaDB 11.4 and PHP 8.3 FPM. |
| **Productivity & Tools** | `linkstack` | LinkStack | 256M | `80/tcp` (Web `:80/`) | Open-source self-hosted Linktree alternative and personal bio link hub running on Nginx + PHP 8.3 + SQLite. |
| **Productivity & Tools** | `miniflux` | Miniflux RSS + PostgreSQL | 512M | `8080/tcp` (Web `:8080/`) | Minimalist, blazing-fast Go RSS reader backed by embedded PostgreSQL 15 with Fever & Google Reader mobile APIs. |
| **Productivity & Tools** | `privatebin` | PrivateBin | 256M | `80/tcp` (Web `:80/`) | Zero-knowledge encrypted pastebin (AES-256 client-side) for safely sharing passwords, configs, and logs. |
| **Productivity & Tools** | `radicale` | Radicale 3 (CalDAV/CardDAV) | 256M | `5232/tcp` (Web `:5232/`) | Private self-hosted CalDAV & CardDAV calendar/contacts server for iOS, Android, macOS, and Thunderbird. |
| **Productivity & Tools** | `roundcube` | Roundcube Webmail | 256M | `80/tcp` (Web `:80/`) | Modern browser IMAP/SMTP webmail client (PHP 8.3 + SQLite) with MIME viewer, contacts, and Sieve filters. |
| **Productivity & Tools** | `rss-bridge` | RSS-Bridge Generator | 128M | `80/tcp` (Web `:80/`) | Generates clean RSS/Atom feeds for 400+ websites that do not provide native feeds (pairs with FreshRSS/Miniflux). |
| **Productivity & Tools** | `wallos` | Wallos Subscription Tracker | 256M | `80/tcp` (Web `:80/`) | Personal & household recurring subscription and expense tracker (PHP 8.3 + SQLite) with renewal alerts. |
| **Productivity & Tools** | `webtrees` | Webtrees Genealogy | 512M | `80/tcp` (Web `:80/`) | Collaborative web-based GEDCOM genealogy and family history application running on PHP 8.3 + MariaDB 11.4. |
| **Productivity & Tools** | `wordpress` | WordPress CMS + MariaDB | 512M | `80/tcp` (Web `:80/`) | Full WordPress self-hosted blog & portal running Nginx + PHP 8.3 FPM + dedicated embedded MariaDB 11.4 database. |
| **Proxy** | `caddy` | Caddy 2 Web & Proxy | 256M | `80/tcp`, `443/tcp` (Web `:80/`) | Modern zero-config web server and automatic HTTPS reverse proxy powered by Caddy 2. |
| **Proxy** | `haproxy` | HAProxy 3.0 Load Balancer | 256M | `80/tcp`, `8404/tcp` (Web `:8404/`) | Production TCP/HTTP L4/L7 reverse proxy, TLS terminator, and load balancer with live HAProxy 3.0 Stats UI (:8404). |
| **Proxy** | `hev-socks5-server` | hev-socks5-server | 128M | `1080/tcp`, `1080/udp` | Ultra-lightweight epoll C SOCKS5 TCP/UDP proxy consuming under 5 MB RAM. |
| **Proxy** | `sing-box` | sing-box Universal Proxy | 256M | `1080/tcp`, `9090/tcp` | Universal multiprotocol proxy core (VLESS, VMess, Trojan, Shadowsocks, Hysteria2, TUN) with Clash API (:9090). |
| **Proxy** | `squid-proxy` | Squid Caching Proxy | 512M | `3128/tcp` | Enterprise HTTP/HTTPS caching and ACL filtering forward proxy pre-configured for LAN subnets. |
| **Proxy** | `tinyproxy` | Tinyproxy HTTP/HTTPS | 128M | `8888/tcp` | Minimal HTTP/HTTPS forward proxy daemon for RFC1918 homelab subnets on port 8888. |
| **Proxy** | `tor-privoxy` | Tor + Privoxy Gateway | 256M | `8118/tcp`, `9050/tcp` | Isolated Tor anonymity router exposing LAN SOCKS5 (:9050) and HTTP proxy via Privoxy (:8118). |
| **Proxy** | `traefik` | Traefik 3 Edge Router | 256M | `80/tcp`, `443/tcp`, `8080/tcp` (Web `:8080/dashboard/`) | Dynamic cloud-edge HTTP/TCP reverse proxy and load balancer with live dashboard on port 8080. |
| **Proxy** | `xray-core` | Xray-core Proxy Platform | 256M | `1080/tcp`, `1081/tcp` | Project X VLESS/XTLS/Reality multiprotocol proxy exposing mixed SOCKS5 (:1080) and HTTP (:1081) listeners. |
| **VPN & Network** | `chrony` | Chrony Stratum NTP Server | 128M | `123/udp` | Ultra-accurate LAN NTP time server and NTS client serving RFC1918 subnets over UDP 123. |
| **VPN & Network** | `cloudflared` | Cloudflare Tunnel | 256M | - | Zero-Trust Cloudflare Tunnel daemon to securely publish internal LAN services without opening WAN ports. |
| **VPN & Network** | `cloudflare-ddns` | Cloudflare-DDNS (Go) | 128M | - | Ultra-lightweight Favonia Cloudflare Dynamic DNS updater supporting IPv4/IPv6 and proxied records. |
| **VPN & Network** | `ddns-client` | DDNS Client (OpenWrt) | 128M | - | Native OpenWrt ddns-scripts Dynamic DNS updater supporting Cloudflare, DuckDNS, No-IP, Porkbun, GoDaddy, and RFC2136. |
| **VPN & Network** | `ddns-updater` | DDNS-Updater Web UI | 128M | `8000/tcp` (Web `:8000/`) | Multi-provider Dynamic DNS updater daemon (Cloudflare, DuckDNS, GoDaddy, Namecheap, Porkbun) with Web UI. |
| **VPN & Network** | `frp` | FRP Fast Reverse Proxy | 128M | `7000/tcp`, `7500/tcp` (Web `:7500/`) | High-performance NAT traversal and reverse tunnel server (frps :7000) with built-in Web Dashboard (:7500). |
| **VPN & Network** | `gluetun` | Gluetun VPN Gateway | 256M | `8888/tcp`, `8388/tcp`, `8000/tcp` | Swiss-army VPN client container exposing HTTP/Shadowsocks proxy gateways over WireGuard or OpenVPN. |
| **VPN & Network** | `kea-dhcp` | ISC Kea DHCP4 + REST API | 256M | `67/udp`, `8000/tcp` | Modern ISC Kea DHCPv4 server and HTTP Control Agent API (safely bound to loopback until configured for LAN). |
| **VPN & Network** | `keepalived` | Keepalived VRRP HA | 128M | - | VRRP High-Availability virtual IP failover and health-checker for redundant gateways and proxies. |
| **VPN & Network** | `netbird` | NetBird Zero-Trust VPN | 256M | `51820/udp` | Open-source WireGuard Zero-Trust mesh VPN peer — run 'netbird up --setup-key <KEY>' in Console. |
| **VPN & Network** | `newt` | Newt (Pangolin Tunnel) | 128M | - | Userspace WireGuard reverse tunnel client connecting internal homelab services to a Pangolin edge node. |
| **VPN & Network** | `ocserv` | OpenConnect SSL-VPN (ocserv) | 256M | `4443/tcp`, `4443/udp` | Cisco AnyConnect-compatible SSL/DTLS VPN server over TCP/UDP 4443 for Windows, macOS, iOS, and Linux clients. |
| **VPN & Network** | `softether` | SoftEther VPN 5 Server | 256M | `443/tcp`, `992/tcp`, `1194/udp`, `5555/tcp` | Multi-protocol enterprise VPN server supporting SSL-VPN, OpenVPN, L2TP/IPsec, SSTP, and EtherIP bridges. |
| **VPN & Network** | `tailscale` | Tailscale Mesh Node | 256M | `41641/udp` | Isolated WireGuard-based Tailscale subnet router / exit node — run 'tailscale up' in Console. |
| **VPN & Network** | `wireguard` | WireGuard Concentrator | 128M | `51820/udp` | Isolated kernel-space WireGuard VPN server on wg0 with auto-generated keys, client1.conf, and ANSI QR code. |
| **VPN & Network** | `zerotier-one` | ZeroTier One SD-WAN | 256M | `9993/udp` | ZeroTier Layer-2 software-defined mesh VPN node with isolated /dev/net/tun virtual switch. |
| **Web & Dev** | `git-server` | Git Server (SSH + HTTP) | 256M | `22/tcp` | Lightweight self-hosted Git repository server over OpenSSH with /srv/git initialized and ready. |
| **Web & Dev** | `goatcounter` | GoatCounter Analytics | 256M | `8080/tcp` (Web `:8080/`) | Lightweight, cookie-free, privacy-respecting web traffic analytics backed by embedded SQLite. |
| **Web & Dev** | `matomo` | Matomo Analytics | 1024M | `80/tcp` (Web `:80/`) | GDPR-compliant privacy-first Google Analytics alternative powered by Nginx, PHP 8.3 FPM, and MariaDB 11.4. |
| **Web & Dev** | `nginx-php8` | Nginx + PHP 8.3 (LEMP) | 512M | `80/tcp`, `443/tcp` (Web `:80/`) | High-performance Nginx SSL web server with PHP 8.3 FPM, SQLite/PDO, cURL, mbstring, and OPcache. |
| **Web & Dev** | `nginx-ui` | Nginx-UI Console | 256M | `9000/tcp`, `80/tcp`, `443/tcp` (Web `:9000/`) | Modern web management dashboard for Nginx vhosts, TLS certificates, live logs, and reverse proxy rules. |
| **Web & Dev** | `typecho` | Typecho Blog | 256M | `80/tcp` (Web `:80/`) | Ultra-lightweight Markdown PHP 8.3 blogging engine pre-installed with SQLite3 and Nginx. |
| **Databases** | `valkey` | Valkey | 256M | `6379/tcp` (Web `:6379/`) | High-performance open-source in-memory key-value datastore (Redis fork) cross-compiled natively for MIPS64 with RDB/AOF persistence. |
| **Files & Media** | `nzbget` | NZBGet | 256M | `6789/tcp` (Web `:6789/`) | Lightweight C++ Usenet NZB binary downloader cross-compiled for MIPS64 with integrated web dashboard. |
| **Monitoring & Alerts** | `owntracks-recorder` | OwnTracks Recorder | 256M | `8083/tcp` (Web `:8083/`) | Private location tracking & telemetry backend (LMDB + HTTP/MQTT) cross-compiled natively for MIPS64. |
| **Productivity & Tools** | `yourls` | YOURLS | 384M | `80/tcp` (Web `:80/admin/`) | Self-hosted URL shortener & link analytics suite running on PHP 8.3, Nginx, and MariaDB 11.4. |
| **Web & Dev** | `joomla` | Joomla 6 CMS | 384M | `80/tcp` (Web `:80/`) | Full-featured extensible PHP 8.3 Content Management System backed by Nginx and MariaDB 11.4. |
| **Productivity & Tools** | `organizr` | Organizr v2 | 256M | `80/tcp` (Web `:80/`) | Unified homelab web portal & service dashboard on PHP 8.3, Nginx, and SQLite. |
| **Productivity & Tools** | `freescout` | FreeScout Help Desk | 384M | `80/tcp` (Web `:80/`) | Self-hosted PHP 8.3 help desk & shared email inbox (Help Scout alternative) with Nginx, cron scheduler, and MariaDB 11.4. |
| **Productivity & Tools** | `cypht` | Cypht Webmail | 384M | `80/tcp` (Web `:80/`) | Lightweight unified IMAP/SMTP webmail & RSS reader running on PHP 8.3, Nginx, and MariaDB 11.4. |
| **Productivity & Tools** | `leantime` | Leantime | 384M | `80/tcp` (Web `:80/`) | Open-source project management, Kanban & strategy platform on PHP 8.3, Nginx, and MariaDB 11.4. |

### Wave 5 & Wave N Compatibility Notes

- **Wave 5 Verified (32 apps):** 24 Go `mips64` apps (4 official upstream `linux-mips64` releases + 20 `mips64` cross-compiled binaries hosted in [`bins-wave5`](https://github.com/ph7ti/octeon-openwrt-scripts/releases/tag/bins-wave5)) and 8 pure-Python 3.11 apps (`apprise-api`, `kapowarr`, `lidify`, `medusa`, `mylar3`, `scraparr`, `sonobarr`, `tautulli`).
- **Wave N Batch 1 Verified (9 apps — Track N1 OpenWrt Lite Hybrid):**
  - **Native `mips64_octeonplus` musl C/C++ cross-compilations** hosted in [`bins-waveN`](https://github.com/ph7ti/octeon-openwrt-scripts/releases/tag/bins-waveN): `valkey` (`9.2.2`), `nzbget` (`26.3`), and `owntracks-recorder` (`1.0.7` with LMDB).
  - **PHP 8.3 + Nginx / MariaDB 11.4 / SQLite** prebuilt releases with native `--data-dir` (`/data`) persistence: `yourls`, `joomla`, `organizr`, `freescout`, `cypht`, and `leantime`.
- **Wave N Tier 2 Roadmap — Gentoo `mips3_n64` (`--distro gentoo`):**
  - Applications requiring **PHP ≥8.4**, **Ruby**, **Rust/maturin Python wheels** (`calibreweb`, `anki-sync-server`, `deluge`, `sabnzbd`, `beaverhabits`, `certmate`, `lazylibrarian`, `notediscovery`, `pyload`, `yamtrack`), or heavyweight multi-runtime stacks (`2fauth`, `bookstack`, `firefly`, `freshrss`, `ghost`, `gitlab`, `homebox`, `invoiceninja`, `kimai`, `koel`, `lychee`, `mastodon`, `netbox`, `nextcloudpi`, `openwebui`, `osticket`, `snipeit`, `zabbix`) are queued for **Tier 2 (`stage3-mips3_n64-openrc`)** compilation recipes.
  - **Firmware Prerequisite (`pa200-lxc-provision`):** Gentoo's autobuild index (`distfiles.gentoo.org/releases/mips/autobuilds/latest-stage3-mips3_n64-openrc.txt`) now publishes timestamped paths (`YYYYMMDDTHHMMSSZ/stage3-mips3_n64-openrc-*.tar.xz`, `~263 MB`) and omits high-level web stacks from `binpackages/23.0/mips3_n64/`. Firmware `pa200-lxc-provision` must match `[^ ]*stage3-mips3_n64-openrc-[^ ]*\.tar\.xz` from `latest-stage3-mips3_n64-openrc.txt` instead of `current-stage3-mips3_n64-openrc/^stage3-` before native `--distro gentoo` provisioning is enabled out of the box.

---

## Contributing New Recipes

1. Create an executable POSIX `sh` script at `apps/<app-id>.sh` that installs/configures the service inside an OpenWrt 24.10 Lite container (with optional `PA200_DATA_DIR` / `/data` support) and writes `/root/PA200_APP_INFO.txt`.
2. Add the app metadata entry to [`catalog.json`](catalog.json).
3. Validate syntax (`sh -n apps/<app-id>.sh`) and test live on `mips64_octeonplus` hardware.
4. Open a Pull Request!
