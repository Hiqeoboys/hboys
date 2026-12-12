#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Hiqeo Bootstrap: AWS EC2 Ubuntu ARM64 (t4g.medium, 2 vCPU, 4 GiB RAM)
# Mengonfigurasi:
#   1. Swap file 2 GB + tuning vm.swappiness=15
#   2. Docker Engine + Docker Compose v2 (arm64 native) + log rotation
#   3. UFW Firewall ketat (hanya port 22, 80, 443; tutup 5432 & 6379 publik)
#   4. AWS CLI v2 (aarch64) untuk upload backup Cloudflare R2 + cron harian
# ==============================================================================

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Jalankan skrip ini dengan sudo atau sebagai root." >&2
  exit 1
fi

ARCH="$(uname -m)"
if [[ "${ARCH}" != "aarch64" && "${ARCH}" != "arm64" ]]; then
  echo "WARNING: Arsitektur terdeteksi '${ARCH}', bukan ARM64 (aarch64). Melanjutkan..."
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "[1/6] Memasang paket sistem & keamanan dasar..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends \
  ca-certificates curl gnupg lsb-release unzip jq ufw fail2ban logrotate postgresql-client

echo "[2/6] Mengonfigurasi Swap 2 GB untuk mencegah OOM..."
if ! swapon --show | grep -q '/swapfile'; then
  if [[ ! -f /swapfile ]]; then
    fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
    chmod 600 /swapfile
    mkswap /swapfile
  fi
  swapon /swapfile
fi

if ! grep -q '^/swapfile ' /etc/fstab; then
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

cat <<'EOF' > /etc/sysctl.d/99-hiqeo-tuning.conf
vm.swappiness=15
vm.vfs_cache_pressure=50
net.core.somaxconn=4096
net.ipv4.tcp_max_syn_backlog=4096
EOF
sysctl --system >/dev/null

echo "[3/6] Mengonfigurasi Docker Engine & Docker Compose v2 (ARM64)..."
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  # shellcheck disable=SC1091
  . /etc/os-release
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

mkdir -p /etc/docker
cat <<'EOF' > /etc/docker/daemon.json
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
EOF
systemctl enable --now docker
systemctl restart docker

if [[ -n "${SUDO_USER:-}" ]]; then
  usermod -aG docker "${SUDO_USER}" || true
fi

echo "[4/6] Mengatur UFW Firewall (hanya buka 22, 80, 443; blokir 5432 & 6379)..."
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment 'SSH'
ufw allow 80/tcp comment 'HTTP ACME'
ufw allow 443/tcp comment 'HTTPS API'
ufw allow 443/udp comment 'HTTP/3 QUIC'
ufw deny 5432/tcp comment 'Block public PostgreSQL'
ufw deny 6379/tcp comment 'Block public Redis'
ufw --force enable
ufw status verbose

systemctl enable --now fail2ban

echo "[5/6] Memasang AWS CLI v2 (untuk upload backup Cloudflare R2)..."
if ! command -v aws >/dev/null 2>&1; then
  TMP_AWS="$(mktemp -d)"
  AWS_ARCH="aarch64"
  [[ "${ARCH}" == "x86_64" ]] && AWS_ARCH="x86_64"
  curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}.zip" -o "${TMP_AWS}/awscliv2.zip"
  unzip -q "${TMP_AWS}/awscliv2.zip" -d "${TMP_AWS}"
  "${TMP_AWS}/aws/install" --update
  rm -rf "${TMP_AWS}"
fi

echo "[6/6] Mengonfigurasi Log Rotation & Cron Backup Harian ke R2..."
cat <<'EOF' > /etc/logrotate.d/hiqeo
/var/log/hiqeo-*.log {
  daily
  rotate 14
  compress
  delaycompress
  missingok
  notifempty
  copytruncate
}
EOF

chmod +x "${BACKEND_DIR}/scripts/"*.sh

cat <<EOF > /etc/cron.d/hiqeo-backup
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# Jalankan setiap hari pukul 19:15 UTC (02:15 WIB)
15 19 * * * root ${BACKEND_DIR}/scripts/backup_to_r2.sh >> /var/log/hiqeo-backup.log 2>&1
EOF
chmod 644 /etc/cron.d/hiqeo-backup

echo "SUKSES: EC2 Ubuntu ARM64 siap menjalankan stack Hiqeo."
echo "Langkah berikutnya:"
echo "  1. Salin ${BACKEND_DIR}/.env.example menjadi ${BACKEND_DIR}/.env dan isi secret produksi."
echo "  2. Jalankan: cd ${BACKEND_DIR} && docker compose up -d --build"
