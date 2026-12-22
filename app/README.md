# Hiqeo

Aplikasi teman mendaki gunung untuk Android dan iOS. Isinya pelacakan, peta offline, navigasi jalur, chat komunitas, dan SOS.

Versi aplikasi `0.1.0+2` (pembaruan build Desember 2026, acuan commit `96ca52d`). Fokus pengerjaan saat ini ada pada hardening backend mandiri AWS EC2, paritas Android/iOS, dan persiapan rilis produksi.

> **Baca ini dulu.** Hiqeo cuma alat bantu. Ia tidak menggantikan persiapan, perlengkapan, pengalaman, registrasi pendakian resmi, atau tim SAR.
> SOS tidak menjamin bantuan datang. Siaran sekitar 5 km, push notification, dan pesan WhatsApp baru terkirim kalau jaringan, baterai, izin, dan perangkatnya mendukung. Aplikasi tidak pernah mengklaim sudah menghubungi Basarnas secara otomatis; tombol 115 dan 112 membuka dialer telepon di perangkat.
> Kalori dan estimasi waktu tiba hanya perkiraan. Data jalur dan peta bisa berubah dan bisa saja keliru, jadi keputusan navigasi tetap di tangan pengguna.

---

## Status build ini (handoff untuk orang berikutnya)

Dokumen ini menggantikan catatan Blueprint v1.0 (Oktober 2026). Repositori sudah bermigrasi penuh dari Supabase ke backend mandiri di AWS EC2, mengganti konsep Grup Chat dan BLE Mesh menjadi Sosial 2-tab (Komunitas dan Leaderboard), memperluas katalog gunung se-Indonesia, serta menambahkan portal Web dan Admin berbasis Next.js.

### Yang sudah masuk di gelombang Desember 2026

