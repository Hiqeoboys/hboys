# Rencana Fase 5: Sosial, Riwayat, Profil, Pencapaian

Status: draf, menunggu konfirmasi keputusan di bagian 7. Belum ada kode yang ditulis.

Sumber audit: `../app/lib` (commit kerja saat ini) dan `../backend/src/routes`, `../backend/src/services/r2.ts`, `../backend/src/services/fcm.ts`, `../backend/src/worker.ts`, `../backend/src/middleware/auth.ts`, `../backend/src/utils/plus.ts`.

## 1. Temuan audit

### 1.1 Prefiks achievements

- `registerAchievementRoutes` mendaftarkan setiap route di dua prefiks: `for (const prefix of ['/api', '/v1'])`. Handler-nya sama.
- Flutter memakai `/api/achievements/sync`, `/api/achievements/pins`, `/api/users/{id}/achievements`.
- Rekomendasi: native memakai `/v1/...` supaya semua endpoint satu prefiks. Kontraknya identik (keputusan K1).

### 1.2 Sync achievements bersifat full replace

- `POST /achievements/sync` menghapus semua baris `user_unlocked_badges` yang tidak ada di `unlocked_badges` (`DELETE ... WHERE NOT (badge_id = ANY(...))`). Array kosong menghapus semuanya.
- Body `.strict()`: `{streak{weekly_current, weekly_longest, weekly_status, has_recovery_shield, shield_earned_session_id?, monthly_current, monthly_longest, monthly_status, computed_at}, unlocked_badges[{badge_id, unlocked_at, session_id?, mountain_name?, is_pinned?}], pinned_badge_ids?}`. `badge_id` harus salah satu dari 25 id di `VALID_BADGE_IDS`.
- `PATCH /achievements/pins {badge_ids}`: maksimal 3, 400 `BADGE_NOT_UNLOCKED` bila belum terbuka di server.
- `GET /users/{id}/achievements`: menghormati `stats_visibility`. Bila tidak boleh dilihat, server menjawab `can_view: false` dengan daftar kosong, bukan 403.
- Risiko: Flutter menghitung lencana hanya dari DB lokal. Login di perangkat baru sebelum riwayat terhidrasi berarti sync mengirim daftar kosong, dan server menghapus semua lencana user. Native harus menunda sync sampai hidrasi `GET /v1/hikes` pertama untuk akun itu berhasil (keputusan K5).

### 1.3 Gerbang Plus di server

Sumber: `requireFullPlusSocial` dan `hasFullPlusSocial` (paket Pelajar, Tahunan, Lifetime).

| Endpoint | Kode galat |
|---|---|
| `POST /v1/communities` | 403 `HIQEO_PLUS_SOCIAL_REQUIRED` |
| `POST /v1/communities/{id}/messages` | 403 `HIQEO_PLUS_SOCIAL_REQUIRED` |
| `POST /v1/friends/request` | 403 `HIQEO_PLUS_SOCIAL_REQUIRED` |
| `POST /v1/media/presign` kind `community-media` | 403 `HIQEO_PLUS_SOCIAL_REQUIRED` |
| `POST /v1/media/presign` kind `jejak-media`, `POST /v1/jejak/posts` dengan media | 403 `HIQEO_PLUS_REQUIRED` |

- Akun gratis tetap bisa membaca chat, join/leave, menerima pertemanan, dan melaporkan.
- Native mem-port `hasFullPlusSocial`/`isActivePlus` beserta set paketnya 1:1 dari `utils/plus.ts`. Fungsi ini hanya untuk menyembunyikan atau menonaktifkan tombol. Server tetap penentu, dan 403 di atas ditampilkan sebagai status "butuh Plus", bukan galat umum.

### 1.4 WebSocket `/v1/ws`

- Auth lewat header `Authorization: Bearer <access>` saat handshake. OkHttp bisa mengirim header ini, jadi token tidak perlu masuk query string.
- Close code: 4001 dengan alasan `AUTH_REQUIRED`, `INVALID_TOKEN`, `ACCOUNT_NOT_FOUND`, atau `SESSION_REVOKED`. 4003 `FORBIDDEN_ORIGIN` hanya bila header `Origin` dikirim, dan OkHttp tidak mengirimnya.
- Server memeriksa token hanya saat handshake. Koneksi tetap hidup setelah token akses kedaluwarsa.
- Server mengirim ping WS tiap 30 detik. Frame klien `{"type":"ping"}` dijawab `{"event":"pong","ts"}`.
- `{"type":"subscribe_community","communityId"}`: maksimal 25. Diabaikan diam-diam bila user bukan owner, anggota, atau pengunjung ruang (`community_room_visits`). `unsubscribe_community` sama bentuknya.
- Channel `user:<id>` otomatis.
- Event yang benar-benar dipublikasikan backend:
  - `community_message {communityId, message}`
  - `community_message_deleted {communityId, messageId}`
  - `friendship {friendship}`
  - `emergency_contact`
  - `sos {sosId}`
  - `sos_nearby {sosId}`
