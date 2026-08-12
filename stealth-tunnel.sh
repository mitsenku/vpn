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

# ── Cleanup function for signal handling ──────────────────────────────
TUNNEL_PID=""
TUNNEL_LOG=""

cleanup() {
    echo ""
    echo -e "${YELLOW}Shutting down Cloudflare tunnel...${NC}"
    if [ -n "$TUNNEL_PID" ] && kill -0 "$TUNNEL_PID" 2>/dev/null; then
        kill "$TUNNEL_PID" 2>/dev/null
        wait "$TUNNEL_PID" 2>/dev/null || true
    fi
    if [ -n "$TUNNEL_LOG" ] && [ -f "$TUNNEL_LOG" ]; then
        rm -f "$TUNNEL_LOG"
    fi
    echo -e "${GREEN}Tunnel stopped cleanly.${NC}"
    exit 0
}

trap cleanup INT TERM EXIT

echo -e "${CYAN}"
echo "  ╔════════════════════════════════════════════════════════════╗"
echo "  ║     Cloudflare Stealth Tunnel (VPS IP Completely Hidden)   ║"
echo "  ║     Your phone connects ONLY to Cloudflare on Port 443     ║"
echo "  ╚════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# ── 1. Check & Ensure Xray is Running ─────────────────────────────────
if ! docker ps --format '{{.Names}}' | grep -q "xray-stealth"; then
    echo -e "${YELLOW}Starting Xray stealth container...${NC}"
    if docker compose version >/dev/null 2>&1; then
        docker compose up -d xray
    else
        docker-compose up -d xray
    fi
    sleep 2
fi

# ── 2. Read or Generate Unique UUID ───────────────────────────────────
CONFIG_FILE="${SCRIPT_DIR}/xray/config.json"
if [ ! -f "$CONFIG_FILE" ]; then
    mkdir -p "${SCRIPT_DIR}/xray"
    UUID=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen 2>/dev/null || tr -dc 'a-f0-9' < /dev/urandom | head -c 32 | sed -E 's/(.{8})(.{4})(.{4})(.{4})(.{12})/\1-\2-\3-\4-\5/')
    if [ -z "$UUID" ]; then
        echo -e "${RED}Failed to generate UUID. Install uuid-runtime.${NC}"
        exit 1
    fi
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
    chmod 600 "$CONFIG_FILE"

    # Restart xray to pick up the new config
    if docker compose version >/dev/null 2>&1; then
        docker compose restart xray
    else
        docker-compose restart xray
    fi
    sleep 2
fi

UUID=$(grep -o '"id": "[^"]*"' "$CONFIG_FILE" | head -n1 | cut -d'"' -f4)

if [ -z "$UUID" ]; then
    echo -e "${RED}Error: Could not read UUID from xray/config.json.${NC}"
    exit 1
fi

# ── 3. Check / Download cloudflared binary ────────────────────────────
if command -v cloudflared >/dev/null 2>&1; then
    CLOUDFLARED_BIN="cloudflared"
    echo -e "${GREEN}  ✓ Found cloudflared in system PATH${NC}"
elif [ -f "${SCRIPT_DIR}/cloudflared" ]; then
    CLOUDFLARED_BIN="${SCRIPT_DIR}/cloudflared"
    echo -e "${GREEN}  ✓ Found local cloudflared binary${NC}"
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
    echo -e "${GREEN}  ✓ cloudflared downloaded successfully${NC}"
fi

# ── 4. Launch Cloudflare Tunnel & Extract Hostname ─────────────────────
# Use mktemp with secure permissions for the log file
TUNNEL_LOG=$(mktemp /tmp/cf_stealth_XXXXXX.log)
chmod 600 "$TUNNEL_LOG"

echo -e "${YELLOW}Connecting to Cloudflare Anycast Edge Network...${NC}"
$CLOUDFLARED_BIN tunnel --url "http://127.0.0.1:8080" > "$TUNNEL_LOG" 2>&1 &
TUNNEL_PID=$!

# Wait for tunnel URL to appear (up to 30 seconds)
CF_HOST=""
for i in {1..30}; do
    sleep 1
    CF_HOST=$(grep -oE 'https://[a-zA-Z0-9-]+\.trycloudflare\.com' "$TUNNEL_LOG" | head -n1 | sed 's|https://||' || true)
    if [ -n "$CF_HOST" ]; then
        break
    fi
    # Check if cloudflared died
    if ! kill -0 "$TUNNEL_PID" 2>/dev/null; then
        echo -e "${RED}cloudflared exited unexpectedly. Log output:${NC}"
        cat "$TUNNEL_LOG"
        exit 1
    fi
done

if [ -z "$CF_HOST" ]; then
    echo -e "${RED}Failed to obtain Cloudflare tunnel URL after 30 seconds. Log output:${NC}"
    cat "$TUNNEL_LOG"
    exit 1
fi

# ── 5. Generate VLESS Client Link ─────────────────────────────────────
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

# Display QR code in terminal (LOCAL ONLY — no external services)
if command -v qrencode >/dev/null 2>&1; then
    qrencode -t ANSIUTF8 "${VLESS_URL}"
else
    echo -e "  ${YELLOW}⚠ qrencode is not installed. Install it for a QR code:${NC}"
    echo -e "    ${BOLD}apt-get install -y qrencode${NC}"
    echo -e "  For now, copy the VLESS URL above into your phone app manually."
fi

echo ""
echo -e "  ${CYAN}${BOLD}━━━━━━━━━━━━ Recommended Free Mobile Apps ━━━━━━━━━━━━━━━${NC}"
echo -e "  • ${BOLD}Android:${NC}  ${GREEN}v2rayNG${NC} or ${GREEN}NekoBox${NC} (Play Store / GitHub)"
echo -e "               -> Open App -> Tap '+' -> 'Import config from Clipboard' or 'Scan QR code'"
echo -e "  • ${BOLD}iOS/iPhone:${NC} ${GREEN}FoXray${NC}, ${GREEN}Streisand${NC}, or ${GREEN}Shadowrocket${NC} (App Store)"
echo -e "               -> Open App -> Scan QR code or paste link"
echo -e "  • ${BOLD}Windows / Mac:${NC} ${GREEN}v2rayN${NC} or ${GREEN}Nekoray${NC}"
echo ""
echo -e "${YELLOW}Tunnel is running (PID: ${TUNNEL_PID}). Press ${BOLD}Ctrl+C${NC}${YELLOW} to stop.${NC}"

# Keep attached so user can terminate with Ctrl+C
# The trap handler will clean up the background process
wait "$TUNNEL_PID" 2>/dev/null || true
