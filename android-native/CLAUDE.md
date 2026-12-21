# Hiqeo Android native

Port aplikasi Flutter Hiqeo (`../app`) ke Kotlin + Jetpack Compose. Proyek Flutter tetap utuh sebagai referensi dan tetap menjadi aplikasi iOS.

## Prinsip migrasi

- Sumber kebenaran hanya dua: kode `../app/lib/` dan kontrak `../backend/src/routes`. `README.md` di root sudah usang, jadi abaikan.
- Jangan port: `packages/mesh_protocol`, `supabase/`, `features/settings` dan `features/sharing` (folder kosong), dan klaim chat E2E (chat tidak terenkripsi di kode Flutter).
- Backend tidak diubah. Native mengikuti kontrak backend yang ada.
- Satu modul Gradle `:app`, paket feature-first: `core/`, `data/`, `feature/<nama>/`, `ui/`. Modul baru hanya bila waktu build menuntut.
- Logika domain murni (GPS filter, auto-pause, kalori, `geo_utils`, guidance, username policy) di-port 1:1. Kasus uji Dart-nya dipakai ulang sebagai tes Kotlin.
- Fase dianggap selesai bila `./gradlew assembleDevDebug testDevDebugUnitTest lint` hijau, ditambah satu uji manual di emulator.

## Keputusan yang sudah dikunci

- applicationId `id.nama.hiqeo`, dengan suffix `.dev` dan `.staging`. Upgrade in-place dari `id.nama.nama_app` (Flutter) diputuskan sebelum rilis.
- Deep link OAuth `hiqeo://login-callback`. Backend mengizinkan prefiks `hiqeo://`, dan skema ini tidak bentrok dengan Flutter (`id.nama.namaapp://`).
- DI memakai Hilt. State memakai ViewModel + StateFlow.
- Token dan kunci identitas disimpan di DataStore, dienkripsi AEAD Tink yang kuncinya dijaga Android Keystore. EncryptedSharedPreferences tidak dipakai karena sudah deprecated.
- Tink juga dipakai untuk X25519 (`subtle.X25519`, kunci mentah 32 byte) dan nanti Ed25519 (verifikasi entitlement Plus).
- `compileSdk`/`targetSdk` 36, minSdk 26. Robolectric diuji di SDK 36.
- Karena SDK 36, beberapa library ditahan di versi yang `minCompileSdk`-nya ≤ 36: Compose BOM 2026.06.01, lifecycle 2.10.0, navigation 2.9.6, OkHttp 5.4.0. Rilis yang lebih baru menuntut SDK 37. Peringatan lint `GradleDependency`/`NewerVersionAvailable` untuk versi ini disengaja. Sebelum menaikkan versi, cek `./gradlew :app:checkDevDebugAarMetadata`.
- Room tidak mendukung `CHECK`. Aturan CHECK dari drift ditegakkan lewat `init { require(...) }` di entity.
- Konfigurasi dibaca dari `keys.properties` (di-gitignore, contoh di `keys.properties.example`). Kunci `<flavor>.NAMA` menimpa `NAMA`.
- Mapbox `com.mapbox.maps:android-ndk27:11.35.1`, sama dengan `mapbox_maps_flutter` 3.35.1 supaya cache TileStore setara. Maven rilis Mapbox publik: `MAPBOX_DOWNLOADS_TOKEN` opsional dan hanya dibaca `settings.gradle.kts`. `MAPBOX_ACCESS_TOKEN` masuk BuildConfig dan wajib token publik `pk.`; build gagal bila diisi `sk.`. Bila kosong, layar peta 2D dan unduhan offline menampilkan status "belum dikonfigurasi".
- Haze ditahan di 1.7.2 karena Haze 2.x menuntut compileSdk 37. Blur kaca hanya aktif di API 31+ dan bila `VisualEffectPolicy.glassBlur`; selain itu fill pekat (`glassFillSafe`). Kaca di atas peta tidak pernah di-blur.
- `androidx.webkit` 1.18.0 dan `androidx.hilt:hilt-lifecycle-viewmodel-compose` 1.3.0 (untuk `hiltViewModel()`).
- Coil ditahan di 3.5.0 (`coil-compose` + `coil-network-okhttp`), karena 3.6+ menarik Compose foundation 1.12 yang menuntut compileSdk 37. `HiqeoApp` adalah `SingletonImageLoader.Factory` dengan `OkHttpNetworkFetcherFactory` di atas klien `@BareHttpClient` (tanpa `AuthInterceptor`/`TokenAuthenticator`), jadi token Hiqeo tidak pernah ikut ke URL gambar publik. `Avatar` hanya memuat URL `https://`.
- `androidx.exifinterface` 1.4.2 (sudah ditarik Coil) dideklarasikan langsung untuk `ImageCompressor`. `android.media.ExifInterface` tidak dipakai karena punya bug keamanan di API lama.
- `androidx.lifecycle:lifecycle-process` 2.10.0 (`ProcessLifecycleOwner` untuk WS + heartbeat) dan Media3 1.9.2 (`media3-exoplayer`, `media3-ui`; `minCompileSdk` 35). Keduanya tidak menaikkan Compose BOM, lifecycle, atau `core` (dicek `dependencyInsight` + `checkDevDebugAarMetadata`).
- ExoPlayer memakai `DefaultHttpDataSource` bawaan (HttpURLConnection), bukan OkHttp Hiqeo, jadi token tidak ikut ke R2. Hanya URL `https://` yang diputar. Player di-`pause()` saat `ON_PAUSE` dan di-`release()` di `DisposableEffect.onDispose`.
- Avatar: Photo Picker (`PickVisualMedia`, tanpa izin media) dan kamera sistem (`TakePicture`, tanpa izin `CAMERA`, tanpa CameraX). `FileProvider` memakai authority `${applicationId}.fileprovider` dan hanya membagikan `cacheDir/camera/`. Foto kamera mentah dihapus setelah diproses.
- Peta 3D memakai WebView + `WebViewAssetLoader` di `https://appassets.androidplatform.net/assets/maplibre/trail_3d_map.html`. Navigasi dibatasi ke domain itu dan `about:blank`. `allowFileAccess`/`allowContentAccess` mati, dan `allowUniversalAccessFromFileURLs` tidak pernah diaktifkan. Saat dibuang, panggil `destroyTrailMap()` lalu `WebView.destroy()`.
- Kompas (`CompassSensor.compassEvents`) berupa `callbackFlow` yang melepas listener di `awaitClose`. Koleksi hanya lewat `collectAsStateWithLifecycle`.
- Robolectric memakai `application=android.app.Application` (lihat `src/test/resources/robolectric.properties`), karena `HiqeoApp` memanggil native Mapbox.

