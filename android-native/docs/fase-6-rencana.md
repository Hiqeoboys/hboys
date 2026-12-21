# Rencana Fase 6: Plus, Leaderboard, Strava, Cuaca, Backup, Segmen, Kartu

Status: final. Keputusan K1–K16 di bagian 8 sudah dikonfirmasi (2026-12-21). 6A sedang dieksekusi; 6B dan 6C menyusul di sesi terpisah setelah 6A hijau dan di-commit.

Sumber audit:

- Flutter: `../app/lib/features/{plus,strava,kartu,preparation,guides,social,map/application}`, `../app/lib/config/plans.dart`, `../app/lib/core/ui/prism/hiqeo_user_avatar.dart`.
- Tes Dart: `../app/test/unit/{plus_entitlement,cloud_backup_bundle,strava_parser_security,wave5_kartu_and_sport_science,hiqeo21_hotfix_weather_kartu_sync,share_card_engine_stage1}_test.dart`.
- Backend: `../backend/src/routes/{plus,hikes,strava,catalog}.ts`, `../backend/src/utils/plus.ts`, `../backend/src/middleware/auth.ts`.
- Native: `feature/map/offline/OfflinePackRepository.kt`, `core/plus/PlusEligibility.kt`, `ui/components/Avatar.kt`, `ui/HiqeoNavHost.kt`, manifest gabungan `devDebug`.

## 1. Temuan audit

### 1.1 Aktivasi Plus: tidak ada jalur pembayaran di mana pun

- Backend tidak punya endpoint pembelian. Tidak ada verifikasi Google Play (`purchaseToken`, `androidpublisher`), Midtrans, RevenueCat, atau kode redeem. Tidak ada kode yang menulis `is_plus = true`. Plus hanya bisa diberikan lewat DB/admin.
- Verifikasi pelajar (`/v1/plus/student-verification/*`, OTP email akademik atau KTM manual) hanya mengisi `student_verified_at`. Status Plus tidak berubah.
- Flutter memakai `MockSubscriptionRepository`. `purchase()` mengembalikan "Pembayaran belum tersedia", `restore()` mengembalikan `nothingToRestore`. Komentar kodenya menyebut RevenueCat/Play Billing sebagai rencana, belum ada implementasi.
- Kesimpulan: keputusan "Google Play Billing sesuai kesiapan backend" tidak cocok dengan kode. Backend belum siap. Lihat K1.

### 1.2 Entitlement Ed25519: hanya ada di klien, penerbitnya cuma debug

- Format token Flutter adalah `payloadB64url.signatureB64url`. Yang ditandatangani adalah byte ASCII segmen payload apa adanya. Payload JSON berisi `{v:1, sub, plan, iat, exp|null}`, dengan `exp` null berarti seumur hidup.
- Penerbitnya hanya `DevEntitlementIssuer` (debug) dengan seed `00..1f` dan kunci publik `A6EHv_POEL4dcN0Y50vAmWfk1jCbpQ1fHdyGZBJVMbg=`. Backend tidak menerbitkan token apa pun.
- Build rilis memakai kunci dari `--dart-define=PLUS_PUBLIC_KEY`. Bila kosong, `RejectingEntitlementVerifier` menolak semua token.
- Status Plus yang sungguh berlaku di produksi berasal dari profil akun (`is_plus`, `plus_plan_id`, `plus_expires_at`). Native sudah menyimpannya di `TokenStore.current().user`, yang disegarkan `AuthRepository.refreshProfile()`.
- `PlusController` Flutter menggabungkan dua sumber: grant akun dan token. Aturannya:
  - Prioritas: active > grace > expired > free. Bila prioritas sama, menang yang lifetime atau yang punya akses sosial penuh.
  - Masa tenggang 3 hari, di-clamp 3..3.
  - Anti mundur jam: `lastSeenUtc` tidak pernah turun.
  - Token dihapus bila akun bukan Plus, berganti akun, atau `sub` token berbeda dari userId.
- Tink 1.24.0 yang sudah terpasang cukup. Konstruktor `com.google.crypto.tink.subtle.Ed25519Verify(byte[] publicKey)` langsung memakai `PureJavaImpl` (dicek di `tink-android-1.24.0-sources.jar`). Konstruktor itu tidak menyentuh JCE `KeyFactory("Ed25519")`, jadi aman di API 26. `Ed25519Verify.create(key)` mencoba JCE dulu lalu jatuh ke pure Java, jadi juga aman, tetapi konstruktor lebih sederhana. `subtle.Ed25519Sign` tersedia untuk tes dan penerbit debug. Tidak perlu dependensi baru.

### 1.3 Konfigurasi Plus: format server berbeda dari Flutter

- `GET /v1/plus/config` (publik) mengembalikan `{version: 2, graceDays: 3, plans: [{id, title, priceIdr, durationDays}]}`. Paketnya: `starter` Rp15.000 3 hari, `alam_monthly` Rp29.000 30 hari, `student_alam` Rp49.000 365 hari, `annual` Rp149.000 365 hari. Respons tidak membawa `flags`.
- Flutter tidak pernah memanggil endpoint ini. Paywall-nya memakai daftar lokal `buildDefaultPlusPlans()`: `trip_pass_3d` Rp7.900, `student_annual` Rp79.000, `annual` Rp149.000, dengan `flags.leaderboard = true` ditanam di mock.
- `PlusPlan.tryParse` Flutter menuntut `priceLabel`/`periodLabel`, jadi format server akan ditolak seluruhnya. ID dan harga paket berbeda di kedua sisi. Lihat K3.
- Endpoint lain: `GET /v1/plus/subscription-history` mengembalikan `{items}` (maks 50).