| Area | Perubahan utama di build ini |
|---|---|
| Backend mandiri (`backend/`) | Menggantikan Supabase dengan Fastify 5 (TypeScript, Node.js 22), PostgreSQL 16 + PostGIS, Redis 7, background worker (FCM, WhatsApp SOS, cleanup, purge R2), WebSocket `/v1/ws`, dan Cloudflare R2 dua bucket terpisah (publik dan privat). Migrasi SQL berjalan sampai `0026_security_hardening.sql`. |
| Hardening & Post-Quantum (`backend/`, `infra/ec2-ubuntu/`) | Reverse proxy memakai Caddy 2.10 (`backend/Caddyfile`) dengan TLS 1.3 + `X25519MLKEM768`, disertai paket deploy Ubuntu 26.04 LTS arm64 (Nginx PQC, Cloudflare Tunnel 0 inbound port, systemd sandbox, dan `verify-ec2-pqc.sh`). Portal admin memakai Zero-Trust BFF (HMAC-SHA256, sesi DB, TOTP MFA) dan role DB non-superuser `hiqeo_admin_panel`. Commit `96ca52d` (19 Des 2026) merapikan TLS 1.3 PQC di Caddy 2.10, binding internal Docker `api:3000`, serta mengizinkan `PG_SSL_MODE=disable` hanya untuk loopback dan Docker bridge lokal (`postgres`, `hiqeo_postgres`). |
| Web & Portal Admin (`app/web/`) | Aplikasi Next.js 15 berisi halaman marketing, katalog peta offline publik, halaman unduh APK, dan dashboard `/admin` (overview, moderasi laporan, verifikasi KTM mahasiswa, kurasi gunung, audit SOS, log audit, Database Explorer dengan allowlist dan masking, serta panel Monitoring error dan keamanan). |
| Katalog gunung & peta offline (`app/assets/geojson/`) | Bertambah menjadi 37 jalur di 31 gunung se-Indonesia (bukan lagi katalog kosong atau Jawa Barat saja). Area unduhan offline Mapbox dihitung dari poligon GeoJSON per jalur dengan fallback koridor GPX, ditambah pratinjau MapLibre dan tampilan rute 3D (`hiqeo_route_3d_map_view.dart`). |
| Pelacakan, analitik, pencapaian & Strava | Mendukung aktivitas Hiking (`/lacak/hiking`) dan Jogging (`/lacak/jogging`), guard kedatangan finish, sinkronisasi outbox dua arah (`HikeSyncOutboxWorker`), grafik sport science di riwayat, sistem pencapaian + streak + story card editor (`app/lib/features/achievements/`), serta impor Strava lewat OAuth atau berkas `.gpx`/`.tcx`/`.fit` (kuota 3x untuk Free, tanpa batas untuk Plus). |
| Sosial & komunitas | Menggantikan konsep Grup Chat dan BLE Mesh lama dengan 2 tab: Komunitas (chat realtime WebSocket, media R2, reply, `@mention` khusus FCM tanpa masuk inbox, mute, moderasi) dan Leaderboard (Mountains, Distance, Elevation dengan validasi rute di backend), plus daftar teman (`/teman`). Endpoint backend feed Jejak (`/v1/jejak/*`) dan smart ranker juga sudah tersedia. |
| SOS Hybrid, P3K & Panduan Pemula | Saat online mengirim siaran ke pengguna sekitar radius ketat 5 km (PostGIS `ST_DWithin`) dan kontak darurat (FCM + WhatsApp Cloud API), ditambah senter Morse dan sirene. Saat offline masuk antrean otomatis dengan aksi cepat geser 112/115, SMS darurat, dan salin koordinat. Panduan P3K (`/p3k`) dan Panduan Pemula (`/panduan-pemula`) sudah tersedia. |
| Kartu Pendakian v2 & ekspor video | 10 preset lama diganti 20 preset kanvas sudut tajam (`share_card_presets_1_to_5.dart` sampai `16_to_20.dart`) dengan kustomisasi warna, foto, dan video. Pipeline compositor video ber-overlay transparan sudah dibuat native di Android (`HiqeoVideoOverlayCompositor.kt`, `HiqeoFramesToVideoEncoder.kt`) dan iOS (`AppDelegate.swift` lewat AVFoundation). |
| Hiqeo Plus | Tiga paket: Tiket 1x Naik `Rp7.900` (3 hari), Paket Mahasiswa `Rp79.000/tahun` (verifikasi email akademik OTP atau KTM), dan Paket Tahunan `Rp149.000/tahun`. Mencakup cuaca rute (Open-Meteo), estimasi & itinerary, analitik lanjutan, rekap tahunan, dan cadangan cloud sesi gzip. |
| Paritas iOS & CI/CD | Kanal native iOS di `AppDelegate.swift` sudah sejajar dengan Android (kontak, file picker `.gpx`/`.tcx`/`.fit`, compositor/kompresor video, dialer, low power mode, eksklusi backup iCloud). `codemagic.yaml` menangani build `release-android` (AAB + APK), `release-ios-testflight`, dan `ios-unsigned-sideload`. |

### Yang sedang dikerjakan dan masih terbuka

