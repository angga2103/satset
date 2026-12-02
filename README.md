# ⚡ SATSET - Automated Xray Multi-Protocol VPN Tunneling Stack & Multi-VPS Cluster

Skrip otomatisasi instalasi dan manajemen layanan tunneling Xray-core multi-protokol berkinerja tinggi untuk server VPS Debian dan Ubuntu. Dilengkapi dengan arsitektur **Multi-VPS Cluster (Master-Cabang)**, manajemen limit kuota, deteksi multi-login auto-lock, bot Telegram Store terintegrasi QRIS Pakasir & PAYG harian, Nginx reverse proxy terpadu, dan panel kontrol CLI modern.

---

## 🚀 One-Line Installer (Instalasi Cepat)

Jalankan perintah satu baris berikut di terminal VPS Anda sebagai **root** (otomatis menunggu *APT lock* saat VPS baru boot, menjaga konfigurasi SSH lokal, memprioritaskan IPv4, dan mengunduh skrip sebelum masuk `screen`):

```bash
bash -c 'export DEBIAN_FRONTEND=noninteractive; apt-get update -y -o DPkg::Lock::Timeout=120 || true; apt-get install -y -o DPkg::Lock::Timeout=120 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" curl wget screen && (curl -4 -fL --connect-timeout 10 --max-time 30 -o setup.sh https://raw.githubusercontent.com/angga2103/satset/main/setup.sh || wget -4 --timeout=15 -O setup.sh https://raw.githubusercontent.com/angga2103/satset/main/setup.sh) && chmod +x setup.sh && screen -S setup-session ./setup.sh'
```

> [!TIP]
> **Mengapa menggunakan `screen`?**
> Jika koneksi internet atau SSH Anda terputus di tengah proses instalasi, proses di VPS tetap berjalan aman di latar belakang. Anda dapat kembali ke layar instalasi kapan saja dengan mengetik:
> ```bash
> screen -r setup-session
> ```

---

## 🌐 Arsitektur Multi-VPS Cluster (Master & Cabang)

SATSET kini mendukung pengelolaan **banyak VPS sekaligus (Multi-Server Cluster)** di bawah satu kendali VPS Master atau Bot Telegram Store:

```
                  ┌─────────────────────────────────────────┐
                  │          👑 VPS MASTER PUSAT            │
                  │   - Dashboard CLI (m-node)              │
                  │   - Database Global & PAYG Worker       │
                  │   - SATSET Bot Telegram Store           │
                  └───────────────┬─────────────────────────┘
                                  │
          Bidirectional Handshake │ (REST API Daemon Port 9090)
                                  │
     ┌────────────────────────────┼────────────────────────────┐
     ▼                            ▼                            ▼
┌────────────────────────┐  ┌────────────────────────┐  ┌────────────────────────┐
│   🌐 VPS CABANG #1     │  │   🌐 VPS CABANG #2     │  │   🌐 VPS CABANG #3     │
│   🇸🇬 Singapore Node    │  │   🇯🇵 Tokyo Node        │  │   🇮🇩 Jakarta Node      │
│   satset-node daemon   │  │   satset-node daemon   │  │   satset-node daemon   │
└────────────────────────┘  └────────────────────────┘  └────────────────────────┘
```

### 🌟 Keunggulan Multi-VPS Cluster:
1. **Pemilihan Lokasi Server di Bot Telegram**:
   - Pengguna bot dapat memilih server tujuan saat membeli akun (misal: 🇮🇩 Indonesia, 🇸🇬 Singapura, 🇯🇵 Tokyo, 🇺🇸 US, dll).
   - Pembuatan akun otomatis diteruskan ke VPS cabang yang dipilih tanpa membebani server utama.
2. **Koneksi Cepat Menggunakan Token & Handshake 2 Arah**:
   - Cukup salin token koneksi dari VPS cabang format `satset-node://domain:port#key=...`.
   - Master dan Cabang melakukan handshake dua arah otomatis untuk memvalidasi kunci keamanan dan mendaftarkan identitas Master.