### 1.4 Gerbang Plus di server dan masa tenggang

| Fitur | Gerbang server | Tenggang 3 hari? |
|---|---|---|
| Kirim pesan, buat komunitas, minta pertemanan | `hasFullPlusSocial` (sudah di 5A/5B) | Tidak |
| Masuk peringkat leaderboard | `hasFullPlusSocial` di query | Tidak |
| Backup cloud `/v1/backups/sessions` | `requireHiqeoPlus` = `isActivePlus` (semua paket, termasuk `starter`), 403 `HIQEO_PLUS_REQUIRED` | Tidak |
| Impor Strava tanpa batas | `isActivePlus`, gratis maks 3 | Tidak |
| Peta offline, cuaca, Kartu | Tidak ada (murni klien) | Ya, di Flutter |

Tenggang hanya bermakna untuk gerbang klien. Native harus menampilkan 403 server apa adanya.

### 1.5 Peta offline: Flutter memakai slot per identitas

- Plus (`hasPlus`, termasuk tenggang dan paket starter) tidak dibatasi.
- Non-Plus (gratis atau tamu) punya satu slot `unlockedOfflineRouteId` per scope `user:<userId>` atau `guest`. Ketukan pertama mengunci slot. Jalur lain diblokir, baik untuk diunduh maupun dibuka. Slot dilepas bila region-nya sudah tidak ada di disk.
- File peta tidak pernah dihapus saat logout atau ganti akun. Yang direset hanya slotnya.
- Native: `OfflinePackRepository.accessGuard` (`fun interface OfflineMapAccessGuard { suspend fun canDownload(downloadKey, downloadedKeys) }`) dipanggil di `download()`. Hook untuk membuka peta belum ada. Lihat K4.

### 1.6 Leaderboard

- `GET /v1/leaderboard?category=&period=` butuh auth. Query `.strict()`.
  - `category`: `mountains|distance|elevation` (alias `summits|gunung|jarak|elevasi`).
  - `period`: `weekly|monthly|yearly|all|all_time`, default `yearly`.
  - Bila query tidak valid, server diam-diam memakai default.
- Respons `{entries: [{rank_pos, user_id, username, display_name, avatar_url, mountains_count, total_distance_m, max_elevation_m, is_official, has_plus_rim, plus_plan_id}], category, period, cached}`. Maks 100 baris. Cache Redis 60 detik.
- Sesi masuk perhitungan bila memenuhi semua syarat berikut: `source='hiqeo'`, hiking, `distance_m > MIN`, `reached_summit`, `leaderboard_eligible` (dihitung server), `stats_visibility='everyone'`, dan pemilik punya Plus sosial penuh aktif.
- Server tidak punya filter per gunung. Yang ada hanya kategori "jumlah gunung".
- Flutter (`social_leaderboard_tab.dart`, 1.204 baris):
  - 3 kategori. Periode dikunci `yearly` (variabel `final`).
  - Cache SWR 20 menit per kategori.
  - Banner sesi hiking yang belum tersinkron, dengan tombol coba sync.
  - Status `offline` dan `unauthenticated`.
  - Pengguna non-sosial-penuh tetap bisa melihat papan.
- Native sudah punya `evaluateLeaderboardEligibility` (Fase 3) untuk alasan kelayakan per sesi.

### 1.7 Strava

Endpoint backend:

- `GET /v1/strava/status` mengembalikan `{isUnlimited, usedCount, limit, remaining, oauthConfigured, oauthConnected, athleteName}`.
- `POST /v1/strava/import` mengimpor berkas yang di-parse klien. Skema strict: `id?`, `local_uuid?`, `external_key`, `source_format: gpx|tcx|fit|oauth`, `activity_type`, `trail_name?`, metrik, `route_points ≤ 10000`, `route_polyline_b64?`, `started_at`, `ended_at`. Respons 201 untuk impor baru, 200 `duplicate`, 403 `STRAVA_IMPORT_LIMIT_REACHED` (dengan snapshot kuota), dan 400 `INVALID_STRAVA_PAYLOAD`/jarak terlalu pendek.
- `GET /v1/strava/oauth/start` mengembalikan `{authorizeUrl}` atau 503 `STRAVA_OAUTH_NOT_CONFIGURED`. Redirect ke callback server.
- `GET /v1/strava/oauth/callback` adalah halaman HTML server "Akun Strava Terhubung". Tidak ada redirect balik ke aplikasi dan tidak ada deep link, jadi tidak mungkin bentrok dengan `hiqeo://login-callback`. Aplikasi cukup memeriksa ulang `status` saat resume.
- `GET /v1/strava/activities` mengembalikan 20 aktivitas terakhir, `{items: [{activityId, externalKey, name, activityType, distanceM, movingSeconds, elevationGainM, startedAt}]}`. Galat: 401 `STRAVA_NOT_CONNECTED`, 502 `STRAVA_UPSTREAM_ERROR`.
- `POST /v1/strava/activities/{id}/import` (id numerik, tanpa body). Server mengambil detail + stream lalu menyimpan `source='strava'`, `leaderboard_eligible=false`. Respons `{ok, id, duplicate, session, ...kuota}` atau 403 `STRAVA_IMPORT_LIMIT_REACHED`.
- Tidak ada endpoint disconnect. Token Strava tidak bisa dicabut dari aplikasi. Lihat K6.

