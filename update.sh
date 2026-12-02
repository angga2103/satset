#!/usr/bin/env bash
set -Eeuo pipefail

LOGFILE="/root/setup.log"
exec > >(tee -a "$LOGFILE") 2>&1

############################################
# TRAP ERROR
############################################
trap 'echo "[FATAL] Error di baris $LINENO. Cek $LOGFILE"; exit 1' ERR

############################################
# KONFIG LOCKED
############################################
XRAY_VERSION="25.5.16"
REPO_RAW="https://raw.githubusercontent.com/angga2103/satset/main"
CROWDSEC_AUTO_ENROLL="OFF"
IPTABLES_LIMIT_MODE="NORMAL"

export DEBIAN_FRONTEND=noninteractive

############################################
# UTIL
############################################
info(){ echo -e "\e[1;36m[INFO]\e[0m $*"; }
ok(){ echo -e "\e[1;32m[OK]\e[0m $*"; }
warn(){ echo -e "\e[1;33m[WARN]\e[0m $*"; }
die(){ echo -e "\e[1;31m[FATAL]\e[0m $*"; exit 1; }

wait_apt_lock() {
    local waited=0
    export DEBIAN_FRONTEND=noninteractive
    while fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || \
          fuser /var/lib/dpkg/lock >/dev/null 2>&1 || \
          fuser /var/lib/apt/lists/lock >/dev/null 2>&1 || \
          fuser /var/cache/apt/archives/lock >/dev/null 2>&1; do
        warn "APT sedang digunakan oleh proses lain (unattended-upgrades). Menunggu... (${waited}s)"
        sleep 3
        waited=$((waited + 3))
        if [ "$waited" -ge 45 ]; then
            warn "Melepaskan lock APT yang tertahan secara aman..."
            systemctl stop unattended-upgrades apt-daily.service apt-daily-upgrade.service 2>/dev/null || true
            killall -15 apt apt-get unattended-upgrade 2>/dev/null || true
            sleep 2
            killall -9 apt apt-get dpkg unattended-upgrade 2>/dev/null || true
            rm -f /var/lib/apt/lists/lock /var/cache/apt/archives/lock /var/lib/dpkg/lock* 2>/dev/null || true
            break
        fi
    done
    DEBIAN_FRONTEND=noninteractive dpkg --configure -a --force-confdef --force-confold 2>/dev/null || true
}

safe_stop_port_conflicts() {
    local target_ports=(80 443 8080)
    for port in "${target_ports[@]}"; do
        local pids
        pids=$(ss -lptn "sport = :$port" 2>/dev/null | grep -oP 'pid=\K[0-9]+' | sort -u)
        if [ -z "$pids" ]; then
            pids=$(lsof -t -i :"$port" -sTCP:LISTEN 2>/dev/null | sort -u || true)
        fi

        if [ -n "$pids" ]; then
            for pid in $pids; do
                local pname
                pname=$(ps -p "$pid" -o comm= 2>/dev/null || echo "unknown")
                if [[ "$pname" == *"nginx"* ]]; then
                    info "Menghentikan proses Nginx lama (PID: $pid)..."
                    kill -15 "$pid" 2>/dev/null || true
                    sleep 0.5
                    kill -9 "$pid" 2>/dev/null || true
                elif [[ "$pname" == *"apache"* ]] || [[ "$pname" == *"httpd"* ]]; then
                    warn "Terdeteksi Web Server non-Nginx ($pname, PID: $pid) di port $port. Menonaktifkan..."
                    systemctl stop apache2 2>/dev/null || systemctl stop httpd 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
                    systemctl disable apache2 2>/dev/null || true
                else
                    warn "Port $port digunakan oleh proses lain: $pname (PID: $pid)"
                fi
            done
        fi
    done
}

############################################
# VALIDASI
############################################
[[ $EUID -eq 0 ]] || die "Jalankan sebagai root"

. /etc/os-release
[[ "${ID}" == "ubuntu" || "${ID}" == "debian" ]] || die "OS tidak didukung"
[[ "$(uname -m)" == "x86_64" || "$(uname -m)" == "aarch64" || "$(uname -m)" == "arm64" ]] || die "Arsitektur tidak didukung"

############################################
# PRECHECK
############################################
info "Precheck environment"
command -v curl >/dev/null || die "curl tidak ada"
command -v wget >/dev/null || die "wget tidak ada"
ok "Precheck OK"

############################################
# PAKET DASAR
############################################
info "Install paket dasar"
if [ -f /etc/gai.conf ]; then
  sed -i 's/^#precedence ::ffff:0:0\/96  100/precedence ::ffff:0:0\/96  100/' /etc/gai.conf 2>/dev/null || true
  grep -q "^precedence ::ffff:0:0/96  100" /etc/gai.conf 2>/dev/null || echo "precedence ::ffff:0:0/96  100" >> /etc/gai.conf 2>/dev/null || true