- Flutter juga mendengar `notification`, tetapi backend tidak pernah mengirimnya.
- Flutter (`hiqeo_ws_client.dart`):
  - Backoff 1, 2, 4, 8 detik, lalu 15 detik seterusnya. Reset saat terhubung.
  - Ping JSON tiap 25 detik.
  - Subscribe ulang setelah reconnect.
  - Disconnect saat logout.
  - Kelemahan: close 4001 tidak ditangani khusus, jadi klien reconnect selamanya dengan token basi.

### 1.5 Presence

- Flutter `AppPresenceService`: heartbeat `POST /v1/presence/heartbeat` tiap 2 menit 30 detik selama aplikasi resumed, dengan jeda minimal 30 detik. Timer berhenti saat paused.
- Ping yang sama juga memastikan token FCM dan lokasi perangkat (≤ 10 menit). Bagian itu sudah ada di native (`PushTokenRegistrar`).

### 1.6 Komunitas, mute, unread

- `GET /v1/communities`: semua komunitas (LIMIT 200), plus `is_member`, `my_role`, `last_read_at`, dan ringkasan pesan terakhir. Daftar ini sekaligus menjadi daftar penemuan komunitas.
- CRUD komunitas:
  - `POST /v1/communities` (Plus) `{name 1–80, description ≤400?, avatar_url https?}`
  - `PATCH /v1/communities/{id}` dan `DELETE /v1/communities/{id}`: owner saja.
- Keanggotaan dan ruang:
  - `POST /v1/communities/{id}/join` dan `POST /v1/communities/{id}/leave`.
  - `GET /v1/communities/{id}/members`: maksimal 500.
  - `POST /v1/communities/{id}/first-entry`: mencatat kunjungan.
- `GET /v1/communities/{id}/messages?before=<ISO>&limit≤100`:
  - Default 40, urut naik.
  - Riwayat dipotong di `first_entered_at`, jadi pesan sebelum kunjungan pertama tidak pernah terlihat.
- `POST /v1/communities/{id}/messages` (Plus, anggota):
  - Body `.strict()` `{message_type text|image|video, content ≤4000, media_url https, media_thumbnail_url, media_mime, media_duration_sec 1–60, reply_to_message_id, mentioned_user_ids ≤20}`.
  - Teks kosong dijawab 400 `EMPTY_MESSAGE`. URL media non-R2 dijawab 403 `INVALID_MEDIA_URL`.
- `DELETE /v1/communities/messages/{id}`: pengirim atau owner, soft delete.
- Status baca:
  - `GET /v1/communities/latest-unread`.
  - `POST /v1/communities/{id}/read {messageId?}`.
- Mute:
  - `GET /v1/mutes` dan `PUT /v1/mutes {room_type group|community, room_id, is_muted, muted_until?}`.
  - Flutter memakai `9999-12-31T23:59:59Z` sebagai "selamanya" (`chat_mute_service.dart:52`).
  - PUT boleh diulang oleh `RetryInterceptor` karena idempoten.
- Flutter `SocialUnreadStore` (818 baris) menggabungkan `latest-unread`, aktivitas lokal, dan penanda baca. Tesnya hanya 79 baris (`social_unread_store_test.dart`).

### 1.7 Jejak: backend lengkap, Flutter tanpa UI

- Backend punya `/v1/jejak/upload-url`, `posts`, `feed`, `like`, `comments`, `report`, dan `DELETE`.
- `features/social/data/jejak_service.dart` tidak pernah dipanggil dari presentation mana pun. `SosialPage` hanya punya tab Komunitas dan Leaderboard.
- Menurut aturan sumber kebenaran, tidak ada UI Jejak yang bisa di-port (keputusan K2).

### 1.8 Media dan R2

- `POST /v1/media/presign {kind, contentType, bytes, communityId?}` mengembalikan `{uploadUrl, publicUrl, objectKey, bucketTier, headers}`.
  - `headers` berisi `Content-Type` dan `Cache-Control`.
  - URL berlaku 180 detik.
- `PutObjectCommand` menandatangani `ContentType`, `ContentLength` (= `bytes` yang dideklarasikan), dan `CacheControl`. Karena itu, PUT wajib:
  - lewat `OkHttpClient` tanpa `AuthInterceptor`, `TokenAuthenticator`, dan `RetryInterceptor`, sehingga tidak ada `Authorization` dan tidak ada ulang otomatis;
  - mengirim `Content-Type` persis seperti di `headers`, tanpa `; charset`. Pakai `ByteArray.toRequestBody(contentType.toMediaType())`, jangan body String;
  - mengirim `Cache-Control` persis sama;
  - mengirim jumlah byte persis sama dengan `bytes` saat presign. Kompres dulu, baru presign;
  - tidak memakai `Content-Encoding` atau gzip.
- Batas per kind:
  - `avatar` dan `community-avatar`: 2 MiB, gambar saja.
  - `community-media` dan `jejak-media`: gambar 10 MiB, video 50 MiB.
  - MIME: `image/webp|jpeg|png`, `video/mp4|webm|quicktime`.
- Flutter tidak memanggil `/v1/media/verify-upload`. Native juga tidak, setara Flutter.
- Kompresi Flutter:
  - Foto chat: sisi terpanjang ≤ 1920, WebP q86 (cadangan q82).
  - Avatar: 1080, q89.
  - Video H.264: 720p/1080p, 2,5–4 Mbps, target < 23 MB, durasi ≤ 60 detik.
