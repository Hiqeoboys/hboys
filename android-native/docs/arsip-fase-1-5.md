# Arsip Catatan Implementasi Fase 1–5

Catatan detail implementasi fase yang sudah selesai (dipindahkan dari `CLAUDE.md` agar `CLAUDE.md` tetap ringkas dan tidak terpotong batas ukuran konteks). Kontrak aktif, aturan proyek, dan status Fase 6 tetap berada di `CLAUDE.md`.

## Aset peta (Fase 2)

- `app/src/main/assets/geojson/*.geojson` (37 berkas) dan `assets/maplibre/` disalin dari `../app/assets/`. Font Plus Jakarta Sans ada di `res/font/`. Ikon Lucide (ISC) ada di `res/drawable/ic_lucide_*.xml`.
- `assets/catalog/gpx_catalog.json` dibuat oleh `node tools/sync-gpx-catalog.mjs` dari `generated_gpx_catalog.g.dart` dan `trail_geojson_registry.dart` di proyek Flutter. Isinya 37 jalur dari 31 gunung, beserta pemetaan jalur ke GeoJSON. Jalankan ulang skrip ini bila katalog Flutter berubah.
- Berkas GPX tidak dibundel. GPX diunduh dari backend lalu di-cache. Tes parser memakai `../data_pipeline/gpx/*.gpx` bila folder itu ada.
- Region offline `pack_<downloadKey>`. `downloadKey` adalah trailId, atau mountainId bila trailId kosong. Isinya dua style pack (Outdoors, Satellite Streets; `acceptExpired=false`), lalu satu tile region (`acceptExpired=true`, `NetworkRestriction.NONE`) berisi tiga descriptor: vektor z10–15, satelit sampai z14, dan terrain DEM `mapbox://mapbox.mapbox-terrain-dem-v1` sampai z14. Geometri region memakai poligon GeoJSON, atau koridor 750 m bila GeoJSON tidak ada. Metadata region `offline_modes_version` bernilai 3.
- `OfflineMapAccessGuard` diimplementasikan `PlusOfflineMapGuard` (6A).

## Auth dan profil (Fase 1)

- `POST /v1/auth/google {idToken}` mengembalikan pasangan token + `user`. 401 `GOOGLE_AUTH_FAILED`, 409 `IDENTITY_PROVIDER_CONFLICT`. `idToken` berasal dari Credential Manager dengan `serverClientId = GOOGLE_WEB_CLIENT_ID`.
- Apple: buka `GET /v1/auth/oauth/start?provider=apple&redirect_to=hiqeo://login-callback` di Custom Tabs. Backend mengarahkan balik ke `hiqeo://login-callback?code=...`, lalu klien memanggil `POST /v1/auth/oauth/exchange {code}`. Kode sekali pakai dan hidup 90 detik.
- `POST /v1/auth/refresh {refreshToken}` mengembalikan pasangan baru, `user` boleh `null`. 401 `REFRESH_TOKEN_REVOKED`.
- `POST /v1/auth/logout {refreshToken?}` mengembalikan `{ok}`. Endpoint ini tidak butuh token akses.
- `GET /v1/auth/identities` mengembalikan `{identities: [{id, provider, email, created_at}]}`.
- `POST /v1/auth/link {provider, idToken}` mengembalikan `{ok}`. 409 `IDENTITY_ALREADY_LINKED`.
- `DELETE /v1/auth/account` mengembalikan `{ok}`.
- `GET /v1/profiles/me` dan `PATCH /v1/profiles/me` mengembalikan `{profile}`. PATCH hanya menerima `full_name` (1–80), `avatar_url` (https, maks 512), `birth_date` (`YYYY-MM-DD` atau `null`), `stats_visibility` (`everyone|friends|none`), `public_key`.
- `GET /v1/profiles/username-availability?username=` mengembalikan `{available, reason}`. Token opsional; bila ada, username milik sendiri tidak dihitung terpakai.
- `POST /v1/profiles/register {username, publicKeyBase64}` mengembalikan `{profile}`. Kunci publik X25519 base64 standar, regex `^[A-Za-z0-9+/]{43}=$`. 409 `USERNAME_UNAVAILABLE`.
- `POST /v1/profiles/username {username}` mengembalikan `{profile}`. 429 `USERNAME_COOLDOWN` (sekali per 7 hari), 409 `USERNAME_UNAVAILABLE`.
- Onboarding Flutter: `register` lalu PATCH `full_name` + `birth_date`. Username dicek lokal dengan `UsernamePolicy` (port 1:1), lalu ke server.

