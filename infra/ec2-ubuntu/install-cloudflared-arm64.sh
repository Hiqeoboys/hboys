#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Hiqeo Cloudflare Tunnel Installer — STRICT linux/arm64 (aarch64) ONLY
# Target: AWS EC2 Ubuntu 26.04 LTS (Resolute) arm64
#
# Installs official arm64 `cloudflared`, enforces `--post-quantum` and
# `--protocol quic` via systemd drop-in override, and stages /etc/cloudflared.
# ==============================================================================

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Jalankan skrip ini sebagai root (sudo)." >&2
  exit 1
fi

ARCH="$(uname -m)"
DPKG_ARCH="$(dpkg --print-architecture)"
if [[ "${ARCH}" != "aarch64" || "${DPKG_ARCH}" != "arm64" ]]; then
  echo "ERROR: Arsitektur tidak didukung (${ARCH} / ${DPKG_ARCH}). Skrip ini khusus linux/arm64 (aarch64)." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEBIAN_FRONTEND=noninteractive

echo "[1/4] Memasang prasyarat paket..."
apt-get update -y
apt-get install -y --no-install-recommends ca-certificates curl gnupg

echo "[2/4] Memasang cloudflared resmi khusus arm64..."
install -m 0755 -d /usr/share/keyrings
if [[ ! -f /usr/share/keyrings/cloudflare-main.gpg ]]; then
  curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg \
    -o /usr/share/keyrings/cloudflare-main.gpg
  chmod 0644 /usr/share/keyrings/cloudflare-main.gpg
fi

# Gunakan repo resmi Cloudflare dengan [arch=arm64]; fallback ke .deb arm64 resmi jika codename belum diterbitkan
# shellcheck disable=SC1091
. /etc/os-release
CF_CODENAME="${VERSION_CODENAME:-resolute}"
cat <<EOF > /etc/apt/sources.list.d/cloudflared.list
deb [arch=arm64 signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared ${CF_CODENAME} main
EOF

if apt-get update -y && apt-get install -y --no-install-recommends cloudflared; then
  echo "  -> cloudflared terpasang via repositori APT resmi [arch=arm64]."
else
  echo "  -> Repo APT '${CF_CODENAME}' belum tersedia; memasang paket .deb arm64 resmi dari GitHub Releases..."
  rm -f /etc/apt/sources.list.d/cloudflared.list
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "${TMP_DIR}"' EXIT
  curl -fsSL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64.deb" \
    -o "${TMP_DIR}/cloudflared-linux-arm64.deb"
  dpkg -i "${TMP_DIR}/cloudflared-linux-arm64.deb"
  apt-get install -f -y --no-install-recommends
fi

# Pastikan binary benar-benar ARM64
file "$(command -v cloudflared)" | grep -qiE 'aarch64|arm64' || {
  echo "ERROR: Binary cloudflared bukan ARM64!" >&2
  exit 1
}
cloudflared --version

echo "[3/4] Menyiapkan direktori /etc/cloudflared dan template config..."
install -d -m 0750 /etc/cloudflared
if [[ ! -f /etc/cloudflared/config.yml ]]; then
  install -m 0640 "${SCRIPT_DIR}/cloudflared-config.example.yml" /etc/cloudflared/config.yml
  echo "  -> Template disalin ke /etc/cloudflared/config.yml (isi UUID tunnel & path credentials sebelum start)."
else
  echo "  -> /etc/cloudflared/config.yml sudah ada; tidak ditimpa."
fi

echo "[4/4] Mengonfigurasi systemd drop-in (--post-quantum + --protocol quic)..."
if [[ ! -f /etc/systemd/system/cloudflared.service ]]; then
  cat <<'EOF' > /etc/systemd/system/cloudflared.service
[Unit]
Description=Cloudflare Tunnel (Hiqeo Post-Quantum Zero-Open-Port)
After=network-online.target nginx.service
Wants=network-online.target

[Service]
Type=notify
TimeoutStartSec=30
ExecStart=/usr/bin/cloudflared --no-autoupdate --config /etc/cloudflared/config.yml tunnel run
Restart=on-failure
RestartSec=5s
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadOnlyPaths=/etc/cloudflared

[Install]
WantedBy=multi-user.target
EOF
fi

install -d -m 0755 /etc/systemd/system/cloudflared.service.d
cat <<'EOF' > /etc/systemd/system/cloudflared.service.d/override.conf
[Service]
ExecStart=
ExecStart=/usr/bin/cloudflared --no-autoupdate --post-quantum --protocol quic --config /etc/cloudflared/config.yml tunnel run
EOF

systemctl daemon-reload
echo "SUKSES: cloudflared (arm64) + systemd override --post-quantum siap."
echo "Langkah berikutnya:"
echo "  1. Autentikasi & buat tunnel: cloudflared tunnel login && cloudflared tunnel create hiqeo-api"
echo "  2. Edit /etc/cloudflared/config.yml dengan Tunnel UUID dan path JSON credentials (chmod 600)."
echo "  3. Aktifkan layanan: systemctl enable --now cloudflared && systemctl status cloudflared"