1. Lengkapi secret produksi di `backend/.env` (atau `/etc/hiqeo/backend.env`) untuk cutover AWS EC2, terapkan migrasi `0001` sampai `0026`, setel sandi role `hiqeo_admin_panel` dan daftarkan TOTP MFA admin lewat `backend/scripts/admin_security_cli.mjs`, lalu jalankan audit `infra/ec2-ubuntu/verify-ec2-pqc.sh` serta load test `backend/loadtest/k6_1000_users.js`.
2. Hubungkan payment gateway atau billing asli untuk Hiqeo Plus (Google Play Billing, App Store, atau RevenueCat). Saat ini `app/lib/config/plans.dart` masih memakai `MockSubscriptionRepository` yang mengembalikan pesan "Pembayaran belum tersedia".
3. Lakukan pengujian perangkat fisik Android dan iOS untuk render tile offline Mapbox (di emulator sering terhenti karena galat GL), akurasi GPS latar durasi panjang, ekspor video overlay native, push notification FCM/APNs, login OAuth Google/Apple end-to-end (`ENABLE_APPLE_SIGN_IN`), serta uji SOS WhatsApp dan radius 5 km di jaringan seluler nyata.
4. Bangun antarmuka feed Jejak di aplikasi Flutter bila siap diaktifkan. Route backend `/v1/jejak/*` dan `backend/src/services/jejakRanker.ts` sudah selesai dan lulus uji, sedangkan tab Sosial di aplikasi saat ini menampilkan Komunitas dan Leaderboard.
5. Ganti identifier placeholder `id.nama.nama_app`, `id.nama.namaApp`, deep link `id.nama.namaapp://login-callback`, dan nama folder `nama_app` secara terkoordinasi bersama OAuth client, signing Android/iOS, dan `codemagic.yaml` sebelum rilis toko aplikasi.
6. Putuskan nasib arsip lama dan rapikan tes legacy. Folder `packages/mesh_protocol/` dan `supabase/` masih ada sebagai arsip (tidak lagi menjadi dependensi di `app/pubspec.yaml`). Di `app/test/`, sebagian tes widget lama masih memiliki animasi berulang yang membuat `flutter test` global menggantung; karena itu CI menjalankan 12 unit test terfokus.

---

## Kenapa dibuat

- Sinyal di gunung putus-putus. Aplikasi yang bergantung penuh pada internet berhenti bekerja saat paling dibutuhkan.
- Info jalur, pos, cuaca, dan kondisi lapangan tersebar di berbagai grup dan sering sulit dipastikan kebenarannya.
- Laporan darurat sering tidak lengkap karena koordinat, akurasi GPS, dan baterai tidak tercatat rapi saat panik.
- Baterai HP cepat habis jika pelacakan dan efek visual tidak menyesuaikan sisa daya.

## Prinsip perancangan

1. **Offline dulu.** Layar membaca dan menulis ke SQLite lokal lewat `drift` (schema v2). Sinkronisasi sesi (`HikeSyncOutboxWorker`), antrean SOS (`SosOfflineQueueService`), dan delta katalog gunung (`MountainTrailGuideRepository`) berjalan di latar belakang saat koneksi kembali.
2. **Status apa adanya.** Aplikasi hanya menampilkan status terkirim bila server atau perangkat memang mengonfirmasi hasil tersebut. Saat offline, pesan dan SOS dinyatakan masuk antrean lokal.
3. **Privasi lokasi dan data pengguna.** Pengguna mengatur visibilitas statistik (`everyone`, `friends`, `none`), bisa menyembunyikan titik awal dan akhir di kartu berbagi, dan dokumen sensitif (seperti KTM verifikasi mahasiswa) dipisahkan ke bucket R2 privat tanpa akses publik. Ingest log error juga melakukan scrubbing PII dan secret.
4. **Hemat daya.** `PowerProfileController` membaca persentase baterai dan mode hemat daya OS (Android `PowerManager`, iOS Low Power Mode) untuk mengatur profil Normal, Hemat, dan Kritis serta mematikan efek blur dan animasi berat saat daya rendah.
5. **Keamanan berlapis.** Backend menerapkan rotasi refresh token, validasi koordinat dan anti-manipulasi leaderboard, proteksi prototype pollution dan SQLi, Zero-Trust Admin BFF (HMAC-SHA256 + sesi DB + TOTP MFA), serta TLS 1.3 Post-Quantum (`X25519MLKEM768`).

---

## Fitur dan peta layar

### Lima tab utama (`HiqeoShell`)