## Katalog (Fase 2)

- `GET /v1/catalog/mountains` mengembalikan `{trails: [baris mountain_trail_guides, snake_case], cached}` (`TrailGuideDto`). Hasilnya di-cache lewat `OfflineGetCache` dengan kunci `trail_guides_all`.
- `GET /v1/catalog/gpx/{trailId}` mengembalikan teks GPX dengan ETag `"<checksum>"` dan `X-Gpx-Version`. Server menjawab 304 bila `If-None-Match` cocok, 404 `GPX_NOT_FOUND` bila jalur tidak ada, dan 400 `INVALID_TRAIL_ID` bila trailId tidak cocok regex `^[a-z0-9_]+$`.
- `GpxRepository` menyimpan cache di `noBackupFilesDir/gpx_cache/<trailId>.gpx` dan `<trailId>.etag`:
  - Batas ukuran 5 MiB setelah dekompresi gzip.
  - GPX baru di-parse lebih dulu, lalu ditulis atomik (tmp lalu rename). GPX rusak tidak pernah menimpa cache.
  - Saat galat apa pun, cache dipakai. Bila cache juga tidak ada, muncul pesan "Data GPX … belum tersedia di cache maupun server."
- Parser GPX memakai SAX JDK. Input yang memuat `<!DOCTYPE` atau `<!ENTITY` ditolak, dan entitas eksternal tidak pernah di-resolve.
- `OfflineGetCache` menyimpan cache di `noBackupFilesDir/api_cache/<key>.json` dengan format `{ts, payload}`. Cache hanya dipakai untuk status 0, 504, dan ≥ 500.

## Tracking dan sync (Fase 3)

- `POST /v1/hikes/sync` memakai `hikeSessionSchema` `.strict()`. `buildHikeSyncPayload` hanya mengirim kunci di `HIKE_SYNC_ALLOWED_KEYS`. `leaderboard_eligible`, `start_tolerance_m`, dan `summit_tolerance_m` tidak pernah dikirim; Flutter mengirimnya dan ditolak skema. `moving_seconds` 60–604800, `max_elevation_m` ≤ 8850, `route_points` ≤ 10000.
- Galat sync: `API_NOT_CONFIGURED` dan 401 menghentikan flush tanpa retry otomatis. Status 0/408/429/≥500 diulang lewat `HikeSyncWorker`. 4xx lain permanen: sesi ditandai `failed`, lalu flush lanjut ke sesi berikutnya. 403 hanya `STRAVA_IMPORT_LIMIT_REACHED` untuk impor `source='strava'`; native selalu mengirim `hiqeo`.
- Setelah sesi disimpan, `HikeSyncer.flushPending()` dicoba sekali langsung. Worker diantrekan hanya bila hasilnya Retry, dan juga saat aplikasi dibuka. Worker: unique work `hike_sync` (KEEP), `NetworkType.CONNECTED`, backoff eksponensial 10 detik, maksimal 8 percobaan.
- WorkManager diinisialisasi on-demand: `WorkManagerInitializer` dihapus dari manifest, `HiqeoApp` mengimplementasikan `Configuration.Provider` dengan `HiltWorkerFactory`.
- `TrackingService` adalah foreground service `location` (tanpa `ACCESS_BACKGROUND_LOCATION`). Bila `startForeground` dilempar `SecurityException`/`ForegroundServiceStartNotAllowedException` saat restart sistem, service menampilkan notifikasi pemulihan lalu `stopSelf()`. `onDestroy` membatalkan scope (FLP, LocationManager, sensor tekanan dilepas di `awaitClose`), melepas step counter dan wake lock.
- Izin: lokasi presisi wajib. `ACTIVITY_RECOGNITION` (API 29+) dan `POST_NOTIFICATIONS` (API 33+) diminta tetapi opsional. Tanpa barometer atau step sensor, rekaman tetap jalan (elevasi GPS, langkah diperkirakan dari jarak).
- `TrackingController` (singleton) memegang state UI dan finalisasi. Service memegang `TrackingRuntime`. Sesi aktif yang tertinggal dipulihkan dari Room + checkpoint DataStore (`tracking_state`, kunci `hiqeo_tracking_session_checkpoint_v1`, JSON sama dengan Flutter) saat `MainActivity` resumed.
- Start service dijaga watchdog: permintaan start disimpan sampai service attach (`pendingStartRequest`). Bila 10 detik tanpa host, start dikirim ulang sekali; 10 detik lagi tanpa host, fase menjadi Error. `stop()`/discard melepas host segera, supaya `onDestroy` instance lama yang telat tidak menimpa start baru.
- Penyederhanaan yang disengaja: berat 65 kg dan tinggi 170 cm default (profil tubuh menyusul), baseline step counter tidak bertahan saat proses mati, panel simulasi debug tidak di-port, mode turun tidak merekam sesi.
- Sinyal pencapaian (Fase 5A) dihitung `SessionSignals` dari `SystemClock.elapsedRealtime` di setiap update runtime: waktu aktif di luar jeda (`monotonic_moving_seconds`), waktu offline (sampel `NET_CAPABILITY_VALIDATED` di update pertama lalu tiap 15 detik, `offline_duration_seconds`), dan waktu mode turun (`backtracking_seconds`). `offline_map_downloaded` diisi saat start bila pack/jalur sudah diunduh. Disimpan di `stop()` dengan OR/max terhadap metadata lama. Sesi yang dipulihkan setelah proses mati tidak menyimpan waktu aktif (null). Karena mode turun tidak merekam sesi, `backtracking_seconds` praktis selalu 0.