- Video Flutter Android dikompres `android/app/src/main/kotlin/id/nama/nama_app/media/HiqeoVideoCompressor.kt`. Berkas itu Kotlin murni (MediaCodec + EGL, 956 baris), tanpa dependensi.
- Kamera Flutter: halaman kamera kustom (`community_camera_page.dart`, plugin `camera`) ditambah `image_picker` dan `video_player`.

### 1.9 Riwayat

- `GET /v1/hikes` mengembalikan maksimal 200 baris tanpa paginasi.
  - Respons membawa `route_polyline_b64`, tetapi tidak membawa `route_points`.
  - Sesi `source='strava'` ikut muncul.
- Flutter `HikeSyncOutboxWorker.pullFromCloud`:
  - Mencocokkan baris dengan `id`, `local_uuid`, lalu `_findMatchingSession`.
  - Sesi baru disimpan, lalu polyline di-decode ke `track_points`, dengan cadangan `route_points`.
  - Sesi yang sudah ada di-merge: `reachedSummit` OR, nama/id gunung/jalur diisi bila kosong, `max_elevation` maksimum, kalori/langkah diisi bila kosong, `sync_status = synced`.
  - Sesi yang tidak lolos `isSessionValidForPersistence` dilewati.
- Native sudah punya encoder `encodeSimplifiedRoutePolyline` di `feature/tracking/domain/RouteEncoding.kt`. Decoder-nya belum ada.
- Detail Riwayat Flutter:
  - Statistik, profil elevasi + scrubber, playback rute, dan peta layar penuh `assets/maplibre/history_map.html`. Asetnya sudah dibundel di native.
  - API JS: `initHistoryMap`, `updateHistoryRoute`, `setBasemap`, `replayRoute`, `resizeHistoryMap`, `setTheme`, `destroyHistoryMap`, ditambah satu JavaScript channel. Detailnya di `history_maplibre_view.dart:180-340`.
  - Perbandingan segmen memakai `plus/domain/trail_segment_comparison.dart` (Fase 6). "Buat Kartu Bagikan" juga Fase 6.
  - Thumbnail baris memakai ubin Esri yang diunduh (`history_route_tile_preview.dart`).

### 1.10 Profil dan Pengaturan

- `PATCH /v1/profiles/me` tinggal `avatar_url` (https, ≤512) dan `stats_visibility` yang belum ada di `ProfilePatch`.
- Unggah avatar di Flutter ada di `account_controller.dart`: presign kind `avatar`, lalu PUT, lalu PATCH `avatar_url` dengan `?v=<ts>`.
- `GET /v1/profiles/{id}` mengembalikan profil + `can_view_stats` + agregat + `recent_hikes` (10).
- `POST /v1/profiles/batch {userIds ≤100}` dipakai cache profil publik. `GET /v1/profiles/search?q&limit≤15` mencocokkan prefiks username dan tidak menyertakan diri sendiri.
- Pengaturan Flutter (`settings_page.dart`):
  - Izin & baterai: status lokasi, notifikasi, aktivitas fisik, buka setelan sistem, dan minta pengecualian optimasi baterai.
  - Privasi statistik.
  - Tema terang/gelap. Native saat ini selalu ikut sistem.
  - Unduh hanya Wi-Fi: `hiqeo_wifi_only_download`, default `true`.
  - Kebijakan privasi.
  - Hapus cache.
- `showBodyMetricsDialog` (berat/tinggi) tidak dipanggil dari mana pun. Default 65 kg / 170 cm tetap dipakai, tanpa UI.

### 1.11 Notifikasi dan push

- Inbox:
  - `GET /v1/notifications?limit≤100`, tanpa paginasi.
  - `POST /v1/notifications/{id}/read` dan `POST /v1/notifications/read-all`.
- Tipe inbox: `friend_request`, `sos`/`sos_alert`, `sos_nearby`, `emergency_contact_request`. Mention komunitas hanya dikirim lewat FCM dan tidak pernah masuk `user_notifications`.
- FCM backend data-only. `title`, `body`, dan `channel_id` ada di dalam `data`.
- Kanal baru:
  - `hiqeo_community_messages` (`community_chat`)
  - `hiqeo_mentions` (`community_mention`)
  - `hiqeo_social_prep` (`fcm_direct`: `friend_request`, `emergency_contact_request`)
- Server sudah mengecualikan token pengirim dan anggota yang mute.
- Klien Flutter menambah lapis kedua:
  - Buang push dari diri sendiri.
  - Buang push untuk ruang yang dimute lokal.
  - Tekan banner bila ruang itu sedang dibuka.
  - Dedup per `message_id`.
  - Rute tap: komunitas ke ruang chat, `friend_request` ke `/teman`, `emergency_contact_request` ke `/profil`.

### 1.12 Teman dan moderasi

- `GET /v1/friends` mengembalikan `accepted` + `pending` dua arah.
- `POST /v1/friends/request {targetUserId}` (Plus). Permintaan ganda dijawab 200 `{friendship, duplicate:true}`.
- `POST /v1/friends/{id}/respond {accept}`: hanya penerima.
- `DELETE /v1/friends/{id}`.
- `POST /v1/reports {report_type community_message|community|user_account|jejak_post, target_id, reason 1–500, content_snippet?, metadata?}`. Daftar alasan ada di `ModerationService.defaultReasons`.

