#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────
# stealth-tunnel.sh — 100% Cloudflare-Masked Stealth Tunnel for Mobile & PC
#
# Routes all mobile device traffic strictly through Cloudflare Edge (Port 443).
# Your mobile carrier, ISP, and local firewall ONLY see connections to Cloudflare,
# keeping your VPS IP completely invisible and hidden!
# ──────────────────────────────────────────────────────────────────────

set -euo pipefail

# ── Colors & Styling ──────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo -e "${CYAN}"
echo "  ╔════════════════════════════════════════════════════════════╗"
echo "  ║     Cloudflare Stealth Tunnel (VPS IP Completely Hidden)   ║"
echo "  ║     Your phone connects ONLY to Cloudflare on Port 443     ║"
echo "  ╚════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# ── 1. Check & Ensure Xray is Running ─────────────────────────────────
if ! docker ps | grep -q "xray-stealth"; then
    echo -e "${YELLOW}Starting Xray stealth container...${NC}"
    if docker compose version >/dev/null 2>&1; then
        docker compose up -d xray
    else
        docker-compose up -d xray
    fi
fi

# ── 2. Read or Generate Unique UUID ───────────────────────────────────
CONFIG_FILE="${SCRIPT_DIR}/xray/config.json"
if [ ! -f "$CONFIG_FILE" ]; then
    mkdir -p "${SCRIPT_DIR}/xray"
    UUID=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || tr -dc 'a-f0-9' < /dev/urandom | head -c 32 | sed -E 's/(.{8})(.{4})(.{4})(.{4})(.{12})/\1-\2-\3-\4-\5/' || echo "e4b5c82a-3f1d-4d7a-b9c2-5e8f1a2b3c4d")
    cat > "$CONFIG_FILE" << EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "port": 8080,
      "listen": "0.0.0.0",
      "protocol": "vless",
      "settings": {
        "clients": [
          { "id": "${UUID}", "level": 0 }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "/stealth-stream" }
      }
    }
  ],
  "outbounds": [
    { "protocol": "freedom", "tag": "direct" },
    { "protocol": "blackhole", "tag": "block" }
  ]
}
EOF
fi

UUID=$(grep -o '"id": "[^"]*"' "$CONFIG_FILE" | head -n1 | cut -d'"' -f4)

# ── 3. Check / Download cloudflared binary ────────────────────────────
if command -v cloudflared >/dev/null 2>&1; then
    CLOUDFLARED_BIN="cloudflared"
elif [ -f "${SCRIPT_DIR}/cloudflared" ]; then
    CLOUDFLARED_BIN="${SCRIPT_DIR}/cloudflared"
else
    echo -e "${YELLOW}Downloading portable cloudflared binary...${NC}"
    ARCH="$(uname -m)"
    case "$ARCH" in
        x86_64|amd64) DOWNLOAD_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64" ;;
        aarch64|arm64) DOWNLOAD_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64" ;;
        armv7l|armhf) DOWNLOAD_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm" ;;
        *) DOWNLOAD_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64" ;;
    esac
    curl -fsSL "$DOWNLOAD_URL" -o "${SCRIPT_DIR}/cloudflared"
    chmod +x "${SCRIPT_DIR}/cloudflared"
    CLOUDFLARED_BIN="${SCRIPT_DIR}/cloudflared"
fi

# ── 4. Launch Cloudflare Tunnel & Extract Hostname ─────────────────────
TUNNEL_LOG="/tmp/cf_stealth_tunnel.log"
rm -f "$TUNNEL_LOG"

echo -e "${YELLOW}Connecting to Cloudflare Anycast Edge Network...${NC}"
$CLOUDFLARED_BIN tunnel --url "http://127.0.0.1:8080" > "$TUNNEL_LOG" 2>&1 &
TUNNEL_PID=$!

# Wait for tunnel URL to appear
CF_HOST=""
for i in {1..30}; do
    sleep 1
    CF_HOST=$(grep -oE 'https://[a-zA-Z0-9-]+\.trycloudflare\.com' "$TUNNEL_LOG" | head -n1 | sed 's|https://||' || true)
    if [ -n "$CF_HOST" ]; then
        break
    fi
done

if [ -z "$CF_HOST" ]; then
    echo -e "${RED}Failed to obtain Cloudflare tunnel URL. Log output:${NC}"
    cat "$TUNNEL_LOG"
    exit 1
fi

# ── 5. Generate VLESS Client Link ─────────────────────────────────────
# Format: vless://UUID@CF_HOST:443?type=ws&security=tls&path=%2Fstealth-stream&sni=CF_HOST#Cloudflare-Stealth
VLESS_URL="vless://${UUID}@${CF_HOST}:443?type=ws&security=tls&path=%2Fstealth-stream&sni=${CF_HOST}#Cloudflare-Stealth-VPS"

echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}${BOLD}       🚀 CLOUDFLARE STEALTH TUNNEL IS ONLINE!                  ${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${BOLD}🛡️ Traffic Visibility:${NC}   Your ISP / Mobile Carrier sees ONLY Cloudflare (Port 443 HTTPS)"
echo -e "  ${BOLD}🔒 VPS IP Status:${NC}        ${GREEN}100% INVISIBLE & HIDDEN${NC}"
echo -e "  ${BOLD}☁️ Cloudflare Domain:${NC}    ${CF_HOST}"
echo ""
echo -e "  ${CYAN}${BOLD}━━━━━━━━━━━━ Client Connection URL ━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "  ${YELLOW}${BOLD}${VLESS_URL}${NC}"
echo ""
echo -e "  ${CYAN}${BOLD}━━━━━━━━━━━━ Mobile QR Code (Scan with App) ━━━━━━━━━━━━━${NC}"

# Display QR code in terminal
if command -v qrencode >/dev/null 2>&1; then
    qrencode -t ANSIUTF8 "${VLESS_URL}"
else
    # Fallback to online ASCII QR renderer
    curl -s --max-time 5 "https://qrenco.de/${VLESS_URL}" || echo -e "  (Install 'qrencode' to view ASCII QR code, or copy the URL above)"
fi

echo ""
echo -e "  ${CYAN}${BOLD}━━━━━━━━━━━━ Recommended Free Mobile Apps ━━━━━━━━━━━━━━━${NC}"
echo -e "  • ${BOLD}Android:${NC}  ${GREEN}v2rayNG${NC} or ${GREEN}NekoBox${NC} (Play Store / GitHub)"
echo -e "               -> Open App -> Tap '+' -> 'Import config from Clipboard' or 'Scan QR code'"
echo -e "  • ${BOLD}iOS/iPhone:${NC} ${GREEN}FoXray${NC}, ${GREEN}Streisand${NC}, or ${GREEN}Shadowrocket${NC} (App Store)"
echo -e "               -> Open App -> Scan QR code or paste link"
echo -e "  • ${BOLD}Windows / Mac:${NC} ${GREEN}v2rayN${NC} or ${GREEN}Nekoray${NC}"
echo ""
echo -e "${YELLOW}Tunnel is running in background (PID: ${TUNNEL_PID}).${NC}"
echo -e "Press ${BOLD}Ctrl+C${NC} when you want to stop the tunnel."

# Keep attached so user can terminate with Ctrl+C
wait "$TUNNEL_PID" 2>/dev/null || true