## Safety (Fase 4)

- `POST /v1/sos/activate` `.strict()`: `buildSosActivatePayload` hanya mengirim `SOS_ACTIVATE_ALLOWED_KEYS`. `author_id`/`status` (dikirim Flutter) ditolak skema. `accuracy_m` bilangan bulat; server menolak > 1500 m, jadi fix lebih buruk tidak dikirim. `sos_mode` selalu `solo_hike`. Respons `{ok, sosId, nearbyCount, anonymousNearbyCount, emergencyContactsNotified}`; id ganda dijawab dedup dengan hitungan nol.
- `POST /v1/sos/{id}/cancel` tanpa body. 404 `SOS_NOT_FOUND` dianggap selesai.
- `SosSyncer`: kirim langsung dulu (timeout 8 detik aktivasi, 6 detik batal), baru masuk tabel `sos_sync_queue` (kolom `action` = `activate|cancel`). Satu mutex untuk kirim, batal, dan flush. Batal saat aktivasi masih di antrean menghapus barisnya, jadi SOS tidak pernah sampai server. Klasifikasi galat sama dengan `HikeSyncer.classify`; 400/403 permanen. Antrean > 12 jam dibuang.
- `SosSyncWorker`: unique work `sos_sync`, `NetworkType.CONNECTED`. Saat Retry worker mengantre dirinya sendiri (`APPEND_OR_REPLACE`) dengan `setInitialDelay` = `min(300, 5·2^min(n,5) + 0..3)` detik. Dijadwal saat aplikasi dibuka (KEEP) dan saat login.
- Status SOS jujur: banner hanya untuk tahap yang tercapai (`buildSosStatusBanners`). "Pendaki sekitar" hanya bila `nearbyCount > 0`, "kontak darurat" hanya bila `emergencyContactsNotified > 0`.
- Geser SOS hanya aktif saat sesi mendaki atau mode turun. Slide-to-call 112/115 (`ACTION_DIAL`, tanpa `CALL_PHONE`) dan SMS selalu tersedia. WhatsApp dibuka otomatis sekali per SOS (flag di ViewModel) bila online dan ada kontak; `ActivityNotFoundException` jatuh ke wa.me lalu notice SMS.
- Senter Morse + sirene (`SosAlarm`, stream alarm, volume tidak dipaksa) dimiliki `SosViewModel`: `stop()` dipanggil saat batal dan `onCleared()`, selalu mematikan senter dan melepas `MediaPlayer`. Belum ada service SOS, jadi alarm berhenti saat layar SOS ditutup.
- Kontak darurat: `GET/POST /v1/safety/contacts`, `DELETE /v1/safety/contacts/{id}`, `POST /v1/safety/contacts/{id}/respond {accept}`. Native membuat kontak `phone` (maks 3) dan `hiqeo_account` (5A); permintaan `hiqeo_account` masuk bisa diterima/ditolak. Kontak tamu disimpan dengan owner `local-device` dan tidak dipindah saat login. Kontak yang ditambah offline ber-id `local-` dan didorong saat sync berikutnya (409 = sudah ada, baris lokal dibuang).
- FCM tanpa `google-services.json`: `FirebaseInitProvider` dihapus di manifest, `HiqeoApp` memanggil `FirebaseApp.initializeApp` hanya bila keempat `BuildConfig.FIREBASE_*` terisi. Semua akses `FirebaseMessaging` dijaga `isPushConfigured`. Token: `POST /v1/notifications/fcm-token` (login) atau `POST /v1/presence/anonymous-device` (tamu, `NO_AUTH`), dilepas dengan `DELETE /v1/notifications/fcm-token` saat logout. Lokasi perangkat `PUT /v1/presence/device-location` maks tiap 10 menit.
- Push backend data-only. `decidePush` hanya menangani `sos`, `sos_nearby` (ditolak bila jarak server atau GPS perangkat > 5 km, port `strict_5km`) dan `emergency_contact_request`. Tipe sosial diputuskan `decideSocialPush` (Fase 5B). SOS dari diri sendiri diabaikan, satu `sosId` hanya diperingatkan sekali. Aplikasi di depan: overlay Compose (tanpa `SYSTEM_ALERT_WINDOW`); di belakang: notifikasi kanal `hiqeo_sos_urgent` tanpa full-screen intent.
- P3K: `assets/guides/first_aid.json` dibuat `node tools/sync-first-aid.mjs` dari `first_aid_data.dart` + `field_sketch_spec.dart` (16 topik). Hanya 37 sketsa `p3k_*` yang dibundel; 6 topik survival tampil tanpa gambar. Panduan Pemula masih stub.

