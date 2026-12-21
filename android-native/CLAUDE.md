# Hiqeo Android native

Port aplikasi Flutter Hiqeo (`../app`) ke Kotlin + Jetpack Compose. Proyek Flutter tetap utuh sebagai referensi dan tetap menjadi aplikasi iOS.

Detail implementasi historis Fase 1–5 diarsipkan di `docs/arsip-fase-1-5.md`. Rencana & keputusan Fase 6 (K1–K16) ada di `docs/fase-6-rencana.md`; Fase 7 (K1–K16) di `docs/fase-7-polish-rencana.md`; Fase 8 UI (K1–K18) di `docs/fase-8-ui-rencana.md`.

## Prinsip migrasi

- Sumber kebenaran hanya dua: kode `../app/lib/` dan kontrak `../backend/src/routes`. `../app/README.md` dan `README.md` di root sudah usang — jangan ubah dan abaikan.
- Jangan port: `packages/mesh_protocol`, `supabase/`, `features/settings` dan `features/sharing` (folder kosong), dan klaim chat E2E (chat tidak terenkripsi di kode Flutter).
- Backend tidak diubah. Native mengikuti kontrak backend yang ada.
- Satu modul Gradle `:app`, paket feature-first: `core/`, `data/`, `feature/<nama>/`, `ui/`. Modul baru hanya bila waktu build menuntut.
- Logika domain murni (GPS filter, auto-pause, kalori, `geo_utils`, guidance, username policy, Plus, segmen, Kartu) di-port 1:1. Kasus uji Dart dipakai ulang sebagai tes Kotlin.
- Fase dianggap selesai bila `./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint` hijau, ditambah satu uji manual di emulator.

## Keputusan yang sudah dikunci

- applicationId `id.nama.hiqeo`, dengan suffix `.dev` dan `.staging`. Upgrade in-place dari `id.nama.nama_app` (Flutter) diputuskan sebelum rilis.
- Deep link OAuth `hiqeo://login-callback` (tidak bentrok dengan Flutter `id.nama.namaapp://`).
- DI memakai Hilt; state memakai ViewModel + StateFlow.
- Token dan kunci identitas disimpan di DataStore terenkripsi AEAD Tink (kunci di Android Keystore); `EncryptedSharedPreferences` tidak dipakai. Tink juga dipakai untuk X25519 dan Ed25519 (entitlement Plus).
- `compileSdk`/`targetSdk` 36, `minSdk` 26. Robolectric diuji di SDK 36 (`src/test/resources/robolectric.properties`: `application=android.app.Application` karena `HiqeoApp` memanggil native Mapbox).
- Karena SDK 36, beberapa library ditahan di versi `minCompileSdk` ≤ 36: Compose BOM 2026.06.01, lifecycle 2.10.0, navigation 2.9.6, OkHttp 5.4.0, Haze 1.7.2, Coil 3.5.0, Media3 1.9.2 (`minCompileSdk` 35). Peringatan lint `GradleDependency`/`NewerVersionAvailable` disengaja. Cek `./gradlew :app:checkDevDebugAarMetadata` sebelum menaikkan versi apa pun.
- Room tidak mendukung `CHECK`; aturan CHECK dari drift ditegakkan lewat `init { require(...) }` di entity.
- Konfigurasi dibaca dari `keys.properties` (di-gitignore, contoh di `keys.properties.example`); kunci `<flavor>.NAMA` menimpa `NAMA`.
- Mapbox `com.mapbox.maps:android-ndk27:11.35.1` (setara `mapbox_maps_flutter` 3.35.1). `MAPBOX_ACCESS_TOKEN` wajib token publik `pk.` (build gagal jika `sk.`).
- Haze 1.7.2: blur kaca hanya aktif di API 31+ dan bila `VisualEffectPolicy.glassBlur`; selain itu fill pekat (`glassFillSafe`). Kaca di atas peta tidak pernah di-blur.
- `HiqeoApp` adalah `SingletonImageLoader.Factory` dengan `@BareHttpClient` (tanpa auth) sehingga token Hiqeo tidak pernah bocor ke URL publik. `Avatar` hanya memuat `https://`.
- `androidx.exifinterface` 1.4.2 dipakai untuk `ImageCompressor` dan foto latar Kartu (`android.media.ExifInterface` tidak dipakai).
- ExoPlayer memakai `DefaultHttpDataSource` bawaan (tanpa token Hiqeo), hanya URL `https://`, `pause()` saat `ON_PAUSE`, `release()` di `DisposableEffect.onDispose`.
- Media & FileProvider: Photo Picker (`PickVisualMedia`, tanpa izin media) dan kamera sistem (`TakePicture`/`CaptureVideo`, tanpa izin `CAMERA`, tanpa CameraX). `FileProvider` memakai authority `${applicationId}.fileprovider` dan membagikan `cacheDir/camera/` (kamera sistem; berkas mentah dihapus setelah diproses) serta `cacheDir/share/` (ekspor PNG Kartu Pendakian; berkas lama dibersihkan setiap ekspor).
- WebView peta 3D & riwayat memakai `WebViewAssetLoader` di `https://appassets.androidplatform.net/assets/maplibre/...`, navigasi dibatasi ke domain itu + `about:blank`, `allowFileAccess`/`allowContentAccess` mati, dan dibersihkan via `destroy*Map()` lalu `WebView.destroy()`.
- Kompas (`CompassSensor.compassEvents`) melepas listener di `awaitClose` dan dikoleksi lewat `collectAsStateWithLifecycle`.