### 1.13 Backlog Fase 3 dan 4

- Kontak darurat akun Hiqeo (`emergency_contact_sync_service.dart`):
  - Cari user lewat `/v1/profiles/search`.
  - Kirim `POST /v1/safety/contacts {name, contact_kind:'hiqeo_account', contact_user_id, contact_username}`.
  - Simpan di tabel mentah drift `local_hiqeo_emergency_contacts`. Tanggal tabel ini INTEGER epoch ms, beda dengan tabel lain yang memakai teks ISO.
  - Sync keluar dari `GET /v1/safety/contacts`, disaring `user_id == me && contact_kind == 'hiqeo_account'`.
- Migrasi kontak tamu saat login tidak ada di Flutter. `kLocalEmergencyContactOwnerId = 'local-device'` hanya dipakai saat menyimpan. Tidak di-port, sesuai keputusan Fase 4.
- "Kunci grup": `readinessChecks()` di `siap_naik_page.dart` tidak pernah dipanggil. `GroupHikePlanStore` hanya menyimpan rencana solo. Mode SOS `group_hike` tidak dikirim Flutter. Tidak di-port.
- Sinyal pencapaian dari Fase 3:
  - Kolom `session_metadata` (`offline_map_downloaded`, `offline_duration_seconds`, `backtracking_seconds`, `monotonic_moving_seconds`) dan `SessionMetadataMapping` sudah ada. Yang kurang hanya pengisian nilainya.
  - Cara Flutter menghitung (`tracking_controller.dart:1364-1367`, `1900-1955`):
    - stopwatch monotonik berjalan selama merekam dan tidak pause;
    - detik offline bertambah per tik 1 detik, dengan konektivitas disampel di tik 1 lalu tiap 15 tik;
    - detik backtracking bertambah saat mode turun aktif selama merekam;
    - `offline_map_downloaded` di-set dari status pack offline saat mulai.

### 1.14 Pencapaian (domain)

- `achievement_engine.dart` (1473 baris), `achievement_models.dart` (426), `badge_catalog.dart` (263, 25 lencana).
- Dependensi engine:
  - `IndonesiaRegionResolver.resolve` (473 baris kotak wilayah)
  - `MountainPackData.canonicalMountainKey`
  - `HikeAnalytics.estimateStepsForSession`
  - provinsi dari katalog. `gpx_catalog.json` native sudah punya `province`.
- State lokal per akun: pin, `last_server_sync`, `pending_sync`, cache streak.
- Tes: `achievements_system_test.dart` (568 baris). Grup katalog dan streak bisa di-port. Grup widget tidak.

### 1.15 Cache GET

- Flutter meng-cache daftar komunitas (`communities_list`) dan halaman pertama pesan (`comm_msgs_<id>`).
- `OfflineGetCache` native belum dipisah per akun. Data privat hanya boleh masuk setelah kunci cache diberi awalan user dan dihapus saat logout (keputusan K8).

## 2. Pemecahan sub-fase

Disarankan tiga sub-fase. 5A hanya REST, jadi risiko rendah dan langsung menutup lima stub. 5B membawa realtime. 5C memisahkan pekerjaan video yang paling berat.

- 5A: Riwayat, Pencapaian, Profil penuh (termasuk avatar via R2), Pengaturan, Teman + cari + lapor user, Kontak darurat akun Hiqeo, sinyal pencapaian tracking.
- 5B: WebSocket + presence, Komunitas (daftar, detail, join/leave, buat, anggota), chat teks + gambar + balas + sebut + hapus + lapor, mute, unread, inbox Notifikasi, push FCM non-SOS, pemutaran video yang diterima.
- 5C (opsional): kirim video chat (rekam/pilih, kompres, thumbnail, unggah).

Alasan upload R2 masuk 5A: avatar butuh presign + PUT bersih. 5B lalu cukup memakai ulang uploader yang sama untuk `community-media`.

Setiap sub-fase selesai bila `./gradlew assembleDevDebug testDevDebugUnitTest lint` dan `./gradlew :app:checkDevDebugAarMetadata` hijau, satu uji manual di emulator lolos, dan `CLAUDE.md` diperbarui (kontrak + keputusan).

## 3. Rencana 5A

Urutan kerja:

1. Dependensi dan klien bersih:
   - Tambah Coil (bagian 6).
   - Ekspos `refreshClient` di `NetworkModule` sebagai `@BareHttpClient OkHttpClient`.
2. API dan DTO:
   - `HikeApi.list()`.
   - `ProfileApi`: `search`, `batch`, `publicProfile`.
   - `AchievementApi` (`/v1`), `FriendApi`, `ReportApi`, `MediaApi`.
   - `ProfilePatch.avatarUrl()` dan `ProfilePatch.statsVisibility()`.
   - Tambah ke `DtoContractTest`.
3. Riwayat:
   - Port `decodeSimplifiedRoutePolyline`, dengan uji bolak-balik terhadap encoder yang sudah ada.
   - `HistoryHydrator`: port `pullFromCloud` 1:1.
   - Jalankan saat login, saat aplikasi dibuka, dan saat tarik-segarkan.
   - Catat penanda per akun `history_hydrated_<userId>` di DataStore.