Flutter (2.041 baris):

- Lembar impor dibuka dari layar Riwayat.
- Impor berkas `.gpx/.tcx/.fit` lewat parser 889 baris, termasuk decoder FIT biner. Batasnya: 20 MB, DOCTYPE/ENTITY ditolak, jumlah titik dibatasi, TCX linear.
- OAuth lewat `launchUrl`.
- Hasil impor disimpan ke DB lokal.

`GET /v1/hikes` mengembalikan semua sumber, termasuk `strava`. Native cukup menjalankan ulang `HistoryHydrator` setelah impor, tanpa jalur simpan lokal baru.

### 1.8 Cuaca Siap Naik

- Flutter memanggil Open-Meteo langsung (`api.open-meteo.com/v1/forecast`), bukan backend:
  - Parameter: `current`, `hourly` (+ `uv_index`), `daily` (+ `sunrise/sunset`), `timezone=auto`, `forecast_days=7`.
  - Timeout 12 detik.
  - Koreksi suhu puncak dan pos dengan lapse rate −0,65 °C per 100 m.
  - Cache TTL 3 jam per jalur.
- Siap Naik hanya menampilkan ringkasan cuaca untuk pengguna Plus (`hasPlus`). Halaman cuaca rute penuh 2.066 baris dan domain `route_weather.dart` 857 baris.
- Backend punya `GET /v1/weather/route?lat&lon`:
  - Publik, tanpa gerbang Plus.
  - Proxy Open-Meteo 4 hari, `timezone=Asia/Jakarta`.
  - Tanpa `current`, kelembapan, UV, dan matahari terbit/terbenam.
  - Cache Redis 180 detik per koordinat 2 desimal.
- `/v1/forecast` di inventaris CLAUDE.md adalah path Open-Meteo, bukan endpoint backend. Inventaris itu perlu dikoreksi.

### 1.9 Backup cloud

- `GET /v1/backups/sessions` mengembalikan `{backups: [{session_id, activity_type, started_at, ended_at, bundle_gzip_b64, bundle_bytes, device_name, updated_at}]}` (maks 200).
- `PUT /v1/backups/sessions/{sessionId}` memakai skema strict: `activity_type`, `started_at`, `ended_at?`, `bundle_gzip_b64` (4..90.000 karakter), `bundle_bytes` (1..65.536, dicek ulang dari hasil decode), `device_name?`. Upsert per `(user_id, session_id)`.
- Format bundel Flutter: JSON gzip+base64 `{v:1, id, st, et, gid, tid, dm, ms, eg, el, rs, mn, tn, at, lid?, mid?, mel?, pts}`. Titik disederhanakan RDP ε 8 m, maks 350 titik, target 5–15 KB.
- Pemicu Flutter:
  - Unggah satu sesi setelah sync hike, bila `hasPlus`, `autoBackup`, dan aturan Wi-Fi terpenuhi (`wifiOnly` default true).
  - Saat login, `syncAndRestore` memulihkan sesi yang tidak ada di lokal lalu mengunggah sisanya.
- Native sudah memulihkan sesi dari server lewat `HistoryHydrator` (`GET /v1/hikes` + `route_polyline`). Backup hanya bernilai untuk sesi yang tidak pernah berhasil tersinkron ke `/v1/hikes`. Lihat K8.

### 1.10 Perbandingan segmen

- `trail_segment_comparison.dart` (565 baris) murni domain. Ketergantungannya: `HikeSample`, `TrackWaypoint`, `distanceMeters`, dan `MountainPackData` (untuk path GPX). Native punya semua padanannya, termasuk waypoint dari `GpxTrailParser`.
- Detail riwayat Flutter memanggil `buildGroups([sesi ini])` dengan waypoint dari GPX jalur. Hasilnya rincian segmen sesi itu sendiri, tanpa pembanding sesi lain dan tanpa gerbang Plus.
- Pembanding terbaru-vs-sebelumnya (`comparePair`) hanya ada di Analitik Lanjutan (Plus).
- Tes sumber: `wave5_kartu_and_sport_science_test.dart` (label segmen, jumlah segmen, estimasi dari ringkasan).

### 1.11 Kartu Pendakian

- Flutter 12.830 baris:
  - 20 preset (~5.500 baris), painter ~1.600 baris, halaman editor 1.740 baris.
  - Snapshot peta via Mapbox Static Images dan Snapshotter DEM 3D.
  - Ekspor PNG lebar 1080 px, ekspor video, pemilih foto, crop, lembar warna.
- Tier branding (`resolveShareCardAccountTier`):
  - `anon` dan `free`: logo tampil.
  - `starter`: logo tampil di sebagian preset.
  - `student`, `annual`/lifetime: tanpa logo, kecuali 3 preset `signatureAlways`.
  - Kebijakan per preset: `signatureAlways`, `starterAndFree`, `freeOnly`, `none`.
- Native: `StubRoute.Kartu` dibuka dari `HiqeoNavHost` (menu Profil). FileProvider saat ini hanya membagikan `cacheDir/camera/`.

### 1.12 Panduan Pemula dan backlog minor