## Stack

Kotlin 2.4 (built-in Kotlin AGP 9), AGP 9.5, Gradle 9.7, Compose BOM, Navigation Compose (type-safe), Hilt + KSP, Retrofit 3 + OkHttp 5 + kotlinx.serialization, Room 2.8, DataStore Preferences, Tink, Credential Manager + `googleid`, AndroidX Browser (Custom Tabs), Mapbox Maps 11, Haze 1.7.2, AndroidX WebKit 1.18.0, Play Services Location 21.3, WorkManager 2.11 + `hilt-work`, Firebase Messaging (BOM 35.3.0, tanpa plugin `google-services`), Coil 3.5.0, ExifInterface 1.4.2, `lifecycle-process` 2.10.0, Media3 1.9.2. Tes: JUnit4, Robolectric, OkHttp MockWebServer. Versi di `gradle/libs.versions.toml`.

## Kontrak jaringan (wajib sama dengan `../backend`)

- Base URL dari `HIQEO_API_BASE_URL`. Bila kosong, panggilan gagal dengan `API_NOT_CONFIGURED` dan aplikasi tetap jalan offline.
- Galat backend `{code, message}`. Klien memetakan jaringan ke `NETWORK_UNREACHABLE` (0), `REQUEST_TIMEOUT` (504), dan 401 tak pulih ke `SESSION_EXPIRED`.
- Body request divalidasi zod `.strict()`: `Json` global memakai `explicitNulls = false` dan `ignoreUnknownKeys = true`. Kirim `null` eksplisit hanya lewat `JsonObject` (`ProfilePatch`).
- Token camelCase (`accessToken`, `refreshToken`, `expiresIn`, `tokenType`); objek profil snake_case.
- Refresh token diputar tiap `POST /v1/auth/refresh`; memakai token lama mencabut semua sesi user. `TokenAuthenticator` memutar refresh di bawah lock lewat `@BareHttpClient`, maksimal 1 percobaan per request, dan menghapus sesi hanya pada 400/401.
- Retry hanya GET dan PUT (408/429/502/503/504/IOException, maks 3x, 250 ms lalu 1000 ms), kecuali header `X-Hiqeo-No-Retry` (dipakai `PUT /v1/backups/sessions/{sessionId}`, `GET /v1/strava/oauth/start`, `GET /v1/strava/activities`). POST/PATCH/DELETE tidak pernah diulang otomatis.
- `401 STRAVA_NOT_CONNECTED` berasal dari OAuth Strava (bukan JWT Hiqeo), jadi tidak memutar refresh token dan mempertahankan kode `STRAVA_NOT_CONNECTED`.
- Endpoint publik ditandai `X-Hiqeo-No-Auth` (dihapus `AuthInterceptor`).
- Cache GET (`OfflineGetCache`): namespace publik `api_cache/<key>.json` (bertahan saat logout) dan privat `api_cache/users/<userId>/<key>.json` (dihapus saat keluar/ganti akun).

### Fase 6A: Plus, guard peta offline, leaderboard