3. **Proteksi Role Mutex Otomatis**:
   - **VPS Master**: Bertindak sebagai pusat kendali, memantau latency (ping ms), kesehatan layanan, dan bebas menambahkan node cabang.
   - **VPS Cabang**: Terkunci sebagai *Worker Node* yang menginduk ke domain Master. Fitur input token cabang lain otomatis dikunci untuk mencegah anomali siklus (*circular master*).
   - **Standalone**: Status default sebelum dihubungkan, bebas diatur sebagai Master maupun Cabang.
4. **Remote Management dari Master**:
   - Master dapat merestart layanan (Xray, SSH, Dropbear, Nginx, BadVPN), membersihkan RAM cache, flush log, dan memeriksa sesi aktif di seluruh VPS cabang secara terpusat.
5. **Multi-Node PAYG & Anti Multi-Login**:
   - Sistem autodebet harian PAYG (Pay-As-You-Go) memantau saldo pengguna dan menghapus akun di server cabang secara tepat jika saldo habis.
   - Pemeriksaan multi-login memantau sesi aktif di seluruh cluster secara real-time dan menerapkan suspensi otomatis jika batas IP terlampaui.

---

## 📖 Panduan Menghubungkan VPS Cabang ke Master

### Langkah 1: Pasang Skrip di VPS Cabang
Install skrip di VPS Cabang menggunakan *One-Line Installer* seperti biasa. Pada akhir instalasi, layar ringkasan akan menampilkan **Token Koneksi Multi-VPS** Anda.

### Langkah 2: Salin Token dari VPS Cabang
Jika Anda ingin melihat token kapan saja di VPS Cabang, jalankan perintah:
```bash
m-node
```
Pilih opsi `[02]` / `[05]` (**Tampilkan Token & API Key VPS Ini**), atau langsung ketik di terminal:
```bash
satset-node token
```
Contoh token: `satset-node://sg1.domainanda.com:9090#key=a1b2c3d4e5...`

### Langkah 3: Hubungkan ke Master VPS

Anda memiliki 2 cara mudah untuk menghubungkan cabang ke Master:

#### Cara A: Melalui Bot Telegram Store (Rekomendasi)
1. Buka Bot Telegram Store Anda sebagai Admin, ketik `/admin`.
2. Klik tombol **🌐 Kelola Server Node**.
3. Klik tombol **➕ Tambah Server Node**.
4. Paste token koneksi yang telah disalin.
5. Selesai! Bot akan melakukan handshake dan server langsung aktif sebagai opsi lokasi saat membuat akun VPN.

#### Cara B: Melalui Terminal CLI Master
1. Login SSH ke VPS Master Anda, lalu ketik:
   ```bash
   m-node
   ```
2. Pilih menu `[01]` (**Hubungkan VPS Cabang Baru**).
3. Masukkan nama server (misal: `Singapura VIP`) dan bendera emoji (misal: `🇸🇬`).
4. Paste token koneksi node cabang.
5. Sistem akan menguji koneksi, menjalankan handshake, dan mendaftarkan server ke cluster.

---

## 🛠️ Langkah-Langkah Instalasi Mandiri (Opsional)

Jika Anda ingin menjalankan instalasi langkah demi langkah:

### 1. Persiapan Sistem
Pastikan sistem mutakhir dan paket dasar tersedia:
```bash
export DEBIAN_FRONTEND=noninteractive
apt update -y && apt dist-upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"
apt install -y curl wget screen sudo jq bzip2
```

### 2. Download dan Jalankan Setup
```bash
curl -4 -fL --connect-timeout 10 --max-time 30 -o setup.sh https://raw.githubusercontent.com/angga2103/satset/main/setup.sh || wget -4 --timeout=15 -O setup.sh https://raw.githubusercontent.com/angga2103/satset/main/setup.sh
chmod +x setup.sh
./setup.sh
```

### 3. Ikuti Panduan Interaktif
- Tekan **Enter** untuk memulai pemeriksaan sistem.
- Masukkan nama domain/subdomain Anda yang sudah di-*pointing* (A record) ke IP VPS.
- Tunggu hingga proses instalasi seluruh komponen selesai.
- Tekan **Enter** saat instalasi selesai untuk me-*reboot* VPS.

---

## 🌐 Protokol & Port yang Didukung

