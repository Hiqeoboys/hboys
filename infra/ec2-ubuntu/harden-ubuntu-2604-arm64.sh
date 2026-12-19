#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Hiqeo OS Hardening Script — AWS EC2 Ubuntu 26.04 LTS (Resolute) arm64 ONLY
#
# Usage:
#   # Mode 1 (Recommended — Zero Open Ports via AWS SSM / Tailscale + Cloudflare Tunnel):
#   sudo ./harden-ubuntu-2604-arm64.sh --zero-open-ports
#
#   # Mode 2 (Restricted SSH from fixed admin CIDR):
#   sudo ./harden-ubuntu-2604-arm64.sh --allow-ssh-cidr 203.0.113.10/32
#
# Optional flags:
#   --apply-pg-config     Install PostgreSQL hardening drop-in + pg_hba.hardened.conf
#   --allow-https-cf      Allow 443/tcp only from official Cloudflare IPv4/IPv6 ranges (direct mTLS mode)
# ==============================================================================

ALLOW_SSH_CIDR=""
ZERO_OPEN_PORTS="false"
APPLY_PG_CONFIG="false"
ALLOW_HTTPS_CF="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --allow-ssh-cidr)
      ALLOW_SSH_CIDR="${2:-}"
      shift 2
      ;;
    --zero-open-ports)
      ZERO_OPEN_PORTS="true"
      shift
      ;;
    --apply-pg-config)
      APPLY_PG_CONFIG="true"
      shift
      ;;
    --allow-https-cf)
      ALLOW_HTTPS_CF="true"
      shift
      ;;
    *)
      echo "ERROR: Argumen tidak dikenal: $1" >&2
      exit 1
      ;;
  esac
done

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Jalankan skrip ini sebagai root (sudo)." >&2
  exit 1
fi

# 1. Strict architecture & OS verification (aarch64 + Ubuntu 26.04 Resolute)
ARCH="$(uname -m)"
if [[ "${ARCH}" != "aarch64" ]]; then
  echo "ERROR: Arsitektur terdeteksi '${ARCH}', wajib 'aarch64' (linux/arm64)." >&2
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo "ERROR: /etc/os-release tidak ditemukan." >&2
  exit 1
fi
# shellcheck disable=SC1091
. /etc/os-release
if [[ "${ID:-}" != "ubuntu" || "${VERSION_ID:-}" != "26.04" ]]; then
  echo "ERROR: Distro terdeteksi '${ID:-unknown} ${VERSION_ID:-unknown}'. Skrip ini khusus Ubuntu 26.04 LTS (resolute)." >&2
  exit 1
fi

# Safety guard: prevent accidental SSH lockout when running interactively over SSH
if [[ "${ZERO_OPEN_PORTS}" != "true" && -z "${ALLOW_SSH_CIDR}" ]]; then
  echo "ERROR: Tentukan mode UFW secara eksplisit agar tidak terkunci dari server:" >&2
  echo "  --zero-open-ports              (Tutup semua port inbound; pastikan AWS SSM / Tailscale sudah teruji!)" >&2
  echo "  --allow-ssh-cidr <IP/32>       (Izinkan SSH port 22 hanya dari CIDR admin Anda)" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEBIAN_FRONTEND=noninteractive

echo "[1/6] Memasang paket keamanan & mengaktifkan unattended-upgrades..."
apt-get update -y
apt-get install -y --no-install-recommends \
  unattended-upgrades apt-listchanges ufw fail2ban ca-certificates curl openssl

cat <<'EOF' > /etc/apt/apt.conf.d/20auto-upgrades
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF

cat <<'EOF' > /etc/apt/apt.conf.d/52hiqeo-unattended-upgrades
Unattended-Upgrade::Allowed-Origins {
  "${distro_id}:${distro_codename}-security";
  "${distro_id}ESMApps:${distro_codename}-apps-security";
  "${distro_id}ESM:${distro_codename}-infra-security";
};
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
EOF
systemctl enable --now unattended-upgrades

echo "[2/6] Membuat akun layanan non-root 'hiqeo' dan direktori terisolasi..."
if ! id -u hiqeo >/dev/null 2>&1; then
  useradd --system --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin hiqeo
fi
install -d -m 0750 -o root -g hiqeo /etc/hiqeo
install -d -m 0750 -o hiqeo -g hiqeo /var/log/hiqeo
install -d -m 0750 -o hiqeo -g hiqeo /run/hiqeo
if [[ -f /etc/hiqeo/backend.env ]]; then
  chown hiqeo:hiqeo /etc/hiqeo/backend.env
  chmod 0600 /etc/hiqeo/backend.env
fi

echo "[3/6] Hardening SSH (/etc/ssh/sshd_config.d/99-hiqeo-hardening.conf)..."
install -d -m 0755 /etc/ssh/sshd_config.d
cat <<'EOF' > /etc/ssh/sshd_config.d/99-hiqeo-hardening.conf
# Hiqeo Hardened SSH Policy
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
ChallengeResponseAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
MaxSessions 2
LoginGraceTime 30
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no
PermitEmptyPasswords no
ClientAliveInterval 300
ClientAliveCountMax 2
EOF
chmod 0644 /etc/ssh/sshd_config.d/99-hiqeo-hardening.conf
sshd -t
systemctl reload ssh || systemctl reload sshd || true