4. Layar Riwayat:
   - Daftar: thumbnail polyline Canvas tanpa ubin (keputusan K10).
   - Detail: statistik, profil elevasi + scrubber, playback.
   - Peta layar penuh `history_map.html` via `WebViewAssetLoader`:
     - pola dan batasan sama dengan `Trail3DScreen`;
     - saat dibuang, panggil `destroyHistoryMap()` lalu `WebView.destroy()`.
   - Sesi Strava ditampilkan read-only.
5. Sinyal tracking:
   - Isi `monotonicMovingSeconds` dari `SystemClock.elapsedRealtime` selama merekam.
   - Isi `offlineDurationSeconds` dari `ConnectivityManager`, disampel tiap 15 detik.
   - Isi `backtrackingSeconds` (mode turun aktif saat merekam).
   - Isi `offlineMapDownloaded` dari `OfflinePackRepository`.
   - Tambah tes di `TrackingRuntimePauseTest` atau tes baru.
6. Pencapaian:
   - Port `BadgeCatalog`, `AchievementModels`, `AchievementEngine`, `IndonesiaRegionResolver`, dan `canonicalMountainKey` 1:1.
   - `AchievementSyncer`:
     - DataStore per akun;
     - sync hanya setelah `history_hydrated_<userId>` (K5);
     - retry saat aplikasi dibuka bila `pending_sync`.
   - Layar daftar lencana + streak + sematkan (maks 3).
7. Profil:
   - `ProfileScreen` menggantikan `TabHome` Profil: header, avatar dengan rim Plus, 3 lencana tersemat, ringkasan (port `profile_summary.dart`), menu (Akun, Riwayat, Teman, Pencapaian, Kontak Darurat, Pengaturan).
   - `PublicProfileScreen`: profil, statistik bila `can_view_stats`, lencana, tambah teman (gerbang Plus), lapor `user_account`.
8. Avatar:
   - `ImageCompressor`: decode, `android.media.ExifInterface` untuk orientasi, skala, lalu WebP (`WEBP_LOSSY` di API 30+, `WEBP` di bawahnya).
   - `R2Uploader`: presign, lalu PUT lewat `@BareHttpClient`.
   - Alur: Photo Picker, kompres, upload, lalu PATCH `avatar_url?v=<ts>`.
9. Pengaturan:
   - Izin & baterai: status + intent setelan; untuk baterai pakai `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` (K10).
   - Privasi statistik (PATCH `stats_visibility`).
   - Tema sistem/terang/gelap: DataStore, diteruskan ke `HiqeoTheme(dark=…)`.
   - Unduh hanya Wi-Fi: diteruskan ke `OfflinePackRepository`. Cek dulu semantik `offline_pack_service.dart` yang memakai `StorageSettingsService`.
   - Kebijakan privasi.
   - Hapus cache: `api_cache`, `gpx_cache`, cache Coil, dan pack offline via `OfflinePackRepository`.
10. Teman: daftar (diterima + menunggu masuk/keluar), cari dengan debounce 500 ms, kirim (Plus), terima/tolak, hapus.
11. Kontak darurat akun Hiqeo:
    - Room v4 `MIGRATION_3_4`: tabel `local_hiqeo_emergency_contacts`, kolom persis drift dengan tanggal INTEGER epoch ms.
    - `SafetyDao`: query baru.
    - Tab "Akun Hiqeo" di `EmergencyContactsScreen`: cari, undang, status `pending|granted|revoked`.
    - Sync keluar.
12. Navigasi: hapus `StubRoute.Riwayat`, `Pencapaian`, `Teman`, `Pengaturan`. `Notifikasi` tetap stub sampai 5B.

### Berkas 5A

Baru:

- `core/network/AchievementApi.kt`, `FriendApi.kt`, `ReportApi.kt`, `MediaApi.kt`
- `core/network/dto/HistoryDtos.kt`, `AchievementDtos.kt`, `SocialDtos.kt`, `MediaDtos.kt`
- `core/plus/PlusEligibility.kt` (port `utils/plus.ts`: set paket, `isActivePlus`, `hasFullPlusSocial`)
- `core/media/ImageCompressor.kt`, `core/media/R2Uploader.kt`
- `core/prefs/AppPreferences.kt` (tema, unduh hanya Wi-Fi, penanda per akun)
- `feature/history/data/HistoryHydrator.kt`
- `feature/history/ui/HistoryListScreen.kt`, `HistoryDetailScreen.kt`, `HistoryMapView.kt`, `HistoryViewModel.kt`
- `feature/achievements/domain/BadgeCatalog.kt`, `AchievementModels.kt`, `AchievementEngine.kt`, `IndonesiaRegionResolver.kt`
- `feature/achievements/data/AchievementSyncer.kt`
- `feature/achievements/ui/AchievementsScreen.kt`, `AchievementsViewModel.kt`
- `feature/profile/domain/ProfileSummary.kt`
- `feature/profile/ui/ProfileScreen.kt`, `ProfileViewModel.kt`, `PublicProfileScreen.kt`, `PublicProfileViewModel.kt`, `SettingsScreen.kt`, `SettingsViewModel.kt`
- `feature/social/data/FriendsRepository.kt`, `ModerationRepository.kt`
- `feature/social/ui/FriendsScreen.kt`, `FriendsViewModel.kt`, `ReportSheet.kt`
- `ui/components/Avatar.kt` (Coil `AsyncImage`, rim Plus, inisial sebagai cadangan)
- `res/xml/file_paths.xml` (bila K3 memakai kamera sistem)