| Protokol | Transport | Port TLS / HTTPS | Port Non-TLS / HTTP |
| :--- | :--- | :--- | :--- |
| **SSH & WebSocket** | Direct, Dropbear, Stunnel, WS-Proxy | 443, 777, 8443, 2053, 2083, 2087, 2096 | 22 (SSH), 109, 143 (Dropbear), 80, 8080, 8880 |
| **VMess** | WebSocket (WS) & gRPC | 443, 444, 8443, 2053, 2083, 2087, 2096 | 80, 8080, 8880, 2052, 2082, 2086, 2095 |
| **VLess** | WebSocket (WS) & gRPC | 443, 444, 8443, 2053, 2083, 2087, 2096 | 80, 8080, 8880, 2052, 2082, 2086, 2095 |
| **Trojan** | WebSocket (WS) & gRPC | 443, 444, 8443, 2053, 2083, 2087, 2096 | - |
| **Shadowsocks** | WebSocket (WS) & gRPC | 443, 444, 8443, 2053, 2083, 2087, 2096 | 80, 8080, 8880, 2052, 2082, 2086, 2095 |
| **BadVPN / UDP-GW**| UDP Tunnel (Gaming/VoIP) | - | 7100, 7200, 7300 |
| **SATSET Node API**| REST API Daemon (Cluster) | - | 9090 |
| **Web Server** | Nginx Direct (Web Page) | 81 (SSL) | - |

---

## 🖥️ Matriks Dukungan Sistem Operasi

| Sistem Operasi | Rilis / Versi | Status Kompatibilitas |
| :--- | :--- | :--- |
| **Debian** | 10 (Buster) | ✅ Didukung (Stable) |
| **Debian** | 11 (Bullseye) | ✅ Didukung (Stable) |
| **Debian** | 12 (Bookworm) | ✅ Didukung Penuh (Tested) |
| **Ubuntu** | 20.04 LTS (Focal Fossa) | ✅ Didukung (Stable) |
| **Ubuntu** | 22.04 LTS (Jammy Jellyfish) | ✅ Didukung Penuh (Tested) |
| **Ubuntu** | 24.04 LTS (Noble Numbat) | ✅ Didukung Penuh (Tested) |

> [!NOTE]
> **Spesifikasi Minimal VPS:**
> - Arsitektur: `x86_64` (AMD64)
> - RAM: Minimal 1 GB (Dilengkapi auto-swap 2GB untuk stabilitas)
> - Disk: Minimal 10 GB SSD
> - CPU: 1 Core

---

## ✨ Fitur Utama

- **Multi-VPS Cluster**: Hubungkan VPS cabang tanpa batas ke satu Master VPS dan Bot Telegram.
- **Multi-Protokol Lengkap**: Mendukung SSH Tunneling, Dropbear, Stunnel SSL, SSH WebSocket, VMess, VLess, Trojan, dan Shadowsocks.
- **WebSocket SSH Terintegrasi**: Menggunakan daemon `ws-stunnel` berkecepatan tinggi yang kompatibel penuh dengan HTTP Custom, HTTP Injector, OpenTunnel, NetMod, dll.
- **Core Modern**: Menggunakan Xray-core v25.x dengan dukungan protokol TLS 1.3, multiplexing, dan gRPC stream.
- **Nginx Reverse Proxy Terpadu**: Pemisahan jalur path WebSocket (`/`, `/vmess`, `/vless`, `/trojan-ws`, `/ss-ws`) dan gRPC service name yang aman dan teruji.
- **Auto SSL & Fallback Resilient**: Ditenagai oleh `acme.sh` resmi dengan penyedia Let's Encrypt, serta *self-signed fallback* darurat agar layanan web dan proxy tidak pernah *crash* saat DNS domain masih masa propagasi.
- **Cloudflare WARP Tunnel (`m-warp`)**: Integrasi Cloudflare WARP resmi untuk membuka blokir situs dan akses IPv4/IPv6 outbound bersih.
- **Pembatasan Kuota & IP Real-time**: Service otomatis per menit untuk memantau pemakaian kuota dan mengunci akun pengguna yang melebihi batas login (*anti multi-login* lintas cluster).
- **Notifikasi Bot Telegram**: Notifikasi instan ke admin ketika ada pengguna yang terkunci, masa aktif habis, atau limit kuota tercapai.
- **Pengoptimalan Jaringan BBR & TCP**: Sysctl kernel tuning teroptimasi untuk latensi rendah (*low latency*) dan *throughput* tinggi.
- **CLI Dashboard Cepat**: Cukup ketik `menu` di terminal untuk mengakses semua fitur manajemen akun dan server.

