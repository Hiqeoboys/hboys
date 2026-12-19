#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Hiqeo Post-Quantum TLS 1.3 & Host Hardening Audit (Ubuntu 26.04 arm64)
#
# Usage:
#   sudo ./verify-ec2-pqc.sh --domain api.hiqeo.app [--origin 127.0.0.1] [--api-port 3000]
# ==============================================================================

DOMAIN="api.hiqeo.app"
ORIGIN_HOST="127.0.0.1"
API_PORT="3000"
PG_PORT="5432"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --domain)
      DOMAIN="${2:-}"
      shift 2
      ;;
    --origin)
      ORIGIN_HOST="${2:-}"
      shift 2
      ;;
    --api-port)
      API_PORT="${2:-3000}"
      shift 2
      ;;
    --pg-port)
      PG_PORT="${2:-5432}"
      shift 2
      ;;
    *)
      echo "ERROR: Argumen tidak dikenal: $1" >&2
      exit 1
      ;;
  esac
done

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

pass() { echo "[PASS] $*"; PASS_COUNT=$((PASS_COUNT + 1)); }
warn() { echo "[WARN] $*"; WARN_COUNT=$((WARN_COUNT + 1)); }
fail() { echo "[FAIL] $*"; FAIL_COUNT=$((FAIL_COUNT + 1)); }

echo "=== 1. Architecture & OpenSSL 3.5+ Native PQC Check ==="
ARCH="$(uname -m)"
if [[ "${ARCH}" == "aarch64" ]]; then
  pass "Architecture is aarch64 (linux/arm64)"
else
  fail "Architecture is '${ARCH}', expected 'aarch64'"
fi

OPENSSL_VER="$(openssl version 2>/dev/null || echo 'missing')"
echo "  OpenSSL: ${OPENSSL_VER}"
if echo "${OPENSSL_VER}" | grep -Eq 'OpenSSL 3\.([5-9]|[1-9][0-9])\.'; then
  pass "OpenSSL 3.5+ detected (${OPENSSL_VER})"
else
  fail "OpenSSL 3.5+ required for native ML-KEM, found: ${OPENSSL_VER}"
fi

if openssl list -tls1_3 -tls-groups 2>/dev/null | grep -qi 'X25519MLKEM768' \
  || openssl list -tls-groups 2>/dev/null | grep -qi 'X25519MLKEM768'; then
  pass "OpenSSL native PQC group X25519MLKEM768 available"
else
  fail "X25519MLKEM768 group NOT available in OpenSSL"
fi

echo ""
echo "=== 2. Socket Binding Audit (Node.js :${API_PORT} & PostgreSQL :${PG_PORT} Loopback Only) ==="
SS_OUT="$(ss -tulpn 2>/dev/null || true)"

check_loopback_port() {
  local name="$1"
  local port="$2"
  local lines
  lines="$(echo "${SS_OUT}" | grep -E "[:.]${port}[[:space:]]" || true)"
  if [[ -z "${lines}" ]]; then
    warn "${name} tidak terdeteksi listen pada port ${port}"
    return
  fi
  if echo "${lines}" | grep -Eq '(0\.0\.0\.0|\*|\[::\]):'"${port}"'[[:space:]]'; then
    fail "${name} terikat ke wildcard publik (0.0.0.0 / [::]) pada port ${port}!"
    echo "${lines}"
  else
    pass "${name} pada port ${port} terikat ketat ke loopback (127.0.0.1 / [::1])"
  fi
}

check_loopback_port "Node.js API" "${API_PORT}"
check_loopback_port "PostgreSQL" "${PG_PORT}"