Diubah:

- `gradle/libs.versions.toml`, `app/build.gradle.kts`
- `core/network/NetworkModule.kt`, `HikeApi.kt`, `ProfileApi.kt`, `SafetyApi.kt`, `dto/ProfileDtos.kt`
- `core/network/OfflineGetCache.kt` (awalan akun, bila K8)
- `feature/tracking/domain/RouteEncoding.kt` (decoder)
- `feature/tracking/application/TrackingRuntime.kt`, `TrackingController.kt` (sinyal)
- `feature/auth/AuthRepository.kt`, `AuthViewModel.kt`, `AccountScreen.kt` (avatar, hidrasi saat login, reset prefs akun saat logout)
- `feature/safety/data/EmergencyContactRepository.kt`, `feature/safety/ui/EmergencyContactsScreen.kt`
- `feature/map/offline/OfflinePackRepository.kt` (hanya Wi-Fi, hapus semua)
- `data/db/Entities.kt`, `HiqeoDatabase.kt` (v4), `SafetyDao.kt`, `TrackingDao.kt` (query hidrasi bila perlu)
- `ui/HiqeoNavHost.kt`, `ui/theme/HiqeoTheme.kt`
- `HiqeoApp.kt`, `MainActivity.kt` (hidrasi + retry sync achievements saat dibuka)
- `AndroidManifest.xml` (FileProvider bila K3)
- `CLAUDE.md`

Skema: `app/schemas/.../4.json` (dibuat Room).

Tes 5A:

- `feature/achievements/domain/AchievementEngineTest.kt`: port grup "Catalog hygiene" dan "Dual-Layer Streak & Recovery Shield".
- `feature/achievements/data/AchievementSyncerTest.kt` (MockWebServer):
  - path `/v1/achievements/sync`;
  - kunci body persis sesuai skema strict;
  - tidak ada request sebelum hidrasi;
  - `pending_sync` saat offline.
- `feature/history/data/HistoryHydratorTest.kt`: aturan merge, sesi invalid dilewati, polyline di-decode ke `track_points`, kecocokan `local_uuid`.
- `feature/tracking/domain/RouteEncodingTest.kt`: uji bolak-balik + fixture base64 dari Flutter.
- `feature/profile/domain/ProfileSummaryTest.kt`: port `profile_summary_test.dart`.
- `core/plus/PlusEligibilityTest.kt`: port grup "Leaderboard Plus Eligibility" dari `notification_dedup_mute_self_anon_sos_test.dart`.
- `core/media/R2UploaderTest.kt` (MockWebServer):
  - PUT tanpa header `Authorization` walau `TokenStore` berisi token;
  - `Content-Type` persis tanpa charset;
  - `Cache-Control` dari presign;
  - `Content-Length` = `bytes`;
  - 403/5xx tidak diulang;
  - presign lewat klien ber-auth.
- `core/media/ImageCompressorTest.kt`: matematika dimensi (port `computeProportionalMaxDimensions`). Encode Bitmap di Robolectric tidak diuji.
- `data/db/MigrationV3toV4Test.kt`: pola sama dengan `MigrationV2toV3Test` dari `schemas/3.json`. Isi tabel lama utuh, tabel baru bisa ditulis dan dibaca.
- `feature/safety/data/EmergencyContactSyncTest.kt`: tambah kasus `hiqeo_account`.

## 4. Rencana 5B

Urutan kerja:

1. `RealtimeClient` (singleton):
   - OkHttp `newWebSocket` lewat `@BareHttpClient.newBuilder().pingInterval(25s)`. Ping WS frame menggantikan ping JSON Flutter dan mendeteksi koneksi mati.
   - State tunggal `Idle | Connecting | Open | Backoff | Stopped`, diubah hanya di bawah satu `Mutex`.
   - Callback dari instance `WebSocket` lama diabaikan (bandingkan referensi), jadi tidak pernah ada dua koneksi.
   - Backoff 1, 2, 4, 8, lalu 15 detik (port Flutter), reset saat `onOpen`.
   - Simpan set subscribe dan kirim ulang setelah `onOpen`. Pancarkan `Reconnected` supaya chat yang terbuka mengambil pesan yang terlewat lewat REST.
   - Close 4001 `INVALID_TOKEN`: panggil `POST /v1/presence/heartbeat` sekali. 401 di panggilan ini memicu `TokenAuthenticator` me-refresh token, jadi tidak ada jalur refresh kedua. Lalu sambung ulang. Bila hasilnya `SESSION_EXPIRED`, atau close-nya `SESSION_REVOKED`/`ACCOUNT_NOT_FOUND`, masuk `Stopped`.
   - Hidup hanya saat sudah login dan proses di foreground (`ProcessLifecycleOwner` STARTED, K6).
   - Logout: `stop()` mengosongkan subscribe, membatalkan job backoff, lalu `close(1000)`. Ini dipanggil dari alur logout `AuthRepository` sebelum sesi dihapus.
   - Event diparse ke `sealed RealtimeEvent` dan dipancarkan lewat `SharedFlow` (buffer 64). Event tak dikenal diabaikan.