## Stack

Kotlin 2.4 (built-in Kotlin AGP 9), AGP 9.5, Gradle 9.7, Compose BOM, Navigation Compose (rute type-safe), Hilt + KSP, Retrofit 3 + OkHttp 5 + kotlinx.serialization, Room 2.8, DataStore Preferences, Tink, Credential Manager + `googleid`, AndroidX Browser (Custom Tabs), Mapbox Maps 11 (OfflineManager + TileStore), Haze, AndroidX WebKit, Play Services Location 21.3, WorkManager 2.11 + `androidx.hilt:hilt-work`, Firebase Messaging (BOM 35.3.0, tanpa plugin google-services), Coil 3.5.0, ExifInterface 1.4.2, lifecycle-process 2.10.0, Media3 1.9.2 (ExoPlayer + UI). Tes: JUnit4, Robolectric (Room dan `android.net.Uri`), OkHttp MockWebServer. Versi ada di `gradle/libs.versions.toml`.

CameraX tidak dipakai: rekam video chat (5C) lewat kamera sistem.

## Aset peta (Fase 2)

- `app/src/main/assets/geojson/*.geojson` (37 berkas) dan `assets/maplibre/` disalin dari `../app/assets/`. Font Plus Jakarta Sans ada di `res/font/`. Ikon Lucide (ISC) ada di `res/drawable/ic_lucide_*.xml`.
- `assets/catalog/gpx_catalog.json` dibuat oleh `node tools/sync-gpx-catalog.mjs` dari `generated_gpx_catalog.g.dart` dan `trail_geojson_registry.dart` di proyek Flutter. Isinya 37 jalur dari 31 gunung, beserta pemetaan jalur ke GeoJSON. Jalankan ulang skrip ini bila katalog Flutter berubah.
- Berkas GPX tidak dibundel. GPX diunduh dari backend lalu di-cache. Tes parser memakai `../data_pipeline/gpx/*.gpx` bila folder itu ada.
- Region offline `pack_<downloadKey>`. `downloadKey` adalah trailId, atau mountainId bila trailId kosong. Isinya dua style pack (Outdoors, Satellite Streets; `acceptExpired=false`), lalu satu tile region (`acceptExpired=true`, `NetworkRestriction.NONE`) berisi tiga descriptor: vektor z10–15, satelit sampai z14, dan terrain DEM `mapbox://mapbox.mapbox-terrain-dem-v1` sampai z14. Geometri region memakai poligon GeoJSON, atau koridor 750 m bila GeoJSON tidak ada. Metadata region `offline_modes_version` bernilai 3.
- `OfflineMapAccessGuard` diimplementasikan `PlusOfflineMapGuard` (6A, lihat bagian Plus).

