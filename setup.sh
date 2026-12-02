#!/usr/bin/env bash
# ==============================================================================
# VPS One-Click Setup Script (Optimized for Hysteria 2 / QUIC)
# Repository: https://github.com/obace/hhhyyysa32
# Features:
#   - Non-interactive Debian/Ubuntu package update & core tools install
#   - Idempotent 1GB Swap setup (container-safe, fallocate with dd fallback)
#   - BBR + FQ pacing + UDP buffer (16MB) + low swappiness tuning for Hysteria 2
# ==============================================================================

set -euo pipefail

SWAP_FILE="/var/swap"
SWAP_SIZE_MB=1024
SYSCTL_FILE="/etc/sysctl.d/99-zz-hy2-bbr.conf"
AUTO_REBOOT=false

for arg in "$@"; do
  case "$arg" in
    --reboot)
      AUTO_REBOOT=true
      ;;
    --no-swap)
      SWAP_SIZE_MB=0
      ;;
    -h|--help)
      echo "Usage: $0 [--reboot] [--no-swap]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg"
      echo "Usage: $0 [--reboot] [--no-swap]"
      exit 1
      ;;
  esac
done

if [ "${EUID}" -ne 0 ]; then
  echo "Error: Please run this script as root!"
  exit 1
fi

if ! command -v apt-get >/dev/null 2>&1; then
  echo "Error: This script only supports Debian/Ubuntu systems with apt-get."
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

echo "=================================================="
echo "Starting VPS Setup (Optimized for Hysteria 2)..."
echo "=================================================="

# 1. Update & Upgrade Packages
echo "[1/4] Updating and upgrading packages..."
apt-get update -y
apt-get upgrade -y \
  -o Dpkg::Options::="--force-confdef" \
  -o Dpkg::Options::="--force-confold"

# 2. Install Core Dependencies
echo "[2/4] Installing core dependencies..."
apt-get install -y \
  curl wget socat vim screen cron iptables unzip sudo git ca-certificates iproute2

# 3. Configure Swap (idempotent & container-safe)
echo "[3/4] Configuring Swap..."
if [ "$SWAP_SIZE_MB" -eq 0 ]; then
  echo "Swap setup skipped (--no-swap)."
elif swapon --show --noheadings 2>/dev/null | grep -q .; then
  echo "Swap is already active:"
  swapon --show
elif [ -f "$SWAP_FILE" ]; then
  chmod 0600 "$SWAP_FILE"
  if swapon "$SWAP_FILE" 2>/dev/null; then
    if ! grep -q "^${SWAP_FILE}[[:space:]]" /etc/fstab; then
      echo "${SWAP_FILE} none swap sw 0 0" >> /etc/fstab
    fi
    echo "Existing swap file activated."
  else
    echo "Warning: Failed to activate existing swap (unsupported in container?). Skipping."
  fi
else
  if (fallocate -l "${SWAP_SIZE_MB}M" "$SWAP_FILE" 2>/dev/null || \
      dd if=/dev/zero of="$SWAP_FILE" bs=1M count="$SWAP_SIZE_MB" status=none) && \
     chmod 0600 "$SWAP_FILE" && \
     mkswap "$SWAP_FILE" >/dev/null && \
     swapon "$SWAP_FILE" 2>/dev/null; then
    if ! grep -q "^${SWAP_FILE}[[:space:]]" /etc/fstab; then
      echo "${SWAP_FILE} none swap sw 0 0" >> /etc/fstab
    fi
    echo "1GB Swap configured and activated."
  else
    rm -f "$SWAP_FILE"
    echo "Warning: Unable to enable Swap in this environment. Skipping."
  fi
fi

# 4. Enable BBR + FQ + Hysteria 2 UDP Buffer Tuning
echo "[4/4] Applying BBR & Hysteria 2 (QUIC/UDP) sysctl tuning..."
modprobe tcp_bbr 2>/dev/null || true

# Clean conflicting keys from /etc/sysctl.conf if present
if [ -f /etc/sysctl.conf ]; then
  for key in \
    net.core.default_qdisc \
    net.ipv4.tcp_congestion_control \
    net.core.rmem_max \
    net.core.wmem_max \
    net.core.rmem_default \
    net.core.wmem_default \
    vm.swappiness; do
    sed -i "/^[[:space:]]*${key}[[:space:]]*=/d" /etc/sysctl.conf
  done
fi

mkdir -p /etc/sysctl.d
cat > "$SYSCTL_FILE" << 'EOF'
# TCP BBR + FQ pacing (FQ also benefits Hysteria 2 / QUIC packet pacing)
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# Increase UDP/socket buffer limits for Hysteria 2 (quic-go)
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 262144
net.core.wmem_default = 262144

# Prefer RAM over Swap to avoid proxy latency spikes
vm.swappiness = 10
EOF

if sysctl -p "$SYSCTL_FILE"; then
  echo "Sysctl settings applied via $SYSCTL_FILE."
else
  echo "Warning: Some sysctl parameters could not be applied (possibly restricted in container)."
fi

echo "=================================================="
echo "Setup complete!"
echo "  TCP CC   : $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo 'N/A')"
echo "  Qdisc    : $(sysctl -n net.core.default_qdisc 2>/dev/null || echo 'N/A')"
echo "  UDP Max  : rmem=$(sysctl -n net.core.rmem_max 2>/dev/null || echo 'N/A'), wmem=$(sysctl -n net.core.wmem_max 2>/dev/null || echo 'N/A')"
echo "  Swappiness: $(sysctl -n vm.swappiness 2>/dev/null || echo 'N/A')"

if [ -f /var/run/reboot-required ]; then
  if [ "$AUTO_REBOOT" = true ]; then
    echo "Reboot required. System will reboot in 5 seconds..."
    sleep 5
    reboot
  else
    echo "Notice: System updates require a reboot (/var/run/reboot-required). Run 'reboot' when ready."
  fi
elif [ "$AUTO_REBOOT" = true ]; then
  echo "System will reboot in 5 seconds..."
  sleep 5
  reboot
fi
echo "=================================================="