- Billing (K1): `SubscriptionRepository` + `MockSubscriptionRepository` (beli = `Unavailable`, pulihkan = `GET /v1/profiles/me`). Play Billing dipasang di balik interface ini nanti saat backend siap.
- Status Plus (`PlusRepository.access`): menggabungkan grant akun (`TokenStore.current().user`, memakai set server di `PlusEligibility.kt`) dan token Ed25519 tersimpan lewat `mergePlusAccess`. Prioritas: aktif > tenggang > kedaluwarsa > gratis. Tenggang klien tetap 3 hari (`PLUS_GRACE_DAYS`: peta offline & cuaca terbuka; sosial & leaderboard terkunci seperti server). Jam efektif = max(jam, `lastSeen`).
- Token Ed25519 `payloadB64url.signatureB64url`: diverifikasi Tink `Ed25519Verify(byte[])` (pure Java, aman API 26), disimpan AEAD di `EntitlementStore`. Kunci dari `BuildConfig.PLUS_PUBLIC_KEY`; release menolak semua token jika kosong, debug fallback ke kunci dev (`PlusDevTools` di `src/debug/kotlin/` saja).
- Paywall (`PaywallRoute`): dari `GET /v1/plus/config` (`NO_AUTH`, cache publik `plus_config`); fallback `FALLBACK_PLUS_PLANS` (`starter`, `alam_monthly`, `student_alam`, `annual`) tanpa harga + tombol "Coba lagi".
- Guard peta offline (K4): Plus (termasuk tenggang) tanpa batas; gratis/tamu 1 slot (`AccountPrefs` `offline_slot_<user_<id>|guest>`) untuk buka & unduh, dilepas bila region dihapus atau saat ganti akun (berkas peta tidak dihapus). Dilewati selama tracking aktif.
- Rim avatar (K14): `Avatar(plusRim = …)`, cincin `sweepGradient` statis 2 dp dari `has_plus_rim` server / `hasFullPlusSocial` diri sendiri.
- Leaderboard (K5): `GET /v1/leaderboard?category=mountains|distance|elevation&period=yearly`, cache privat + SWR 20 menit, banner pending sync, petunjuk privasi `stats_visibility`.
- Profil publik menampilkan status pertemanan (`friendStatusLabel` dari cache privat `friends`).

### Fase 6B: Cuaca Siap Naik, segmen, backup cloud, Strava

- Cuaca Siap Naik (K7): `RouteWeatherRepository` memanggil langsung Open-Meteo `https://api.open-meteo.com/v1/forecast` lewat `@BareHttpClient` (timeout 12 s, tanpa token). Cache publik `weather_<trailId>` TTL 3 jam. Lapse rate −0,65 °C/100 m, jendela 06:00–17:00, peringatan keselamatan. `WeatherGlanceCard` di `SiapNaikScreen` penuh untuk `hasPlus` (termasuk tenggang), teaser ke Paywall untuk non-Plus.
- Segmen (K9): `TrailSegmentComparisonBuilder` port 1:1; `HistoryDetailViewModel` memuat waypoint dari `GpxRepository.loadCached` dan merender `SegmentSection` untuk sesi tersebut.
- Backup cloud (K8): `SessionBundle` (RDP ε 8 m maks 350 titik, ≤ 65.536 B / 90.000 char base64), `BackupApi` (`GET/PUT /v1/backups/sessions`, PUT `NO_RETRY`), `CloudBackupSyncer`. Unggah pasca-sync hanya bila `isActivePlus` (tanpa tenggang), `backup_auto_<uid>`, dan `backup_wifi_only_<uid>` (default true). 403 `HIQEO_PLUS_REQUIRED` menghentikan unggah sampai status Plus berubah. Pulihkan saat login setelah `HistoryHydrator.hydrate()` melewati sesi yang cocok.
- Strava (K6): `StravaApi` + `StravaRepository` + `StravaViewModel` + `StravaImportSheet` dari Riwayat. OAuth via Custom Tabs (`GET /v1/strava/oauth/start`, cek `status` saat `ON_RESUME`), daftar 20 aktivitas + impor (tanpa disconnect), impor berkas GPX saja (maks 20 MB, SAX tanpa DOCTYPE/ENTITY, maks 10.000 titik, SHA-256 `external_key`). Status terpisah untuk 403 limit, 503 not configured, 401 not connected.

### Fase 6C: Kartu Pendakian (Share Card)