- `beginner_guide_data.dart` (536 baris) + `field_sketch_stepper.dart` (1.018 baris). Gambar dipetakan lewat `FieldSketchId`.
- Aset `app/assets/guides/` di luar `p3k_*`: 65 berkas WebP, total 20 MB, masing-masing 200–464 KB. Sebagai pembanding, 37 sketsa P3K yang sudah dibundel totalnya 12 MB. Lihat K10.
- "Sudah berteman" di profil publik: `GET /v1/profiles/{id}` tidak membawa status pertemanan. Statusnya bisa diturunkan dari cache privat `friends` (5A). Kecil.
- Badge unread di navbar: butuh agregasi unread persisten lintas komunitas. `UnreadTracker` saat ini hanya ada di memori.
- 5C: commit `ee98b36 feat(android): add phase 5C chat video sending` sudah ada, dan CLAUDE.md menandai kode 5C selesai. Ini bertentangan dengan catatan "5C dilewati". Lihat K11.

### 1.13 Avatar Plus

- Flutter: bingkai PNG per tier (`border_student.png` 332 KB, `border_annual.png` 232 KB, `border_ultima.png` 144 KB) dengan animasi 60 fps. Paket gratis dan starter tanpa bingkai.
- Native: DTO sudah membawa `has_plus_rim`/`sender_has_plus_rim` (anggota, pesan, teman, pencarian, leaderboard). Untuk avatar sendiri, nilai yang sama dihitung dari `hasFullPlusSocial(user)`. `Avatar(url, label, size)` dipakai di 6 tempat dalam 5 berkas.

### 1.14 Manifest dan minSdk

Manifest gabungan `devDebug` (dibangun 2026-12-21):

- `uses-feature`: `location.gps`, `sensor.barometer`, `sensor.stepcounter` semuanya `required="false"`.
- Mapbox menambah `glEsVersion 0x00030000 required="true"` dan `hardware.wifi required="false"`.
- Tidak ada izin `CAMERA`, `CALL_PHONE`, atau `SEND_SMS`, jadi tidak ada fitur kamera/telepon tersirat.
  - Kamera lewat intent sistem.
  - Senter memakai `CameraManager.setTorchMode`, yang tanpa izin.
  - Kompas memakai sensor tanpa izin.
  - 112/115 memakai `ACTION_DIAL`; SMS dan WhatsApp lewat intent.
- Izin lokasi tidak menyiratkan fitur karena targetSdk ≥ 21.

Kesimpulan: tidak ada fitur wajib yang tidak sengaja. Baris `required="false"` tambahan untuk kamera/flash/kompas/telepon tidak mengubah penyaringan Play. Lihat K13.

minSdk 26:

- Tink pure Java aman.
- Play Billing 8.1+/9.x punya `minSdk` 23, jadi aman bila K1 memilih billing.
- `glEsVersion` 3.0 dari Mapbox sudah ada sejak Fase 2.

### 1.15 Room

Tidak perlu tabel atau kolom baru:

- Token entitlement dan `lastSeen`: DataStore terenkripsi Tink (pola `TokenStore`).
- Slot peta offline, setelan backup, dan penanda impor: `AccountPrefs`.
- Leaderboard: `OfflineGetCache` privat.
- Cuaca dan konfigurasi Plus: `OfflineGetCache` publik.
- Sesi hasil impor Strava dan pemulihan backup masuk ke `sessions`/`track_points` yang sudah ada.

Skema tetap v4. Tidak ada `MIGRATION_4_5`. Lihat K12.

## 2. Pemecahan sub-fase

| Sub-fase | Isi | Alasan |
|---|---|---|
| 6A | Inti Plus (akses + tenggang + verifier Ed25519 + paywall mock), guard peta offline, rim avatar, leaderboard, "sudah berteman" | Semua fitur lain bergantung pada `PlusAccess`. Leaderboard hanya butuh API + UI. |
| 6B | Cuaca Siap Naik, perbandingan segmen, backup cloud, Strava | Utilitas Plus yang masing-masing berdiri sendiri, tanpa aset besar |
| 6C | Kartu Pendakian (subset preset) + berbagi FileProvider | Port terbesar (12,8 ribu baris Flutter). Dipisah supaya 6A/6B tetap kecil. |
| Polish/rilis | Panduan Pemula + aset, badge unread navbar, preset Kartu sisanya + video, halaman cuaca rute penuh, TCX/FIT, rekap tahunan, analitik lanjutan, estimasi rute, verifikasi pelajar, riwayat langganan | Tidak diminta untuk Fase 6, atau bergantung pada aset/keputusan produk |

Setiap sub-fase selesai bila `./gradlew assembleDevDebug testDevDebugUnitTest lint` hijau, ditambah uji manual di emulator.

## 3. Rencana 6A

1. `core/plus/PlusAccess.kt`: port 1:1 `plus_entitlement.dart`:
   - `EntitlementPayload.tryParse`.
   - `PlusAccessState`.
   - `evaluatePlusAccess(payload, now, graceDays)` dengan tenggang 3 hari.
   - Daftar paket memakai `PlusEligibility.kt` yang sudah ada (daftar server), bukan daftar Flutter.
2. `core/plus/EntitlementVerifier.kt`:
   - Pisah token di `.`, decode base64url (dengan atau tanpa padding).
   - `Ed25519Verify(publicKey).verify(sig, payloadSegment.toByteArray(US_ASCII))`.
   - Semua galat berarti `null`, tidak pernah melempar.
   - Kunci dari `BuildConfig.PLUS_PUBLIC_KEY` (`keys.properties`, dengan override flavor). Bila kosong di build rilis, semua token ditolak. Varian debug memakai kunci dev Flutter.
