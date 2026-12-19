# Hiqeo AWS EC2 Ubuntu 26.04 LTS (`arm64`) — Post-Quantum & Zero-Trust Deploy Pack

Paket konfigurasi produksi untuk menjalankan backend Node.js + PostgreSQL + Nginx PQC (`X25519MLKEM768`) + Cloudflare Tunnel di **AWS EC2 Graviton (`aarch64` / `arm64`) Ubuntu 26.04 LTS (`resolute`)** dengan OpenSSL 3.5+ native.

## Daftar Berkas

- `harden-ubuntu-2604-arm64.sh` — Hardening OS Ubuntu 26.04 `arm64` (validasi arsitektur & distro, `unattended-upgrades`, SSH hardening, kernel `sysctl`, UFW, user non-root `hiqeo`, serta pemasangan opsional hardening PostgreSQL).
- `postgresql-hardening.conf` & `pg_hba.hardened.conf` — Bind `localhost`, `scram-sha-256`, TLS 1.3, `statement_timeout = 5000ms`, `idle_in_transaction_session_timeout = 10000ms`, dan PQC `ssl_groups = 'X25519MLKEM768:X25519'` (otomatis fallback ke `ssl_ecdh_curve = 'X25519'` pada PG <= 17).
- `nginx-pqc.conf` — Reverse proxy TLS 1.3-only dengan `X25519MLKEM768:X25519`, cipher 256-bit (`TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256`), Cloudflare Authenticated Origin Pulls (mTLS), sanitasi header, dan `CF-Connecting-IP` dari rentang resmi Cloudflare.
- `cloudflared-config.example.yml` & `install-cloudflared-arm64.sh` — Instalasi resmi `cloudflared` khusus `arm64` + override `systemd` dengan `--post-quantum` dan `--protocol quic` agar AWS Security Group dapat memakai **0 inbound ports**.
- `hiqeo-api.service` — Unit `systemd` sandboxed untuk Node.js (user non-root `hiqeo`, `EnvironmentFile=/etc/hiqeo/backend.env` mode `0600`, tanpa `MemoryDenyWriteExecute=true` agar V8 JIT stabil).
- `verify-ec2-pqc.sh` — Skrip audit native OpenSSL 3.5+, binding socket `127.0.0.1`, negosiasi TLS 1.3 `X25519MLKEM768`, security headers, UFW, dan skor `systemd-analyze security`.

## Urutan Penerapan Aman di AWS EC2 (`arm64`)

> **PERINGATAN LOCKOUT:** Sebelum menutup port SSH `22` (`--zero-open-ports` atau menghapus rule port 22 di AWS Security Group), **uji terlebih dahulu akses masuk melalui AWS Systems Manager (SSM) Session Manager atau Tailscale** pada sesi terminal terpisah dan pastikan login berhasil.

1. **Verifikasi akses alternatif (SSM / Tailscale) dan siapkan kunci SSH:**
   Pastikan IAM Instance Profile memiliki policy `AmazonSSMManagedInstanceCore` dan `aws ssm start-session --target <instance-id>` berhasil.
2. **Terapkan hardening OS & PostgreSQL:**
   ```bash
   chmod +x infra/ec2-ubuntu/*.sh
   # Opsi A — Zero-Open-Port (setelah SSM / Tailscale teruji):
   sudo ./infra/ec2-ubuntu/harden-ubuntu-2604-arm64.sh --zero-open-ports --apply-pg-config
   # Opsi B — Pertahankan SSH hanya dari IP kantor/admin tetap:
   # sudo ./infra/ec2-ubuntu/harden-ubuntu-2604-arm64.sh --allow-ssh-cidr <ADMIN_IP>/32 --apply-pg-config
   ```
