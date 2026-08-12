# 🛡️ High-Speed VPS VPN with 100% Cloudflare Stealth Masking

A production-ready dual VPN deployment suite for Linux VPS (Ubuntu / Debian). Features **100% Cloudflare Mobile Masking** (where your phone connects **only to Cloudflare on Port 443 HTTPS**, keeping your VPS IP completely invisible), plus a high-speed **WireGuard + Web UI** server with **Google BBR congestion control** for smooth 4K streaming.

---

## ⚡ How Cloudflare Stealth Masking Works (VPS IP 100% Hidden)

```mermaid
sequenceDiagram
    autonumber
    actor Mobile as 📱 Your Phone / Mobile Network
    participant ISP as 🏢 Mobile Carrier / ISP Firewall
    participant CF as ☁️ Cloudflare Anycast Edge (Port 443)
    participant VPS as 🖥️ Your Linux VPS (Hidden)
    participant Internet as 🌐 YouTube / Internet

    Note over Mobile,ISP: Phone connects ONLY to Cloudflare Anycast IP via TLS 1.3 (HTTPS)
    Mobile->>ISP: Standard HTTPS / WebSocket to Cloudflare (*.trycloudflare.com)
    Note over ISP: Firewall sees only standard traffic to Cloudflare.<br/>It CANNOT see YouTube, nor does it know your VPS IP exists!
    ISP->>CF: Relayed to Cloudflare CDN
    CF->>VPS: Cloudflare Tunnel forwards to VPS
    VPS->>Internet: VPS fetches YouTube stream with VPS IP
    Internet-->>VPS: YouTube responds to VPS
    VPS-->>CF: VPS returns stream through Cloudflare Tunnel
    CF-->>Mobile: Cloudflare sends encrypted stream back to Phone
```

### 🔒 Key Advantages:
1. **VPS IP 100% Invisible**: Your mobile network provider / ISP only sees connections to Cloudflare's public CDN IP addresses (`104.16.x.x` / `172.67.x.x`).
2. **Looks Like Normal Web Browsing**: All traffic is encapsulated in TLS 1.3 WebSockets on standard HTTPS port `443`.
3. **Bypasses Deep Packet Inspection (DPI)**: Restrictive firewalls that block standard VPN protocols (like WireGuard or OpenVPN UDP) will not block this because it looks identical to browsing a regular website.
4. **Zero Open Inbound Ports Required**: The Cloudflare Tunnel creates an outbound tunnel from your VPS to Cloudflare, meaning you do not even need open inbound ports for the stealth connection.

---

## 📁 Project Structure

| File | Purpose |
| :--- | :--- |
| **`stealth-tunnel.sh`** | **Cloudflare Stealth Tunnel** — generates instant VLESS link & QR code (VPS IP hidden). |
| **`deploy.sh`** | **1-Click Master Installer** (Installs Docker, tunes kernel, configures firewall, boots VPN). |
| **`docker-compose.yml`** | Docker Compose orchestration for WireGuard + Xray Stealth Engine. |
| **`tunnel.sh`** | Launches a Cloudflare Quick Tunnel for the WireGuard Web UI dashboard. |
| **`tune-network.sh`** | Enables **Google BBR**, Fair Queuing, and tunes TCP/UDP buffer sizes. |
| **`manage.sh`** | CLI tool to start, stop, view live traffic, backup configurations, and update. |
| **`setup.bat`** | Windows helper script to upload files or SSH into the VPS in 1 click. |
| **`xray/config.json`** | Xray VLESS-WebSocket server configuration. |

---

## 🚀 Quick Start (Deploy on Linux VPS)

### Step 1: Upload / Clone & Run Installer
SSH into your Ubuntu / Debian VPS:
```bash
ssh root@YOUR_VPS_IP
```

Navigate to the project folder and run:
```bash
cd "vpn -vps"
chmod +x *.sh
sudo bash deploy.sh
```

---

## 📱 How to Connect Your Mobile (2 Methods)

### Method A: 100% Cloudflare Stealth Masking (Recommended for Firewalls)
*(Your phone connects ONLY to Cloudflare; VPS IP is 100% hidden)*

1. On your VPS, run:
   ```bash
   bash stealth-tunnel.sh
   ```
2. A **VLESS link** and a **QR Code** will be printed directly in your terminal.
3. On your phone:
   - **Android**: Install [v2rayNG](https://github.com/2dust/v2rayNG) or [NekoBox](https://github.com/MatsuriDayo/NekoBoxForAndroid) from Google Play / GitHub -> Tap `+` -> **Scan QR code** (or **Import config from Clipboard**).
   - **iPhone / iOS**: Install [FoXray](https://apps.apple.com/app/foxray/id6448898396), [Streisand](https://apps.apple.com/app/streisand/id6450534064), or [Shadowrocket](https://apps.apple.com/app/shadowrocket/id932747118) from the App Store -> Scan the QR code or paste the link.
   - **Windows / Mac**: Install [v2rayN](https://github.com/2dust/v2rayN) or [Nekoray](https://github.com/MatsuriDayo/nekoray).
4. Tap **Connect**! All traffic now routes through Cloudflare with complete stealth.

---

### Method B: Direct WireGuard VPN (Maximum Direct Speed)

1. Open your browser to `http://YOUR_VPS_IP:51821` (or run `bash tunnel.sh` for an HTTPS dashboard link).
2. Log in with the admin password printed during deployment.
3. Click **+ New Client**, enter your device name.
4. Scan the QR code with the official **WireGuard app** on iOS or Android, or download the `.conf` file for Windows/Mac.

---

## 🛠️ Management CLI (`manage.sh`)

Manage your VPN anytime with:
```bash
sudo bash manage.sh
```

Quick CLI shortcuts:
- **Launch Cloudflare Stealth Tunnel**: `bash stealth-tunnel.sh`
- **View Connected Peers & Bandwidth**: `sudo bash manage.sh status`
- **Stream Live Logs**: `sudo bash manage.sh logs`
- **Restart VPN Stack**: `sudo bash manage.sh restart`
- **Backup Configs & Profiles**: `sudo bash manage.sh backup`
- **Change Admin Password**: `sudo bash manage.sh password`