## Kontrak jaringan (wajib sama dengan `../backend`)

- Base URL dari `HIQEO_API_BASE_URL`. Bila kosong, setiap panggilan gagal dengan `API_NOT_CONFIGURED` dan aplikasi tetap jalan offline.
- Galat backend selalu `{code, message}`. Klien memetakan galat jaringan ke `NETWORK_UNREACHABLE` (status 0) dan `REQUEST_TIMEOUT` (504). 401 pada request bertoken yang tidak bisa dipulihkan dipetakan ke `SESSION_EXPIRED`.
- Body request divalidasi zod `.strict()`: field tak dikenal ditolak, dan `null` berbeda dari field yang absen. `Json` global memakai `explicitNulls = false` dan `ignoreUnknownKeys = true`. Kirim `null` eksplisit hanya lewat `JsonObject` (lihat `ProfilePatch`).
- Field token camelCase (`accessToken`, `refreshToken`, `expiresIn`, `tokenType`). Objek profil snake_case.
- JWT HS256, klaim `sub`, `role`, `isPlus`, `plusPlan`. Default env: akses 900 detik, refresh 30 hari.
- Refresh token diputar setiap `POST /v1/auth/refresh`. Memakai refresh token lama mencabut **semua** sesi user. Karena itu `TokenAuthenticator`:
  - memanggil refresh lewat OkHttpClient terpisah tanpa interceptor auth/authenticator,
  - di dalam lock membandingkan header `Authorization` request dengan token terbaru, dan cukup mengulang request bila token sudah berganti,
  - menyimpan pasangan token baru sebelum lock dilepas,
  - maksimal satu percobaan per request (`priorResponse != null` berarti berhenti),
  - menghapus sesi hanya bila refresh dijawab 400/401, bukan saat offline.
- Retry hanya untuk GET dan PUT, pada status 408/429/502/503/504 serta IOException, kecuali request bertanda `X-Hiqeo-No-Retry` (dihapus `RetryInterceptor` sebelum dikirim; dipakai `PUT /v1/backups/sessions/{sessionId}`, `GET /v1/strava/oauth/start`, dan `GET /v1/strava/activities`). Maksimal 3 percobaan, jeda 250 ms lalu 1000 ms. POST/PATCH/DELETE tidak pernah diulang otomatis.
- `401 STRAVA_NOT_CONNECTED` berasal dari token OAuth Strava (bukan JWT Hiqeo), jadi `TokenAuthenticator` tidak memutar refresh token dan `ApiError` mempertahankan kode `STRAVA_NOT_CONNECTED` alih-alih `SESSION_EXPIRED`.
- Endpoint publik ditandai header `X-Hiqeo-No-Auth` (dihapus `AuthInterceptor` sebelum dikirim) supaya tidak membawa token dan tidak memicu refresh.

### Auth dan profil (Fase 1)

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

### Katalog (Fase 2)

- `GET /v1/catalog/mountains` mengembalikan `{trails: [baris mountain_trail_guides, snake_case], cached}` (`TrailGuideDto`). Hasilnya di-cache lewat `OfflineGetCache` dengan kunci `trail_guides_all`.
- `GET /v1/catalog/gpx/{trailId}` mengembalikan teks GPX dengan ETag `"<checksum>"` dan `X-Gpx-Version`. Server menjawab 304 bila `If-None-Match` cocok, 404 `GPX_NOT_FOUND` bila jalur tidak ada, dan 400 `INVALID_TRAIL_ID` bila trailId tidak cocok regex `^[a-z0-9_]+$`.
- `GpxRepository` menyimpan cache di `noBackupFilesDir/gpx_cache/<trailId>.gpx` dan `<trailId>.etag`:
  - Batas ukuran 5 MiB setelah dekompresi gzip.
  - GPX baru di-parse lebih dulu, lalu ditulis atomik (tmp lalu rename). GPX rusak tidak pernah menimpa cache.
  - Saat galat apa pun, cache dipakai. Bila cache juga tidak ada, muncul pesan "Data GPX … belum tersedia di cache maupun server."
- Parser GPX memakai SAX JDK. Input yang memuat `<!DOCTYPE` atau `<!ENTITY` ditolak, dan entitas eksternal tidak pernah di-resolve.
- `OfflineGetCache` menyimpan cache di `noBackupFilesDir/api_cache/<key>.json` dengan format `{ts, payload}`. Cache hanya dipakai untuk status 0, 504, dan ≥ 500. Cache ini belum dipisah per akun, jadi pakai hanya untuk data publik.