3. `core/plus/PlusRepository.kt` (singleton, `StateFlow<PlusAccess>`):
   - Sumber utama: grant akun dari `TokenStore.current().user`.
   - Sumber opsional: token tersimpan.
   - Gabungan dua sumber memakai aturan prioritas Flutter.
   - Simpan `lastSeen` dan tolak jam mundur.
   - Hapus token bila `sub` ≠ userId atau saat logout.
   - Evaluasi ulang saat `ON_START` proses.
   - `GET /v1/plus/config` (NO_AUTH) di-cache di `OfflineGetCache` publik `plus_config` dan disegarkan paling sering tiap 12 jam.
4. Pembayaran (sesuai K1). Jalur default:
   - Interface `SubscriptionRepository` (`purchase`, `restore`) dengan `MockSubscriptionRepository` yang diikat Hilt. Google Play Billing nanti cukup mengganti binding ini.
   - `feature/plus/ui/PaywallScreen.kt` menampilkan paket dari konfigurasi.
   - Tombol beli menampilkan "Pembayaran belum tersedia".
   - "Pulihkan" menyegarkan profil.
5. Debug saja: `PlusDevTools` di `src/debug/kotlin/` (Tink `Ed25519Sign`, seed dev) dengan padanan kosong di `src/release/kotlin/`. Tombol "Aktifkan Plus uji" ada di Paywall dan hanya tampil di build debug. Tujuannya menguji gerbang klien di emulator tanpa admin DB. Server tetap menolak dengan 403. Lihat K2.
6. Guard peta offline `feature/map/offline/PlusOfflineMapGuard.kt`:
   - Plus (`hasPlus`) selalu diizinkan.
   - Non-Plus: slot `offline_slot_<scope>` di `AccountPrefs`, dengan scope `user_<id>` atau `guest`. Slot dilepas bila region-nya hilang dari `downloaded`.
   - Diinjeksi ke `OfflinePackRepository.accessGuard` lewat Hilt; komentar `shortcut:` dihapus.
   - Hook membuka peta mengikuti K4.
   - Saat akun berganti, hanya slot yang direset. Region tidak dihapus.
   - Pesan blokir menyebut nama jalur yang sedang memegang slot, dengan CTA ke Paywall.
7. Avatar: tambah parameter `plusRim: Boolean = false`.
   - Cincin 2 dp dengan `Brush.sweepGradient` dari token warna yang sudah ada. Cincin statis, tanpa PNG atau animasi (K14).
   - Pemanggil yang punya `has_plus_rim` meneruskannya.
   - Avatar sendiri memakai `hasFullPlusSocial(user)`.
8. Leaderboard:
   - `core/network/LeaderboardApi.kt` + DTO.
   - `feature/social/ui/LeaderboardTab.kt` + `LeaderboardViewModel.kt` menggantikan teks stub di `SocialScreen.kt:178`.
   - 3 kategori, periode sesuai K5.
   - Cache privat `leaderboard_<cat>_<period>` dengan SWR 20 menit di memori.
   - Status `offline` dan `unauthenticated`.
   - Banner sesi hiking pending yang memakai `HikeSyncer`.
   - Baris yang `user_id`-nya sama dengan akun sendiri disorot.
   - Bila akun bukan Plus sosial penuh, teks "lihat saja" tanpa menyebut nama paket (aturan Flutter).
   - Petunjuk `stats_visibility` selain `everyone`.
9. "Sudah berteman" di profil publik: diturunkan dari cache `friends`. Tombol tambah teman disembunyikan bila sudah berteman atau ada permintaan tertunda.
10. CLAUDE.md:
    - Keputusan K1–K14.
    - Koreksi `/v1/forecast` dan inventaris endpoint Fase 6.
    - Hapus catatan "Fase 6" di `OfflineMapAccessGuard`.

### Berkas 6A

Baru:

- `core/plus/PlusAccess.kt`, `EntitlementVerifier.kt`, `PlusRepository.kt`, `EntitlementStore.kt`
- `core/network/PlusApi.kt`, `LeaderboardApi.kt`, `dto/PlusDtos.kt`, `dto/LeaderboardDtos.kt`
- `feature/plus/ui/PaywallScreen.kt`, `PaywallViewModel.kt`
- `feature/map/offline/PlusOfflineMapGuard.kt`
- `feature/social/ui/LeaderboardTab.kt`, `LeaderboardViewModel.kt`
- `src/debug/kotlin/id/nama/hiqeo/core/plus/DevEntitlementIssuer.kt` (bila K2 = ya)

Diubah:

- `feature/map/offline/OfflinePackRepository.kt` (guard diinjeksi) dan modul Hilt terkait
- `ui/components/Avatar.kt` + pemanggil di `ProfileScreens.kt`, `CommunityInfoScreen.kt`, `FriendsScreen.kt`, `SocialScreen.kt`, chat
- `feature/social/ui/SocialScreen.kt` (tab Leaderboard)
- `feature/profile/ui/ProfileScreens.kt` (status berteman), `SettingsScreen.kt` (pintasan Plus, tombol uji debug)
- `ui/HiqeoNavHost.kt` (rute `Paywall`)
- `feature/auth/AuthRepository.kt` (hapus token dan reset slot saat keluar atau ganti akun)
- `app/build.gradle.kts` (`PLUS_PUBLIC_KEY`), `keys.properties.example`, `CLAUDE.md`