echo ""
echo "=== 3. TLS 1.3 Post-Quantum Handshake & 256-bit Cipher Audit ==="
audit_tls_endpoint() {
  local label="$1"
  local target="$2"
  local sni="$3"
  local out
  out="$(openssl s_client -connect "${target}:443" -servername "${sni}" -tls1_3 -groups X25519MLKEM768 </dev/null 2>&1 || true)"

  if echo "${out}" | grep -qi 'TLSv1\.3'; then
    pass "${label}: TLSv1.3 negotiated"
  else
    fail "${label}: TLSv1.3 handshake gagal pada ${target}:443 (SNI ${sni})"
    return
  fi

  if echo "${out}" | grep -qi 'X25519MLKEM768'; then
    pass "${label}: Hybrid PQC key exchange X25519MLKEM768 aktif"
  else
    fail "${label}: X25519MLKEM768 tidak ternegosiasi pada ${target}:443"
  fi

  if echo "${out}" | grep -Eq 'TLS_AES_256_GCM_SHA384|TLS_CHACHA20_POLY1305_SHA256'; then
    local cipher
    cipher="$(echo "${out}" | grep -Eo 'TLS_AES_256_GCM_SHA384|TLS_CHACHA20_POLY1305_SHA256' | head -n 1)"
    pass "${label}: Cipher 256-bit aktif (${cipher})"
  else
    fail "${label}: Cipher suite 256-bit (AES_256_GCM / CHACHA20) tidak aktif"
  fi
}

audit_tls_endpoint "Public Domain (${DOMAIN})" "${DOMAIN}" "${DOMAIN}"
audit_tls_endpoint "Local Origin (${ORIGIN_HOST})" "${ORIGIN_HOST}" "${DOMAIN}"

echo ""
echo "=== 4. HTTP Security Headers Audit (https://${DOMAIN}/health) ==="
HDRS="$(curl -sSI --max-time 10 "https://${DOMAIN}/health" 2>/dev/null || true)"
if [[ -z "${HDRS}" ]]; then
  warn "Gagal mengambil header HTTP dari https://${DOMAIN}/health"
else
  for h in "Strict-Transport-Security" "X-Frame-Options" "X-Content-Type-Options" "Referrer-Policy" "Permissions-Policy" "Content-Security-Policy"; do
    if echo "${HDRS}" | grep -qi "^${h}:"; then
      pass "Header ${h} hadir"
    else
      fail "Header ${h} HILANG pada https://${DOMAIN}/health"
    fi
  done

  if echo "${HDRS}" | grep -qi '^X-Powered-By:'; then
    fail "Header X-Powered-By masih terekspos!"
  else
    pass "Header X-Powered-By disembunyikan"
  fi

  if echo "${HDRS}" | grep -Eqi '^Server:.*nginx/[0-9]'; then
    fail "Versi Nginx masih bocor di header Server (aktifkan server_tokens off)!"
  else
    pass "Versi Nginx tidak bocor pada header Server"
  fi
fi

echo ""
echo "=== 5. Firewall (UFW) & systemd Sandbox Score ==="
if command -v ufw >/dev/null 2>&1; then
  UFW_STATUS="$(ufw status 2>/dev/null || true)"
  if echo "${UFW_STATUS}" | grep -qi 'Status: active'; then
    pass "UFW aktif"
  else
    fail "UFW tidak aktif"
  fi
else
  warn "ufw belum terpasang"
fi

if systemctl list-unit-files hiqeo-api.service >/dev/null 2>&1; then
  SEC_SUMMARY="$(systemd-analyze security hiqeo-api.service 2>/dev/null | tail -n 1 || true)"
  echo "  systemd-analyze security hiqeo-api.service -> ${SEC_SUMMARY}"
  if [[ -n "${SEC_SUMMARY}" ]]; then
    pass "Skor sandboxing hiqeo-api.service berhasil diaudit"
  else
    warn "Gagal membaca skor systemd-analyze security hiqeo-api.service"
  fi
else
  warn "Unit hiqeo-api.service belum terpasang di /etc/systemd/system/"
fi

echo ""
echo "=== RINGKASAN AUDIT ==="
echo "PASS: ${PASS_COUNT} | WARN: ${WARN_COUNT} | FAIL: ${FAIL_COUNT}"
if [[ "${FAIL_COUNT}" -gt 0 ]]; then
  exit 1
fi