## Sosial, profil, riwayat, pencapaian (Fase 5A)

- `OfflineGetCache` punya dua namespace: publik `api_cache/<key>.json` (katalog, tetap ada saat logout) dan privat `api_cache/users/<userId>/<key>.json` (`get(key, userId)`, userId dicek `^[A-Za-z0-9-]{1,64}$`). Saat akun keluar atau berganti, `HiqeoApp` memanggil `clearPrivate()`.
- `AccountPrefs` (DataStore `account_state`, kunci berakhiran `_<userId>`): `history_hydrated_`, `achievements_pinned_`, `achievements_last_server_sync_`, `achievements_pending_sync_`. Saat akun keluar, `history_hydrated_<userId>` direset, jadi login ulang menunggu hidrasi lagi. `AppPreferences` (DataStore `app_settings`): `theme_mode` dan `hiqeo_wifi_only_download` (default true).
- `GET /v1/hikes` (maks 200 sesi) dihidrasi `HistoryHydrator` (port `pullFromCloud`): cocok lewat id/`local_uuid` atau start ±5 s + moving ±5 s, aturan merge Flutter, `route_polyline` (base64 gzip JSON, maks 5 MiB) di-decode ke `track_points`. Hidrasi otomatis sekali per login (saat login atau saat aplikasi dibuka bila belum), tarik ulang manual di layar Riwayat. Galat jaringan tidak menyetel flag.
- Peta riwayat: WebView `assets/maplibre/history_map.html` lewat `WebViewAssetLoader` (aturan sama dengan peta 3D), `initHistoryMap(config)` dengan maks 2200 titik, dibuang dengan `destroyHistoryMap()` lalu `WebView.destroy()`. Thumbnail daftar digambar Canvas.
- Pencapaian: `AchievementEngine` port 1:1 (25 lencana, streak mingguan + bulanan, shield). `AchievementSyncer`:
  - `POST /v1/achievements/sync {streak, unlocked_badges, pinned_badge_ids}` strict, full replace. Waktu ISO dipotong ke milidetik.
  - Sync hanya setelah `history_hydrated_<userId>`; sebelum itu cuma ditandai pending.
  - Sync pertama per akun di HP ini mengambil pin dari `GET /v1/users/{id}/achievements` dulu, supaya full replace tidak menghapus pin server.
  - POST tidak diulang otomatis. Gagal (selain 400) berarti pending, dicoba lagi saat aplikasi dibuka, login, atau sesi baru disimpan.
  - Pin: `PATCH /v1/achievements/pins {badge_ids}` (maks 3, hanya lencana terbuka). Bila gagal, snapshot lengkap dikirim.