Tes 6A:

- `PlusAccessTest`: port semua kasus `plus_entitlement_test.dart`:
  - grup token: tanda tangan sah, lifetime, payload diubah, tanda tangan diubah, token rusak, verifier rilis menolak;
  - grup evaluasi: gratis, aktif, tepat kedaluwarsa = tenggang, akhir tenggang, lifetime;
  - grup payload: versi, `exp < iat`, field kosong.
  - Token ditandatangani di tes dengan `Ed25519Sign` dari seed dev.
- `EntitlementVerifierTest`: kunci publik turunan seed `00..1f` sama dengan konstanta Flutter (pemeriksaan silang format). Base64url dengan dan tanpa padding.
- `PlusRepositoryTest`: prioritas grant vs token, jam mundur, `sub` beda akun menghapus token.
- `PlusOfflineMapGuardTest`: slot pertama, jalur sama, jalur lain diblokir, slot dilepas bila region hilang, scope tamu vs akun, Plus tanpa batas.
- `LeaderboardApiTest` (MockWebServer): query `category`/`period`, parse angka dan `has_plus_rim`, 401 menjadi `unauthenticated`, cache offline.
- `PlusConfigTest`: parse format server (`priceIdr`, `durationDays`), entri rusak dilewati.

## 4. Rencana 6B

1. Cuaca Siap Naik (K7):
   - `feature/weather/data/RouteWeatherRepository.kt`: GET Open-Meteo lewat `@BareHttpClient`, URL sama dengan `buildForecastUri` Flutter, timeout 12 detik.
   - Cache `OfflineGetCache` publik `weather_<trailId>`, TTL 3 jam. Galat jaringan memakai cache dengan label umur.
   - `feature/weather/domain/RouteWeather.kt`: port parser `parseOpenMeteoForecast` untuk ringkasan (sekarang, hari pendakian, puncak dengan lapse rate −0,65 °C/100 m, peringatan hujan/angin/UV).
   - Kartu di `SiapNaikScreen` untuk `hasPlus`. Non-Plus melihat kartu teaser ke Paywall.
   - Halaman cuaca rute penuh tidak di-port.
2. Perbandingan segmen:
   - `feature/history/domain/TrailSegmentComparison.kt` port 1:1 (`buildGroups`, `comparePair`, `routeKeyForSession`).
   - Waypoint diambil dari `GpxRepository` (cache), tanpa jaringan wajib.
   - Bagian "Segmen jalur" di `HistoryDetailScreen`: label, jarak, naik/turun, durasi, pace, VAM, tanda segmen terberat dan paling stabil.
   - Selisih terhadap sesi sebelumnya di jalur sama hanya bila K9 = ya.
3. Backup cloud (K8):
   - `feature/history/data/CloudBackupSyncer.kt` + `SessionBundle.kt` (port `encodeSessionBundle`/`decodeSessionBundle`/RDP). Bundel ≤ 65.536 byte dan base64 ≤ 90.000. Bila masih lebih, ε dinaikkan seperti Flutter, lalu sesi dilewati.
   - Unggah setelah sesi berhasil di-sync bila `isActivePlus` (tanpa tenggang, sesuai server), `backup_auto_<uid>`, dan Wi-Fi sesuai `backup_wifi_only_<uid>` (default true). PUT tidak diulang otomatis.
   - Galat 403 `HIQEO_PLUS_REQUIRED` mematikan percobaan sampai status Plus berubah.
   - Pulihkan saat login setelah hidrasi `GET /v1/hikes`. Sesi yang cocok (id/`local_uuid` atau start ±5 detik, matcher `HistoryHydrator`) dilewati. Sisanya masuk Room dengan owner akun.
   - Kontrol di `SettingsScreen`: otomatis, hanya Wi-Fi, "Cadangkan sekarang".
4. Strava (K6):
   - `core/network/StravaApi.kt` + DTO.
   - `feature/strava/ui/StravaImportSheet.kt` dibuka dari layar Riwayat:
     - Status kuota (`remaining` dari 3, atau tanpa batas).
     - "Hubungkan Strava": `oauth/start` lalu Custom Tabs (`browser` 1.10.0 sudah ada). Saat `ON_RESUME`, `status` diperiksa ulang.
     - Daftar 20 aktivitas, tombol impor per aktivitas.
   - Setelah impor atau duplikat: jalankan `HistoryHydrator.pull()` lalu buka sesi.
   - 403 `STRAVA_IMPORT_LIMIT_REACHED`: lembar kuota habis + CTA Paywall.
   - 503 `STRAVA_OAUTH_NOT_CONFIGURED` dan 401 `STRAVA_NOT_CONNECTED` masing-masing punya status UI sendiri.
   - POST impor tidak diulang otomatis.
   - Impor berkas sesuai K6. Pilihan default: GPX saja, lewat parser SAX yang sudah ada (DOCTYPE/ENTITY ditolak), batas 20 MB, maks 10.000 titik, `source_format: gpx`, `external_key` dari hash isi berkas.

### Berkas 6B

Baru:

- `feature/weather/data/RouteWeatherRepository.kt`, `feature/weather/domain/RouteWeather.kt`, `feature/weather/ui/WeatherGlanceCard.kt`
- `feature/history/domain/TrailSegmentComparison.kt`, `feature/history/ui/SegmentSection.kt`
- `feature/history/data/CloudBackupSyncer.kt`, `SessionBundle.kt`, `core/network/BackupApi.kt`, `dto/BackupDtos.kt`
- `core/network/StravaApi.kt`, `dto/StravaDtos.kt`, `feature/strava/data/StravaRepository.kt`, `feature/strava/ui/StravaImportSheet.kt`, `StravaViewModel.kt`

Diubah:

- `feature/tracking/ui/TrackingScreens.kt` (kartu cuaca di Siap Naik)
- `feature/history/ui/HistoryScreens.kt` (segmen, tombol Strava)
- `feature/tracking/application/HikeSyncer.kt` (memicu backup setelah sync)
- `feature/history/data/HistoryHydrator.kt` (mengekspos matcher untuk pemulihan)
- `feature/profile/ui/SettingsScreen.kt`, `data/AccountPrefs.kt`, `CLAUDE.md`

Tes 6B:

- `RouteWeatherParseTest`: port kasus cuaca dari `hiqeo21_hotfix_weather_kartu_sync_test.dart` (lapse rate, ringkasan hari, JSON rusak).
- `RouteWeatherRepositoryTest` (MockWebServer): URL/query, timeout, cache dipakai saat offline, tanpa header `Authorization`.
- `TrailSegmentComparisonTest`: port kasus `wave5_kartu_and_sport_science_test.dart` (label segmen, estimasi dari ringkasan, sesi tanpa titik).
- `SessionBundleTest`: port `cloud_backup_bundle_test.dart` (ribuan titik menjadi ≤ 15 KB dan pulih, bundel rusak menjadi `null`), ditambah batas 65.536/90.000.
- `CloudBackupSyncerTest` (MockWebServer): kunci body strict, 403 menghentikan percobaan, pemulihan melewati sesi yang cocok.
- `StravaApiTest` (MockWebServer): status, 403 limit membawa kuota, 200 duplikat, 503/401 dipetakan, POST tidak diulang.
- `StravaGpxImportTest`: port kasus keamanan `strava_parser_security_test.dart` yang relevan untuk GPX (20 MB, DOCTYPE/ENTITY, batas titik).

## 5. Rencana 6C

1. `feature/kartu/domain/ShareCardTier.kt`: port `resolveShareCardAccountTier` dan `PresetBrandingPolicy` dari `PlusAccess`.
2. `feature/kartu/domain/KartuData.kt`: port ringkasan sesi (tanggal, gunung, jarak, durasi, elevasi, titik).
3. Render: setiap preset menggambar ke `android.graphics.Canvas` di atas `Bitmap` 1080×1350.
   - Pratinjau menampilkan bitmap yang sama dalam skala kecil. Ekspor dan tes memakai satu jalur kode yang sama.
   - Rute digambar sebagai polyline Canvas (pola thumbnail riwayat 5A). Tanpa Mapbox Static (K15).
   - Foto latar opsional lewat Photo Picker.
4. Subset preset sesuai K15. Default yang diusulkan: 4 preset, terdiri dari 1 `signatureAlways`, 1 `starterAndFree`, 1 `freeOnly`, dan 1 `none`, supaya semua jalur kebijakan logo teruji.
5. Bagikan:
   - Tulis PNG ke `cacheDir/share/kartu_<sessionId>.png`; berkas lama dihapus setiap ekspor.
   - Tambah `<cache-path name="share" path="share/" />` di XML path FileProvider (`${applicationId}.fileprovider`).
   - `Intent.ACTION_SEND` dengan tipe `image/png`, `EXTRA_STREAM`, `FLAG_GRANT_READ_URI_PERMISSION`, lewat `createChooser`.
6. Ganti `StubRoute.Kartu` dengan rute `Kartu(sessionId)`, dibuka dari `HistoryDetailScreen`. Menu Profil membuka sesi terbaru atau Riwayat.

### Berkas 6C

Baru:

- `feature/kartu/domain/ShareCardTier.kt`, `KartuData.kt`
- `feature/kartu/render/KartuRenderer.kt`, `presets/*.kt` (4 berkas)
- `feature/kartu/ui/KartuScreen.kt`, `KartuViewModel.kt`, `KartuSharer.kt`

Diubah:

- `ui/HiqeoNavHost.kt` (`StubRoute.Kartu` dihapus)
- `feature/history/ui/HistoryScreens.kt` (tombol "Buat Kartu Bagikan")
- `res/xml/file_paths.xml` (atau nama berkas FileProvider yang dipakai)
- `CLAUDE.md` (keputusan FileProvider berubah: `camera/` + `share/`)

Tes 6C:

- `ShareCardTierTest`: port kasus tier dan branding dari `share_card_engine_stage1_test.dart`.
- `KartuRendererTest` (Robolectric): setiap preset menghasilkan bitmap 1080×1350, sesi tanpa titik tidak crash.
- `KartuSharerTest`: URI berupa `content://` dari authority FileProvider, berkas ada di `cacheDir/share/`.

## 6. Dependensi baru

| Library | Versi | Status SDK 36 / minSdk 26 | Sub-fase |
|---|---|---|---|
| Tink (sudah ada) | 1.24.0 | `subtle.Ed25519Verify`/`Ed25519Sign` pure Java, tanpa JCE. Aman di API 26. | 6A |
| `androidx.browser` (sudah ada) | 1.10.0 | Sudah dipakai OAuth Apple | 6B |
| `com.android.billingclient:billing-ktx` | 9.2.1 (rilis 2026-12-08), cadangan 8.x | `minSdk` 23 (≤ 26). `minCompileSdk` belum terverifikasi karena Google Maven tidak terjangkau dari sandbox audit. Harus lolos `checkDevDebugAarMetadata`. Menambah izin `com.android.vending.BILLING` dan `<queries>` Play Store. Tanpa `uses-feature`. | Hanya bila K1 = Play Billing |