fi
if grep -rq "cermin.rumahweb.id" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
  info "Mengganti mirror cermin.rumahweb.id ke mirror resmi"
  if grep -qi "ubuntu" /etc/os-release 2>/dev/null; then
    sed -i 's/cermin.rumahweb.id/archive.ubuntu.com/g' /etc/apt/sources.list /etc/apt/sources.list.d/* 2>/dev/null || true
    sed -i 's/archive.ubuntu.com\/ubuntu\([[:space:]]\+.*-security\)/security.ubuntu.com\/ubuntu\1/g' /etc/apt/sources.list /etc/apt/sources.list.d/* 2>/dev/null || true
  else
    sed -i 's/cermin.rumahweb.id/deb.debian.org/g' /etc/apt/sources.list /etc/apt/sources.list.d/* 2>/dev/null || true
  fi
fi
wait_apt_lock
APT_OPTS=(-y -o DPkg::Lock::Timeout=120 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold")
apt-get update -y -o DPkg::Lock::Timeout=120
apt-get install "${APT_OPTS[@]}" \
  ca-certificates gnupg lsb-release \
  curl wget jq unzip tar xz-utils \
  net-tools iproute2 \
  nginx cron \
  iptables iptables-persistent \
  fail2ban vnstat rsyslog dropbear \
  software-properties-common
apt-get install "${APT_OPTS[@]}" bind9-dnsutils 2>/dev/null || apt-get install "${APT_OPTS[@]}" dnsutils 2>/dev/null || true
apt-get install "${APT_OPTS[@]}" bsdextrautils 2>/dev/null || apt-get install "${APT_OPTS[@]}" bsdmainutils 2>/dev/null || true
apt-get install "${APT_OPTS[@]}" libcurl4-openssl-dev 2>/dev/null || true
ok "Paket dasar OK"

############################################
# STRUKTUR DIREKTORI (KOMPATIBEL REPO)
############################################
info "Menyiapkan direktori"
mkdir -p /etc/xray /var/log/xray /run/xray /var/www/html
chown root:root /etc/xray
chmod 755 /etc/xray
chown -R www-data:www-data /var/log/xray /run/xray
chmod 755 /var/log/xray /run/xray
touch /var/log/xray/access.log /var/log/xray/error.log
chmod 644 /var/log/xray/access.log /var/log/xray/error.log 2>/dev/null || true
chown www-data:www-data /var/log/xray/access.log /var/log/xray/error.log 2>/dev/null || true
mkdir -p /etc/{vmess,vless,trojan,shadowsocks,ssh,bot}
mkdir -p /etc/limit/{vmess,vless,trojan,shadowsocks,ssh}/{ip,}
mkdir -p /detail/{vmess,vless,trojan,shadowsocks,ssh}
touch /etc/ssh/.ssh.db
mkdir -p /etc/user-create /usr/local/sbin /usr/local/bin
touch /etc/xray/domain
ok "Direktori siap"

# Auto-detect and fix IPv4 in /etc/xray/ipvps (repair IPv6 corruption)
if [ ! -s /etc/xray/ipvps ] || grep -q ":" /etc/xray/ipvps 2>/dev/null; then
  info "Mendeteksi dan memperbaiki IPv4 VPS..."
  NEW_IPV4=$(curl -4 -s --max-time 3 ipv4.icanhazip.com 2>/dev/null || curl -4 -s --max-time 3 ifconfig.me 2>/dev/null || curl -4 -s --max-time 3 ipinfo.io/ip 2>/dev/null || echo "")
  if [[ "$NEW_IPV4" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "$NEW_IPV4" > /etc/xray/ipvps
    echo "$NEW_IPV4" > /root/ipvps 2>/dev/null || true
    echo "IP=$NEW_IPV4" > /var/lib/ipvps.conf 2>/dev/null || true
    ok "IPv4 berhasil diperbarui: $NEW_IPV4"
  fi
fi

############################################
# DOMAIN
############################################
EXISTING_DOMAIN=""
if [ -s /etc/xray/domain ]; then
  EXISTING_DOMAIN=$(head -n1 /etc/xray/domain | tr -d ' \t\r\n')
elif [ -s /root/domain ]; then
  EXISTING_DOMAIN=$(head -n1 /root/domain | tr -d ' \t\r\n')
fi

if [[ "$EXISTING_DOMAIN" =~ ^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]]; then
  DOMAIN="$EXISTING_DOMAIN"
  ok "Menggunakan domain tersimpan: $DOMAIN"
else
  RECOVERED_DOMAIN=$(openssl x509 -in /etc/xray/xray.crt -noout -subject 2>/dev/null | grep -oP 'CN\s*=\s*\K[^\s,]+' | grep -v 'localhost' | head -n1 || true)
  if [[ ! "$RECOVERED_DOMAIN" =~ ^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]] && [ -d /root/.acme.sh ]; then
    RECOVERED_DOMAIN=$(find /root/.acme.sh -maxdepth 1 -name "*.*" -type d 2>/dev/null | head -n1 | sed 's/.*\///; s/_ecc$//' || true)
  fi

  if [[ "$RECOVERED_DOMAIN" =~ ^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]]; then
    DOMAIN="$RECOVERED_DOMAIN"
    ok "Domain dipulihkan dari sertifikat SSL: $DOMAIN"
  else
    if [ -e /dev/tty ]; then
      read -rp "Masukkan domain (FQDN): " DOMAIN < /dev/tty || true
    else
      DOMAIN="${1:-}"
    fi
    DOMAIN=$(echo "${DOMAIN:-}" | tr -d ' \t\r\n')
    [[ "$DOMAIN" =~ ^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]] || die "Domain tidak valid: '$DOMAIN'"
  fi
fi
echo "$DOMAIN" > /etc/xray/domain
echo "$DOMAIN" > /root/domain
ok "Domain diset: $DOMAIN"

############################################
# SSL (ACME.SH RESMI)
############################################
info "Install SSL"
systemctl stop nginx || true
curl -fsSL https://get.acme.sh | sh || true
~/.acme.sh/acme.sh --set-default-ca --server letsencrypt || true
~/.acme.sh/acme.sh --issue -d "$DOMAIN" --standalone -k ec-256 || true
~/.acme.sh/acme.sh --installcert -d "$DOMAIN" \
  --fullchainpath /etc/xray/xray.crt \
  --keypath /etc/xray/xray.key --ecc || true
if [ ! -s /etc/xray/xray.crt ] || [ ! -s /etc/xray/xray.key ]; then
  warn "Sertifikat Let's Encrypt belum berhasil diterbitkan. Membuat self-signed cert sementara..."
  openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout /etc/xray/xray.key -out /etc/xray/xray.crt \
    -subj "/C=ID/ST=Jakarta/L=Jakarta/O=VPN/OU=Server/CN=$DOMAIN" >/dev/null 2>&1
fi
chown root:www-data /etc/xray/xray.key 2>/dev/null || chown root:root /etc/xray/xray.key
chmod 640 /etc/xray/xray.key
chmod 644 /etc/xray/xray.crt
chown root:root /etc/xray
chmod 755 /etc/xray
ok "SSL OK"

############################################
# XRAY CORE
############################################
info "Install Xray $XRAY_VERSION"
mkdir -p /run/xray /var/log/xray /etc/xray
chown -R www-data:www-data /run/xray /var/log/xray
chmod 755 /run/xray /var/log/xray
touch /var/log/xray/access.log /var/log/xray/error.log 2>/dev/null || true
chmod 644 /var/log/xray/access.log /var/log/xray/error.log 2>/dev/null || true
chown www-data:www-data /var/log/xray/access.log /var/log/xray/error.log 2>/dev/null || true

ARCH_DETECT=$(uname -m)
XRAY_ARCH="64"
case "$ARCH_DETECT" in
  x86_64|amd64) XRAY_ARCH="64" ;;
  aarch64|arm64) XRAY_ARCH="arm64-v8a" ;;
  armv7l|armv7) XRAY_ARCH="arm32-v7a" ;;
  *) XRAY_ARCH="64" ;;
esac

if curl -fsSL --connect-timeout 10 "https://github.com/XTLS/Xray-install/raw/main/install-release.sh" -o /tmp/xray-install.sh 2>/dev/null; then
  bash /tmp/xray-install.sh install -u www-data --version "$XRAY_VERSION" || true
  rm -f /tmp/xray-install.sh
fi

if [ ! -x /usr/local/bin/xray ]; then
  warn "Mengunduh langsung binary Xray Core v$XRAY_VERSION untuk arsitektur $ARCH_DETECT ($XRAY_ARCH)..."
  TMP_ZIP="/tmp/Xray-core.zip"
  if curl -fsSL --connect-timeout 15 -o "$TMP_ZIP" "https://github.com/XTLS/Xray-core/releases/download/v${XRAY_VERSION}/Xray-linux-${XRAY_ARCH}.zip" 2>/dev/null || \
     wget -q --timeout=15 -O "$TMP_ZIP" "https://github.com/XTLS/Xray-core/releases/download/v${XRAY_VERSION}/Xray-linux-${XRAY_ARCH}.zip"; then
    mkdir -p /tmp/xray_bin
    unzip -q -o "$TMP_ZIP" -d /tmp/xray_bin/
    mv -f /tmp/xray_bin/xray /usr/local/bin/xray
    chmod 755 /usr/local/bin/xray
    mkdir -p /usr/local/share/xray /usr/share/xray
    [ -f /tmp/xray_bin/geosite.dat ] && cp -n /tmp/xray_bin/geosite.dat /usr/local/share/xray/ 2>/dev/null || true
    [ -f /tmp/xray_bin/geoip.dat ] && cp -n /tmp/xray_bin/geoip.dat /usr/local/share/xray/ 2>/dev/null || true
    rm -rf /tmp/xray_bin "$TMP_ZIP"
  fi
fi

[ -d /usr/bin/xray ] && rm -rf /usr/bin/xray
ln -sf /usr/local/bin/xray /usr/bin/xray

# Lindungi akun pengguna: buat backup dan jangan timpa config.json jika sudah ada
if [ -f /etc/xray/config.json ]; then
  cp -f /etc/xray/config.json /etc/xray/config.json.bak 2>/dev/null || true
fi
if [ ! -s /etc/xray/config.json ]; then
  wget -q -O /etc/xray/config.json "$REPO_RAW/config/config.json"
fi
chown root:root /etc/xray/config.json 2>/dev/null || true
chmod 644 /etc/xray/config.json 2>/dev/null || true

if [ ! -f /etc/systemd/system/xray.service ]; then
cat > /etc/systemd/system/xray.service <<'EOF'
[Unit]
Description=Xray Service
Documentation=https://github.com
After=network.target nss-lookup.target
[Service]
User=www-data
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload 2>/dev/null || true
fi
mkdir -p /usr/local/share/xray /usr/share/xray
wget -q -O /usr/local/share/xray/geosite.dat "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat" 2>/dev/null || true
wget -q -O /usr/local/share/xray/geoip.dat "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat" 2>/dev/null || true
cp -f /usr/local/share/xray/geosite.dat /usr/share/xray/geosite.dat 2>/dev/null || true
cp -f /usr/local/share/xray/geoip.dat /usr/share/xray/geoip.dat 2>/dev/null || true
ok "Xray OK"

############################################
# NGINX CONFIG
############################################
info "Konfigurasi Nginx"
safe_stop_port_conflicts

# Pastikan Nginx ter-update ke patch keamanan terbaru dari distro / security repo
wait_apt_lock
apt-get update -y -o DPkg::Lock::Timeout=120
apt-get install --only-upgrade -y -o DPkg::Lock::Timeout=120 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" nginx 2>/dev/null || \
apt-get install -y -o DPkg::Lock::Timeout=120 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" nginx

# Ketahanan systemd: otomatis restart Nginx jika crash atau dimatikan mendadak
mkdir -p /etc/systemd/system/nginx.service.d
cat > /etc/systemd/system/nginx.service.d/override.conf <<'EOF'
[Service]
Restart=always
RestartSec=3s
EOF
systemctl daemon-reload 2>/dev/null || true

wget -q -O /etc/nginx/conf.d/xray.conf "$REPO_RAW/config/xray.conf"
sed -i "s/xxx/$DOMAIN/g" /etc/nginx/conf.d/xray.conf
wget -q -O /etc/nginx/nginx.conf "$REPO_RAW/config/nginx.conf"
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl restart nginx
ok "Nginx OK"

############################################
# DROPBEAR & SSH WEBSOCKET TUNNEL
############################################
info "Setup Dropbear & SSH WebSocket Tunnel"
cat > /etc/default/dropbear <<'EOF'
NO_START=0
DROPBEAR_PORT=109
DROPBEAR_EXTRA_ARGS="-p 143"
DROPBEAR_BANNER="/etc/issue.net"
DROPBEAR_RECEIVE_WINDOW=65536
EOF
cat > /etc/issue.net <<'EOF'
<font color="blue"><b>================================</b></font><br>
<font color="green"><b>   SATSET PREMIUM TUNNELING SERVER   </b></font><br>
<font color="blue"><b>================================</b></font><br>
<font color="red"><b>TERMS OF SERVICE:</b></font><br>
<font color="white"><b>- NO DDOs / SPAM / HACKING</b></font><br>
<font color="white"><b>- NO TORRENT / P2P</b></font><br>
<font color="white"><b>- MAX 2 DEVICES / MULTILOGIN</b></font><br>
<font color="blue"><b>================================</b></font>
EOF
grep -qx "/bin/false" /etc/shells 2>/dev/null || echo "/bin/false" >> /etc/shells
grep -qx "/usr/sbin/nologin" /etc/shells 2>/dev/null || echo "/usr/sbin/nologin" >> /etc/shells
mkdir -p /run/satset /etc/ssh /detail/ssh /etc/limit/ssh/ip /etc/limit/ssh
touch /etc/ssh/.ssh.db
systemctl enable dropbear >/dev/null 2>&1 || true
systemctl restart dropbear >/dev/null 2>&1 || true

wget -q -O /usr/local/bin/ws-stunnel "$REPO_RAW/files/ws-stunnel.py?v=$(date +%s)" 2>/dev/null || \
curl -fsSL -o /usr/local/bin/ws-stunnel "$REPO_RAW/files/ws-stunnel.py?v=$(date +%s)" 2>/dev/null || true
chmod +x /usr/local/bin/ws-stunnel 2>/dev/null || true
wget -q -O /etc/systemd/system/ws-stunnel.service "$REPO_RAW/files/ws-stunnel.service?v=$(date +%s)" 2>/dev/null || true
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable --now ws-stunnel >/dev/null 2>&1 || true
systemctl restart ws-stunnel >/dev/null 2>&1 || true
ok "Dropbear & SSH WS Tunnel OK"

############################################
# BADVPN UDPGW (GAMING 7100, 7200, 7300)
############################################
info "Setup BadVPN UDPGW Multi-Port"
wget -q -O /tmp/install-badvpn.sh "$REPO_RAW/files/install-badvpn.sh" || true
chmod +x /tmp/install-badvpn.sh 2>/dev/null || true
bash /tmp/install-badvpn.sh || true
rm -f /tmp/install-badvpn.sh
ok "BadVPN UDPGW OK"

############################################
# FIREWALL LIMIT
############################################
info "Firewall limit ($IPTABLES_LIMIT_MODE)"
cat >/usr/local/sbin/firewall-limit <<'EOF'
#!/usr/bin/env bash
MODE="${1:-NORMAL}"
iptables -N XRAY_LIMIT 2>/dev/null || true
iptables -F XRAY_LIMIT
iptables -A XRAY_LIMIT -m state --state ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || true
if [[ "$MODE" == "AGRESIF" ]]; then
  iptables -A XRAY_LIMIT -p tcp --syn -m limit --limit 200/s --limit-burst 400 -j RETURN
  iptables -A XRAY_LIMIT -p tcp -m connlimit --connlimit-above 500 -j DROP
else
  iptables -A XRAY_LIMIT -p tcp --syn -m limit --limit 500/s --limit-burst 1000 -j RETURN
  iptables -A XRAY_LIMIT -p tcp -m connlimit --connlimit-above 1000 -j DROP
fi
iptables -D INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || true
iptables -I INPUT 1 -m state --state ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || true
iptables -D INPUT -j XRAY_LIMIT 2>/dev/null || true
iptables -I INPUT 2 -j XRAY_LIMIT 2>/dev/null || true
EOF
chmod +x /usr/local/sbin/firewall-limit
/usr/local/sbin/firewall-limit "$IPTABLES_LIMIT_MODE"
mkdir -p /etc/iptables
iptables -I INPUT -p tcp --dport 22 -j ACCEPT 2>/dev/null || true
iptables -I INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || true
iptables-save > /etc/iptables/rules.v4 2>/dev/null || true

if [ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null)" != "1" ] && command -v ip6tables >/dev/null 2>&1 && ip6tables -L -n >/dev/null 2>&1; then
    ip6tables -I INPUT -p tcp --dport 22 -j ACCEPT 2>/dev/null || true
    ip6tables -I INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || true
    ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true
    [ -f /usr/share/netfilter-persistent/plugins.d/25-ip6tables ] && chmod +x /usr/share/netfilter-persistent/plugins.d/25-ip6tables 2>/dev/null || true
else
    [ -f /usr/share/netfilter-persistent/plugins.d/25-ip6tables ] && chmod -x /usr/share/netfilter-persistent/plugins.d/25-ip6tables 2>/dev/null || true
fi
netfilter-persistent save 2>/dev/null || true
ok "Firewall OK"

############################################
# FAIL2BAN & SYSTEM STABILIZATION
############################################
info "Setup Fail2ban"
cat >/etc/fail2ban/jail.d/basic.conf <<'EOF'
[DEFAULT]
ignoreip = 127.0.0.1/8 ::1

[sshd]
enabled = true
EOF
systemctl enable --now fail2ban 2>/dev/null || true
ok "Fail2ban OK"

# Nonaktifkan limiter legacy lama yang menyebabkan Xray restart berulang setiap menit
LIMIT_SERVICES=(limiter-vm limiter-vl limiter-trj limiter-shd limitvmess limitvless limittrojan limitshadowsocks)
for s in "${LIMIT_SERVICES[@]}"; do
    systemctl stop "$s.timer" "$s.service" 2>/dev/null || true
    systemctl disable "$s.timer" "$s.service" 2>/dev/null || true
done

############################################
# MENU REPO
############################################
info "Install menu"
TMP_DIR=$(mktemp -d)
wget -q -O "${TMP_DIR}/menu.zip" "$REPO_RAW/menu/menu.zip?v=$(date +%s)" 2>/dev/null || \
curl -fsSL -o "${TMP_DIR}/menu.zip" "$REPO_RAW/menu/menu.zip?v=$(date +%s)" 2>/dev/null || true
if [ -f "${TMP_DIR}/menu.zip" ]; then
    unzip -o -q "${TMP_DIR}/menu.zip" -d "${TMP_DIR}"
    if [ -d "${TMP_DIR}/menu" ]; then
        sed -i 's/\r$//' "${TMP_DIR}/menu"/* 2>/dev/null || true
        chmod +x "${TMP_DIR}/menu"/*
        mv -f "${TMP_DIR}/menu"/* /usr/local/sbin/
    else
        sed -i 's/\r$//' "${TMP_DIR}"/* 2>/dev/null || true
        chmod +x "${TMP_DIR}"/* 2>/dev/null || true
        mv -f "${TMP_DIR}"/* /usr/local/sbin/ 2>/dev/null || true
    fi
fi
rm -rf "${TMP_DIR}"
wget -q -O /usr/local/sbin/bot-store "$REPO_RAW/menu/bot-store?v=$(date +%s)" 2>/dev/null || \
curl -fsSL -o /usr/local/sbin/bot-store "$REPO_RAW/menu/bot-store?v=$(date +%s)" 2>/dev/null || true
chmod +x /usr/local/sbin/bot-store 2>/dev/null || true

mkdir -p /etc/satset/bot-store
CACHE_BUSTER="?v=$(date +%s)"
BOT_FILES=(config.py database.py pakasir.py xray_manager.py payg_worker.py bot.py requirements.txt satset-bot.service install_store.sh xray_patcher.py node_client.py)
for f in "${BOT_FILES[@]}"; do
    wget -q -O "/etc/satset/bot-store/$f" "$REPO_RAW/bot-store/$f${CACHE_BUSTER}" 2>/dev/null || \
    curl -fsSL -o "/etc/satset/bot-store/$f" "$REPO_RAW/bot-store/$f${CACHE_BUSTER}" 2>/dev/null || true
done
chmod +x /etc/satset/bot-store/install_store.sh 2>/dev/null || true
chmod +x /etc/satset/bot-store/xray_patcher.py 2>/dev/null || true
python3 /etc/satset/bot-store/xray_patcher.py >/dev/null 2>&1 || true
systemctl restart xray 2>/dev/null || true

# Pasang SatSet Node Agent (Multi-VPS Cluster Engine)
wget -q -O /usr/local/bin/satset-node "$REPO_RAW/files/satset-node.py${CACHE_BUSTER}" 2>/dev/null || \
curl -fsSL -o /usr/local/bin/satset-node "$REPO_RAW/files/satset-node.py${CACHE_BUSTER}" 2>/dev/null || true
chmod +x /usr/local/bin/satset-node 2>/dev/null || true
ln -sf /usr/local/bin/satset-node /usr/bin/satset-node 2>/dev/null || true
cp -f /usr/local/bin/satset-node /usr/local/bin/satset_node.py 2>/dev/null || true

wget -q -O /etc/systemd/system/satset-node.service "$REPO_RAW/files/satset-node.service${CACHE_BUSTER}" 2>/dev/null || \
curl -fsSL -o /etc/systemd/system/satset-node.service "$REPO_RAW/files/satset-node.service${CACHE_BUSTER}" 2>/dev/null || true

mkdir -p /etc/satset
if [ ! -s /etc/satset/node-key.txt ]; then
    NODE_NEW_KEY=$(python3 -c "import secrets; print(secrets.token_hex(24))" 2>/dev/null || openssl rand -hex 24 2>/dev/null || tr -dc 'a-f0-9' < /dev/urandom | head -c 48 2>/dev/null)
    if [ -n "$NODE_NEW_KEY" ]; then
        echo "$NODE_NEW_KEY" > /etc/satset/node-key.txt
        chmod 600 /etc/satset/node-key.txt 2>/dev/null || true
    fi
fi

systemctl daemon-reload 2>/dev/null || true
systemctl enable satset-node 2>/dev/null || true
systemctl restart satset-node 2>/dev/null || true

if [ -x /etc/satset/venv/bin/pip ]; then
    /etc/satset/venv/bin/pip install -q -r /etc/satset/bot-store/requirements.txt 2>/dev/null || true
fi

# Sinkronkan SATSET-PAY (Micro QRIS Payment Gateway)
info "Sinkronisasi SATSET-PAY (Micro QRIS Gateway)"
mkdir -p /etc/satset/satset-pay/{parsers,templates}
PAY_FILES=(app.py config.py database.py qris_engine.py requirements.txt install.sh macrodroid_guide.md README.md termux_listener.py termux_setup.sh termux_guide.md)
for f in "${PAY_FILES[@]}"; do
    wget -q -O "/etc/satset/satset-pay/$f" "$REPO_RAW/satset-pay/$f${CACHE_BUSTER}" 2>/dev/null || \
    curl -fsSL -o "/etc/satset/satset-pay/$f" "$REPO_RAW/satset-pay/$f${CACHE_BUSTER}" 2>/dev/null || true
done
PAY_PARSER_FILES=(__init__.py gobiz.py shopee.py dana.py)
for f in "${PAY_PARSER_FILES[@]}"; do
    wget -q -O "/etc/satset/satset-pay/parsers/$f" "$REPO_RAW/satset-pay/parsers/$f${CACHE_BUSTER}" 2>/dev/null || \
    curl -fsSL -o "/etc/satset/satset-pay/parsers/$f" "$REPO_RAW/satset-pay/parsers/$f${CACHE_BUSTER}" 2>/dev/null || true
done
PAY_TMPL_FILES=(login.html dashboard.html checkout.html)
for f in "${PAY_TMPL_FILES[@]}"; do
    wget -q -O "/etc/satset/satset-pay/templates/$f" "$REPO_RAW/satset-pay/templates/$f${CACHE_BUSTER}" 2>/dev/null || \
    curl -fsSL -o "/etc/satset/satset-pay/templates/$f" "$REPO_RAW/satset-pay/templates/$f${CACHE_BUSTER}" 2>/dev/null || true
done
chmod +x /etc/satset/satset-pay/install.sh 2>/dev/null || true

# Shortcut CLI satset-pay
cat << 'EOFCLI' > /usr/local/sbin/satset-pay
#!/bin/bash
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[1;36m'
NC='\033[0m'

IP_VPS=$(curl -4 -s --max-time 3 ipv4.icanhazip.com 2>/dev/null || hostname -I | awk '{print $1}')

while true; do
    clear
    echo -e "${CYAN}====================================================${NC}"
    echo -e "${GREEN}      SATSET-PAY: SELF-HOSTED QRIS GATEWAY          ${NC}"
    echo -e "${CYAN}====================================================${NC}"
    STATUS=$(systemctl is-active satset-pay 2>/dev/null || echo "inactive")
    if [ "$STATUS" = "active" ]; then
        echo -e "Status Service : ${GREEN}ACTIVE (Running on port 8088)${NC}"
    else
        echo -e "Status Service : ${RED}INACTIVE / STOPPED${NC}"
    fi
    echo -e "Dashboard Admin: ${YELLOW}http://${IP_VPS}:8088/admin${NC}"
    echo -e "Webhook HP URL : ${YELLOW}http://${IP_VPS}:8088/api/v1/webhook/listener${NC}"
    echo -e "${CYAN}====================================================${NC}"
    echo -e " [1] Start / Restart Service"
    echo -e " [2] Stop Service"
    echo -e " [3] Lihat Live Log (journalctl)"
    echo -e " [4] Lihat Transaksi Terakhir (SQLite)"
    echo -e " [5] Lihat Mutasi Masuk (SQLite)"
    echo -e " [6] Jalankan Ulang Installer"
    echo -e " [0] Keluar"
    echo -e "${CYAN}====================================================${NC}"
    read -rp "Pilih menu [0-6]: " opt
    case "$opt" in
        1)
            systemctl restart satset-pay
            echo -e "${GREEN}Service berhasil direstart!${NC}"
            sleep 1.5
            ;;
        2)
            systemctl stop satset-pay
            echo -e "${YELLOW}Service dihentikan.${NC}"
            sleep 1.5
            ;;
        3)
            journalctl -u satset-pay -f -n 50
            ;;
        4)
            sqlite3 /etc/satset/satset-pay/satset_pay.db "SELECT id, invoice_no, order_id, amount_total, status, created_at FROM invoices ORDER BY id DESC LIMIT 10;" 2>/dev/null || echo "Belum ada database/transaksi."
            read -rp "Tekan Enter untuk kembali..."
            ;;
        5)
            sqlite3 /etc/satset/satset-pay/satset_pay.db "SELECT id, source, amount, is_matched, created_at FROM mutations ORDER BY id DESC LIMIT 10;" 2>/dev/null || echo "Belum ada mutasi."
            read -rp "Tekan Enter untuk kembali..."
            ;;
        6)
            bash /etc/satset/satset-pay/install.sh
            read -rp "Tekan Enter untuk kembali..."
            ;;
        0)
            exit 0
            ;;
        *)
            echo -e "${RED}Pilihan tidak valid.${NC}"
            sleep 1
            ;;
    esac
done
EOFCLI
chmod +x /usr/local/sbin/satset-pay 2>/dev/null || true

if systemctl is-active --quiet satset-pay 2>/dev/null; then
    systemctl restart satset-pay 2>/dev/null || true
fi

# Terapkan TCP BBR Speed Booster & Firewall Anti-DDoS
systemctl stop network-tune.service 2>/dev/null || true
systemctl disable network-tune.service 2>/dev/null || true
rm -f /etc/systemd/system/network-tune.service /usr/local/sbin/network-tune.sh 2>/dev/null || true
systemctl daemon-reload 2>/dev/null || true

mkdir -p /etc/satset
wget -q -O /usr/local/sbin/tune-network "$REPO_RAW/files/tune-network.sh${CACHE_BUSTER}" 2>/dev/null || \
curl -fsSL -o /usr/local/sbin/tune-network "$REPO_RAW/files/tune-network.sh${CACHE_BUSTER}" 2>/dev/null || true
chmod +x /usr/local/sbin/tune-network 2>/dev/null || true
cp -f /usr/local/sbin/tune-network /etc/satset/tune-network.sh 2>/dev/null || true
ln -sf /usr/local/sbin/tune-network /usr/local/sbin/bbr 2>/dev/null || true
/usr/local/sbin/tune-network apply >/dev/null 2>&1 || true

# Pasang SSH Quota & Traffic Accounting
wget -q -O /usr/local/sbin/limit-ssh "$REPO_RAW/files/limit-ssh.sh${CACHE_BUSTER}" 2>/dev/null || \
curl -fsSL -o /usr/local/sbin/limit-ssh "$REPO_RAW/files/limit-ssh.sh${CACHE_BUSTER}" 2>/dev/null || true
chmod +x /usr/local/sbin/limit-ssh 2>/dev/null || true
cp -f /usr/local/sbin/limit-ssh /etc/satset/limit-ssh.sh 2>/dev/null || true
echo "*/1 * * * * root /usr/local/sbin/limit-ssh" > /etc/cron.d/limit-ssh 2>/dev/null || true