- Plus: `PlusEligibility` port `utils/plus.ts` server (`isActivePlus`, `hasFullPlusSocial`), bukan daftar paket Flutter yang berbeda. Kirim permintaan teman butuh Plus sosial penuh (403 `HIQEO_PLUS_SOCIAL_REQUIRED`); menerima, menolak, menghapus, dan melapor tetap gratis.
- Teman: `GET /v1/friends` (cache privat `friends`), `POST /v1/friends/request {targetUserId}` (ganda dijawab 200 `{duplicate: true}`), `POST /v1/friends/{id}/respond {accept}`, `DELETE /v1/friends/{id}` (404 dianggap selesai). Cari: `GET /v1/profiles/search?q&limit=15`, debounce 500 ms.
- Lapor: `POST /v1/reports {report_type, target_id, reason, content_snippet?, metadata}` strict. Alasan 1–500, `details`/cuplikan dipotong 500, `metadata` berisi `community_id`/`reported_user_id`/`details` seperti Flutter. 5A hanya melapor `user_account` dari profil publik.
- Profil publik: `GET /v1/profiles/{id}`, statistik hanya bila `can_view_stats`. Privasi statistik: PATCH `stats_visibility` `everyone|friends|none`.
- Avatar R2:
  - `compressAvatarWebp`: potong 1:1 di tengah, maks 1080 px, WebP q89 (`WEBP_LOSSY` di API 30+), orientasi EXIF, maks 2 MiB.
  - `R2Uploader`: `POST /v1/media/presign {kind, contentType, bytes}` lewat klien ber-token, lalu PUT ke `uploadUrl` lewat `@BareHttpClient`. Content-Type, Cache-Control, dan Content-Length ikut ditandatangani, jadi dikirim persis dari `headers` presign. PUT tidak diulang (URL hidup 180 detik). `publicUrl` wajib https dan bukan URL presigned.
  - Lalu PATCH `avatar_url` = `publicUrl?v=<epoch ms>`.
- Kontak darurat akun Hiqeo: cari username, `POST /v1/safety/contacts {name, contact_kind: hiqeo_account, contact_user_id, contact_username}` (butuh online; 409 `CONTACT_ALREADY_EXISTS`), status `pending|granted|revoked` dicerminkan saat sync. Batas 3 menghitung kontak telepon + akun yang belum `revoked`.
- Unduh peta dengan setelan "hanya Wi-Fi" saat HP di data seluler menampilkan konfirmasi (port `mobileDataWarning` Flutter), bukan larangan.
- "Bersihkan cache" hanya menghapus `cacheDir`, cache Coil, dan cache GET privat. Riwayat, peta offline, GPX, dan katalog tidak disentuh.

## Realtime, komunitas, chat, notifikasi (Fase 5B & 5C)

