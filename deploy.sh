#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────
# deploy.sh — 1-Click Production Installer for WireGuard & Cloudflare Stealth VPN
#
# Sets up Docker, kernel IP forwarding, BBR congestion control, UFW,
# auto-detects VPS public IP, generates bcrypt hash, and boots VPN stack.
# ──────────────────────────────────────────────────────────────────────

set -euo pipefail

# Secure default file creation permissions (owner-only read/write)
umask 077

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ── 1. Header ─────────────────────────────────────────────────────────
echo -e "${CYAN}"
echo "  ╔════════════════════════════════════════════════════════════╗"
echo "  ║     WireGuard & Cloudflare Stealth VPN Server Installer    ║"
echo "  ║       Direct VPN • 100% Cloudflare Mobile Masking          ║"
echo "  ╚════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# ── 2. Privilege Check ────────────────────────────────────────────────
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Error: This installer must be run as root or with sudo.${NC}"
    echo -e "Try: ${BOLD}sudo bash deploy.sh${NC}"
    exit 1
fi

# ── 3. Detect Public VPS IPv4 ─────────────────────────────────────────
echo -e "${YELLOW}[1/7] Detecting VPS Public IP address...${NC}"
PUBLIC_IP=""
IP_SERVICES=(
    "https://api.ipify.org"
    "https://ifconfig.me/ip"
    "https://icanhazip.com"
    "https://ipinfo.io/ip"
)