# Pasang Modul Cloudflare WARP & Smart Routing
wget -q -O /usr/local/sbin/tune-warp "$REPO_RAW/files/tune-warp.sh${CACHE_BUSTER}" 2>/dev/null || \
curl -fsSL -o /usr/local/sbin/tune-warp "$REPO_RAW/files/tune-warp.sh${CACHE_BUSTER}" 2>/dev/null || true
chmod +x /usr/local/sbin/tune-warp 2>/dev/null || true
cp -f /usr/local/sbin/tune-warp /etc/satset/tune-warp.sh 2>/dev/null || true
ln -sf /usr/local/sbin/tune-warp /usr/local/sbin/warp 2>/dev/null || true

# Pastikan outbound warp ada di /etc/xray/config.json tanpa menghapus akun
if [ -f /etc/xray/config.json ]; then
    python3 -c "
import json, re
try:
    with open('/etc/xray/config.json', 'r', encoding='utf-8', errors='ignore') as f:
        content = f.read()
    clean = re.sub(r'^\s*#.*$', '', content, flags=re.MULTILINE)
    clean = re.sub(r'//.*$', '', clean, flags=re.MULTILINE)
    data = json.loads(clean)
    outbounds = data.get('outbounds', [])
    if not any(ob.get('tag') == 'warp' for ob in outbounds):
        outbounds.append({
            'protocol': 'socks',
            'tag': 'warp',
            'settings': {'servers': [{'address': '127.0.0.1', 'port': 40000}]}
        })
        idx = content.find('\"outbounds\"')
        if idx != -1:
            prefix = content[:idx]
            outbounds_json = json.dumps(outbounds, indent=2)
            routing = data.get('routing', {})
            routing_json = json.dumps(routing, indent=2)
            dns = data.get('dns', {})
            dns_json = json.dumps(dns, indent=2) if dns else None
            outbounds_indented = '  \"outbounds\": ' + '\n'.join('  ' + line if i > 0 else line for i, line in enumerate(outbounds_json.splitlines()))
            routing_indented = '  \"routing\": ' + '\n'.join('  ' + line if i > 0 else line for i, line in enumerate(routing_json.splitlines()))
            tail = outbounds_indented + ',\n' + routing_indented
            if dns_json:
                dns_indented = '  \"dns\": ' + '\n'.join('  ' + line if i > 0 else line for i, line in enumerate(dns_json.splitlines()))
                tail += ',\n' + dns_indented
            tail += '\n}\n'
            new_content = prefix + tail
            test_clean = re.sub(r'^\s*#.*$', '', new_content, flags=re.MULTILINE)
            json.loads(test_clean)
            with open('/etc/xray/config.json', 'w', encoding='utf-8') as f:
                f.write(new_content)