3. **Jalankan migrasi PostgreSQL, setel sandi `hiqeo_admin_panel`, dan daftarkan TOTP MFA admin (tanpa `psql` manual):**
   ```bash
   cd /opt/hiqeo/backend
   MIGRATION_DATABASE_URL="postgresql://postgres:<PG_OWNER_PW>@127.0.0.1:5432/hiqeo" \
     node scripts/admin_security_cli.mjs migrate --env /etc/hiqeo/backend.env
   MIGRATION_DATABASE_URL="postgresql://postgres:<PG_OWNER_PW>@127.0.0.1:5432/hiqeo" \
     node scripts/admin_security_cli.mjs set-admin-role-password --env /etc/hiqeo/backend.env
   node scripts/admin_security_cli.mjs enroll-mfa --email ops@hiqeo.app --verify --env /etc/hiqeo/backend.env
   node scripts/admin_security_cli.mjs status --env /etc/hiqeo/backend.env
   ```
   *Catatan:* Hard-delete di Admin Database Explorer berjalan lewat RPC `SECURITY DEFINER` single-row `public.admin_delete_allowlisted_row(...)` sehingga role `hiqeo_admin_panel` tidak pernah membutuhkan `GRANT DELETE` langsung pada tabel.
   *Catatan PostgreSQL PQC:* PostgreSQL 18+ mendukung `ssl_groups = 'X25519MLKEM768:X25519'`. Pada PostgreSQL <= 17, skrip hardening otomatis menggantinya menjadi `ssl_ecdh_curve = 'X25519'` agar layanan tidak gagal start.
4. **Siapkan environment produksi dan unit `hiqeo-api.service`:**
   ```bash
   sudo install -m 0600 -o hiqeo -g hiqeo /opt/hiqeo/backend/.env.example /etc/hiqeo/backend.env
   # Edit /etc/hiqeo/backend.env: isi secret acak >= 32 karakter (termasuk BFF_HMAC_SECRET, R2_PUBLIC_BUCKET, R2_PRIVATE_BUCKET)
   sudo install -m 0644 infra/ec2-ubuntu/hiqeo-api.service /etc/systemd/system/hiqeo-api.service
   sudo systemctl daemon-reload
   sudo systemctl enable --now hiqeo-api
   ```
5. **Pasang sertifikat origin & Nginx PQC:**
   - Simpan Cloudflare Origin Certificate di `/etc/ssl/hiqeo/origin-cert.pem` dan private key (`0600`) di `/etc/ssl/hiqeo/origin-key.pem`.
   - Jika memakai Direct HTTPS + mTLS, unduh Cloudflare Authenticated Origin Pull CA ke `/etc/ssl/cloudflare/authenticated_origin_pull_ca.pem` (untuk mode tunnel-only lokal, ubah `ssl_verify_client off;` dan bind `listen 127.0.0.1:443 ssl http2;`).
   ```bash
   sudo install -m 0644 infra/ec2-ubuntu/nginx-pqc.conf /etc/nginx/sites-available/hiqeo-api.conf
   sudo ln -sf /etc/nginx/sites-available/hiqeo-api.conf /etc/nginx/sites-enabled/hiqeo-api.conf
   sudo rm -f /etc/nginx/sites-enabled/default
   sudo nginx -t && sudo systemctl reload nginx
   ```
6. **Pasang Cloudflare Tunnel (`arm64`, `--post-quantum`):**
   ```bash
   sudo ./infra/ec2-ubuntu/install-cloudflared-arm64.sh
   # Login, buat tunnel, isi /etc/cloudflared/config.yml, lalu:
   sudo systemctl enable --now cloudflared
   ```
   Setelah tunnel aktif dan traffic HTTPS mengalir lancar, tutup seluruh inbound rule (0 inbound ports) pada AWS EC2 Security Group.
7. **Verifikasi Post-Quantum & Hardening secara menyeluruh:**
   ```bash
   sudo ./infra/ec2-ubuntu/verify-ec2-pqc.sh --domain api.hiqeo.app --origin 127.0.0.1 --api-port 3000
   ```