- Domain & branding (`feature/kartu/domain/ShareCardTier.kt`, `KartuData.kt`): port `resolveShareCardAccountTier` (`Anon`, `Free`, `Starter`, `Student`, `Annual` dari `PlusAccess` + status login) dan `PresetBrandingPolicy` (`SignatureAlways`, `StarterAndFree`, `FreeOnly`, `None`). `KartuData.fromSession` merangkum tanggal, gunung, jarak, durasi, elevasi, dan rute ternormalisasi 0..1 (aman saat titik kosong).
- Render `Canvas`/`Bitmap` tunggal (K15, `feature/kartu/render/KartuRenderer.kt` + `presets/*.kt`): 4 preset mencakup keempat kebijakan logo (`VerticalIndex` = `SignatureAlways`, `RouteSilhouette` = `StarterAndFree`, `GiantMetric` = `FreeOnly`, `MattePrint` = `None`). Seluruh jalur (pratinjau, ekspor PNG, dan tes Robolectric) merender `Bitmap` `1080×1350` yang sama via `android.graphics.Canvas` dengan polyline Canvas (tanpa Mapbox Static).
- Foto latar opsional via Photo Picker (`PickVisualMedia`, tanpa izin media): `decodeBackdropBitmap` menerapkan `inSampleSize` aman (`computeBackdropSampleSize`) sesuai dimensi target + rotasi `androidx.exifinterface.media.ExifInterface` agar foto besar tidak memicu OOM.
- Berbagi PNG (`KartuSharer`): menulis `cacheDir/share/kartu_<sessionId>.png` (nama file disanitasi, berkas lama di `share/` dihapus setiap ekspor), dibagikan lewat `FileProvider` (`${applicationId}.fileprovider`, `<cache-path name="share" path="share/" />` di `res/xml/file_paths.xml`) dengan `Intent.ACTION_SEND` (`image/png`, `EXTRA_STREAM`, `FLAG_GRANT_READ_URI_PERMISSION`) via `Intent.createChooser`.
- Navigasi: `StubRoute.Kartu` diganti rute `Kartu(sessionId)` dari `HistoryDetailScreen` ("Buat Kartu Bagikan"); menu "Kartu Pendakian" di Profil membuka sesi selesai terbaru bila ada atau mengarahkan ke `RiwayatRoute` bila belum ada sesi.

### Fase 7: Polish & Panduan Pemula

- Gerbang Plus release (7A): `PlusRepository(keepTokenOnFreeAccount = BuildConfig.DEBUG)`. Release mencabut token Ed25519 tersimpan bila akun yang login bukan Plus (seperti `syncAccountPlus` Flutter); token tamu tetap. Debug mempertahankannya agar gerbang klien bisa diuji.
- Fallback WebGL (7A): `new maplibregl.Map` dibungkus `try/catch` di kedua HTML MapLibre. Bila gagal, bridge mengirim `{type: "webglUnavailable"}` dan layar menampilkan teks fallback (Trail3D ditambah tombol "Peta 2D").
- Panduan Pemula (7B): `BeginnerGuideData.kt` + `FieldSketch.kt` port 1:1 (3 bab, 9 topik, langkah tenda per jenis × ukuran). `PanduanPemulaRoute(topicId)` merender `BeginnerGuideScreen` (chip bab, kartu topik, `HorizontalPager` langkah, pil overlay tenda). Tidak ada lagi rute stub; `ui/BackTopBar.kt` berisi `BackTopBar`.
- Aset panduan (7B): 101 sketsa WebP di `assets/guides/` (40 Panduan, 24 `surv_*`, 37 `p3k_*`) dihasilkan `tools/compress-guides.py` (Pillow lokal, lebar maks 960 px, q70; hasil di-commit, tanpa dependensi build). Jalankan ulang skrip lalu `node tools/sync-first-aid.mjs` bila sketsa Flutter berubah. `BeginnerGuideDataTest` menjaga tiap berkas < 150 KB dan tanpa aset yatim. `ui/components/AssetImage` men-decode aset dengan downsample.
- Unread persisten (7C): penanda baca komunitas disimpan di `AccountPrefs` `chat_read_marks_<userId>` (JSON `encodeReadMarks`), dipangkas ke komunitas yang diikuti, dan dihapus beserta `CommunityRepository.clearForAccountChange()` saat akun keluar/berganti. `readCursor(roomId)` = penanda lokal atau kursor server yang lebih baru.
- Badge navbar (7C): `NavBarItem.badge` menggambar titik `notificationBadge` di tab Sosial dari `CommunityList.hasAnyUnread` (`ui/ShellViewModel`), disegarkan lewat `LifecycleStartEffect(userId)`. Fitur native; Flutter tidak punya badge navbar.
- Ruang chat (7C): pil "N pesan belum dibaca" dari `computeUnreadMarker` (port Dart) dengan kursor yang diambil sebelum `markRead`; `markRead` ditunda sampai posisi awal selesai; pil hilang saat mengirim pesan. Token `@username` disorot (`mentionRanges`) dengan aksen `#A7F3D0` gelap / `#115E59` terang (≥ 4,5:1 di kedua bubble).