| Tab | Rute | Isi utama |
|---|---|---|
| Beranda | `/beranda` | Sapaan sesuai jam, kartu cuaca rute, ringkasan perjalanan terakhir, fitur utama (termasuk akses kontak darurat), panduan pemula, kartu "Semua fitur" lipat, dan pintasan inbox notifikasi (`/notifikasi`) |
| Peta | `/peta`, `/peta/detail`, `/peta/jalur` | Katalog 31 gunung / 37 jalur Indonesia, detail jalur dan info HTM/perizinan, peta layar penuh Mapbox v11, unduhan area offline berbasis GeoJSON, pratinjau 3D rute, kompas, dan navigasi pelacakan naik/turun |
| Track | `/lacak`, `/lacak/hiking`, `/lacak/jogging` | Pemilih aktivitas Hiking atau Jogging, pelacakan GPS offline, metrik real-time, grafik elevasi, jeda/lanjut/selesai dengan guard kedatangan |
| Sosial | `/grup` (`SosialPage`) | Dua tab: Komunitas (chat realtime WebSocket, media R2, reply, `@mention`, mute, moderasi) dan Leaderboard (Mountains, Distance, Elevation) |
| Profil | `/profil` | Identitas dan avatar, lencana pencapaian, ringkasan statistik lokal/sinkron, pintu ke Hiqeo Plus, Akun (`/akun`, `/lengkapi-profil`), Riwayat (`/riwayat`), Daftar Teman (`/teman`), dan Pengaturan (`/pengaturan`) |

### Layar di luar navigasi bawah

| Layar | Rute | Fungsi |
|---|---|---|
| Startup Gate | `/splash` | Inisialisasi lokal sebelum masuk ke shell utama agar tidak memicu lonjakan permintaan jaringan saat startup |
| Siap Naik | `/siap-naik` | Daftar persiapan dan pengecekan perlengkapan sebelum mendaki |
| SOS Hybrid & P3K | `/sos`, `/p3k` | Aktivasi SOS tekan-tahan, hitung mundur batal, kategori darurat, siaran 5 km & kontak darurat, senter Morse, sirene, antrean offline, tombol geser 115/112, SMS darurat, salin koordinat, serta panduan pertolongan pertama |
| Panduan Pemula | `/panduan-pemula` | Materi etika gunung, packing carrier, tenda, dan dapur lapangan dengan ilustrasi langkah |
| Kartu Pendakian | `/kartu` | 20 preset sudut tajam, sakelar sembunyikan awal/akhir, pemilih foto/video, ekspor PNG transparan 1080x1350, dan ekspor video overlay native |
| Pencapaian | `/pencapaian` | Daftar lencana, streak, pin profil, dan story card editor |
| Alur Hiqeo Plus | Rute `PlusRoutes` | Paywall, cuaca rute (Open-Meteo), estimasi & itinerary, analitik lanjutan (sport science), rekap tahunan, kelola langganan, dan verifikasi mahasiswa |

---

## Teknologi

