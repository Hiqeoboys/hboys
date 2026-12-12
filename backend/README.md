# Hiqeo Self-Hosted Backend (AWS EC2 `t4g.medium` ARM64)

Backend mandiri Fastify (TypeScript, Node.js 22), PostgreSQL 16 + PostGIS, Redis 7 LRU, Background Worker, dan Caddy reverse proxy yang menggantikan seluruh ketergantungan Supabase pada satu instance AWS EC2 `t4g.medium` (2 vCPU ARM64 Graviton, 4 GiB RAM). Media objek tetap memakai Cloudflare R2 via Presigned PUT/GET URL.

## Arsitektur Container & Batas Memori (`docker-compose.yml`)

| Service | Peran | `mem_limit` | Catatan Konfigurasi |
|---|---|---:|---|
| `postgres` | PostgreSQL 16 + PostGIS 3.4 | `1650m` | `shared_buffers=1GB`, `work_mem=8MB`, `maintenance_work_mem=128MB`, `max_connections=60` (`postgres/postgresql.conf`) |
| `api` | Node.js 22 + Fastify HTTP & `/v1/ws` | `550m` | `PG_POOL_MAX=25` |
| `worker` | Worker antrean Redis (FCM push, WhatsApp SOS, R2 purge, cleanup) | `400m` | `WORKER_PG_POOL_MAX=8` |
| `redis` | Redis 7 Alpine cache katalog/feed + antrean job | `160m` | `maxmemory 128mb`, `allkeys-lru` |
| `caddy` | Reverse proxy + auto-HTTPS Let's Encrypt + rate limit + zstd/gzip | `150m` | Custom build `Dockerfile.caddy` + `caddy-ratelimit` |

---

## Panduan Deploy ke AWS EC2 `t4g.medium` (Ubuntu ARM64)

### 1. Salin `backend/` ke Server EC2
Dari komputer lokal (arah DNS A record `api.hiqeo.app` harus sudah mengarah ke IP Elastic/publik EC2, Security Group AWS buka port `22`, `80`, dan `443`):

```bash
rsync -avz --exclude node_modules --exclude dist ./backend/ ubuntu@<IP_EC2>:/opt/hiqeo/backend/
```

### 2. Siapkan Host Ubuntu ARM64 (Swap 2 GB, Docker, UFW, Log Rotation)
Masuk via SSH ke EC2 dan jalankan sekali pada VM baru:

```bash
ssh ubuntu@<IP_EC2>
cd /opt/hiqeo/backend
chmod +x scripts/*.sh
sudo ./scripts/setup_ec2_ubuntu_arm.sh
```

> Skrip ini membuat swap file 2 GB, memasang Docker + Docker Compose plugin, mengaktifkan UFW agar hanya port `22`, `80`, dan `443` yang terbuka ke publik (`5432` Postgres & `6379` Redis tetap terisolasi), serta mengonfigurasi rotasi log Docker.

### 3. Lengkapi `.env` Produksi
```bash
cp .env.example .env
nano .env
```
Isi seluruh nilai rahasia (`POSTGRES_PASSWORD`, `REDIS_PASSWORD`, `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, `ACADEMIC_EMAIL_PEPPER`, `SOS_SIGNING_SECRET`, `GOOGLE_OAUTH_CLIENT_IDS`, `R2_*`, `FCM_*`, `WHATSAPP_*`, `RESEND_API_KEY`, dan `SOURCE_SUPABASE_DB_URL` untuk langkah migrasi). Jangan pernah commit `.env` ke Git.

### 4. Nyalakan Stack Docker Compose
```bash
docker compose up -d --build postgres redis
docker compose up -d --build
docker compose ps
```
Pada boot pertama PostgreSQL kosong, `./postgres/init/01_schema.sql` dan `./postgres/init/02_seeds.sql` otomatis dijalankan.

### 5. Migrasi Skema & Data dari Supabase Lama (Cutover)
Pastikan `SOURCE_SUPABASE_DB_URL` di `.env` sudah diisi dengan connection string PostgreSQL Supabase lama (akses direct/session pooler IPv4):

```bash
./scripts/migrate_from_supabase.sh
```
Skrip akan mengekspor data dari Supabase (`pg_dump`), memuat ke PostgreSQL container `hiqeo_postgres`, dan mencetak perbandingan jumlah baris per tabel untuk verifikasi sebelum trafik dialihkan.

### 6. Aktifkan Backup Harian ke Cloudflare R2 Privat
Tambahkan cron harian (mis. pukul `02:30` UTC / `09:30` WIB) agar dump `.sql.gz` otomatis diunggah ke bucket privat `R2_BACKUP_BUCKET` dengan retensi 14 hari:

```bash
(crontab -l 2>/dev/null; echo "30 2 * * * /opt/hiqeo/backend/scripts/backup_to_r2.sh >> /var/log/hiqeo_backup.log 2>&1") | crontab -
```

### 7. Verifikasi Produksi & Load Test k6 (1.000 User Serentak)
1. Cek health endpoint melalui Caddy HTTPS:
   ```bash
   curl -fsS https://api.hiqeo.app/health
   ```
   Harus mengembalikan JSON status PostgreSQL dan Redis `"ok": true`.
2. Jalankan simulasi beban `50 -> 250 -> 1000 VU` menggunakan [loadtest/k6_1000_users.js](loadtest/k6_1000_users.js):
   ```bash
   k6 run -e BASE_URL=https://api.hiqeo.app loadtest/k6_1000_users.js
   ```
   Target threshold: `p(95) < 1500ms` dan error rate `< 1%`.
3. Build klien Flutter & Web dengan endpoint baru:
   - Flutter: `flutter build appbundle --dart-define=HIQEO_API_BASE_URL=https://api.hiqeo.app` (plus `MAPBOX_ACCESS_TOKEN`, `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_IOS_CLIENT_ID`).
   - Web Next.js: setel `NEXT_PUBLIC_API_BASE_URL=https://api.hiqeo.app` dan `HIQEO_API_BASE_URL=https://api.hiqeo.app`.

---

## Reset Leaderboard & Impor GPX ke PostgreSQL

### Reset Leaderboard Aman
Menghapus kelayakan peringkat hasil uji coba (`reached_summit = false, leaderboard_eligible = false` pada `public.hike_sessions`) serta membersihkan seluruh cache `leaderboard:*` di Redis tanpa menyentuh akun, profil, atau langganan Plus pengguna:

```bash
cd /opt/hiqeo/backend
chmod +x scripts/reset_leaderboard.sh
./scripts/reset_leaderboard.sh
# Opsional bila ingin menghapus total baris sesi pendakian uji coba:
# ./scripts/reset_leaderboard.sh --purge-hiking-sessions
```

### Impor / Sinkronisasi File GPX ke PostgreSQL AWS
Unggah folder berisi berkas `.gpx` ke container `hiqeo_api` dan jalankan skrip impor idempoten:

```bash
docker cp /tmp/hiqeo_gpx_import hiqeo_api:/tmp/gpx_import
docker cp /opt/hiqeo/backend/scripts/import_gpx_to_db.mjs hiqeo_api:/tmp/import_gpx_to_db.mjs
docker exec hiqeo_api node /tmp/import_gpx_to_db.mjs /tmp/gpx_import
```