### Tracking dan sync (Fase 3)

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

### Safety (Fase 4)

- `POST /v1/sos/activate` `.strict()`: `buildSosActivatePayload` hanya mengirim `SOS_ACTIVATE_ALLOWED_KEYS`. `author_id`/`status` (dikirim Flutter) ditolak skema. `accuracy_m` bilangan bulat; server menolak > 1500 m, jadi fix lebih buruk tidak dikirim. `sos_mode` selalu `solo_hike`. Respons `{ok, sosId, nearbyCount, anonymousNearbyCount, emergencyContactsNotified}`; id ganda dijawab dedup dengan hitungan nol.
- `POST /v1/sos/{id}/cancel` tanpa body. 404 `SOS_NOT_FOUND` dianggap selesai.
- `SosSyncer`: kirim langsung dulu (timeout 8 detik aktivasi, 6 detik batal), baru masuk tabel `sos_sync_queue` (kolom `action` = `activate|cancel`). Satu mutex untuk kirim, batal, dan flush. Batal saat aktivasi masih di antrean menghapus barisnya, jadi SOS tidak pernah sampai server. Klasifikasi galat sama dengan `HikeSyncer.classify`; 400/403 permanen. Antrean > 12 jam dibuang.
- `SosSyncWorker`: unique work `sos_sync`, `NetworkType.CONNECTED`. Saat Retry worker mengantre dirinya sendiri (`APPEND_OR_REPLACE`) dengan `setInitialDelay` = `min(300, 5·2^min(n,5) + 0..3)` detik. Dijadwal saat aplikasi dibuka (KEEP) dan saat login.
- Status SOS jujur: banner hanya untuk tahap yang tercapai (`buildSosStatusBanners`). "Pendaki sekitar" hanya bila `nearbyCount > 0`, "kontak darurat" hanya bila `emergencyContactsNotified > 0`.
- Geser SOS hanya aktif saat sesi mendaki atau mode turun. Slide-to-call 112/115 (`ACTION_DIAL`, tanpa `CALL_PHONE`) dan SMS selalu tersedia. WhatsApp dibuka otomatis sekali per SOS (flag di ViewModel) bila online dan ada kontak; `ActivityNotFoundException` jatuh ke wa.me lalu notice SMS.
- Senter Morse + sirene (`SosAlarm`, stream alarm, volume tidak dipaksa) dimiliki `SosViewModel`: `stop()` dipanggil saat batal dan `onCleared()`, selalu mematikan senter dan melepas `MediaPlayer`. Belum ada service SOS, jadi alarm berhenti saat layar SOS ditutup.
- Kontak darurat: `GET/POST /v1/safety/contacts`, `DELETE /v1/safety/contacts/{id}`, `POST /v1/safety/contacts/{id}/respond {accept}`. Native hanya membuat kontak `phone` (maks 3); permintaan `hiqeo_account` masuk bisa diterima/ditolak, mengundang akun Hiqeo menyusul di Fase 5. Kontak tamu disimpan dengan owner `local-device` dan tidak dipindah saat login. Kontak yang ditambah offline ber-id `local-` dan didorong saat sync berikutnya (409 = sudah ada, baris lokal dibuang).
- FCM tanpa `google-services.json`: `FirebaseInitProvider` dihapus di manifest, `HiqeoApp` memanggil `FirebaseApp.initializeApp` hanya bila keempat `BuildConfig.FIREBASE_*` terisi. Semua akses `FirebaseMessaging` dijaga `isPushConfigured`. Token: `POST /v1/notifications/fcm-token` (login) atau `POST /v1/presence/anonymous-device` (tamu, `NO_AUTH`), dilepas dengan `DELETE /v1/notifications/fcm-token` saat logout. Lokasi perangkat `PUT /v1/presence/device-location` maks tiap 10 menit.
- Push backend data-only. `decidePush` hanya menangani `sos`, `sos_nearby` (ditolak bila jarak server atau GPS perangkat > 5 km, port `strict_5km`) dan `emergency_contact_request`. Tipe sosial diputuskan `decideSocialPush` (Fase 5B). SOS dari diri sendiri diabaikan, satu `sosId` hanya diperingatkan sekali. Aplikasi di depan: overlay Compose (tanpa `SYSTEM_ALERT_WINDOW`); di belakang: notifikasi kanal `hiqeo_sos_urgent` tanpa full-screen intent.
- P3K: `assets/guides/first_aid.json` dibuat `node tools/sync-first-aid.mjs` dari `first_aid_data.dart` + `field_sketch_spec.dart` (16 topik). Hanya 37 sketsa `p3k_*` yang dibundel; 6 topik survival tampil tanpa gambar. Panduan Pemula masih stub.