| Bidang | Pilihan saat ini |
|---|---|
| Aplikasi mobile | Flutter (Dart `^3.3.0`), satu basis kode untuk Android dan iOS |
| Kode native | Kotlin (`MainActivity.kt`, `HiqeoVideoOverlayCompositor.kt`, `HiqeoFramesToVideoEncoder.kt`, `HiqeoVideoCompressor.kt`) dan Swift (`AppDelegate.swift` dengan AVFoundation, ContactsUI, Photos, UserNotifications) |
| Peta & rute | Mapbox Maps SDK v11 (`mapbox_maps_flutter`), aset MapLibre untuk pratinjau riwayat, 37 poligon GeoJSON + katalog GPX lokal, `geo_utils` |
| Lokasi & sensor | `geolocator`, `flutter_compass`, `pedometer`, `sensors_plus`, `battery_plus`, `flutter_foreground_task` |
| Database lokal | SQLite lewat `drift` (schema v2: `Sessions`, `TrackPoints`, `SosEvents`, `EmergencyContacts`) |
| Backend API & Worker | Node.js 22, Fastify 5, TypeScript 5.8, WebSocket (`/v1/ws`), PostgreSQL 16 + PostGIS 3.4, Redis 7 |
| Penyimpanan media | Cloudflare R2 (`@aws-sdk/client-s3`) dengan bucket publik dan bucket privat terpisah |
| Reverse proxy & infra | Caddy 2.10 (`caddy-ratelimit`, TLS 1.3 `X25519MLKEM768`) untuk Docker Compose; Nginx PQC + Cloudflare Tunnel (`arm64`) di AWS EC2 Ubuntu 26.04 LTS |
| Web & Portal Admin | Next.js 15, React 19, TypeScript, Tailwind CSS, Three.js / React Three Fiber, GSAP (`app/web/`) |
| Autentikasi | Google Sign-In, Apple Sign-In (opsional via flag), JWT akses + rotasi refresh token di backend, Zero-Trust BFF + TOTP MFA untuk admin |
| Notifikasi & SOS | Firebase Cloud Messaging (FCM), APNs, WhatsApp Cloud API (worker Redis), Resend (email transaksional) |
| Observabilitas | Sentry (`sentry_flutter`, `@sentry/nextjs`) dan endpoint monitoring internal (`/v1/monitoring/*`) |
| CI/CD | GitHub Actions (`.github/workflows/ci.yml`) dan Codemagic (`codemagic.yaml`) |

---

## Struktur repo

```
app/                   aplikasi Flutter (core / design / features / infrastructure)
  lib/core/            brand, konfigurasi API, Sentry, kanal platform, Hiqeo Prism UI
  lib/design/          tema Alpine Frost & Obsidian, liquid glass, gooey selector, motion
  lib/features/        achievements, analytics, auth, compass, guides, history, home, kartu,
                       map, notifications, onboarding, plus, preparation, profile, safety,
                       settings, sharing, shell, social, splash, strava, tracking, trails
  lib/infrastructure/  api, auth, cache, crypto, database (drift), location, map, network,
                       notifications, power, storage (R2), tracking
  assets/              geojson (37 jalur), guides, brand, fonts, borders, maplibre, audio
  shaders/             hiqeo_mesh.frag
  tool/                build_release.ps1, sync_gpx_trails.dart
  web/                 web publik & portal Admin Next.js 15 (hiqeo-web)
  test/                186 file uji Dart (109 unit, 60 widget, dll.)
backend/               backend mandiri Fastify + PostgreSQL/PostGIS + Redis + Caddy
  src/                 routes, services, middleware, db, redis, tests, worker.ts
  migrations/          migrasi SQL 0001_init.sql sampai 0026_security_hardening.sql
  scripts/             admin_security_cli.mjs, migrate_from_supabase.sh, backup_to_r2.sh,
                       import_gpx_to_db.mjs, reset_leaderboard.sh, setup_ec2_ubuntu_arm.sh
  loadtest/            k6_1000_users.js
infra/ec2-ubuntu/      paket hardening & deploy AWS EC2 Ubuntu 26.04 arm64 (Nginx PQC + cloudflared)
packages/
  geo_utils/           haversine, bearing, jarak titik-ke-polyline, format koordinat (dipakai app)
  mesh_protocol/       arsip protokol BLE mesh 32-byte (tidak dipakai di app/pubspec.yaml)
data_pipeline/         validasi dan pengemasan data jalur (GeoJSON + manifest)
docs/                  peta migrasi AWS, ADR, model ancaman, security review, spesifikasi layar
tools/                 skrip bootstrap dan validasi lokal
supabase/              arsip/seed lama sebelum cutover ke backend mandiri
codemagic.yaml         pipeline build rilis Android AAB/APK, iOS TestFlight, & iOS unsigned IPA
.github/workflows/     CI otomatis untuk packages, app, backend, dan data_pipeline
```

### Nama merek dan identifier paket