---

## 📋 Perintah Cepat (Shortcuts)

Ketik perintah berikut langsung di terminal VPS Anda:

- `menu` : Membuka Menu Utama VPS
- `m-node` : Kelola Multi-VPS Cluster & Node Cabang (Master, Cabang, Standalone)
- `satset-node` : Daemon service & manajemen API Key VPS Cabang
- `m-ssh` : Kelola Akun SSH & WebSocket (addssh, trialssh, renewssh, delssh, cekssh)
- `addssh` : Buat Akun SSH & WebSocket Baru
- `trialssh` : Buat Akun SSH Trial 1 Hari
- `delssh` : Hapus Akun SSH
- `renewssh` : Perpanjang Masa Aktif Akun SSH
- `cekssh` : Cek Pengguna SSH yang Sedang Login Online
- `m-vmess` : Kelola Akun VMess (Buat Akun, Trial, Cek Login, Perpanjang, Hapus)
- `m-vless` : Kelola Akun VLess
- `m-trojan` : Kelola Akun Trojan
- `m-shadowsocks` : Kelola Akun Shadowsocks
- `m-warp` : Pengaturan Cloudflare WARP (Status, On/Off, Mode)
- `m-bot` : Pengaturan Bot Telegram Notifikasi & SATSET Store Bot
- `bot-store` : Panel CLI Manajemen Bot Store & PAYG
- `m-domain` : Ganti Domain atau Perbarui Sertifikat SSL
- `fixcert` : Memperbarui / Menerbitkan Ulang Sertifikat SSL Domain
- `m-rebuild` : Reset & Rebuild Stack Instalasi
- `speedtest` : Menjalankan Pengujian Kecepatan Jaringan VPS
- `running` / `restart` : Memeriksa Status & Memulai Ulang Semua Layanan

---

## 🤖 SATSET Telegram Store Bot (QRIS Pakasir & PAYG)

Repository ini dilengkapi dengan bot Telegram otomatis untuk jualan akun tunneling VPN yang terintegrasi langsung dengan payment gateway **Pakasir QRIS**, sistem **Pay-As-You-Go (PAYG)**, dan **Multi-Server Selection**.

### ✨ Fitur Unggulan Bot:
1. **Dukungan Multi-Server (Pilih Lokasi VPS)**:
   - Pembeli dapat memilih lokasi server yang diinginkan (🇮🇩 Indonesia Master, 🇸🇬 Singapore Cabang, dll).
   - Menampilkan status ping latency dan ketersediaan server secara transparan.
2. **Sistem Saldo & Top Up Instan (QRIS Real-Time)**:
   - Pengguna dapat mengisi saldo kapan saja secara instan.
   - Menggunakan gateway **Pakasir**: barcode QRIS dinamis dibuat otomatis dan dapat dibayar menggunakan seluruh bank (BCA, BRI, BNI, Mandiri) dan e-wallet (GoPay, OVO, DANA, ShopeePay, LinkAja).
   - Verifikasi otomatis ganda: background worker mendeteksi pembayaran sukses dan langsung mengkredit saldo pengguna secara *real-time*.
3. **Paket Bulanan Standar**:
   - Pembelian akun 30 hari seharga **Rp 8.000 / akun** (harga dapat diubah via `/admin` atau `bot-store`).
   - Mendukung 5 protokol: **SSH & WebSocket**, **VMess**, **VLess**, **Trojan**, dan **Shadowsocks**.
   - Auto-create akun langsung di server tujuan dan mengirimkan detail akun serta link config siap pakai.