except Exception:
    pass
" 2>/dev/null || true
fi

# Pasang Engine Rebuild OS Mandiri (Aman & Lokal)
wget -q -O /etc/satset/reinstall.sh "$REPO_RAW/files/reinstall.sh${CACHE_BUSTER}" 2>/dev/null || \
curl -fsSL -o /etc/satset/reinstall.sh "$REPO_RAW/files/reinstall.sh${CACHE_BUSTER}" 2>/dev/null || true
chmod +x /etc/satset/reinstall.sh 2>/dev/null || true

if systemctl is-active --quiet satset-bot 2>/dev/null; then
    systemctl restart satset-bot 2>/dev/null || true
fi

ok "Menu & Bot Store OK"

############################################
# FINAL
############################################
chown root:root /etc/xray 2>/dev/null || true
chmod 755 /etc/xray 2>/dev/null || true
chown root:root /etc/xray/config.json 2>/dev/null || true
chmod 644 /etc/xray/config.json 2>/dev/null || true
[ -f /etc/xray/xray.key ] && chown root:www-data /etc/xray/xray.key 2>/dev/null && chmod 640 /etc/xray/xray.key
[ -f /etc/xray/xray.crt ] && chown root:root /etc/xray/xray.crt 2>/dev/null && chmod 644 /etc/xray/xray.crt
mkdir -p /var/log/xray /run/xray
chown -R www-data:www-data /var/log/xray /run/xray 2>/dev/null || true
chmod 755 /var/log/xray /run/xray 2>/dev/null || true