### Sosial, profil, riwayat, pencapaian (Fase 5A)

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

### Realtime, komunitas, chat, notifikasi (Fase 5B)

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

### Plus, guard peta offline, leaderboard (Fase 6A)

Rencana dan keputusan K1–K16 ada di `docs/fase-6-rencana.md`.

- Billing (K1): `SubscriptionRepository` dengan `MockSubscriptionRepository`. Beli selalu `Unavailable`. Pulihkan membaca ulang `GET /v1/profiles/me`. Backend belum punya endpoint verifikasi pembelian; Google Play Billing dipasang di balik interface ini nanti, tanpa mengubah Paywall.
- Status Plus (`PlusRepository.access`, port PlusController Flutter tanpa billing) menggabungkan dua sumber lewat `mergePlusAccess`:
  - Grant akun dari `TokenStore.current().user` (`is_plus`, `plus_plan_id`, `plus_expires_at`), memakai daftar paket server (`PlusEligibility.kt`).
  - Token Ed25519 tersimpan (opsional).
  - Prioritas: aktif > tenggang > kedaluwarsa > gratis. Bila seri, akun menang kalau lifetime atau sosial penuh.
  - Tenggang klien tetap 3 hari (`PLUS_GRACE_DAYS`). Selama tenggang, peta offline tetap terbuka. Sosial dan leaderboard langsung terkunci, sama seperti server.
  - Jam efektif = max(jam, `lastSeen`), jadi jam yang diputar mundur tidak memperpanjang token.
  - Dihitung ulang setiap profil atau akun berubah (`HiqeoApp`) dan setiap guard dipanggil.
- Token entitlement `payloadB64url.signatureB64url`:
  - Payload `{v:1, sub, plan, iat, exp|null}`. Tanda tangan dibuat atas byte ASCII segmen payload.
  - Diverifikasi `EntitlementVerifier` lewat konstruktor `Ed25519Verify(byte[])` Tink (Java murni, aman di API 26; bukan `KeyFactory("Ed25519")`).
  - Disimpan AEAD di DataStore `hiqeo_secure` (`EntitlementStore`, kunci `plus_entitlement_token_v1` dan `plus_entitlement_last_seen_v1`). Subjek = userId, atau `local-device` untuk tamu.
  - Token dengan subjek lain dibuang saat `refresh()`, termasuk saat logout.
  - Shortcut: token tidak dicabut walau akun bukan Plus (Flutter mencabutnya), supaya token uji bisa dipakai di akun gratis.
- Kunci: `BuildConfig.PLUS_PUBLIC_KEY` (base64url 32 byte; build gagal bila formatnya salah). Bila kosong:
  - Release: `PlusDevTools.fallbackPublicKey` null, jadi semua token ditolak.
  - Debug: memakai kunci dev Flutter (`A6EHv_…`).
- `PlusDevTools` punya dua versi:
  - `src/debug/kotlin/...`: seed dev `00..1f` (Tink `Ed25519Sign`) dan `canIssueTestToken = true`.
  - `src/release/kotlin/...`: tanpa seed, tanpa kunci, `issueTestToken` = null.
  - Tombol "Aktifkan Plus uji" (30 hari, `annual`) dan "Hapus token uji" ada di Paywall dan hanya tampil bila `canIssueTestToken`. Token uji hanya membuka gerbang klien; server tetap 403.
  - Tesnya ada di `src/testDebug`.
- Paywall (`PaywallRoute`, dari Profil dan dialog batas peta): paket dari `GET /v1/plus/config` (publik, `NO_AUTH`, cache publik `plus_config`).
  - Entri rusak (id/judul kosong, harga negatif, durasi ≤ 0, ID ganda) dilewati.
  - Bila gagal dan cache kosong: `FALLBACK_PLUS_PLANS` (`starter`, `alam_monthly`, `student_alam`, `annual`) tanpa harga, tombol pilih nonaktif, dan tombol "Coba lagi".
  - Harga diformat `formatRupiah` ("Rp7.900").
- Guard peta offline (K4, port 1:1 `evaluateOpen`/`evaluateDownload` Flutter):
  - Plus (termasuk tenggang) tanpa batas. Tamu tidak pernah dianggap Plus.
  - Gratis dan tamu dapat satu slot (`AccountPrefs` `offline_slot_<user_<id>|guest>`). Buka peta pertama mengklaim slot. Unduh tidak mengklaim, tetapi ditolak bila slot atau peta lain sudah terunduh atau sedang diunduh.
  - Slot yang petanya tidak terunduh lagi dilepas. Jadi menghapus peta pemegang slot (dialog "Hapus peta …" di detail gunung) selalu membebaskan slot.
  - Slot direset saat akun keluar atau berganti (`clearOfflineSlots`). Berkas peta tidak pernah dihapus.
  - Buka peta 2D/3D dari detail gunung lewat `MountainDetailViewModel.open`. Gerbang dilewati selama `TrackingController.state.isActive`. Mulai mendaki di Siap Naik tidak digerbang.
  - `OfflinePackRepository.download` mengecek ulang dengan `downloaded + jobs.keys` sebagai pertahanan.