- WebSocket `GET /v1/ws` (`RealtimeClient`, satu per proses):
  - Token lewat header `Authorization: Bearer`, tidak pernah di query. Klien OkHttp `@BareHttpClient` + `pingInterval` 25 detik; server mengirim ping tiap 30 detik.
  - Frame klien `{type: subscribe_community|unsubscribe_community, communityId}`. Server maks 25 ruang dan diam-diam menolak ruang yang belum `first-entry`, jadi `ChatViewModel` memanggil `first-entry` sebelum subscribe. Ruang disubscribe ulang setiap `onOpen`, lalu event `Reconnected` dipancarkan dan layar chat mengambil ulang halaman terbaru.
  - Event server (`event`): `community_message`, `community_message_deleted`, `friendship`, `emergency_contact`, `sos`, `sos_nearby`. Frame rusak, `pong`, dan event lain diabaikan.
  - Backoff 1, 2, 4, 8 detik lalu 15 detik, direset saat `onOpen`. Callback dari `WebSocket` lama diabaikan (dibandingkan per referensi, di bawah satu Mutex dan satu jalur `limitedParallelism(1)`).
  - Close 4001 `SESSION_REVOKED`/`ACCOUNT_NOT_FOUND` dan 4003 langsung `Stopped`. 4001 lain (`INVALID_TOKEN`, `AUTH_REQUIRED`) memicu refresh lewat `POST /v1/presence/heartbeat` (401 di sana menjalankan `TokenAuthenticator`, jadi tidak ada jalur refresh kedua). Setelah refresh selalu lewat backoff, maksimal 2 kali berturut-turut, lalu `Stopped`. Hitungan direset hanya oleh pesan masuk atau close non-4001. Heartbeat yang dijawab `SESSION_EXPIRED` juga berarti `Stopped`.
  - `RealtimeLifecycle` menyalakan WS + heartbeat hanya saat login dan `ProcessLifecycleOwner` STARTED; di latar belakang keduanya berhenti (subscribe disimpan). `AuthRepository.signOut`/`deleteAccount` memanggil `realtime.stop()` sebelum `tokenStore.clear()`.
- `PresenceHeartbeat`: ping saat start lalu tiap 150 detik, jeda minimal 30 detik kecuali `force`, galat jaringan diabaikan.
- Komunitas (`CommunityRepository`):
  - `GET /v1/communities` mengirim `last_read_at` sebagai teks Postgres (`2026-11-20 10:00:00.123+00`), dibaca `parseServerInstant`. Daftar di-cache privat `communities_list`, halaman pertama pesan di `comm_msgs_<uuid tanpa tanda hubung>` (K8). Halaman lama (`before`) tidak di-cache.
  - Unread (K7, port `SocialUnreadStore`): pesan orang lain, id-nya bukan `last_read_message_id` lokal/server, dan lebih baru dari max(baca lokal, `last_read_at` daftar + `latest-unread`, `joined_at`, `first_entered_at`, `account_created_at`). Bila `latest-unread` berhasil tetapi ruang tidak ada di dalamnya, ruang itu tidak unread. Saat daftar dari cache, `latest-unread` tidak dipanggil.
  - `POST /{id}/read {messageId?}` best effort setelah tanda baca lokal (`UnreadTracker`, hanya di memori).
  - Buat: `POST /v1/communities {name, description?}` (Plus), lalu avatar `community-avatar` (butuh id + owner) dan `PATCH avatar_url = publicUrl?v=<epoch ms>`. PATCH memakai `coalesce`, jadi field null tidak dikirim dan tidak bisa menghapus nilai. Hapus/ubah hanya owner (403 `OWNER_REQUIRED`).
  - `PresignRequest.communityId` wajib untuk `community-media` (anggota + Plus) dan `community-avatar`.
- Chat:
  - `POST /{id}/messages` strict; `SendMessageRequest` tanpa default null, jadi hanya field terisi yang dikirim. Kirim optimistis dengan id `local-<uuid>`; POST tidak pernah diulang otomatis, pesan gagal bisa "Ulangi" atau "Buang". Event WS untuk pesan yang sama digabung per id server.
  - Foto: `compressChatPhotoWebp` (sisi terpanjang ≤ 1920, WebP q86 lalu q82, ≤ 10 MiB, EXIF dibuang), unggah `community-media`, lalu pesan `image` dengan `media_url` + `media_mime`.
  - Sebutan: `activeMentionQuery`/`mentionCandidates` (maks 6, tanpa diri sendiri), `resolveMentionedUserIds` maks 20 dari daftar anggota.
  - Hapus `DELETE /v1/communities/messages/{id}` (pengirim atau owner). Lapor `community_message` lewat `SocialRepository.report` dengan `community_id` + `reported_user_id`.
  - Kirim pesan butuh Plus sosial penuh (403 `HIQEO_PLUS_SOCIAL_REQUIRED`, `ApiException.requiresPlusSocial`); membaca, bergabung, keluar tetap gratis.