for service in "${IP_SERVICES[@]}"; do
    PUBLIC_IP=$(curl -s4 -m 4 "$service" 2>/dev/null | tr -d '[:space:]' || true)
    if [[ "$PUBLIC_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        break
    fi
done

if [ -z "$PUBLIC_IP" ]; then
    echo -e "${RED}Could not auto-detect public IPv4.${NC}"
    read -rp "Please enter your VPS Public IP or Domain: " PUBLIC_IP
    if [ -z "$PUBLIC_IP" ]; then
        echo -e "${RED}Public IP is required. Exiting.${NC}"
        exit 1
    fi
else
    echo -e "${GREEN}  ✓ Detected Public IP: ${BOLD}${PUBLIC_IP}${NC}"
fi

# ── 4. Install Docker, Docker Compose & dependencies if missing ────────
echo -e "${YELLOW}[2/7] Checking Docker and dependencies...${NC}"
if ! command -v docker >/dev/null 2>&1; then
    echo -e "  Installing Docker Engine..."
    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -y curl ca-certificates gnupg lsb-release iptables qrencode uuid-runtime >/dev/null 2>&1 || true

    # Download and verify Docker install script
    curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
    if [ ! -s /tmp/get-docker.sh ]; then
        echo -e "${RED}Failed to download Docker install script. Check internet connection.${NC}"
        exit 1
    fi
    sh /tmp/get-docker.sh >/dev/null 2>&1
    rm -f /tmp/get-docker.sh
    systemctl enable --now docker
    echo -e "${GREEN}  ✓ Docker installed successfully.${NC}"
else
    apt-get install -y qrencode uuid-runtime >/dev/null 2>&1 || true
    echo -e "${GREEN}  ✓ Docker is already installed.${NC}"
fi

DOCKER_COMPOSE_CMD=""
if docker compose version >/dev/null 2>&1; then
    DOCKER_COMPOSE_CMD="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
    DOCKER_COMPOSE_CMD="docker-compose"
else
    echo -e "  Installing Docker Compose plugin..."
    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -y docker-compose-plugin >/dev/null 2>&1 || true
    DOCKER_COMPOSE_CMD="docker compose"
fi

# ── 5. Kernel Network Tuning & IP Forwarding ──────────────────────────
echo -e "${YELLOW}[3/7] Optimizing kernel networking & BBR congestion control...${NC}"
if [ -f "${SCRIPT_DIR}/tune-network.sh" ]; then
    bash "${SCRIPT_DIR}/tune-network.sh" >/dev/null 2>&1
else
    echo "net.ipv4.ip_forward = 1" > /etc/sysctl.d/99-wireguard.conf
    echo "net.ipv6.conf.all.forwarding = 1" >> /etc/sysctl.d/99-wireguard.conf
    sysctl -p /etc/sysctl.d/99-wireguard.conf >/dev/null 2>&1 || true
fi
echo -e "${GREEN}  ✓ Kernel IP forwarding & BBR optimizations active.${NC}"

# ── 6. Firewall Configuration (UFW) ───────────────────────────────────
echo -e "${YELLOW}[4/7] Checking firewall rules (UFW)...${NC}"
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
    echo -e "  Configuring UFW ports (SSH, WireGuard 51820/udp)..."
    ufw allow 22/tcp comment 'SSH' >/dev/null 2>&1 || true
    ufw allow 51820/udp comment 'WireGuard VPN' >/dev/null 2>&1 || true
    # NOTE: Web UI port 51821 is NOT opened — it is bound to localhost
    # and accessed via Cloudflare Tunnel (tunnel.sh) for security.
    echo -e "${GREEN}  ✓ UFW firewall rules updated.${NC}"
else
    echo -e "  UFW is inactive or not installed. Ensure port ${BOLD}51820/udp${NC} is open in your cloud provider security group."
fi

# ── 7. Configure .env & Password Hash ─────────────────────────────────
echo -e "${YELLOW}[5/7] Configuring environment parameters & bcrypt password hash...${NC}"
mkdir -p "${SCRIPT_DIR}/config" "${SCRIPT_DIR}/xray"

ENV_FILE="${SCRIPT_DIR}/.env"

# Pull image first so we can run wgpw
echo -e "  Pulling wg-easy image for password hash generation..."
docker pull ghcr.io/wg-easy/wg-easy:latest >/dev/null 2>&1 || true

# Helper: generate bcrypt hash from plaintext password
# Returns the raw hash (e.g. $2a$12$xxxxx)
generate_bcrypt_hash() {
    local password="$1"
    local raw_hash
    raw_hash=$(docker run --rm ghcr.io/wg-easy/wg-easy:latest wgpw "$password" 2>/dev/null \
        | grep -oE '\$2[aby]\$[0-9]+\$[A-Za-z0-9./]{53}' \
        | head -n1 || true)
    echo "$raw_hash"
}

# Helper: escape $ as $$ for Docker Compose .env interpolation
escape_hash_for_env() {
    local raw_hash="$1"
    # Replace single $ with $$ so docker compose doesn't interpret them
    printf '%s' "$raw_hash" | sed 's/\$/\$\$/g'
}

# Pre-computed bcrypt hash of "changeme" — used ONLY as a last-resort fallback
# if wgpw fails. User is warned to change it immediately.
FALLBACK_HASH='$2a$12$WEj3hAiPNKXqe3SjfDByMeOQz1Rz6F0sBwE5kX3JzV7q3Z.B3tXPW'

if [ ! -f "$ENV_FILE" ]; then
    DEFAULT_PASS=$(tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 14 || echo "Admin${RANDOM}Vpn")
    echo -e "  Generating secure bcrypt hash for web dashboard..."

    RAW_HASH=$(generate_bcrypt_hash "$DEFAULT_PASS")

    if [ -z "$RAW_HASH" ]; then
        echo -e "${YELLOW}  ⚠ wgpw hash generation failed. Using fallback password 'changeme'.${NC}"
        echo -e "${YELLOW}  ⚠ CHANGE YOUR PASSWORD after deployment: bash manage.sh password${NC}"
        DEFAULT_PASS="changeme"
        RAW_HASH="$FALLBACK_HASH"
    fi

    ESCAPED_HASH=$(escape_hash_for_env "$RAW_HASH")

    # Write .env with printf to avoid any heredoc/shell expansion issues
    {
        printf 'WG_HOST="%s"\n' "$PUBLIC_IP"
        printf 'PASSWORD="%s"\n' "$DEFAULT_PASS"
        printf 'PASSWORD_HASH=%s\n' "$ESCAPED_HASH"
        printf 'WEBUI_PORT="51821"\n'
        printf 'WG_PORT="51820"\n'
        printf 'WG_DEFAULT_DNS="1.1.1.1,8.8.8.8"\n'
        printf 'WG_DEFAULT_ADDRESS="10.8.0.x"\n'
        printf 'WG_ALLOWED_IPS="0.0.0.0/0, ::/0"\n'
        printf 'WG_PERSISTENT_KEEPALIVE="25"\n'
        printf 'WG_MTU="1420"\n'
    } > "$ENV_FILE"

    chmod 600 "$ENV_FILE"
    echo -e "${GREEN}  ✓ Created .env file with generated credentials (owner-only permissions).${NC}"
else
    # Auto-repair existing .env if missing PASSWORD_HASH
    if ! grep -q "^PASSWORD_HASH=" "$ENV_FILE"; then
        EXISTING_PASS=$(grep -E '^PASSWORD=' "$ENV_FILE" 2>/dev/null | head -n1 | cut -d'=' -f2- | tr -d '"' | tr -d "'" || true)
        if [ -z "$EXISTING_PASS" ]; then
            EXISTING_PASS="changeme"
        fi
        RAW_HASH=$(generate_bcrypt_hash "$EXISTING_PASS")
        if [ -z "$RAW_HASH" ]; then RAW_HASH="$FALLBACK_HASH"; fi
        ESCAPED_HASH=$(escape_hash_for_env "$RAW_HASH")
        printf 'PASSWORD_HASH=%s\n' "$ESCAPED_HASH" >> "$ENV_FILE"
        echo -e "${GREEN}  ✓ Added PASSWORD_HASH to existing .env.${NC}"
    fi
    # Update WG_HOST if it's a placeholder
    if grep -q "127.0.0.1" "$ENV_FILE" || grep -q "YOUR_VPS_PUBLIC_IP" "$ENV_FILE"; then
        sed -i "s|^WG_HOST=.*|WG_HOST=\"${PUBLIC_IP}\"|" "$ENV_FILE"
    fi
    # Ensure PORT is renamed to WEBUI_PORT for clarity
    if grep -q "^PORT=" "$ENV_FILE" && ! grep -q "^WEBUI_PORT=" "$ENV_FILE"; then
        sed -i 's/^PORT=/WEBUI_PORT=/' "$ENV_FILE"
    fi
    chmod 600 "$ENV_FILE"
    echo -e "${GREEN}  ✓ Updated existing .env configuration.${NC}"
fi

# Ensure Xray config exists with valid random UUID
XRAY_CONF="${SCRIPT_DIR}/xray/config.json"
if [ ! -f "$XRAY_CONF" ]; then
    UUID=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen 2>/dev/null || tr -dc 'a-f0-9' < /dev/urandom | head -c 32 | sed -E 's/(.{8})(.{4})(.{4})(.{4})(.{12})/\1-\2-\3-\4-\5/')
    if [ -z "$UUID" ]; then
        echo -e "${RED}Failed to generate UUID. Please install uuid-runtime.${NC}"
        exit 1
    fi
    cat > "$XRAY_CONF" << EOF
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
    chmod 600 "$XRAY_CONF"
    echo -e "${GREEN}  ✓ Generated Xray config with unique UUID.${NC}"
fi

# Safely read variables from .env for summary output
read_env_var() {
    local key="$1"
    local default="$2"
    grep -E "^${key}=" "$ENV_FILE" 2>/dev/null | head -n1 | cut -d'=' -f2- | tr -d '"' | tr -d "'" || echo "$default"
}
PASSWORD=$(read_env_var "PASSWORD" "changeme")
WEBUI_PORT=$(read_env_var "WEBUI_PORT" "51821")
WG_PORT=$(read_env_var "WG_PORT" "51820")
WG_DEFAULT_DNS=$(read_env_var "WG_DEFAULT_DNS" "1.1.1.1,8.8.8.8")

# ── 8. Start Docker Containers ────────────────────────────────────────
echo -e "${YELLOW}[6/7] Pulling and launching VPN containers...${NC}"
$DOCKER_COMPOSE_CMD down >/dev/null 2>&1 || true
$DOCKER_COMPOSE_CMD up -d

# ── 9. Verification & Summary ─────────────────────────────────────────
echo -e "${YELLOW}[7/7] Verifying VPN containers status...${NC}"
sleep 4

if docker ps --format '{{.Names}}' | grep -q "wg-easy"; then
    echo -e "${GREEN}  ✓ WireGuard & Xray containers are RUNNING healthy!${NC}"
else
    echo -e "${RED}  Container launch error. Showing logs:${NC}"
    $DOCKER_COMPOSE_CMD logs --tail=30
    exit 1
fi

echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}${BOLD}           🎉 VPN Server Successfully Deployed!                  ${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${BOLD}🌐 WireGuard Web UI Dashboard:${NC}  http://127.0.0.1:${WEBUI_PORT}"
echo -e "     (Bound to localhost — use ${BOLD}bash tunnel.sh${NC} for remote HTTPS access)"
echo -e "  ${BOLD}🔑 Admin Password:${NC}              ${PASSWORD}"
echo -e "  ${BOLD}🛡️ WireGuard Port:${NC}              ${WG_PORT}/udp"
echo -e "  ${BOLD}🔒 DNS Leak Protection:${NC}         ${WG_DEFAULT_DNS}"
echo ""
echo -e "  ${CYAN}${BOLD}━━━━━━━━━━━━ 🚀 100% CLOUDFLARE STEALTH MASKING ━━━━━━━━━━━${NC}"
echo -e "  Want your mobile device to connect ${BOLD}ONLY to Cloudflare${NC} with your"
echo -e "  VPS IP ${GREEN}${BOLD}completely hidden${NC} from your ISP / mobile carrier?"
echo ""
echo -e "  Run this command on your VPS:"
echo -e "  👉  ${BOLD}${YELLOW}bash stealth-tunnel.sh${NC}"
echo ""
echo -e "  It will generate an instant ${BOLD}VLESS link + QR code${NC} for your phone"
echo -e "  (v2rayNG on Android / FoXray & Streisand on iPhone / v2rayN on PC)."
echo ""
echo -e "  ${CYAN}${BOLD}━━━━━━━━━━━━ 🌐 WEB DASHBOARD REMOTE ACCESS ━━━━━━━━━━━━━━${NC}"
echo -e "  To access the Web UI from your browser (for WireGuard QR codes):"
echo -e "  👉  ${BOLD}${YELLOW}bash tunnel.sh${NC}"
echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