4. **Fitur Pay-As-You-Go (PAYG)**:
   - Skema fleksibel tanpa komitmen sebulan: pengguna hanya membayar harian sebesar **Rp 300 / hari**.
   - Sistem melakukan auto-debet saldo secara otomatis setiap pergantian hari (00:00 WIB) di server lokal maupun cabang.
   - Jika saldo pengguna habis, bot otomatis menonaktifkan akun sementara dan memberi notifikasi ke pengguna untuk segera melakukan top up.
5. **Trial Gratis 1 Hari**:
   - Fasilitas uji coba 24 jam gratis bagi pengguna baru (dibatasi 1x per ID Telegram).
6. **Panel Admin & Mass Broadcast**:
   - Menu manajemen Multi-VPS node langsung dari bot (Tambah/Hapus Cabang, Monitoring Ping, Restart Layanan).
   - Kirim pesan broadcast ke seluruh pengguna bot dengan 1 kali klik.
   - Admin dapat menambahkan saldo pengguna secara manual (`/addsaldo <user_id> <jumlah>`).
   - Statistik live: total pengguna, total akun aktif, dan total omset pendapatan.

### 🚀 Cara Memasang Bot Store:
Jalankan perintah berikut di terminal VPS Anda:
```bash
bash <(curl -fsSL https://raw.githubusercontent.com/angga2103/satset/main/bot-store/install_store.sh)
```
*Atau buka menu CLI VPS dengan mengetik `menu` -> pilih `08` (Bot Telegram) -> pilih `01` (Pasang/Setup Bot Store).*

Ikuti panduan interaktif untuk memasukkan:
- **BOT_TOKEN** (didapatkan dari [@BotFather](https://t.me/BotFather))
- **ADMIN_ID** (ID akun Telegram Anda, dapat dicek via [@userinfobot](https://t.me/userinfobot))
- **PAKASIR_PROJECT_SLUG** & **PAKASIR_API_KEY** (dari dashboard akun [Pakasir](https://app.pakasir.com/))

### ⚙️ Manajemen Bot Store via CLI:
Kapan saja Anda ingin memeriksa log bot, merestart service, atau mengubah harga, cukup ketik:
```bash
bot-store
```

---

## 🔧 Pemecahan Masalah (Troubleshooting)

### 1. Port 9090 / Gagal Terhubung ke VPS Cabang
Pastikan firewall atau security group cloud provider (seperti AWS, GCP, DigitalOcean, Linode) membuka port **9090 TCP**. Cek status service di cabang:
```bash
systemctl status satset-node
```
Jika service belum aktif, jalankan:
```bash
systemctl restart satset-node
```

### 2. Sertifikat SSL Gagal Terbit
Pastikan domain sudah terarah ke IP VPS dengan mengetik:
```bash
ping namadomain.com
```
Jika IP sudah sesuai namun SSL belum aktif, perbarui sertifikat dengan:
```bash
fixcert
```

### 3. Memeriksa Status Layanan
```bash
systemctl status xray
systemctl status nginx
systemctl status satset-node
systemctl status fail2ban
```

### 4. Menjalankan Update Skrip Terbaru
```bash
wget -q https://raw.githubusercontent.com/angga2103/satset/main/update.sh && chmod +x update.sh && ./update.sh
```

### 5. Mirror Repositori Bermasalah (misal: `cermin.rumahweb.id`)
Skrip instalasi sudah secara otomatis mendeteksi dan mengalihkan mirror bermasalah seperti `cermin.rumahweb.id` ke server mirror resmi Ubuntu/Debian. Jika Anda mengalami kegagalan saat menjalankan `apt update` manual sebelum instalasi, jalankan perintah ini:
- **Untuk Ubuntu:**
  ```bash
  sudo sed -i 's/cermin.rumahweb.id/archive.ubuntu.com/g' /etc/apt/sources.list /etc/apt/sources.list.d/* 2>/dev/null || true
  ```
- **Untuk Debian:**
  ```bash
  sudo sed -i 's/cermin.rumahweb.id/deb.debian.org/g' /etc/apt/sources.list /etc/apt/sources.list.d/* 2>/dev/null || true
  ```
Lalu ulangi `apt update -y`.

---

## 📄 Lisensi
Skrip ini dilisensikan di bawah lisensi terbuka [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
