#!/usr/bin/env bash
# Preferred now: infra/ansible/playbook.yml (see infra/README.md); this script is the manual fallback.
# ResideFix — one-time setup of the Azure VM (Ubuntu 24.04) that Jenkins deploys to.
#
# Installs Docker and Docker Compose from Ubuntu's own packages, adds 2 GB of swap
# (the B2ats_v2 size has only 1 GB of RAM), lets the admin user run Docker, and
# creates the folder the Jenkins "Deploy to Azure" stage copies compose.yaml into.
#
# Run it once, as root, in one of these ways:
#   - Azure portal → the VM → Operations → Run command → RunShellScript → paste this file
#   - ssh azureuser@<vm> 'sudo bash -s' < scripts/azure-vm-setup.sh
# Running it again is safe: every step checks whether it is already done.
set -euo pipefail

APP_USER="${APP_USER:-azureuser}"
APP_DIR="/home/${APP_USER}/residefix"
SWAP_FILE=/swapfile
SWAP_SIZE=2G

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root (sudo bash $0)" >&2
  exit 1
fi

echo "==> Docker"
if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get install -y -q docker.io docker-compose-v2 curl
fi
systemctl enable --now docker
docker --version
docker compose version

echo "==> Swap (${SWAP_SIZE})"
if ! swapon --show=NAME --noheadings | grep -qx "$SWAP_FILE"; then
  if [ ! -f "$SWAP_FILE" ]; then
    fallocate -l "$SWAP_SIZE" "$SWAP_FILE"
    chmod 600 "$SWAP_FILE"
    mkswap "$SWAP_FILE"
  fi
  swapon "$SWAP_FILE"
fi
grep -q "^$SWAP_FILE " /etc/fstab || echo "$SWAP_FILE none swap sw 0 0" >> /etc/fstab
free -h

echo "==> Docker access for ${APP_USER}"
usermod -aG docker "$APP_USER"

echo "==> App folder ${APP_DIR}"
# compose.yaml has build: ./backend and ./frontend; the VM never builds, but the folders
# must exist for Compose to load the file.
install -d -o "$APP_USER" -g "$APP_USER" "$APP_DIR" "$APP_DIR/backend" "$APP_DIR/frontend"

echo "ResideFix VM is ready. Jenkins can now deploy to it."