Tidak perlu dependensi baru untuk:

- Ed25519: Tink.
- Custom Tabs: `browser`.
- Cuaca: OkHttp `@BareHttpClient` + kotlinx.serialization.
- Gzip bundel: `java.util.zip`.
- RDP dan jarak: `geo_utils` yang sudah di-port.
- Kartu: Canvas/Bitmap.
- Berbagi: FileProvider `core`.
- Parser GPX Strava: `GpxTrailParser` (SAX JDK).

Prosedur menaikkan versi sama dengan Fase 5:

1. Tambah satu library.
2. Jalankan `dependencyInsight` untuk `androidx.compose.ui`, `androidx.lifecycle`, dan `androidx.core`. Versinya harus tetap dari pin.
3. Jalankan `./gradlew :app:checkDevDebugAarMetadata`.
4. Bila gagal, turunkan versi library, jangan menaikkan SDK.

## 7. Risiko

- Plus di produksi hanya bisa diberikan lewat DB/admin sampai backend punya endpoint pembelian. Paywall native tidak bisa menjual apa pun.
- Token dev (debug) membuka gerbang klien, tetapi server tetap menolak fitur sosial, backup, dan impor Strava tanpa batas. Pengujian manual harus memakai akun Plus asli di DB staging.
- Open-Meteo langsung berarti IP perangkat terlihat oleh pihak ketiga (sama dengan Flutter).
- Token Strava tidak bisa diputus dari aplikasi tanpa endpoint baru di backend.
- Panduan Pemula +20 MB APK bila dibundel apa adanya.

## 8. Keputusan (dikonfirmasi 2026-12-21)

- K1. Pembayaran: mock seperti Flutter, tanpa dependensi Play Billing. Mock disembunyikan di balik interface `SubscriptionRepository` (`purchase(planId)`, `restore()`), supaya Google Play Billing bisa disambungkan begitu backend punya endpoint verifikasi.
- K2. Ed25519: port verifier, penyimpanan token, dan aturan gabungan Flutter. Kunci rilis dibaca dari `PLUS_PUBLIC_KEY`; bila kosong, semua token ditolak. Seed dev dan penerbit token hanya ada di `src/debug/kotlin/`.
- K3. Daftar paket Paywall dari `GET /v1/plus/config`. Bila gagal dan cache kosong, tampilkan fallback dengan ID paket server (`starter`, `alam_monthly`, `student_alam`, `annual`) dan tombol coba lagi.
- K4. Guard peta offline berlaku untuk unduh dan buka, setara Flutter.
- K5. Leaderboard: periode dikunci tahunan, 3 kategori. Tanpa filter per gunung.
- K6. Strava: OAuth (Custom Tabs, cek status saat resume) + daftar dan impor aktivitas + impor berkas GPX. TCX/FIT ditunda. Tanpa disconnect.
- K7. Cuaca: Open-Meteo langsung, gerbang `hasPlus` termasuk tenggang, hanya kartu ringkas di Siap Naik.
- K8. Backup cloud: (a) unggah setelah sync, pulihkan saat login hanya sesi yang tidak ditemukan hidrasi, setelan otomatis + hanya Wi-Fi.
- K9. Detail riwayat: rincian segmen sesi itu saja.
- K10. Panduan Pemula pindah ke fase polish/rilis.
- K11. Commit `ee98b36` (5C kirim video) dipertahankan apa adanya. "Sudah berteman" masuk 6A. Badge unread navbar ke polish.
- K12. Room tetap v4 tanpa migrasi.
- K13. Manifest tidak menambah `uses-feature`.
- K14. Rim avatar: cincin gradien statis 2 dp untuk `has_plus_rim`.
- K15. Kartu: 4 preset, polyline Canvas tanpa Mapbox Static, PNG saja.
- K16. Pemecahan 6A / 6B / 6C + polish seperti bagian 2.

### Guardrail eksekusi 6A

1. Seed privat Ed25519 dev dan `DevEntitlementIssuer` hanya di `src/debug/kotlin/`. Tombol "Aktifkan Plus uji" hanya tampil di build debug. APK `release` tidak membawa seed dev dan menolak semua token bila `PLUS_PUBLIC_KEY` kosong.
2. Pengguna non-Plus selalu bisa menghapus pack peta yang memegang slot untuk berganti gunung. Guard buka peta tidak memblokir sesi tracking yang sedang berjalan.
3. Paywall: bila `/v1/plus/config` gagal dan cache belum ada, tampilkan fallback/retry dengan ID paket server.
4. `compileSdk = 36`, `minSdk = 26`, Room v4.

## 9. Di luar Fase 6

- Rekap tahunan + ekspor videonya.
- Analitik lanjutan dan sport science.
- Estimasi rute.
- Verifikasi pelajar (OTP dan KTM).
- Riwayat dan kelola langganan.
- Halaman cuaca rute penuh.
- Ekspor GPX.
- Leaderboard grup (Flutter `LeaderboardScope.group` hanya dummy).
- `peakBadges`.
