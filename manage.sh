#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────
# manage.sh — WireGuard & Cloudflare Stealth VPN Management CLI
#
# Manage, restart, view live traffic, backup configurations, and
# launch Cloudflare stealth tunnels.
# ──────────────────────────────────────────────────────────────────────

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

get_compose_cmd() {
    if docker compose version >/dev/null 2>&1; then
        echo "docker compose"
    elif command -v docker-compose >/dev/null 2>&1; then
        echo "docker-compose"
    else
        echo "docker compose"
    fi
}
COMPOSE="$(get_compose_cmd)"

show_header() {
    echo -e "${CYAN}"
    echo "  ╔════════════════════════════════════════════════════════════╗"
    echo "  ║      WireGuard & Cloudflare Stealth VPN Management CLI     ║"
    echo "  ╚════════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
}

cmd_status() {
    show_header
    echo -e "${YELLOW}Active Containers:${NC}"
    $COMPOSE ps
    echo ""
    echo -e "${YELLOW}Active Connected WireGuard Peers:${NC}"
    # Use non-interactive mode (-i without -t) for script compatibility
    if docker exec wg-easy wg show 2>/dev/null; then
        :
    else
        echo -e "${RED}WireGuard container is not running or wg is not available.${NC}"
    fi
}

cmd_logs() {
    show_header
    echo -e "${YELLOW}Streaming live logs (Press Ctrl+C to exit)...${NC}"
    $COMPOSE logs -f --tail=100
}

cmd_restart() {
    show_header
    echo -e "${YELLOW}Restarting VPN services...${NC}"
    $COMPOSE restart
    echo -e "${GREEN}✓ Services restarted successfully.${NC}"
}

cmd_stop() {
    show_header
    echo -e "${YELLOW}Stopping VPN services...${NC}"
    $COMPOSE stop
    echo -e "${GREEN}✓ Services stopped.${NC}"
}

cmd_start() {
    show_header
    echo -e "${YELLOW}Starting VPN services...${NC}"
    $COMPOSE up -d
    echo -e "${GREEN}✓ Services started.${NC}"
}

cmd_update() {
    show_header
    echo -e "${YELLOW}Pulling latest container images...${NC}"
    $COMPOSE pull
    echo -e "${YELLOW}Recreating containers with latest updates...${NC}"
    $COMPOSE up -d --force-recreate
    echo -e "${GREEN}✓ VPN services successfully updated!${NC}"
}