### Fase 8: Polish UI (Prism)

- Tema (8A): `hiqeoColorScheme(colors)` mengisi seluruh peran M3 dari token Hiqeo; ripple alfa 0,08; splash `Theme.Hiqeo.Launch`; latar per rute `backgroundPageFor`. Ikon Lucide (`ic_lucide_*.xml`, 129 ikon) dihasilkan `tools/sync-lucide-icons.mjs` dari nama `LucideIcons.<nama>` di `../app/lib` (paket `lucide-static` diunduh manual ke folder sementara; tidak ada dependensi build). Ikon baru hanya lewat skrip itu.
- Komponen bersama (8B, `ui/components/`): `HiqeoButton`/`HiqeoButtonPair`/`HiqeoIconButton`, `HiqeoTabHeader`/`HiqeoTabColumn`/`hiqeoContentWidth`, `TelemetrySurface` (berbingkai atau Open Canvas) + `OpenCanvasDivider`, `GradientCard` + `MeshPalette` (22 palet) + `MeshInk`, `DotMatrixText`, `HiqeoStateView`, `SegmentedSelector`, `HiqeoChip`, `HiqeoSearchField`, `HiqeoSwitch`, `MenuRow`, `HiqeoSheet`, `HiqeoDialog`, `SnackbarEffect` (satu `HiqeoSnackbarHost` di `HiqeoNavHost`), `HiqeoLogo`, `HiqeoSkeleton`. Layar baru memakai komponen ini, bukan `AlertDialog`/`TextButton`/`OutlinedButton`/`FilterChip` M3.
- Tab utama (8C): Beranda baru (`BerandaScreen` + `BerandaViewModel` hanya-baca, `greetingForHour`), Profil, Peta, Lacak, dan Sosial memakai `HiqeoTabColumn`; Peringkat jadi bagian daftar Sosial (`leaderboardItems`).
- Alur inti (8D): Siap Naik, Lacak Live, Detail Gunung, Peta Jalur/3D (`MapTopBar`, `GlassTier.OverMap`), SOS, P3K, Kontak Darurat, overlay SOS sekitar. `SlideToConfirm` memakai `systemGestureExclusion`, ketuk = dialog konfirmasi yang sama dengan TalkBack, dan haptik sekali di ambang 0,85.
- Layar sekunder (8E): Riwayat, detail riwayat + segmen, Pencapaian, Kartu, Paywall, Akun + onboarding, Pengaturan, Notifikasi, Teman, Profil publik, ruang chat + Info komunitas, Panduan Pemula, Strava, Cuaca. Pesan ViewModel tampil lewat snackbar. Form memakai label terlihat, `KeyboardOptions`, dan inset IME lewat `safeDrawingPadding`/sheet.
- ViewModel tidak diubah selama Fase 8 (K16), kecuali `BerandaViewModel` baru. Tanpa dependensi baru dan tanpa `ui-test` Compose: tes UI berupa fungsi murni (`HiqeoButtonTest`, `MeshPaletteContrastTest`, `DotMatrixGlyphTest`, `LucideIconsTest`, `HiqeoColorSchemeTest`, `GreetingTest`).

### Inventaris endpoint

- Fase 1–5 (sudah; detail di `docs/arsip-fase-1-5.md`): `/v1/auth/*`, `/v1/profiles/*` (kecuali `batch`/`lookup`), `/v1/catalog/mountains`, `/v1/catalog/gpx/{trailId}`, `/v1/hikes/sync`, `GET /v1/hikes`, `/v1/sos/*`, `/v1/safety/contacts/*`, `/v1/notifications/*`, `/v1/presence/*`, `/v1/friends/*`, `/v1/reports`, `/v1/media/presign`, `/v1/achievements/*`, `/v1/users/{id}/achievements`, `/v1/communities/*`, `GET /v1/ws`, `/v1/mutes`.
- Fase 6A (sudah): `/v1/plus/config` (publik), `/v1/leaderboard`.
- Fase 6B (sudah): `/v1/strava/*`, `/v1/backups/sessions`, Open-Meteo `https://api.open-meteo.com/v1/forecast` (K7).
- Fase 6C (sudah): tanpa endpoint baru.
- Fase 7 (sudah): tanpa endpoint baru.
- Fase 8 (sudah): tanpa endpoint baru.