Nama yang terlihat pengguna berpusat di `app/lib/core/brand/app_brand.dart` (`AppBrand.name`, `AppBrand.lockup`, `AppBrand.kartuGalleryFolder`). Label launcher Android (`AndroidManifest.xml`) dan `CFBundleDisplayName` iOS (`Info.plist`) dicerminkan terpisah dan harus diubah bersamaan.

`applicationId`, bundle id, dan skema deep link masih memakai `id.nama.nama_app`, `id.nama.namaApp`, dan `id.nama.namaapp://login-callback` agar build yang sudah terpasang dan konfigurasi OAuth serta Codemagic yang terdaftar tidak langsung rusak. Ganti seluruhnya secara terkoordinasi sebelum rilis publik pertama.

---

## Menjalankan proyek

Kebutuhan dasar: Flutter stable (beserta Dart), Node.js 22, Python 3, JDK 17 untuk Android, Docker Compose (untuk backend lokal), dan Xcode bila membangun iOS.

### 1. Aplikasi Flutter (`app/`)

Salin `app/.env.example` menjadi `app/.env` untuk pengembangan lokal, atau berikan variabel publik lewat `--dart-define` / `--dart-define-from-file`:

```env
HIQEO_API_BASE_URL=https://api.hiqeo.com
GOOGLE_WEB_CLIENT_ID=<client-id-web>.apps.googleusercontent.com
GOOGLE_IOS_CLIENT_ID=<client-id-ios>.apps.googleusercontent.com
MAPBOX_ACCESS_TOKEN=pk.<token-publik-mapbox>
```

Variabel opsional klien: `ENABLE_APPLE_SIGN_IN`, `SENTRY_DSN`, `PLUS_PUBLIC_KEY`, `PRIVACY_POLICY_URL`. Jangan pernah memasukkan secret backend (`JWT_*`, `R2_SECRET_*`, `BFF_HMAC_SECRET`) atau token rahasia Mapbox (`sk.*`) ke aplikasi. Tanpa `HIQEO_API_BASE_URL`, fitur offline lokal tetap jalan, sementara login, sinkronisasi, komunitas, dan SOS online nonaktif.

```bash
cd app
flutter pub get
flutter run -d <device-id> \
  --dart-define=HIQEO_API_BASE_URL=https://api.hiqeo.com \
  --dart-define=MAPBOX_ACCESS_TOKEN=pk.<token>
```

Build rilis Android ter-obfuscate di Windows (membutuhkan `app/android/key.properties` dan `app/.env`):

```powershell
cd app
.\tool\build_release.ps1 -Target appbundle
# atau -Target apk
```

Sinkronisasi katalog jalur setelah menambah berkas GPX:

```bash
cd app
dart run tool/sync_gpx_trails.dart
```

### 2. Backend (`backend/`)

Salin `backend/.env.example` menjadi `backend/.env`, isi variabel koneksi PostgreSQL, Redis, JWT, R2, dan secret BFF/MFA.

```bash
cd backend
npm install
npm run dev          # Fastify API + WebSocket
npm run worker:dev   # Background worker (FCM, WhatsApp SOS, cleanup)
```

Menjalankan seluruh stack (PostgreSQL + PostGIS, Redis, API, Worker, Caddy) lewat Docker Compose:

```bash
cd backend
docker compose up -d --build
```

Migrasi keamanan, penyetelan role `hiqeo_admin_panel`, dan pendaftaran MFA admin:

```bash
cd backend
npm run security:migrate
npm run security:set-admin-role-pw
npm run security:enroll-mfa
npm run security:status
```

Panduan deploy lengkap AWS EC2, cutover, dan verifikasi Post-Quantum ada di `backend/README.md`, `infra/ec2-ubuntu/README.md`, dan `docs/aws_migration_map.md`.

### 3. Web & Portal Admin (`app/web/`)

Salin `app/web/.env.example` menjadi `app/web/.env`. Pastikan `HIQEO_API_BASE_URL` mengarah ke backend dan `BFF_HMAC_SECRET` (server-only, tanpa prefiks `NEXT_PUBLIC_`) sama dengan milik backend.