if [ -x /usr/local/bin/xray ]; then
    /usr/local/bin/xray run -test -config /etc/xray/config.json >/dev/null 2>&1 || true
fi

if [ -d /etc/systemd ]; then
    mkdir -p /etc/systemd/journald.conf.d
    cat > /etc/systemd/journald.conf.d/satset-limit.conf <<'EOFJ'
[Journal]
SystemMaxUse=50M
RuntimeMaxUse=30M
EOFJ
    systemctl restart systemd-journald 2>/dev/null || true
fi

systemctl daemon-reload
systemctl enable --now nginx xray cron vnstat dropbear ws-stunnel badvpn-udpgw@7100 badvpn-udpgw@7200 badvpn-udpgw@7300 satset-node
if [ -x /usr/local/bin/satset-node ]; then
    echo ""
    echo -e "\e[1;36m====================================================\e[0m"
    echo -e "\e[1;32m      NODE CLUSTER CONNECTION TOKEN (MULTI-VPS)     \e[0m"
    echo -e "\e[1;36m====================================================\e[0m"
    /usr/local/bin/satset-node token 2>/dev/null || true
    echo -e "\e[1;36m====================================================\e[0m"
    echo -e "Salin token di atas dan masukkan di Master VPS / Bot Store"
    echo -e "untuk menghubungkan VPS ini ke cluster multi-server."
    echo ""
fi
ok "SETUP SELESAI — Reboot disarankan"