- Mute (`ChatMuteRepository`): `GET/PUT /v1/mutes` (`{room_type, room_id, is_muted, muted_until?}` strict), disimpan per akun di `AccountPrefs` `chat_mutes_<userId>` supaya service FCM bisa memeriksa tanpa jaringan. Selamanya = `9999-12-31T23:59:59Z`; baris server `is_muted` dengan `muted_until` null juga selamanya. Aksi offline disimpan `pending` dan dikirim ulang saat `refresh` (daftar komunitas dibuka); pending menang atas server.
- Inbox: `GET /v1/notifications?limit=100`, `POST /{id}/read`, `POST /read-all`. Dimuat ulang saat event WS `friendship`, `emergency_contact`, `sos`, `sos_nearby`. Ketukan: `friend_request` ke Teman, `emergency_contact*` ke Kontak Darurat, SOS lewat `decidePush` (radius 5 km yang sama) ke overlay.
- Push sosial (`decideSocialPush`, dicek sebelum `decidePush`):
  - `community_chat` ke kanal `hiqeo_community_messages`, `community_mention` ke `hiqeo_mentions` (IMPORTANCE_HIGH), `friend_request` ke `hiqeo_social_prep`.
  - Diabaikan bila pengirim = diri sendiri, ruang dimute lokal (chat dan sebutan), atau ruang sedang terbuka (`SafetyAlerts.activeCommunityId`, diisi saat layar chat resumed). Dedup `msg:<message_id>` lewat `SafetyAlerts.firstTime`. SOS tidak pernah terkena mute.
  - Satu notifikasi per ruang (id = hash `community:<id>`). Ketukan membawa extra `EXTRA_ROUTE` (`community:<id>|friends|contacts|notifications`, `AppRoute.parse`) dengan `FLAG_IMMUTABLE or FLAG_UPDATE_CURRENT`. `MainActivity` memprosesnya di `onCreate` (hanya bila `savedInstanceState == null`) dan `onNewIntent`, lalu `removeExtra`, jadi rotasi tidak membuka rute dua kali.
- Navigasi: tab Grup = `SocialScreen` (Komunitas + Leaderboard 6A, tautan Teman dan Notifikasi). Rute penuh layar `KomunitasChat(id)`, `KomunitasInfo(id)`, `NotifikasiRoute`. `StubRoute.Notifikasi` dihapus.
- Kirim video (5C):
  - Sumber: Photo Picker `ImageAndVideo` (dibedakan MIME) atau kamera sistem `CaptureVideo` dengan `EXTRA_DURATION_LIMIT` 60, tanpa izin `CAMERA` (manifest gabungan tidak boleh mendeklarasikannya, karena `ACTION_VIDEO_CAPTURE` lalu menuntut izin itu). Rekaman di `cacheDir/camera/chat_capture.mp4` (FileProvider) dan dihapus setelah diproses.
  - `prepareChatVideo` (port `uploadCommunityVideo`): salin ke `cacheDir/chat_video/`, durasi `MediaMetadataRetriever` > 60 detik ditolak, thumbnail frame pertama lebar ≤ 960 WebP q85, lalu `HiqeoVideoCompressor` (disalin 1:1 dari `../app/android/.../media/`, kecuali konversi `SAMPLE_FLAG_SYNC` ke `BUFFER_FLAG_KEY_FRAME`) dengan `computeVideoCompressionProfile` (port 1:1: 1080p hanya bila sumber HD dan anggaran 23 MB cukup, bitrate 2,5–4 Mbps). Hasil MP4 maks 25 MiB.
  - Fail-closed seperti Flutter: bila kompresi gagal, berkas mentah (bisa membawa atom GPS) tidak pernah diunggah.
  - Unggah video `community-media` `video/mp4` lewat `R2Uploader.upload(kind, file, …)` (dialirkan dari berkas, Content-Length = ukuran berkas), thumbnail `image/webp` best effort, lalu pesan `video` dengan `media_url`, `media_thumbnail_url?`, `media_mime`, `media_duration_sec` 1–60. Tanpa keterangan teks, sama seperti foto.
- Tidak di-port di 5B: `/v1/profiles/batch` dan `/v1/profiles/lookup` (nama anggota sudah ada di `/members`), pemisah "pesan belum dibaca" di dalam ruang, sorot teks sebutan, badge unread di navbar, dan tanda baca yang bertahan saat proses mati.