echo "[4/6] Hardening kernel sysctl (/etc/sysctl.d/99-hiqeo-security.conf)..."
cat <<'EOF' > /etc/sysctl.d/99-hiqeo-security.conf
# SYN flood & spoofing defense
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# Disable ICMP redirects & source routing (IPv4 + IPv6)
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.secure_redirects = 0
net.ipv4.conf.default.secure_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0

# Memory & kernel pointer hardening
kernel.randomize_va_space = 2
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.suid_dumpable = 0
EOF
chmod 0644 /etc/sysctl.d/99-hiqeo-security.conf
sysctl --system >/dev/null

echo "[5/6] Mengonfigurasi UFW Firewall (idempotent)..."
ufw --force reset
ufw default deny incoming
ufw default allow outgoing

if [[ -n "${ALLOW_SSH_CIDR}" ]]; then
  ufw allow from "${ALLOW_SSH_CIDR}" to any port 22 proto tcp comment 'Admin SSH restricted CIDR'
else
  echo "  -> Mode ZERO-OPEN-PORTS aktif (port 22 ditutup; kelola via AWS SSM Session Manager / Tailscale)."
fi

if [[ "${ALLOW_HTTPS_CF}" == "true" ]]; then
  echo "  -> Membuka 443/tcp khusus dari rentang IP resmi Cloudflare (mode mTLS Authenticated Origin Pulls)..."
  CF_CIDRS=(
    173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22
    141.101.64.0/18 108.162.192.0/18 190.93.240.0/20 188.114.96.0/20
    197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13
    104.24.0.0/14 172.64.0.0/13 131.0.72.0/22
    2400:cb00::/32 2606:4700::/32 2803:f800::/32 2405:b500::/32
    2405:8100::/32 2a06:98c0::/29 2c0f:f248::/32
  )
  for cidr in "${CF_CIDRS[@]}"; do
    ufw allow from "${cidr}" to any port 443 proto tcp comment 'Cloudflare Origin Pull'
  done
fi

ufw --force enable
ufw status verbose
systemctl enable --now fail2ban

echo "[6/6] Konfigurasi PostgreSQL Hardening (opsional via --apply-pg-config)..."
if [[ "${APPLY_PG_CONFIG}" == "true" ]]; then
  if [[ -d /etc/postgresql ]]; then
    PG_VER="$(find /etc/postgresql -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -Vr | head -n 1)"
    if [[ -n "${PG_VER}" && -d "/etc/postgresql/${PG_VER}/main" ]]; then
      PG_CONF_DIR="/etc/postgresql/${PG_VER}/main"
      install -d -m 0750 -o postgres -g postgres "${PG_CONF_DIR}/conf.d"

      PG_MAJOR="${PG_VER%%.*}"
      TMP_PG_CONF="$(mktemp)"
      cp "${SCRIPT_DIR}/postgresql-hardening.conf" "${TMP_PG_CONF}"
      if [[ "${PG_MAJOR}" -lt 18 ]]; then
        echo "  -> PostgreSQL ${PG_VER} (<= 17) terdeteksi: memakai fallback ssl_ecdh_curve = 'X25519' agar service tidak gagal start."
        sed -i "s/^ssl_groups = 'X25519MLKEM768:X25519'$/ssl_ecdh_curve = 'X25519'/" "${TMP_PG_CONF}"
      else
        echo "  -> PostgreSQL ${PG_VER} (>= 18) terdeteksi: mengaktifkan ssl_groups = 'X25519MLKEM768:X25519'."
      fi

      install -m 0640 -o postgres -g postgres "${TMP_PG_CONF}" "${PG_CONF_DIR}/conf.d/99-hiqeo-hardening.conf"
      rm -f "${TMP_PG_CONF}"

      if [[ -f "${PG_CONF_DIR}/pg_hba.conf" && ! -f "${PG_CONF_DIR}/pg_hba.conf.bak-pre-hardening" ]]; then
        cp -p "${PG_CONF_DIR}/pg_hba.conf" "${PG_CONF_DIR}/pg_hba.conf.bak-pre-hardening"
      fi
      install -m 0640 -o postgres -g postgres "${SCRIPT_DIR}/pg_hba.hardened.conf" "${PG_CONF_DIR}/pg_hba.conf"

      systemctl restart postgresql
      echo "  -> PostgreSQL ${PG_VER} berhasil di-hardening dan direstart."
    else
      echo "  -> Direktori cluster /etc/postgresql/<ver>/main tidak ditemukan; dilewati."
    fi
  else
    echo "  -> PostgreSQL belum terpasang di /etc/postgresql; dilewati."
  fi
else
  echo "  -> Lewati auto-apply PostgreSQL (tambahkan --apply-pg-config untuk menerapkan)."
fi

echo "SUKSES: Hardening OS Ubuntu 26.04 LTS arm64 selesai."
