#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────
# tune-network.sh — High-Speed Linux Kernel & BBR Network Optimizer
#
# Enables Google BBR Congestion Control, MTU Probing, and Buffer Tuning
# to maximize WireGuard streaming speeds and eliminate packet loss.
# ──────────────────────────────────────────────────────────────────────

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

if [ "$EUID" -ne 0 ]; then
    echo -e "${YELLOW}Please run with sudo or as root: sudo bash tune-network.sh${NC}"
    exit 1
fi

echo -e "${CYAN}"
echo "  ╔════════════════════════════════════════════════════════════╗"
echo "  ║      WireGuard VPS Network & BBR Congestion Optimizer      ║"
echo "  ╚════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

echo -e "${YELLOW}[1/4] Enabling Linux kernel BBR module...${NC}"
modprobe tcp_bbr 2>/dev/null || true
echo "tcp_bbr" > /etc/modules-load.d/bbr.conf 2>/dev/null || true

echo -e "${YELLOW}[2/4] Writing optimized network sysctl parameters...${NC}"
cat > /etc/sysctl.d/99-wireguard-tuning.conf << 'EOF'
# Enable IPv4 & IPv6 Packet Forwarding
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1

# Google BBR Congestion Control + FQ Queue Discipline
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# TCP Buffer Sizes (Optimized for High Bandwidth & 4K Streaming)
net.core.rmem_max = 67108864
net.core.wmem_max = 67108864
net.core.rmem_default = 65536
net.core.wmem_default = 65536
net.core.netdev_max_backlog = 10000
net.ipv4.tcp_rmem = 4096 87380 33554432
net.ipv4.tcp_wmem = 4096 65536 33554432

# Path MTU Probing (Prevents connection hangs / ICMP blackholes)
net.ipv4.tcp_mtu_probing = 1

# TCP Fast Open for faster connection handshakes
net.ipv4.tcp_fastopen = 3

# Memory and Socket Tuning
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
EOF

echo -e "${YELLOW}[3/4] Applying sysctl configurations...${NC}"
sysctl --system > /dev/null 2>&1 || sysctl -p /etc/sysctl.d/99-wireguard-tuning.conf > /dev/null 2>&1

echo -e "${YELLOW}[4/4] Verifying active congestion control...${NC}"
CURRENT_CC=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo "unknown")
CURRENT_QDISC=$(sysctl -n net.core.default_qdisc 2>/dev/null || echo "unknown")
IP_FWD=$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo "0")

echo ""
echo -e "${GREEN}  ✓ Network Tuning Complete!${NC}"
echo -e "  • Congestion Control : ${BOLD}${CURRENT_CC}${NC} (Google BBR)"
echo -e "  • Queue Discipline   : ${BOLD}${CURRENT_QDISC}${NC} (Fair Queuing)"
echo -e "  • IPv4 Forwarding    : ${BOLD}${IP_FWD}${NC} (Enabled)"
echo ""