- Rim avatar (K14): `Avatar(plusRim = …)`, cincin `sweepGradient` statis 2 dp di dalam ukuran avatar, warna sapuan Flutter. Sumbernya `has_plus_rim` server (anggota, teman, cari, profil publik, leaderboard), dan `hasFullPlusSocial` untuk avatar sendiri.
- Leaderboard (K5): `GET /v1/leaderboard?category=mountains|distance|elevation&period=yearly` (butuh token).
  - Cache privat `leaderboard_<cat>_yearly`. Di memori ada SWR 20 menit per kategori.
  - Status: belum login, offline (0/504 tanpa cache), galat, kosong.
  - Banner "N pendakian belum tersinkron" dengan tombol sinkron (`HikeSyncer.flushPending`).
  - Pengguna tanpa Plus sosial penuh hanya melihat, dengan catatan tanpa nama paket. Pengguna sosial penuh dengan `stats_visibility` ≠ `everyone` diberi petunjuk privasi; server hanya memasukkan `everyone`.
- Profil publik menampilkan status pertemanan (`friendStatusLabel` dari `GET /v1/friends` cache privat): "Sudah berteman", "Permintaan pertemanan terkirim", atau "Menunggu jawabanmu di Teman". Tombol tambah disembunyikan bila sudah ada relasi.

### Cuaca Siap Naik, segmen, backup cloud, Strava (Fase 6B)

- Cuaca Siap Naik (K7): `RouteWeatherRepository` memanggil langsung Open-Meteo `https://api.open-meteo.com/v1/forecast` lewat `@BareHttpClient` (timeout 12 detik, tanpa token Hiqeo). Cache di namespace **publik** `OfflineGetCache` (`weather_<trailId>`, TTL 3 jam, bertahan saat logout); saat offline/galat jaringan, cache lama dipakai dengan label umur. `RouteWeather` mem-port `parseOpenMeteoForecast`, lapse rate −0,65 °C/100 m, ringkasan jendela pendakian 06:00–17:00, dan peringatan keselamatan (hipotermia < 8 °C, badai/hujan ≥ 75%, angin ≥ 35 km/jam, UV ≥ 8). `WeatherGlanceCard` di `SiapNaikScreen` tampil penuh untuk `hasPlus` (termasuk tenggang 3 hari); non-Plus melihat kartu teaser ke `Paywall`. Halaman cuaca rute penuh tidak di-port.
- Perbandingan segmen (K9): `TrailSegmentComparisonBuilder` port 1:1 (`buildGroups`, `comparePair`, `routeKeyForSession`). `HistoryDetailViewModel` memuat waypoint dari `GpxRepository.loadCached` (cache lokal saja tanpa jaringan wajib) dan merender `SegmentSection` untuk rincian segmen sesi itu sendiri (label, jarak, naik/turun, durasi, pace, VAM, tanda terberat & paling stabil).
- Backup cloud (K8 = a): `SessionBundle` (`encodeSessionBundle`, `encodeSessionBundleWithinLimits`, `decodeSessionBundle`) menyederhanakan titik RDP ε 8 m hingga maks 350 titik; bila > 65.536 byte atau base64 > 90.000 karakter, ε dinaikkan bertahap lalu sesi dilewati bila tetap melebihi batas. `BackupApi` (`GET /v1/backups/sessions`, `PUT /v1/backups/sessions/{sessionId}` bertanda `NO_RETRY`) + `CloudBackupSyncer`:
  - Unggah setelah `HikeSyncer` berhasil hanya bila `isActivePlus` (**tanpa** masa tenggang, selaras server), `backup_auto_<uid>`, dan `backup_wifi_only_<uid>` (default `true`).
  - `403 HIQEO_PLUS_REQUIRED` menghentikan percobaan unggah sampai status Plus profil berubah.
  - Pulihkan saat login di `HiqeoApp` setelah `HistoryHydrator.hydrate()` selesai; sesi yang cocok (`id`/`local_uuid` atau waktu mulai ±5 detik lewat `HistoryHydrator.findMatching`) dilewati, sisanya masuk Room.
  - Kontrol di `SettingsScreen`: otomatis, hanya Wi-Fi, dan "Cadangkan sekarang".