2. `PresenceHeartbeat`: tiap 150 detik selama STARTED, jeda minimal 30 detik, galat diabaikan. Satu `repeatOnLifecycle` bersama `RealtimeClient`.
3. Komunitas:
   - `CommunityRepository`: semua REST di 1.6.
   - Daftar: anggota dulu, lalu sisanya. Unread dihitung dari field daftar + `latest-unread` (K7).
   - Detail/anggota, join/leave, buat (Plus), ubah/hapus (owner), avatar komunitas (`community-avatar`, owner).
4. Chat:
   - `ChatViewModel`: `first-entry` saat dibuka, subscribe WS, halaman 40 dengan `before`, dan optimistic send.
   - Kirim teks dan gambar (`community-media`, Plus).
   - Balas dan sebut (pemilih anggota).
   - Hapus (pengirim/owner).
   - Lapor `community_message`.
   - `read` saat pesan terakhir terlihat.
   - Unsubscribe saat layar ditutup.
   - Penampil media layar penuh.
   - Video yang diterima: thumbnail, lalu diputar Media3 ExoPlayer (K4). Player dilepas di `onDispose`.
5. Mute: `ChatMuteRepository` (cache lokal + `GET/PUT /v1/mutes`). Pilihan durasi mengikuti `chat_mute_sheet.dart`. "Selamanya" = `9999-12-31T23:59:59Z`.
6. Notifikasi:
   - Inbox: daftar, tandai dibaca, baca semua.
   - Muat ulang saat event WS `friendship`, `emergency_contact`, `sos`, atau `sos_nearby`.
   - Tap mengikuti peta rute Flutter.
7. Push non-SOS:
   - Perluas `decidePush` untuk `community_chat`, `community_mention`, `friend_request`.
   - Buat kanal `hiqeo_community_messages`, `hiqeo_mentions`, `hiqeo_social_prep`.
   - Guard: pengirim = saya, ruang dimute, ruang sedang terbuka, dedup `message_id`.
   - `PendingIntent` ke rute.
8. Navigasi: tab Grup menjadi `SocialScreen` (Komunitas + Leaderboard sebagai stub Fase 6). Hapus `StubRoute.Notifikasi`.

### Berkas 5B

Baru:

- `core/realtime/RealtimeClient.kt`, `RealtimeEvent.kt`, `RealtimeLifecycle.kt`
- `core/presence/PresenceHeartbeat.kt`
- `core/network/CommunityApi.kt`, `NotificationApi.kt`
- `feature/social/data/CommunityRepository.kt`, `ChatMuteRepository.kt`
- `feature/social/domain/UnreadRules.kt`, `MuteRules.kt`, `SenderName.kt` (port `resolveCommunitySenderName`)
- `feature/social/ui/SocialScreen.kt`, `CommunityListScreen.kt`, `CommunityInfoScreen.kt`, `CommunityChatScreen.kt`, `ChatViewModel.kt`, `MuteSheet.kt`, `MediaViewerScreen.kt`, `VideoPlayer.kt`
- `feature/notifications/data/NotificationsRepository.kt`
- `feature/notifications/ui/NotificationsScreen.kt`, `NotificationsViewModel.kt`
- `core/push/SocialNotifier.kt`

Diubah:

- `core/network/NetworkModule.kt`, `SafetyApi.kt` (`PresenceApi.heartbeat`)
- `core/push/PushHandling.kt`, `HiqeoMessagingService.kt`
- `feature/auth/AuthRepository.kt` (stop realtime saat logout)
- `feature/safety/data/EmergencyContactRepository.kt` (muat ulang saat event `emergency_contact`)
- `feature/social/data/FriendsRepository.kt` (muat ulang saat event `friendship`)
- `HiqeoApp.kt`, `ui/HiqeoNavHost.kt`, `AndroidManifest.xml` (kanal, tanpa izin baru)
- `gradle/libs.versions.toml`, `app/build.gradle.kts`
- `CLAUDE.md`

Tes 5B:

- `core/realtime/RealtimeClientTest.kt` (MockWebServer `withWebSocketUpgrade`):
  - header `Authorization` terkirim;
  - subscribe ulang setelah server menutup koneksi;
  - urutan backoff 1/2/4/8/15 dengan jam virtual (`runTest`);
  - `stop()` saat backoff tidak membuka koneksi baru;
  - `start()` dua kali tetap satu koneksi;
  - callback koneksi lama diabaikan;
  - 4001 `INVALID_TOKEN` memanggil heartbeat lalu sambung ulang;
  - 4001 `SESSION_REVOKED` masuk `Stopped`;
  - frame rusak diabaikan.
- `core/presence/PresenceHeartbeatTest.kt`: port "throttles rapid pings unless force=true and stops timer cleanly".
- `feature/social/domain/UnreadRulesTest.kt`: port `social_unread_store_test.dart`.
- `feature/social/domain/MuteRulesTest.kt`: port bagian mute dari `wave1_backend_cache_presence_test.dart` dan "Siklus mute -> unmute".
- `core/push/PushHandlingTest.kt`: kasus baru sesuai `notification_dedup_mute_self_anon_sos_test.dart` dan `social_part2_logic_test.dart` (rute per tipe, tekan banner di ruang terbuka, anti-diri-sendiri, dedup).
- `feature/social/data/CommunityRepositoryTest.kt` (MockWebServer): body pesan strict (tanpa field null yang tidak diminta), 403 `HIQEO_PLUS_SOCIAL_REQUIRED` dipetakan ke status Plus, POST tidak diulang.