cmd_backup() {
    show_header
    BACKUP_DIR="${SCRIPT_DIR}/backups"
    mkdir -p "$BACKUP_DIR"
    chmod 700 "$BACKUP_DIR"
    TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
    BACKUP_FILE="${BACKUP_DIR}/vpn_backup_${TIMESTAMP}.tar.gz"

    echo -e "${YELLOW}Backing up configurations and client profiles...${NC}"
    BACKUP_TARGETS=()
    [ -d "${SCRIPT_DIR}/config" ] && BACKUP_TARGETS+=(config)
    [ -d "${SCRIPT_DIR}/xray" ] && BACKUP_TARGETS+=(xray)
    [ -f "${SCRIPT_DIR}/.env" ] && BACKUP_TARGETS+=(.env)

    if [ ${#BACKUP_TARGETS[@]} -gt 0 ]; then
        tar -czf "$BACKUP_FILE" -C "${SCRIPT_DIR}" "${BACKUP_TARGETS[@]}"
        # Set backup to owner-only read (contains private keys and passwords)
        chmod 600 "$BACKUP_FILE"
        echo -e "${GREEN}✓ Backup successfully created (owner-only permissions):${NC}"
        echo -e "  File: ${BOLD}${BACKUP_FILE}${NC}"
    else
        echo -e "${RED}Error: No config directories found to backup.${NC}"
    fi
}

# Helper: generate bcrypt hash from plaintext password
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
    printf '%s' "$raw_hash" | sed 's/\$/\$\$/g'
}

cmd_password() {
    show_header
    echo -e "${YELLOW}Change WireGuard Web UI Admin Password${NC}"
    read -rsp "Enter new admin password: " NEW_PASS
    echo ""
    if [ -z "$NEW_PASS" ]; then
        echo -e "${RED}Password cannot be empty.${NC}"
        exit 1
    fi

    if [ ! -f "${SCRIPT_DIR}/.env" ]; then
        echo -e "${RED}Error: .env file not found. Run deploy.sh first.${NC}"
        exit 1
    fi

    echo -e "  Generating bcrypt hash..."
    RAW_HASH=$(generate_bcrypt_hash "$NEW_PASS")
    if [ -z "$RAW_HASH" ]; then
        echo -e "${RED}Failed to generate password hash. Is Docker running?${NC}"
        exit 1
    fi
    ESCAPED_HASH=$(escape_hash_for_env "$RAW_HASH")

    # Update PASSWORD (use | delimiter to avoid issues with special chars)
    sed -i "s|^PASSWORD=.*|PASSWORD=\"${NEW_PASS}\"|" "${SCRIPT_DIR}/.env"

    # Update or add PASSWORD_HASH
    if grep -q "^PASSWORD_HASH=" "${SCRIPT_DIR}/.env"; then
        # Remove old line and append new (avoids sed issues with $ in hash)
        grep -v "^PASSWORD_HASH=" "${SCRIPT_DIR}/.env" > "${SCRIPT_DIR}/.env.tmp"
        printf 'PASSWORD_HASH=%s\n' "$ESCAPED_HASH" >> "${SCRIPT_DIR}/.env.tmp"
        mv "${SCRIPT_DIR}/.env.tmp" "${SCRIPT_DIR}/.env"
    else
        printf 'PASSWORD_HASH=%s\n' "$ESCAPED_HASH" >> "${SCRIPT_DIR}/.env"
    fi
    chmod 600 "${SCRIPT_DIR}/.env"

    echo -e "${YELLOW}Restarting wg-easy container to apply new password...${NC}"
    $COMPOSE up -d --force-recreate wg-easy
    echo -e "${GREEN}✓ Password updated successfully!${NC}"
}

show_menu() {
    show_header
    echo "  1) Status & Connected Peers"
    echo "  2) Live Logs"
    echo "  3) Start All Services"
    echo "  4) Stop All Services"
    echo "  5) Restart All Services"
    echo "  6) Update Containers to Latest Version"
    echo "  7) Backup VPN Configs & Profiles"
    echo "  8) Change Web UI Password"
    echo "  9) Launch Cloudflare Stealth Tunnel (VPS IP 100% Hidden)"
    echo " 10) Launch Web UI Cloudflare Dashboard Tunnel"
    echo "  0) Exit"
    echo ""
    read -rp "Select an option [0-10]: " choice
    case "$choice" in
        1) cmd_status ;;
        2) cmd_logs ;;
        3) cmd_start ;;
        4) cmd_stop ;;
        5) cmd_restart ;;
        6) cmd_update ;;
        7) cmd_backup ;;
        8) cmd_password ;;
        9) bash "${SCRIPT_DIR}/stealth-tunnel.sh" ;;
        10) bash "${SCRIPT_DIR}/tunnel.sh" ;;
        0) exit 0 ;;
        *) echo -e "${RED}Invalid option.${NC}" ;;
    esac
}

ACTION="${1:-menu}"
case "$ACTION" in
    status) cmd_status ;;
    logs) cmd_logs ;;
    start) cmd_start ;;
    stop) cmd_stop ;;
    restart) cmd_restart ;;
    update) cmd_update ;;
    backup) cmd_backup ;;
    password) cmd_password ;;
    stealth) bash "${SCRIPT_DIR}/stealth-tunnel.sh" ;;
    tunnel) bash "${SCRIPT_DIR}/tunnel.sh" ;;
    menu) show_menu ;;
    *)
        echo "Usage: $0 {status|logs|start|stop|restart|update|backup|password|stealth|tunnel|menu}"
        exit 1
        ;;
esac