- Strava (K6): `StravaApi` + `StravaRepository` + `StravaViewModel` + `StravaImportSheet` (dari layar Riwayat). Kuota dari `GET /v1/strava/status`, OAuth via Custom Tabs ke `authorizeUrl` (`GET /v1/strava/oauth/start`) dan cek ulang `status` saat `ON_RESUME`, daftar 20 aktivitas (`GET /v1/strava/activities`) + impor (`POST /v1/strava/activities/{id}/import`). Tanpa disconnect (backend belum punya endpoint). Setelah impor/duplikat menjalankan `HistoryHydrator.hydrate()` lalu membuka sesi (`decodeSimplifiedRoutePolyline` mendukung baik gzip array Hiqeo maupun JSON objek base64 dari Strava OAuth). Status UI terpisah untuk `403 STRAVA_IMPORT_LIMIT_REACHED` (CTA Paywall + kuota), `503 STRAVA_OAUTH_NOT_CONFIGURED`, dan `401 STRAVA_NOT_CONNECTED`. Impor berkas GPX saja (TCX/FIT ditunda): stream dibaca berbatas 20 MB (`readBoundedBytes`), parse lewat `GpxTrailParser` (tolak DOCTYPE/ENTITY), maks 10.000 titik, `source_format: gpx`, `external_key` dari SHA-256 isi berkas.

### Endpoint fase berikutnya (inventaris dari `../app/lib`)

- Fase 2 (sudah): `/v1/catalog/mountains` dan `/v1/catalog/gpx/{trailId}`, keduanya publik (`NO_AUTH`). `/v1/catalog/mountains/{id}` belum dipakai.
- Fase 3 (sudah): `/v1/hikes/sync`. Ditunda: `GET /v1/hikes` (hidrasi riwayat) ke Fase 5, `/v1/backups/sessions` ke Fase 6.
- Fase 4 (sudah): `/v1/sos/activate`, `/v1/sos/{id}/cancel`, `/v1/safety/contacts`, `/v1/safety/contacts/{id}`, `/v1/safety/contacts/{id}/respond`, `/v1/notifications/fcm-token`, `/v1/presence/anonymous-device`, `/v1/presence/device-location`.
- Fase 5A (sudah): `GET /v1/hikes`, `/v1/friends`, `/v1/reports`, `/v1/media/presign`, `GET /v1/profiles/{id}`, `GET /v1/profiles/search`, `/v1/achievements/sync`, `/v1/achievements/pins`, `/v1/users/{id}/achievements`.
- Fase 5B (sudah, kecuali `/v1/profiles/batch` dan `/v1/profiles/lookup`): `/v1/communities/*`, WebSocket (`subscribe_community`, `unsubscribe_community`), `/v1/mutes`, `/v1/notifications/*` (selain fcm-token), `/v1/presence/heartbeat`, `/v1/profiles/batch`, `/v1/profiles/lookup`. `/v1/jejak/*` dilewati (Flutter tidak punya UI).
- Fase 6A (sudah): `/v1/plus/config` (publik), `/v1/leaderboard`.
- Fase 6B (sudah): `/v1/strava/*`, `/v1/backups/sessions`, cuaca Siap Naik langsung ke Open-Meteo `https://api.open-meteo.com/v1/forecast` (K7). `/v1/forecast` bukan endpoint backend Hiqeo; backend hanya punya proxy `/v1/weather/route`, dan Flutter tidak memakainya.
- Fase 6C: tanpa endpoint baru; Kartu Pendakian memakai polyline Canvas (tanpa Mapbox Static, K15).

## Database lokal

Room `hiqeo.db`. Nama tabel, kolom, dan indeks sama dengan drift (`../app/lib/infrastructure/database/app_database.dart`). Tanggal disimpan sebagai teks ISO-8601 UTC, sama seperti drift (`store_date_time_values_as_text`), supaya impor DB Flutter tetap mungkin.