## Database lokal

Room `hiqeo.db` versi **4** (skema diekspor ke `app/schemas/`). Nama tabel/kolom sama dengan drift; tanggal teks ISO-8601 UTC (kecuali `local_hiqeo_emergency_contacts` memakai epoch ms INTEGER seperti drift).

- v1: `sessions`, `track_points` (FK `session_id` cascade), `sos_events`, `emergency_contacts`. Sesi di-upsert (bukan REPLACE) agar `track_points` tidak terhapus cascade.
- v2 (`MIGRATION_1_2`): `session_metadata` (tanpa FK; aturan merge di `mergeMetadata`).
- v3 (`MIGRATION_2_3`): `sos_sync_queue` (FK ke `sos_events` cascade; `sos_events` selalu `@Insert`).
- v4 (`MIGRATION_3_4`): `local_hiqeo_emergency_contacts`.
- Belum dipindah: `cached_user_profiles`, `cached_public_profiles`.

## Roadmap

1. Fondasi (selesai): Gradle, flavor, klien API + refresh JWT, Room v1, auth Google/Apple + deep link, onboarding username.
2. Peta & shell (kode selesai, menunggu uji manual di emulator): 5 tab, design token, `geo_utils`, katalog + 37 GeoJSON, parser GPX, Mapbox offline, 3D WebView, cache GET offline.
3. Tracking (kode selesai, menunggu uji manual di emulator): `TrackingService` foreground `location`, `TrackingEngine`, checkpoint recovery, Room v2, `HikeSyncWorker`, UI Lacak/Siap Naik/Live/Mode Turun.
4. Safety (kode selesai, menunggu uji manual di emulator/perangkat nyata): SOS + antrean Room v3 + WorkManager (`setInitialDelay` manual 5·2^n+jitter maks 300 s), kontak darurat, P3K, slide-to-call 115/112, FCM + overlay SOS terdekat.
5. Sosial & akun (`docs/fase-5-rencana.md`):
   - 5A (kode selesai, menunggu uji manual di emulator): riwayat + hidrasi + peta, pencapaian + sinyal, profil + avatar R2, profil publik, pengaturan, teman + lapor, kontak darurat akun Hiqeo (Room v4).
   - 5B (kode selesai, menunggu uji manual di emulator/perangkat nyata): WebSocket + presence, komunitas + chat, mute, unread, inbox, push non-SOS, putar video.
   - 5C (kode selesai, menunggu uji manual di perangkat nyata): kirim video chat (kompres H.264, thumbnail, R2).
6. Plus & sisanya (`docs/fase-6-rencana.md`, K16):
   - 6A (kode selesai, menunggu uji manual di emulator): inti Plus (mock billing + Ed25519 + Paywall), guard peta offline, rim avatar, leaderboard, status berteman.
   - 6B (kode selesai, menunggu uji manual di emulator): cuaca Siap Naik (Open-Meteo), segmen riwayat, backup cloud, Strava.
   - 6C (kode selesai, menunggu uji manual di emulator): Kartu Pendakian (4 preset Canvas 1080×1350, foto latar EXIF-safe, berbagi PNG via FileProvider).
7. Polish & Panduan Pemula (`docs/fase-7-polish-rencana.md`; kode selesai, menunggu uji manual di emulator): 7A gerbang Plus release + fallback WebGL, 7B Panduan Pemula + kompresi aset panduan, 7C unread persisten + badge navbar + pemisah unread + sorotan sebutan.
8. Polish UI (`docs/fase-8-ui-rencana.md`; kode selesai, menunggu uji di HP fisik): 8A tema + splash + ikon Lucide, 8B komponen Prism bersama, 8C tab utama + Beranda, 8D alur inti, 8E layar sekunder.

## Perintah

Windows tanpa `java` di PATH: set `JAVA_HOME` ke JBR Android Studio dulu.

Bila Gradle gagal dengan `Unable to establish loopback connection` (sandbox memblokir socket AF_UNIX `Selector` JDK), set `JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:\nonexistent_uds_dir"`.

Jangan menulis `/*` di dalam komentar Kotlin (misalnya path `` `/v1/friends/*` ``). Kotlin mendukung komentar blok bersarang sehingga sisa berkas ikut jadi komentar.

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio1/jbr"
./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint
```