## 5. Rencana 5C (opsional)

- Kirim video chat dari Photo Picker atau rekam via `ActivityResultContracts.CaptureVideo` (sistem). Batas ≤ 60 detik dicek lewat `MediaMetadataRetriever`.
- Kompres dengan menyalin `HiqeoVideoCompressor.kt` dari proyek Flutter (tanpa dependensi baru), plus port `computeVideoCompressionProfile` + tes.
- Thumbnail diambil `MediaMetadataRetriever.getFrameAtTime`, lalu WebP.
- Upload video + thumbnail (`community-media`), lalu `POST messages` `message_type=video`.

## 6. Dependensi baru

| Library | Versi | Status compileSdk 36 | Sub-fase |
|---|---|---|---|
| `io.coil-kt.coil3:coil-compose` + `coil-network-okhttp` | kandidat 3.5.0, turun ke 3.4.x/3.3.x bila perlu | Belum diverifikasi. Risiko: Coil terbaru bisa menarik Compose 1.12 (compileSdk 37). | 5A |
| `androidx.lifecycle:lifecycle-process` | 2.10.0 (sama dengan pin lifecycle) | Aman, satu keluarga dengan pin yang ada | 5B |
| `androidx.media3:media3-exoplayer` + `media3-ui` | 1.9.2 | `minCompileSdk=35` (dibaca dari AAR di cache Gradle lokal) | 5B |
| `androidx.camera:*` | 1.6.2 | `minCompileSdk=36` (dibaca dari AAR lokal) | Hanya bila K3 = CameraX |

Tidak perlu dependensi baru untuk:

- WebSocket: OkHttp 5.4.0.
- Photo Picker: `activity` 1.13.1.
- EXIF: `android.media.ExifInterface`.
- WebP: `Bitmap.CompressFormat`.
- Tes migrasi: pola yang sudah ada.
- Kompres video: salin berkas Kotlin Flutter.

Prosedur menaikkan versi:

1. Tambah satu library.
2. Jalankan `./gradlew :app:dependencyInsight --configuration devDebugRuntimeClasspath --dependency androidx.compose.ui`. Versi Compose harus tetap dari BOM 2026.06.01.
3. Ulangi untuk `androidx.lifecycle` dan `androidx.core`.
4. Jalankan `./gradlew :app:checkDevDebugAarMetadata`.
5. Bila gagal, turunkan versi library, jangan menaikkan SDK.

## 7. Keputusan yang perlu dikonfirmasi

- K1. Prefiks achievements: `/v1` (disarankan) atau `/api` seperti Flutter.
- K2. Jejak: lewati di Fase 5 (disarankan, karena Flutter tidak punya UI). Alternatifnya UI baru, yang berarti fitur baru dan bukan port.
- K3. Kamera: Photo Picker + kamera sistem (`TakePicture`, tanpa izin `CAMERA`, tanpa CameraX; disarankan), atau halaman kamera kustom CameraX 1.6.2 setara Flutter.
- K4. Video: putar video yang diterima di 5B (Media3 1.9.2), kirim video di 5C (disarankan). Alternatif: semuanya di 5B, atau tanpa video sama sekali.
- K5. Sync achievements hanya setelah hidrasi riwayat pertama per akun (disarankan, mencegah lencana di server terhapus). Alternatifnya 1:1 Flutter.
- K6. WebSocket dan heartbeat hanya saat aplikasi di foreground (disarankan; push menangani latar). Alternatifnya hidup sampai logout seperti Flutter. Penanganan 4001 via heartbeat-refresh adalah perbaikan terhadap Flutter.
- K7. Unread dihitung dari field `GET /v1/communities` + `latest-unread` (port aturan dan tesnya), tanpa port penuh `SocialUnreadStore` 818 baris.
- K8. Cache offline daftar komunitas dan halaman pertama pesan: beri awalan userId pada kunci `OfflineGetCache` dan hapus saat logout (disarankan). Alternatifnya tanpa cache untuk data privat.
- K9. Pemecahan 5A, 5B, 5C seperti bagian 2.
- K10. Default kecil:
  - thumbnail riwayat tanpa ubin Esri (polyline saja);
  - baterai lewat layar setelan, tanpa izin `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`;
  - berat/tinggi tetap default tanpa UI;
  - tab Leaderboard tetap stub Fase 6.

## 8. Di luar Fase 5

Leaderboard (`/v1/leaderboard`), Strava, Plus/entitlement Ed25519, perbandingan segmen, Kartu Pendakian, backup cloud, `/v1/profiles/lookup` (tidak dipakai alur yang di-port), `/v1/media/get-url` dan `/v1/media/proxy` (media komunitas memakai URL publik), `/v1/media/verify-upload`, `cached_user_profiles`/`cached_public_profiles` (diganti cache memori + disk Coil).