```bash
cd app/web
npm install
npm run dev
```

### 4. Menjalankan tes

#### Backend (cepat, mandiri tanpa DB eksternal)

```bash
cd backend
npm test
```

#### Flutter (jalankan file uji spesifik, bukan global)

Jangan menjalankan `flutter test` ke seluruh folder `test/` karena sebagian tes widget legacy memiliki animasi berulang yang membuat `pumpAndSettle()` menggantung. Gunakan subset CI berikut (identik dengan `.github/workflows/ci.yml` dan `codemagic.yaml`):

```bash
cd app
flutter analyze --no-fatal-infos --no-fatal-warnings lib test/unit/ios_parity_and_ci_sync_test.dart
flutter test \
  test/unit/ios_parity_and_ci_sync_test.dart \
  test/unit/auth_service_test.dart \
  test/unit/notification_dedup_mute_self_anon_sos_test.dart \
  test/unit/gpx_remote_cache_geojson_size_anon_limit_test.dart \
  test/unit/offline_map_and_strava_reliability_test.dart \
  test/unit/strava_parser_security_test.dart \
  test/unit/tracking_pause_resume_reliability_test.dart \
  test/unit/finish_arrival_guard_test.dart \
  test/unit/shared_location_service_test.dart \
  test/unit/power_test.dart \
  test/unit/strict_5km_sos_radius_test.dart \
  test/unit/security_hardening_test.dart \
  --timeout 30s
```

#### Paket Dart dan data jalur

```bash
(cd packages/geo_utils && dart analyze && dart test)
(cd packages/mesh_protocol && dart analyze && dart test)
python3 data_pipeline/scripts/validate_trails.py \
  data_pipeline/packs/contoh_gunung/trails.geojson \
  data_pipeline/packs/contoh_gunung/poi.geojson
```

---

## Status verifikasi

Bagian ini memisahkan hasil yang benar-benar dijalankan pada build ini dari bagian yang baru diuji lewat mock/CI atau belum dicoba di perangkat fisik.

### Diverifikasi pada build ini (commit `96ca52d`, 20 Des 2026)

- `cd backend && npm test` (build TypeScript + `node --test`) dijalankan langsung dan lulus 43/43 tes (0 gagal) mencakup achievements, Admin DB Explorer (allowlist, masking, RBAC, audit), telemetry privacy scrubber, security monitor (honeypot, SQLi/probe, credential stuffing, anomali GPS), domain Plus/leaderboard/Jejak, seluruh route inti, hardening Zero-Trust BFF/R2/PG SSL, dan `securityAuditSuite.test.ts` (AUDIT-1 sampai AUDIT-6).
- Pipeline CI di `.github/workflows/ci.yml` dan `codemagic.yaml` mengunci validasi plist iOS, guard anti-variabel legacy (`SUPABASE_`, `RESEND_`), 12 unit test fokus Flutter, paket Dart (`geo_utils`, `mesh_protocol`), `backend`, dan `data_pipeline`.
- Direktori `app/test/` memuat 186 file uji Dart (109 unit, 60 widget, sisanya integrasi/akar). Catatan verifikasi layar awal di emulator sebelumnya tetap tersimpan pada dokumen fitur di folder `docs/`.

### Belum diverifikasi penuh di perangkat atau produksi