- `sessions`, `track_points` (FK `session_id` cascade), `sos_events`, `emergency_contacts`.
- `session_metadata` (Room v2, `MIGRATION_1_2`): kolom sama dengan tabel mentah drift, kecuali `session_id` NOT NULL. Tanpa FK, seperti drift. Aturan `ON CONFLICT DO UPDATE` drift ada di `mergeMetadata`. Sesi disimpan dengan upsert, bukan REPLACE, supaya `track_points` tidak ikut terhapus cascade. Baris dibatasi pemilik: bila ada user aktif, owner harus sama; tanpa user, owner harus null atau `guest`.
- `sos_sync_queue` (Room v3, `MIGRATION_2_3`): satu baris per SOS (`sos_id` PK, FK ke `sos_events` cascade), `action`, `payload_json`, `queued_at_utc`, `attempts`. Pengganti antrean SharedPreferences Flutter. Karena cascade, `sos_events` ditulis dengan `@Insert`, tidak pernah REPLACE.
- `local_hiqeo_emergency_contacts` (Room v4, `MIGRATION_3_4`): kolom persis drift, tanggal `consent_at_utc`/`created_at_utc` INTEGER epoch ms (berbeda dari tabel lain, sama seperti drift). `init` menolak `contact_user_id` kosong dan status selain `pending|granted|revoked`.
- Tabel mentah drift yang belum dipindah: `cached_user_profiles`, `cached_public_profiles`.
- DAO dibuat di fase yang memakainya. Skema diekspor ke `app/schemas/`.

## Roadmap

1. Fondasi: Gradle, flavor, klien API + refresh JWT, Room 4 tabel, auth Google/Apple + deep link, onboarding username.
2. (Kode selesai, menunggu uji manual di emulator) Shell 5 tab (`beranda`, `peta`, `lacak`, `grup`, `profil`) + rute penuh layar sebagai stub, design token (warna, Plus Jakarta Sans, glass dengan fallback tanpa blur, motion), port `geo_utils`, katalog gunung + 37 GeoJSON bundel, parser GPX, Mapbox `OfflineManager`/`TileStore` (region `pack_<key>`), tampilan 3D via WebView, cache GET offline.
3. (Kode selesai, menunggu uji manual di emulator) Tracking: foreground service `location`, FusedLocation, barometer/pedometer, port `TrackingEngine` + domain, checkpoint recovery, tabel `session_metadata` (migrasi Room v2), `HikeSyncWorker` (WorkManager). UI: tab Lacak, Siap Naik inti (tanpa cuaca), layar rekaman live, mode turun.
4. (Kode selesai, menunggu uji manual di emulator dan perangkat nyata) Safety: SOS tahan 3 detik + hitung mundur + kategori + tangga status, antrean SOS di Room + WorkManager, kontak darurat, P3K, slide-to-call 115/112 (`ACTION_DIAL`), FCM + overlay SOS terdekat.
5. Sosial dan akun, dipecah tiga (rencana di `docs/fase-5-rencana.md`):
   - 5A (kode selesai, menunggu uji manual di emulator): riwayat + hidrasi + peta riwayat, pencapaian + sinyal tracking, profil + avatar R2, profil publik, pengaturan, teman + cari + lapor akun, kontak darurat akun Hiqeo.
   - 5B (kode selesai, menunggu uji manual di emulator dan perangkat nyata): WebSocket + presence, komunitas + chat, mute, unread, inbox notifikasi, push FCM non-SOS, putar video.
   - 5C (kode selesai, menunggu uji manual di perangkat nyata): kirim video chat (galeri atau kamera sistem, kompres H.264, thumbnail, unggah R2).
6. Plus dan sisanya, dipecah sesuai `docs/fase-6-rencana.md` (K16):
   - 6A (kode selesai, menunggu uji manual di emulator): inti Plus (mock billing di balik `SubscriptionRepository`, entitlement Ed25519, Paywall), guard peta offline, rim avatar, leaderboard, status "sudah berteman".
   - 6B (kode selesai, menunggu uji manual di emulator): cuaca Siap Naik (Open-Meteo), rincian segmen riwayat, backup cloud, Strava.
   - 6C: Kartu Pendakian (4 preset, PNG, polyline Canvas).
   - Polish/rilis: Panduan Pemula (K10), badge unread navbar.

WorkManager punya backoff minimal 10 detik dan tidak bisa dibatasi 300 detik. Rumus Flutter `5·2^n + jitter, maks 300 s` dihitung sendiri lewat `setInitialDelay`. SOS selalu dicoba langsung sebelum masuk antrean.

## Perintah

Windows tanpa `java` di PATH: set `JAVA_HOME` ke JBR Android Studio dulu.

Bila Gradle gagal dengan `Unable to establish loopback connection` (sandbox memblokir socket AF_UNIX `Selector` JDK), set `JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:\nonexistent_uds_dir"`. JDK lalu jatuh ke pipe TCP loopback.

Jangan menulis `/*` di dalam komentar Kotlin (misalnya path `` `/v1/friends/*` ``). Kotlin mendukung komentar blok bersarang, jadi sisa berkas ikut jadi komentar. Gejalanya KSP melapor kelas "could not be resolved".

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio1/jbr"
./gradlew assembleDevDebug testDevDebugUnitTest lint
```