- Render tile peta offline Mapbox di perangkat fisik Android dan iOS (pengujian emulator sebelumnya kerap terhenti karena galat GL `GFXSTREAM`).
- Pelacakan GPS latar durasi panjang, akurasi auto-pause saat berjalan nyata, serta perbedaan manajemen baterai antar merek HP.
- Ekspor video overlay native (`compositeVideoWithOverlay`) pada perangkat fisik Android dan iOS dengan berbagai resolusi video kamera.
- Login OAuth Google dan Apple end-to-end (termasuk mengaktifkan `ENABLE_APPLE_SIGN_IN`) serta pengiriman push notification FCM/APNs pada build signed.
- Alur SOS lapangan lengkap: verifikasi penerimaan siaran radius 5 km dan pengiriman WhatsApp Cloud API di jaringan seluler nyata.
- Pembayaran Hiqeo Plus nyata (saat ini masih `MockSubscriptionRepository`).
- Penerapan penuh di AWS EC2 produksi (`verify-ec2-pqc.sh`, Cloudflare Tunnel 0 inbound port, backup harian ke R2, dan load test `k6_1000_users.js` 1.000 VU).
- Audit keamanan eksternal untuk komponen kripto sisi perangkat dan review menyeluruh sebelum rilis publik (daftar periksa ada di `docs/security_review.md` dan `docs/threat_model.md`).

---

## Desain antarmuka

- Mode terang (Alpine Frost): latar `#EEF2F7`, primer `#182032`, permukaan `#FFFFFF`, sekunder `#D6DFEB`, teks utama `#111827`, teks sekunder `#475569`, peringatan `#B82934`.
- Mode gelap (Obsidian): latar `#080B12`, primer `#F4F1EA`, permukaan `#161B27`, sekunder `#252D3F`, teks utama `#F5F7FA`, teks sekunder `#9BA6B8`, peringatan `#E0705C`. Pilihan Terang/Gelap/Ikuti sistem berlaku langsung tanpa restart.
- Hiqeo Prism UI memakai shader mesh di `app/shaders/hiqeo_mesh.frag`, sementara visualisasi grafik sport science memakai token `HiqeoAnalyticsColors` dengan kontras WCAG AA minimal 4,5:1 di kedua tema.
- Tipografi memakai Plus Jakarta Sans (400/500/700/800), ikon garis 1,8 px, dan area sentuh minimal 44 px.
- Efek *liquid glass* (`BackdropFilter`) dipakai pada navbar dan panel kaca dengan fallback pekat (`glassFillFallback`) pada perangkat lemah atau profil daya Hemat/Kritis. Efek gooey hanya dipakai pada indikator navbar dan buka/tutup kartu "Semua fitur" di Beranda, mati otomatis bila animasi dikurangi atau daya rendah, dan tidak dipasang di kontrol SOS.

---

## Dokumentasi terkait

- `docs/aws_migration_map.md`: peta migrasi penuh dari Supabase ke Fastify/PostgreSQL/Redis/R2 beserta daftar endpoint `/v1/*`.
- `backend/README.md`: arsitektur container Docker Compose, batas memori `t4g.medium`, reset leaderboard, dan impor GPX.
- `infra/ec2-ubuntu/README.md`: panduan hardening AWS EC2 Ubuntu 26.04 arm64, Nginx PQC, Cloudflare Tunnel, dan verifikasi.
- `docs/adr/`: catatan keputusan arsitektur (jangan ubah keputusan dasar tanpa ADR baru).
- `docs/security_review.md` dan `docs/threat_model.md`: model ancaman dan daftar tinjauan keamanan pra-pilot.
- `docs/beranda.md`, `docs/peta_offline.md`, `docs/sos.md`, `docs/kartu_pendakian.md`, `docs/profil.md`, `docs/plus_entitlement.md`, `docs/plus_layar.md`, `docs/navbar.md`, `docs/mode_gelap_dan_performa.md`: spesifikasi dan catatan detail per area.

---

## Lisensi dan atribusi

- Font Plus Jakarta Sans memakai SIL Open Font License 1.1 (`app/assets/fonts/`).
- Peta dan tile berasal dari Mapbox. Atribusi wajib tampil di aplikasi; lisensi data dan batas biaya unduhan offline harus diperiksa sebelum produksi.
- Prakiraan cuaca rute memakai data Open-Meteo melalui layanan cuaca rute Hiqeo.
