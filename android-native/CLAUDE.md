# Hiqeo Android native

Port aplikasi Flutter Hiqeo (`../app`) ke Kotlin + Jetpack Compose. Proyek Flutter tetap utuh sebagai referensi dan tetap menjadi aplikasi iOS.

Detail implementasi historis Fase 1–5 diarsipkan di `docs/arsip-fase-1-5.md`. Rencana & keputusan Fase 6 (K1–K16) ada di `docs/fase-6-rencana.md`; Fase 7 (K1–K16) di `docs/fase-7-polish-rencana.md`; Fase 8 UI (K1–K18) di `docs/fase-8-ui-rencana.md`.

## Prinsip migrasi

- Sumber kebenaran hanya dua: kode `../app/lib/` dan kontrak `../backend/src/routes`. `../app/README.md` dan `README.md` di root sudah usang — jangan ubah dan abaikan.
- Jangan port: `packages/mesh_protocol`, `supabase/`, `features/settings` dan `features/sharing` (folder kosong), dan klaim chat E2E (chat tidak terenkripsi di kode Flutter).
- Backend tidak diubah. Native mengikuti kontrak backend yang ada. Pengecualian yang disetujui: `GET /v1/profiles/{userId}/hikes/{hikeId}/route` dan `has_route` di `recent_hikes` (Batch 6B), migrasi `0027` dan endpoint Jejak, komentar, dan blokir (lihat "Jejak dan Profil baru"), serta `officialSql` untuk centang admin (lihat "Beranda, pemuatan, dan identitas").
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

Kotlin 2.4 (built-in Kotlin AGP 9), AGP 9.5, Gradle 9.7, Compose BOM, Navigation Compose (type-safe), Hilt + KSP, Retrofit 3 + OkHttp 5 + kotlinx.serialization, Room 2.8, DataStore Preferences, Tink, Credential Manager + `googleid`, AndroidX Browser (Custom Tabs), Mapbox Maps 11, Haze 1.7.2, AndroidX WebKit 1.18.0, Play Services Location 21.3, WorkManager 2.11 + `hilt-work`, Firebase Messaging (BOM 35.3.0, tanpa plugin `google-services`), Coil 3.5.0, ExifInterface 1.4.2, `lifecycle-process` 2.10.0, Media3 1.9.2 (ExoPlayer, `transformer`, `effect`). Tes: JUnit4, Robolectric, OkHttp MockWebServer. Versi di `gradle/libs.versions.toml`.

## Kontrak jaringan (wajib sama dengan `../backend`)

- Base URL dari `HIQEO_API_BASE_URL`. Bila kosong, panggilan gagal dengan `API_NOT_CONFIGURED` dan aplikasi tetap jalan offline.
- Galat backend `{code, message}`. Klien memetakan jaringan ke `NETWORK_UNREACHABLE` (0), kegagalan TLS ke `SECURE_CONNECTION_FAILED` (0), `REQUEST_TIMEOUT` (504), dan 401 tak pulih ke `SESSION_EXPIRED`.
- `../backend/Caddyfile` wajib menerima TLS 1.2 dan 1.3. Android 8 dan 9 tidak punya TLS 1.3; tanpa TLS 1.2 semua permintaannya gagal sebelum sampai ke API.
- Body request divalidasi zod `.strict()`: `Json` global memakai `explicitNulls = false` dan `ignoreUnknownKeys = true`. Kirim `null` eksplisit hanya lewat `JsonObject` (`ProfilePatch`).
- Token camelCase (`accessToken`, `refreshToken`, `expiresIn`, `tokenType`); objek profil snake_case.
- Refresh token diputar tiap `POST /v1/auth/refresh`; memakai token lama mencabut semua sesi user. `TokenAuthenticator` memutar refresh di bawah lock lewat `@BareHttpClient`, maksimal 1 percobaan per request, dan menghapus sesi hanya pada 400/401.
- Retry hanya GET dan PUT (408/429/502/503/504/IOException, maks 3x, 250 ms lalu 1000 ms), kecuali header `X-Hiqeo-No-Retry` (dipakai `PUT /v1/backups/sessions/{sessionId}`, `GET /v1/strava/oauth/start`, `GET /v1/strava/activities`). POST/PATCH/DELETE tidak pernah diulang oleh `RetryInterceptor`, tetapi OkHttp sendiri bisa mengirim ulang saat koneksi putus. Untuk endpoint yang tidak mencegah pengajuan ganda, pakai `retrofit.withoutSilentRetry()` (kini `PlusApi` dan `JejakApi`).
- `401 STRAVA_NOT_CONNECTED` berasal dari OAuth Strava (bukan JWT Hiqeo), jadi tidak memutar refresh token dan mempertahankan kode `STRAVA_NOT_CONNECTED`.
- Media publik dibuka dari `R2_PUBLIC_BASE_URL` milik server. Jangan memakai alamat `r2.dev`: DNS Telkomsel membelokkannya ke `internetbaik.telkomsel.com`, jadi foto terunggah tetapi tidak tampil. Pakai domain sendiri yang terhubung ke bucket.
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

- Cuaca Siap Naik (K7): `RouteWeatherRepository` memanggil langsung Open-Meteo `https://api.open-meteo.com/v1/forecast` lewat `@BareHttpClient` (timeout 12 s, tanpa token). Cache publik `weather_<trailId>` TTL 3 jam. Lapse rate −0,65 °C/100 m, jendela 06:00–17:00, peringatan keselamatan. Tampil sebagai ringkasan di `SiapNaikScreen` dan layar penuh `CuacaRute` untuk `hasPlus` (termasuk tenggang); non-Plus mendapat sheet Piko ke Paywall (lihat Paritas Flutter).
- Segmen (K9): `TrailSegmentComparisonBuilder` port 1:1; `HistoryDetailViewModel` memuat waypoint dari `GpxRepository.loadCached` dan merender `SegmentSection` untuk sesi tersebut.
- Backup cloud (K8): `SessionBundle` (RDP ε 8 m maks 350 titik, ≤ 65.536 B / 90.000 char base64), `BackupApi` (`GET/PUT /v1/backups/sessions`, PUT `NO_RETRY`), `CloudBackupSyncer`. Unggah pasca-sync hanya bila `isActivePlus` (tanpa tenggang), `backup_auto_<uid>`, dan `backup_wifi_only_<uid>` (default true). 403 `HIQEO_PLUS_REQUIRED` menghentikan unggah sampai status Plus berubah. Pulihkan saat login setelah `HistoryHydrator.hydrate()` melewati sesi yang cocok.
- Strava (K6): `StravaApi` + `StravaRepository` + `StravaViewModel` + `StravaImportSheet` dari Riwayat. OAuth via Custom Tabs (`GET /v1/strava/oauth/start`, cek `status` saat `ON_RESUME`), daftar 20 aktivitas + impor (tanpa disconnect), impor berkas GPX saja (maks 20 MB, SAX tanpa DOCTYPE/ENTITY, maks 10.000 titik, SHA-256 `external_key`). Status terpisah untuk 403 limit, 503 not configured, 401 not connected.

### Fase 6C: Kartu Pendakian (Share Card)

- Domain & branding (`feature/kartu/domain/ShareCardTier.kt`, `KartuData.kt`): port `resolveShareCardAccountTier` (`Anon`, `Free`, `Starter`, `Student`, `Annual` dari `PlusAccess` + status login) dan `PresetBrandingPolicy` (`SignatureAlways`, `StarterAndFree`, `FreeOnly`, `None`). `KartuData.fromSession` merangkum tanggal, gunung, jarak, durasi, elevasi, dan rute ternormalisasi 0..1 (aman saat titik kosong).
- Render `Canvas`/`Bitmap` tunggal (K15, `feature/kartu/render/KartuRenderer.kt` + `presets/*.kt`): pratinjau, thumbnail, ekspor PNG, dan tes memakai jalur `android.graphics.Canvas` yang sama dengan polyline Canvas (tanpa Mapbox Static). Preset, rasio, dan editor: lihat "Kartu dan berbagi (Batch 5 audit UI)".
- Foto latar opsional via Photo Picker (`PickVisualMedia`, tanpa izin media): `decodeBackdropBitmap` menerapkan `inSampleSize` aman (`computeBackdropSampleSize`) sesuai dimensi target + rotasi `androidx.exifinterface.media.ExifInterface` agar foto besar tidak memicu OOM.
- Berbagi PNG (`KartuSharer`): menulis `cacheDir/share/kartu_<sessionId>.png` (nama file disanitasi, berkas lama di `share/` dihapus setiap ekspor), dibagikan lewat `FileProvider` (`${applicationId}.fileprovider`, `<cache-path name="share" path="share/" />` di `res/xml/file_paths.xml`) dengan `Intent.ACTION_SEND` (`image/png`, `EXTRA_STREAM`, `FLAG_GRANT_READ_URI_PERMISSION`) via `Intent.createChooser`.
- Navigasi: `StubRoute.Kartu` diganti rute `Kartu(sessionId)` dari `HistoryDetailScreen` ("Buat Kartu Bagikan"). Pintu lainnya ada di Beranda.

### Fase 7: Polish & Panduan Pemula

- Gerbang Plus release (7A): `PlusRepository(keepTokenOnFreeAccount = BuildConfig.DEBUG)`. Release mencabut token Ed25519 tersimpan bila akun yang login bukan Plus (seperti `syncAccountPlus` Flutter); token tamu tetap. Debug mempertahankannya agar gerbang klien bisa diuji.
- Fallback WebGL (7A): `new maplibregl.Map` dibungkus `try/catch` di kedua HTML MapLibre. Bila gagal, bridge mengirim `{type: "webglUnavailable"}` dan layar menampilkan teks fallback (Trail3D ditambah tombol "Peta 2D").
- Panduan Pemula (7B): `BeginnerGuideData.kt` + `FieldSketch.kt` port 1:1 (3 bab, 9 topik, langkah tenda per jenis × ukuran). `PanduanPemulaRoute(topicId)` merender `BeginnerGuideScreen` (chip bab, topik Open Canvas, `IllustratedStepDeck`, pil pilihan tenda). Tidak ada lagi rute stub; `ui/BackTopBar.kt` berisi `BackTopBar`.
- Aset panduan (7B): 101 sketsa WebP di `assets/guides/` (40 Panduan, 24 `surv_*`, 37 `p3k_*`) dihasilkan `tools/compress-guides.py` (Pillow lokal, lebar maks 960 px, q70; hasil di-commit, tanpa dependensi build). Jalankan ulang skrip lalu `node tools/sync-first-aid.mjs` bila sketsa Flutter berubah. `BeginnerGuideDataTest` menjaga tiap berkas < 150 KB dan tanpa aset yatim. `ui/components/AssetImage` men-decode aset dengan downsample.
- Unread persisten (7C): penanda baca komunitas disimpan di `AccountPrefs` `chat_read_marks_<userId>` (JSON `encodeReadMarks`), dipangkas ke komunitas yang diikuti, dan dihapus beserta `CommunityRepository.clearForAccountChange()` saat akun keluar/berganti. `readCursor(roomId)` = penanda lokal atau kursor server yang lebih baru.
- Badge navbar (7C): `NavBarItem.badge` menggambar titik `notificationBadge` di tab Sosial dari `CommunityList.hasAnyUnread` (`ui/ShellViewModel`), disegarkan lewat `LifecycleStartEffect(userId)`. Fitur native; Flutter tidak punya badge navbar.
- Ruang chat (7C): pil "N pesan belum dibaca" dari `computeUnreadMarker` (port Dart) dengan kursor yang diambil sebelum `markRead`; `markRead` ditunda sampai posisi awal selesai; pil hilang saat mengirim pesan. Token `@username` disorot (`mentionRanges`) dengan warna `mentionOutgoing`/`mentionIncoming` di `ChatRoomColors`.

### Fase 8: Polish UI (Prism)

- Tema (8A): `hiqeoColorScheme(colors)` mengisi seluruh peran M3 dari token Hiqeo; ripple alfa 0,08; splash `Theme.Hiqeo.Launch`; latar per rute `backgroundPageFor`. Ikon Lucide (`ic_lucide_*.xml`, 129 ikon) dihasilkan `tools/sync-lucide-icons.mjs` dari nama `LucideIcons.<nama>` di `../app/lib` (paket `lucide-static` diunduh manual ke folder sementara; tidak ada dependensi build). Ikon baru hanya lewat skrip itu.
- Komponen bersama (8B, `ui/components/`): `HiqeoButton`/`HiqeoButtonPair`/`HiqeoIconButton`, `HiqeoTabHeader`/`HiqeoTabColumn`/`hiqeoContentWidth`, `TelemetrySurface` (berbingkai atau Open Canvas) + `OpenCanvasDivider`, `GradientCard` + `MeshPalette` (22 palet) + `MeshInk`, `DotMatrixText`, `HiqeoStateView`, `SegmentedSelector`, `HiqeoChip`, `HiqeoSearchField`, `HiqeoSwitch`, `MenuRow`, `HiqeoSheet`, `HiqeoDialog`, `SnackbarEffect` (satu `HiqeoSnackbarHost` di `HiqeoNavHost`), `HiqeoLogo`, `HiqeoLoading`. Layar baru memakai komponen ini, bukan `AlertDialog`/`TextButton`/`OutlinedButton`/`FilterChip` M3.
- Tab utama (8C): Beranda baru (`BerandaScreen` + `BerandaViewModel` hanya-baca, `greetingForHour`), Profil, Peta, Lacak, dan Sosial memakai `HiqeoTabColumn`; Peringkat jadi bagian daftar Sosial (`leaderboardItems`).
- Alur inti (8D): Siap Naik, Lacak Live, Detail Gunung, Peta Jalur/3D (`MapTopBar`, `GlassTier.OverMap`), SOS, P3K, Kontak Darurat, overlay SOS sekitar. `SlideToConfirm` memakai `systemGestureExclusion`, ketuk = dialog konfirmasi yang sama dengan TalkBack, dan haptik sekali di ambang 0,85.
- Layar sekunder (8E): Riwayat, detail riwayat + segmen, Pencapaian, Kartu, Paywall, Akun + onboarding, Pengaturan, Notifikasi, Teman, Profil publik, ruang chat, Panduan Pemula, Strava, Cuaca. Pesan ViewModel tampil lewat snackbar. Form memakai label terlihat, `KeyboardOptions`, dan inset IME lewat `safeDrawingPadding`/sheet.
- ViewModel tidak diubah selama Fase 8 (K16), kecuali `BerandaViewModel` baru. Tanpa dependensi baru dan tanpa `ui-test` Compose: tes UI berupa fungsi murni (`HiqeoButtonTest`, `MeshPaletteContrastTest`, `DotMatrixGlyphTest`, `LucideIconsTest`, `HiqeoColorSchemeTest`, `GreetingTest`).

### Paritas Flutter: Beranda & sub-halaman

Acuan: screenshot HP pengguna (360 × 800 dp, skala teks 0,9) dan `../app/lib`. Bagian ini mengganti keputusan Fase 8 K2 (mesh), K5 (selector), K6 (switch), dan K12 (isi Beranda).

- Tipografi (`HiqeoTypography.kt`), berlaku di semua layar:
  - `letterSpacing` yang kosong di Flutter diisi geometri Material 3 (bodyMedium 0,25; bodySmall 0,4; bodyLarge/labelMedium 0,5; titleMedium 0,15; titleSmall/labelLarge 0,1). `TextStyle(fontSize: …)` polos Flutter = `hiqeoText(size)`.
  - Tinggi baris memakai `em`, sehingga `copy(fontSize = …)` ikut mengubahnya, dan `LineHeightStyle.Trim.None`.
  - `FlutterTextMotion` (`TextMotion.Animated`) menempatkan glif di posisi pecahan piksel; tanpanya teks menyempit 3-6% di layar 320 dpi. `TextStyle(...)` mentah wajib memakainya.
- `Modifier.insetBorder` = border `Container` Flutter (ikut mendorong isi). `Modifier.border` hanya untuk padanan `DecoratedBox`.
- Kaca (`LiquidGlassSurface`): alfa isian mengikuti hasil ukur screenshot (gelap 0,026; terang 0,048), bukan angka di kode Flutter. Jendela dialog tidak punya blur, jadi `HiqeoDialog` beralas `surface` pekat.
- Komponen khas di `ui/components/`: `MeshShader` (AGSL di API 33+, bitmap CPU dengan rumus sama di API 26-32), `Gooey` (selector dan switch), `AvatarBorder`, `SwipeToStartSlider`, `RadialTicks`, `Piko`, `OfficialBadge`, `GlassSheetHost` (sheet di dalam layar agar blur bekerja dan navbar tetap di atasnya), `HiqeoOutlinedField`, `insetBorder`/`TwoColumnRow`/`MetricCell` di `TelemetrySurface.kt`; `NavBarMorph` di `ui/nav/`; `HexagonBadge` di `feature/achievements/ui/`; `IllustratedStepDeck` di `feature/guides/ui/StepDeck.kt` (dipakai Panduan Pemula dan P3K).
- Ikon `Icons.*_rounded` Flutter tersedia sebagai `ic_material_*.xml`.
- `feature/preparation/`: `PackingList`, `HikingPlanEstimate`, `PreparationStore`, dan `PreparationViewModel` (gunung terpilih, perlengkapan, mulai pendakian, ringkasan cuaca/estimasi). Prakiraan per pos ada di `feature/weather/domain/RouteWeatherPosts.kt`.
- Rute: `CuacaRute`, `EstimasiRute`, `PaywallRoute(requireFullSocial)`. `P3kDetail` dihapus; topik P3K terbuka di tempat.

### Paritas Flutter: Peta & sub-halaman

Berkas ada di `feature/map/ui/`. ViewModel hanya membaca katalog, GPX, cuaca, dan estimasi yang sudah ada; `domain/`, `data/`, dan Room tidak berubah.

- Peta Gunung (`MountainListScreen`): daftar Open Canvas, chip provinsi besar (`HiqeoChip(large = true)`), status Offline/Terkunci/persen/Gagal per baris, pita offline dari `Context.internetAvailability()`.
- Detail Gunung (`MountainDetailScreen`): hero, pratinjau Mapbox (`TrailPreviewMap`, `textureView = true` agar sudut bulat ikut memotong), baris unduhan, ringkasan Cuaca/Estimasi (`RouteGlanceSheets`; ringkasan terbuka untuk semua, halaman penuh lewat gerbang Plus), dan INFORMASI JALUR (`TrailGuideSection`, logika murni di `TrailGuideText.kt`). Data panduan yang kosong ditulis "Belum ada data", bukan ditebak.
- Peta Jalur (`TrailMapScreen` + `TrailMapViewModel`): kontrol dan panel memakai `MapGlass` dengan `MapOverlayTheme` (selalu palet gelap, tanpa blur). Satu panel tampil dengan prioritas petunjuk, kompas, HUD, lalu pratinjau. Kamera dan atribusi Mapbox mengikuti tinggi panel.
- 3D memakai terrain Mapbox di peta yang sama (DEM sudah termasuk paket offline). Rute `PetaJalur3D` (WebView MapLibre) tinggal cadangan saat token Mapbox kosong.
- Mode turun dari Peta Jalur hidup di `TrailMapViewModel`, tidak direkam, dan berhenti saat layar ditutup. Teks peringatan garis lurus tetap dari `StraightLineGuidanceTexts`.
- `computeNextPostProgress` mode turun menerima rute `TrackRoute.reversed()` dan tidak membalik jarak pos lagi. Elevasi basecamp pada cuaca per pos diambil dari titik awal GPX.
- Sheet kaca tema terang memakai isian 0,84 (Flutter 0,60) agar teks sekunder di atas tirai ≥ 4,5:1.

### Paritas Flutter: Tracking & sub-halaman

Tanpa endpoint, tabel, atau dependensi baru; `TrackingController`, `TrackingService`, checkpoint, dan sinkronisasi tidak berubah.

- Hub Lacak (`feature/tracking/ui/LacakHomeScreen.kt`): dua kartu mode, pintasan Analitik dan Rekap (ikon gembok bila tanpa paket penuh). Riwayat dibuka dari Profil. Memilih mode lain saat sesi berjalan hanya memunculkan pesan; sesi tidak diganti.
- Live (`LiveTrackingScreen.kt`, `LiveGauges.kt`): rute `LacakLive(prepareJogging)`. `prepareJogging = true` membuka layar siap jogging; hub memanggil `controller.reset()` dulu agar hasil sesi sebelumnya tidak menutup layar. Skala gauge murni ada di `domain/TrackingGaugeScale.kt`.
- Gerbang Analitik dan Rekap: `PlusAccess.hasFullPlanIncludingGrace` (Mahasiswa/Tahunan, termasuk tenggang; Starter tidak). Yang tidak berhak melihat `PlusLockedPage`.
- Sumber data: sesi selesai yang lolos `isMeaningfulCompletedSession` di HP ini. Titik GPS dimuat hanya untuk sesi dalam rentang/tahun yang tampil. Belum ada penyimpanan data tubuh, jadi langkah dan kalori memakai 170 cm / 65 kg.
- Analitik Lanjutan (`feature/analytics/`): `HikeAnalytics.build` + `SportScienceReport.build` (port Dart), grafik Canvas di `AnalyticsCharts.kt`. Susunan, warna, dan jarak mengikuti Flutter, kecuali blok "Catatan modul" yang dihapus karena catatannya sudah ada di lembar bawah: grafik memakai token `analytics.zone*` dan `highRisk`. `HiqeoColors.chart` tinggal untuk Rekap dan perbandingan segmen. Beda dari Flutter: ACWR butuh beban di tiga minggu sebelumnya; tanpa itu rasionya selalu tepat 4 dan memicu peringatan cedera palsu.
- Rekap Tahunan (`feature/recap/`): hanya angka dan aturan akses yang berasal dari Flutter; tampilannya baru dan tidak mengikuti Flutter. Tahun digambar sebagai punggungan (`render/RecapRidge.kt`), satu puncak per minggu aktif, dipakai layar dan poster. Setiap bab hanya tampil bila datanya ada.
- Poster 9:16 (`render/RecapPoster.kt`): pratinjau adalah bitmap yang dibagikan lewat `KartuSharer`. "Sembunyikan lokasi" menghapus nama tempat dan bentuk rute. Tes piksel butuh `@GraphicsMode(NATIVE)`.
- Video 9:16 dari hari terberat: lihat Batch 6 audit UI.

### Paritas Flutter: Sosial & sub-halaman

Tanpa endpoint, tabel, atau dependensi baru. Berkas ada di `feature/social/ui/`.

- Tab Sosial (`SocialScreen.kt`): judul dan `GooeySelector` (Jejak/Komunitas/Peringkat, titik unread lewat `dot`) tetap di atas, isi bergulir di bawahnya. Tombol Teman dan Notifikasi tidak ada di sini (Teman dari Profil, Notifikasi dari Beranda). Gerbang Plus lewat sheet Piko di `GlassSheetHost`.
- Ruang chat: `CommunityChatScreen.kt` (susunan, posisi gulir, sheet, dialog), `ChatRoomChrome.kt` (`ChatRoomColors`, header kaca, dropdown, pil tanggal/unread, toast), `ChatBubbles.kt`, `ChatComposer.kt`, `ChatSheets.kt`, `ChatMedia.kt`. Daftar mengalir di belakang header dan composer; `ChatSlot` (`domain/ChatTimeline.kt`) menentukan klaster, sudut gelembung, dan pemisah hari.
- Dua sumber blur: `roomHaze` (daftar) untuk header dan composer, `screenHaze` (seluruh ruang) untuk dropdown.
- Rute `KomunitasInfo` dihapus. Info komunitas adalah sheet tanpa daftar anggota, sama seperti Flutter; anggota tetap dimuat untuk nama, bingkai avatar, dan panel sebutan.
- Border `LiquidGlassSurface` tidak mendorong isi, jadi padding memakai angka Flutter apa adanya. `Container(border)` Flutter mendorong isi: tambahkan lebar border ke padding.
- `HiqeoDialog` + `HiqeoOutlinedField` = `AlertDialog` + `TextField` bergaris Flutter. `ReportDialog.onSubmit` mengembalikan `Boolean`; dialog tertutup hanya bila laporan terkirim.
- Media: `ChatMediaViewer` dan `ChatMediaPreview` digambar di dalam layar chat (bukan `Dialog`) agar kaca header punya blur. Satu ExoPlayer dibuat saat video diputar, bukan per pesan. `TextureView` harus terpasang sebelum rasio video diketahui: tanpa permukaan, ExoPlayer tidak pernah melaporkan ukuran. Pratinjau foto mematikan cache memori Coil karena URI kamera selalu sama.
- `ChatMediaSharer`: unduh ke `cacheDir/share/` lewat `@BareHttpClient`. "Simpan ke galeri" hanya di API 29+ (tanpa izin penyimpanan), lewat `core/media/GallerySaver.kt` yang dipakai bersama editor kartu.
- Beda yang disengaja: kamera sistem menggantikan kamera di dalam aplikasi Flutter (tombol kamera membuka sheet foto/video/galeri), status "Mengirim…/Gagal terkirim" + Ulangi/Buang, "Versi offline" menggantikan jumlah anggota di header saat pesan dari cache, dan petunjuk privasi leaderboard.

### Paritas Flutter: Profil & sub-halaman

Tanpa endpoint, tabel, atau dependensi baru.

- Profil (`ProfileScreens.kt`): identitas di tengah, tiga kartu mesh, tombol Edit Profil dan Daftar Teman, satu baris ritme dan lencana, lalu tab Jejak dan Riwayat (lihat "Jejak dan Profil baru"). Ringkasan dan ritme dihitung ulang saat akun berganti atau keluar, karena sesi disaring menurut pemiliknya.
- Akun (`feature/auth/`): `AccountScreen.kt` (susunan), `AccountSheets.kt` (nama, username, sumber foto lewat `GlassSheetHost`), `AccountViewModel.kt`, `BirthDateDialog.kt` (kalender M3 berbahasa Indonesia; kepadatannya dikecilkan supaya tetap berjarak 16 dp di layar 360 dp).
- Foto profil dan media chat memakai kerangka penampil yang sama (`ui/components/MediaViewer.kt`).
- Riwayat: daftar di `HistoryScreens.kt` (`HistoryTab`, isi tab Riwayat di Profil; `SessionRow` tanpa gambar rute seperti Flutter), detail di `HistoryDetailScreen.kt` dan `SessionReportSections.kt`. Hitungannya murni di `history/domain/`: `RouteReplay` (posisi putar ulang menurut jarak, bukan indeks titik) dan `SessionReport` (port `SessionSportScienceReport`).
- Peta detail riwayat 232 dp dikendalikan native lewat `showHistoryRoute(from, to, withHead)` di `history_map.html`. Rute digambar pada `style.load`, bukan `load`: tanpa sinyal ubin gagal dimuat dan `load` tidak pernah datang. Satu jari menggulir halaman, dua jari menggeser peta.
- `scaleDownToWidth()` (`DotMatrixText.kt`) melaporkan tinggi intrinsik yang sudah diperkecil; tanpa itu label di bawah angka hilang di dalam baris `IntrinsicSize.Min`.
- Angka desimal `DotMatrixText` memakai koma. Tepi isi sub-halaman 16 dp (sejajar tombol kembali), tab utama 20 dp.
- Baris yang memuat `Avatar` berbingkai Plus jangan di-`clip`: bingkainya melebar melewati tepi baris.

### Keselamatan (Batch 1 audit UI)

Status dan daftar uji HP ada di `docs/audit-ui-tersisa.md`. Tanpa endpoint, tabel, atau dependensi baru.

- Back di layar SOS (tombol sistem dan bilah atas) lewat `sosBackAction(phase)`. Hitung mundur dan SOS aktif selalu meminta konfirmasi; tombol utama, ketuk luar, dan Back pada dialog mempertahankan SOS. Hitung mundur tetap berjalan di balik dialog.
- `SosViewModel.stopSos()` adalah satu-satunya pintu untuk berhenti; tahap dibaca saat dipanggil. `leaveWhenIdle` sengaja tidak memakai `rememberSaveable`.
- Status SOS dari `sosDelivery` dan `sosDeliverySteps` (`SosMessages.kt`): "Terkirim" hanya bila server menerima, dan tangga status selalu empat baris agar layar tidak bergeser.
- Telepon 112/115 di layar SOS adalah ketuk biasa karena dialer masih meminta pengguna menekan panggil. `SlideToConfirm` hanya dipakai untuk mengirim SOS.
- Koordinat ditampilkan 5 desimal (`CoordinateBox`), sama dengan teks yang disalin. Merah darurat memakai `SOS_RED` di kedua tema, bukan `warning`.
- `NearbySosOverlay` adalah jendela `Dialog` yang tidak tertutup oleh ketuk luar. Jaraknya dihitung dari posisi HP ini bila ada.
- `openWhatsapp` tidak punya cadangan `wa.me`; bila gagal, pengguna diarahkan ke SMS.

### Kesan pertama dan jalan buntu (Batch 2 audit UI)

Status dan daftar uji HP ada di `docs/audit-ui-tersisa.md`. Tanpa tabel atau dependensi baru.

- Lengkapi Profil memakai `usernameChecks` (`feature/auth/UsernameCheck.kt`): aturan lokal seketika, lalu `GET /v1/profiles/username-availability` setelah 450 ms. Simpan tidak menunggu pemeriksaan ini, karena `POST /v1/profiles/register` memeriksa ulang. `reason` dari server ditampilkan apa adanya.
- `Piko` digambar di Canvas dengan tujuh ekspresi (`PikoExpression`), sama seperti Flutter; tidak ada berkas aset Piko.
- Peta gagal dimuat: `mapIssue` memilih pesannya. Bila gaya Mapbox gagal atau tidak selesai dalam 15 detik, `loadBlankStyle` memasang bidang polos supaya jalur, pos, dan posisi tetap tergambar. Huruf label peta digambar HP (`ALL_GLYPHS_RASTERIZED_LOCALLY`); tanpa itu ubin menunggu huruf yang gagal diunduh dan titik pos ikut hilang.
- Izin rekam lewat `rememberTrackingPermissionRequest(onReady)`; dialognya dipilih `recordingDialog`. Jangan menambah snackbar izin sendiri di pemanggil.
- `NotificationPrompt` menawarkan notifikasi sekali setelah masuk akun, hanya di tab utama. `MainActivity` tidak lagi meminta izin saat dibuka.
- `LiveRestore` (`ui/ShellViewModel.kt`) membuka Lacak Live sekali per peluncuran bila sesi masih berjalan, dan hanya dari tab utama.
- Pesan "butuh Plus" atau "masuk dulu" wajib punya tombol: `PlusNotice(actionLabel, onAction)` atau `HiqeoStateView(actionLabel, onAction)`.

### Penyeragaman komponen (Batch 3 audit UI)

Status dan daftar uji HP ada di `docs/audit-ui-tersisa.md`. Tanpa endpoint, tabel, atau dependensi baru.

- Sheet hanya lewat `GlassSheetHost`; `ModalBottomSheet` tidak dipakai. `HiqeoSheet` adalah isi berjudul di dalamnya: gagang dan judul tetap, isi bergulir. Jangan menaruh daftar bergulir lain di dalamnya.
- Dialog hanya lewat `HiqeoDialog` (tombol bertumpuk 52 dp, hanya isi yang bergulir). Aksi hapus memakai `destructive = true`; pilihan kedua yang berbahaya memakai `secondaryDestructive = true`.
- `SnackbarEffect(message, onShown)` mengosongkan pesan tepat saat tampil (`showEach`). Pemuatan otomatis yang gagal jangan mengisi pesan berulang; lihat `SocialViewModel.refresh(manual)`.
- Pemuatan memakai `HiqeoLoading`, bukan kerangka kartu (lihat "Beranda, pemuatan, dan identitas").
- Tarik-untuk-segarkan memakai `HiqeoPullToRefresh`. `LeaderboardUiState.refreshing` hanya menyala untuk muat ulang kategori yang sedang tampil.
- Teks paling kecil 11 sp; `minFontSize` di bawah itu hanya batas penyusutan otomatis. Baris yang bisa diketuk minimal 48 dp.
- Tes yang merender layar beranimasi tanpa akhir wajib memakai `ShadowChoreographer.setPaused(true)` + `setFrameDelay`; tanpa itu Looper Robolectric berputar selamanya.

### Polish layar sekunder (Batch 4 audit UI)

Status dan daftar uji HP ada di `docs/audit-ui-tersisa.md`. Tanpa endpoint, tabel, atau dependensi baru.

- Kartu cuaca Beranda memakai `homeWeatherPages` (`feature/home/domain/HomeCards.kt`): gunung yang direncanakan dulu, maksimal 5 halaman, berganti sendiri tanpa titik penanda. Berhenti saat tab tersembunyi atau TalkBack aktif, dan berganti tanpa animasi saat gerak dikurangi. Jangan mengisi angka cuaca sebelum prakiraan asli ada.
- Header Beranda hanya memuat tombol notifikasi. SOS dibuka dari "Fitur Lainnya".
- Daftar gunung disaring lewat `List<MountainPack>.matching` dan `ProvinceChips`, dipakai tab Peta dan `MountainPicker`.
- Profil publik membedakan `PublicProfileError.NotFound` dan `Unreachable`. Muat ulang yang gagal mempertahankan profil yang sudah tampil.
- `FRIEND_AWAITS_ME` adalah satu-satunya teks status pertemanan yang bisa diketuk (membuka Teman), di profil publik dan sheet pengirim chat. Status lain di profil publik berupa ikon di kanan atas (`friendIcon`).
- Foto layar penuh memakai `ViewerPhoto`, yang sudah punya "Coba lagi".
- Haptik dipasang di komponen bersama: `HiqeoButton`, `HiqeoPillButton`, `MapCircleButton`, `MapPill`, `MapFloatingPill`, dan navbar. Jangan menambah getaran lagi di pemanggilnya.
- `GET /v1/leaderboard` tidak mengirim peringkat pemanggil, jadi peringkat sendiri di luar 100 besar tidak bisa ditampilkan tanpa mengubah backend.

### Kartu dan berbagi (Batch 5 audit UI)

Status, preset yang ditunda, dan daftar uji HP ada di `docs/audit-ui-tersisa.md`. Tanpa endpoint, tabel, dependensi, atau izin baru.

- Satu rute `Kartu(sessionId, badgeId)`: sesi, lencana, atau streak bila keduanya null. Ketiganya adalah `KartuSubject` dan memakai editor serta mesin gambar yang sama.
- Kartu selalu tiga lapis: foto, latar (`CardLayer.Base`: tirai, kertas, atau warna polos), lalu statistik (`CardLayer.Stats`). `render(only = …)` menghasilkan satu lapis untuk pratinjau. Posisi foto (`PhotoFrame`) dan statistik (`StatsFrame`) digambar GPU di pratinjau dan dihitung dengan rumus yang sama saat ekspor.
- Preset hanya menggambar statistik. Latarnya didaftarkan di `drawBase`; bila ditaruh di preset, latar ikut bergeser bersama statistik. Area foto yang bukan seluruh kartu didaftarkan di `photoWindow`.
- Gestur di pratinjau mengikuti alat yang terbuka: alat Foto menggerakkan foto, alat lain menggerakkan statistik. Ketuk dua kali mengembalikan lapis itu ke posisi awal.
- Preset adalah ekstensi `CardCanvas` dengan ukuran pecahan `u` (sisi pendek), `w`, dan `h`, sehingga berlaku di semua rasio. Teks terkecil 0,03 × `u`. Preset baru: entri `KartuPreset`, satu fungsi gambar, serta satu baris di `drawHike` dan `drawBase`.
- Data yang tidak ada dikosongkan, tidak dikarang: tanpa titik GPS tidak ada rute, tanpa ketinggian tidak ada profil. Pengecualian hanya lubang siluet gunung di `PeakWindow`, yang tanpa data menjadi hiasan tanpa angka.
- `KartuStyle`: null berarti bawaan preset, teks kosong berarti tanpa teks. Warna pilihan pengguna tidak diubah; hanya warna bawaan yang menyesuaikan latar. Ganti preset melepas warna teks dan aksen.
- Thumbnail (288 px) hanya digambar saat alat Preset terbuka, satu per satu, dan lapis besar digambar serial lewat `collectLatest`. Jangan menggambar ukuran penuh untuk daftar.
- Simpan: `MediaStore` di API 29+, pemilih dokumen sistem (`CreateDocument`) di API 26-28. `WRITE_EXTERNAL_STORAGE` tidak dipakai.
- Layar editor selalu gelap di kedua tema dan memakai `LightStatusBarIcons` (`ui/components/StatusBarIcons.kt`).

### Fitur Plus dan Riwayat (Batch 6 audit UI)

Rencana dan keputusan K1 sampai K14 ada di `docs/batch-6-rencana.md`; status dan daftar uji HP di `docs/audit-ui-tersisa.md`. 6A, 6B, dan 6C selesai di kode. Room tetap v4.

- Kelola Langganan (`KelolaLanggananRoute`): kartu status dari `subscriptionHero`, riwayat dari `subscriptionEntries`. Status riwayat dihitung dari tanggal, karena kolom `status` di server bisa basi. Tanggal mulai dibaca dari profil, bukan `PlusAccess.issuedAt`.
- Tautan Google Play hanya ada di Kelola Langganan. Sakelar cadangan cloud hanya ada di Pengaturan, dibuka lewat `PengaturanRoute(openBackup = true)`.
- Paket Pelajar ditahan `needsStudentProof` di setiap tombol beli Paywall. Server belum memeriksanya; tambahkan di server sebelum Play Billing dipasang.
- Verifikasi Pelajar (`VerifikasiPelajarRoute`): `StudentUiState.status` null berarti belum diketahui, dan form tidak boleh tampil. Server tidak mencegah pengajuan ganda, jadi kegagalan jaringan saat mengirim selalu memuat ulang status dulu.
- Tahap OTP disimpan di `SavedStateHandle`. Data pengajuan tidak di-cache (nama dan nomor induk).
- Dokumen kartu hanya di memori: foto di-encode ulang tanpa EXIF, PDF dikirim apa adanya. Unggahnya lewat `R2Uploader.uploadPrivate`, yang mengembalikan `objectKey` dan bukan URL.
- Paywall, Kelola, dan Verifikasi saling membuka. Pakai `openPlans` di `HiqeoNavHost` supaya tumpukan layar tidak berputar.
- Peta Riwayat (`PetaRiwayat(sessionId, userId?)`): tanpa `userId` membaca Room, dengan `userId` membaca server. Peta kecil di Detail Riwayat tetap WebView.
- Gaya peta layar penuh dimuat lewat `rememberMapStyle` (`feature/map/ui/MapStyle.kt`): bidang polos setelah 15 detik atau gagal, dan coba ulang saat internet kembali. Dipakai Peta Jalur dan Peta Riwayat; jangan menyalinnya ke layar lain. Atribusi dan ikon status bar lewat `MapOrnaments`.
- Garis putar ulang memakai `line-trim-offset` (butuh `lineMetrics`), jadi GeoJSON tidak dikirim ulang setiap frame. `ReplayState` dan `RunReplay` dipakai bersama Detail Riwayat.
- Rute orang lain dipotong di server (`backend/src/utils/routePrivacy.ts`), tidak pernah di aplikasi. Rute `trimmed` tidak menampilkan titik awal/akhir, kilometer, atau jam. Rute Strava hanya untuk pemiliknya.
- Video Rekap: `RecapVideoScene.draw` menggambar satu frame utuh dan selalu pekat, karena Media3 mengalikan alfa `CanvasOverlay` dua kali. API `@UnstableApi` Transformer hanya ada di `feature/recap/data/RecapVideoExporter.kt`.
- `MapSnapshotOptions.size` memakai piksel gambar, bukan titik logis; salah satuan membuat rute tidak sejajar dengan peta. `RouteCamera` menghitung kamera dan posisi titik dengan rumus yang sama.
- Atribusi peta di video digambar `drawAttribution`, dan 80 px terbawah bingkai peta harus tetap kosong untuknya dan untuk logo Mapbox.
- `KartuSharer.newFile` dan `exportPng` membersihkan `cacheDir/share/`. Jangan memanggilnya selama ekspor video berjalan.

### Perbaikan dari uji perangkat fisik (Desember 2026)

Status dan daftar uji HP ada di `docs/audit-ui-tersisa.md` (Batch 7). Tanpa endpoint, tabel, atau dependensi baru. Izin baru: `FOREGROUND_SERVICE_DATA_SYNC`.

Login:

- Google memakai `GetSignInWithGoogleOption` (alur tombol), bukan One Tap. `GoogleCredentialClient.idToken` selalu mengembalikan token atau melempar `ApiException`; tidak ada jalur `null`. Play Services memakai tipe "dibatalkan" juga untuk akun yang ditolak (misalnya `[16]`), jadi hanya pembatalan tanpa kode yang dianggap batal oleh pengguna.
- `AuthRepository.openSession` menukar token di `NonCancellable` dan mengambil profil bila server tidak mengirimnya. Akun lama baru dilepas setelah akun baru diterima (`switchGoogleAccount`).
- `TokenStore`: sesi berlaku di memori dulu, lalu disimpan. Kegagalan Keystore atau disk menjadi `SESSION_NOT_SAVED`. Perubahan dari refresh atau profil wajib lewat `replaceBlocking`, supaya respons akun lama tidak menimpa akun baru.
- Sesi hanya dihapus bila server menolak refresh token. Kegagalan jaringan tidak mengeluarkan akun.
- Galat akun tampil lewat satu `SnackbarEffect` di `HiqeoNavHost` untuk semua layar (kecuali Lengkapi Profil). Jangan menambah snackbar galat akun di layar lain. `AuthUiState.offerBrowser` menampilkan "Masuk lewat browser".

Tab utama:

- Kelima tab hidup di `ui/TabHost.kt`, di bawah `NavHost`. Rute tab di `NavHost` kosong dan hanya meneruskan transisinya lewat `TabFade`. Tab yang pernah dibuka tetap tersusun; saat tersembunyi ia tidak diukur, tidak digambar, dan siklus hidupnya CREATED. ViewModel tab milik Activity. Tab terpilih berganti satu frame sebelum `TabFade` terpasang, jadi `TabFades.alpha` harus 0 sampai saat itu; `BackTransitionTest` memeriksa pikselnya per frame.
- Jendela (`Dialog`) dan animasi tanpa akhir di layar tab wajib memeriksa `LocalTabActive`; `HiqeoDialog`, `MediaViewer`, dan `ambientMotion()` sudah melakukannya. Flow cukup memakai `collectAsStateWithLifecycle`.
- `AchievementSyncer.recomputeIfStale()` dipakai saat membuka tab; `recompute()` memuat titik GPS semua sesi.
- Nilai kolom teks harus berasal dari state yang berubah seketika (`MountainListViewModel.query`), bukan dari hasil `combine`. Nilai yang terlambat membuat huruf hilang saat mengetik cepat.
- Tes yang butuh penyusunan ulang Compose memakai `Recomposer` sendiri seperti `TabHostTest`. Recomposer bawaan hanya bekerja di tes Compose pertama dalam satu JVM.

Mode ringan (`VisualEffectPolicy.light`):

- Aktif di perangkat lemah (`isLowRamDevice`, sampai 4 inti, RAM di bawah 4 GiB, atau di bawah API 29), baterai kritis, atau Penghemat Baterai. Kebijakan dibaca ulang saat aplikasi tampil dan saat Penghemat Baterai berubah.
- Yang dimatikan: blur kaca, ayunan latar, animasi hias, gooey, bayangan kedua, dan mesh AGSL (diganti bitmap yang di-cache). Susunan, warna, dan mesh tetap sama.
- Efek mahal baru wajib memeriksa sifat turunannya (`glassBlur`, `ambientMotion`, `layeredShadows`, `meshShader`, `backgroundDrift`), bukan `deviceTier` langsung. Sumber blur memakai `Modifier.glassSource`, bukan `hazeSource`.
- Tanpa blur, kaca memakai `glassFillFallback` yang hampir pekat, supaya teks di belakangnya tidak terbaca tembus.

Peta offline:

- Unduhan milik `OfflineMapWorker` (WorkManager, foreground service `dataSync`), satu pekerjaan unik per jalur. GPX diunduh lebih dulu, lalu ubin jalur itu saja. Status dan kemajuan dibaca dari WorkManager lewat `offlineStates`, bukan disimpan di ViewModel.
- `OfflineManager` Mapbox hanya boleh dipanggil dari main thread. Dari thread lain callback-nya tidak pernah datang dan tidak ada galat. Semua panggilannya ada di `MapboxOfflineMapStore`.
- Setelah sambungan putus sesaat, Mapbox bisa diam selamanya. Worker membatalkan dan mengulang bila selama 3 menit tidak ada kemajuan dan hampir tidak ada data masuk (`failWhenStalled`); ubin yang sudah masuk tidak diunduh ulang.
- Ukuran dan persen hanya dari Mapbox (`OfflineMapStore.estimate`), dihitung per byte. Jangan menampilkan `OfflineMapSizeEstimator`: hasilnya 9 MB untuk unduhan 110 MB. Jalur di gunung yang sama berbagi paket ubin, jadi sisa unduhan jalur lain dihitung ulang setelah satu jalur selesai atau dihapus.
- Tipe `dataSync` harus dideklarasikan di Play Console sebelum rilis.

### Jejak dan Profil baru (Desember 2026)

Rencana dan keputusan K1 sampai K16 ada di `docs/rencana-jejak-profil.md`; daftar uji HP di `docs/audit-ui-tersisa.md` (Batch 9). Tanpa dependensi atau izin baru. Room tetap v4.

Urutan pemasangan: migrasi `0027_jejak_privacy_comments_and_blocks.sql`, lalu backend, lalu aplikasi. Login dan `/v1/profiles/me` membaca kolom `jejak_visibility`, jadi backend baru tanpa migrasi membuat login gagal. Aplikasi baru dengan backend lama tetap jalan: `ApiException.isRouteMissing` mengenali endpoint yang belum ada, dan `ProfileDto.jejakVisibility` null menyembunyikan setelannya.

- Riwayat tidak punya layar sendiri dan hanya dibuka dari tab Riwayat di Profil.
- Akses yang dulu ada di menu Profil: Hiqeo Plus lewat lencana paket di Profil dan Pengaturan; Kontak Darurat lewat Beranda, SOS, dan Pengaturan; Kartu Pendakian lewat Beranda dan Detail Riwayat; akun lewat Edit Profil.
- `CollapsingPager` (`ui/components/`): kepala yang terlipat, tab tetap, dan satu halaman geser per tab. Setiap halaman wajib memakai `LazyListState` yang diberikan. Dipakai Profil dan Profil publik.
- `JejakList` memegang satu daftar Jejak (linimasa, milik sendiri, atau milik orang lain) dan mendengarkan `JejakRepository.changes`, jadi suka, hapus, komentar, dan blokir di satu layar langsung terlihat di layar lain. Pemuatan ulang otomatis hanya bila isinya lebih tua dari 5 menit.
- Daftar hanya menampilkan foto pertama. Geseran foto di dalam daftar akan berebut dengan geseran antar-tab; sisanya dibuka di `PhotoPagerViewer`.
- Membuat Jejak: sesi dikirim ke server dulu, karena server menolak sesi yang tidak dikenalnya. Jawaban yang hilang diperiksa lewat daftar milik sendiri sebelum mengirim ulang (`wasPosted`); komentar memakai cara yang sama (`arrived`). Foto yang sudah terunggah tidak diulang. Draf ada di `SavedStateHandle`.
- Sesi impor Strava tidak bisa dibagikan ke Jejak (`isShareableToJejak`), dan server menolaknya juga. Peta rute tidak ikut dibagikan.
- Foto butuh Plus aktif; cerita dan sesi tidak.
- Komentar: penulisnya bisa menghapus, pemilik Jejak bisa menyembunyikan dan menampilkan lagi. Komentar tersembunyi tetap terlihat oleh penulis dan pemilik Jejak.
- Blokir (`BlockRepository`, `/v1/blocks`): server menyaring profil, Jejak, komentar, dan pesan komunitas, serta mengakhiri pertemanan. `BlockRepository.ids` menyaring yang tidak lewat server, yaitu pesan realtime dan cache chat. SOS dan kontak darurat tidak pernah membaca blokir.
- Setiap `ReportDialog` untuk seorang pengguna memberi `blockName`, sehingga dialognya menawarkan "Blokir juga". Laporan yang sudah diterima tidak diulang bila blokirnya gagal (`blockAfterReport`).
- `jejak_visibility` (`everyone`, `friends`, `none`) berlaku untuk semua Jejak akun, termasuk yang lama. Nilai per Jejak (`public`, `friends`) hanya bisa mempersempitnya.
- Belum disaring: pratinjau pesan terakhir di daftar komunitas, titik unread, dan Peringkat masih bisa menampilkan pengguna yang diblokir. Suka dan komentar tidak mengirim notifikasi.

### Beranda, pemuatan, dan identitas (Desember 2026)

Daftar uji HP ada di `docs/audit-ui-tersisa.md` (Batch 10). Tanpa endpoint, tabel, atau dependensi baru.

Kartu cuaca Beranda:

- Kartu dan gradiennya diam. Yang bergulir hanya nama gunung, kondisi, dan suhu (`RollingLine`, `DotMatrixOdometer`).
- `awaitWeatherTurn` menunggu gulungan berhenti dulu, lalu menghitung `WEATHER_HOLD_MS`. Jangan memakai `delay` tetap sejak awal gulungan.

Pemuatan:

- `HiqeoLoading(text)` baru terlihat setelah 300 ms, tanpa kartu atau blok bertonal, dan teksnya menyebut apa yang dimuat. `HiqeoLoadingRow` untuk satu baris di dalam kartu. Jangan membuat kerangka kartu lagi.
- Data yang sudah pernah dibaca tampil sejak frame pertama: `MountainCatalogRepository.loadedPacks`, memori di `GpxRepository.loadCached`, dan memori di `RouteWeatherRepository`. ViewModel memakainya sebagai nilai awal `stateIn`, bukan `loading = true`.
- `GpxRepository` wajib tetap satu instans, dan berkas GPX hanya ditulis lewat `load`; memorinya juga mencatat berkas yang belum ada.
- Peta Jalur menampilkan rute tersimpan dulu, lalu menggantinya dengan versi server.

Bingkai dan centang:

- Bingkai avatar dipilih dari `plus_plan_id`, bukan dari `has_plus_rim` saja. DTO baru yang memuat pengguna wajib membawa keduanya dan `is_official`. Paket yang kosong atau tidak dikenal mendapat avatar polos, tidak pernah ditebak sebagai Tahunan. Starter juga polos: server tidak memberinya bingkai dan Flutter tidak punya gambarnya.
- Daftar paket hanya ada di `PlusEligibility.kt` (`STUDENT_PLANS`, `ANNUAL_PLANS`, `LIFETIME_PLANS`), dan dipakai bingkai serta Paywall.
- Akun admin tidak punya `is_official` di database. Server menggabungkan keduanya lewat `officialSql` (`backend/src/utils/visibility.ts`); kueri baru yang mengirim `is_official` pengguna wajib memakainya. Aplikasi cukup membaca `isOfficial`.

`ScreenStateTest` menyusun layar sungguhan di 360 dp dengan jam buatan untuk jeda cuaca, gradien yang diam, pemuatan singkat, dan lebar saringan Riwayat.

### Inventaris endpoint

- Fase 1–5 (sudah; detail di `docs/arsip-fase-1-5.md`): `/v1/auth/*`, `/v1/profiles/*` (kecuali `batch`/`lookup`), `/v1/catalog/mountains`, `/v1/catalog/gpx/{trailId}`, `/v1/hikes/sync`, `GET /v1/hikes`, `/v1/sos/*`, `/v1/safety/contacts/*`, `/v1/notifications/*`, `/v1/presence/*`, `/v1/friends/*`, `/v1/reports`, `/v1/media/presign`, `/v1/achievements/*`, `/v1/users/{id}/achievements`, `/v1/communities/*`, `GET /v1/ws`, `/v1/mutes`.
- Fase 6A (sudah): `/v1/plus/config` (publik), `/v1/leaderboard`.
- Fase 6B (sudah): `/v1/strava/*`, `/v1/backups/sessions`, Open-Meteo `https://api.open-meteo.com/v1/forecast` (K7).
- Fase 6C (sudah): tanpa endpoint baru.
- Fase 7 (sudah): tanpa endpoint baru.
- Fase 8 (sudah): tanpa endpoint baru.
- Batch 2 audit UI (sudah): `GET /v1/profiles/username-availability` (tanpa auth di backend).
- Batch 6A audit UI (sudah): `GET /v1/plus/subscription-history`, `GET /v1/plus/student-verification`, dan `POST` `otp/request`, `otp/confirm`, `ktm-upload-url`, `manual` di bawahnya.
- Batch 6B audit UI (sudah; di produksi sejak 25 Desember 2026): `GET /v1/profiles/{userId}/hikes/{hikeId}/route`.
- Batch 6C audit UI (sudah): tanpa endpoint baru.
- Jejak dan Profil baru (sudah; migrasi `0027` dan backend di produksi sejak 25 Desember 2026): `GET /v1/jejak/feed`, `POST` dan `DELETE /v1/jejak/posts`, `like`, `report`, dan `comments` di bawahnya (termasuk `DELETE …/comments/{commentId}` dan `PUT …/comments/{commentId}/hidden`), `GET /v1/profiles/{userId}/jejak`, serta `/v1/blocks`.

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
4. Safety (kode selesai, menunggu uji manual di emulator/perangkat nyata): SOS + antrean Room v3 + WorkManager (`setInitialDelay` manual 5·2^n+jitter maks 300 s), kontak darurat, P3K, telepon 115/112, FCM + overlay SOS terdekat.
5. Sosial & akun (`docs/fase-5-rencana.md`):
   - 5A (kode selesai, menunggu uji manual di emulator): riwayat + hidrasi + peta, pencapaian + sinyal, profil + avatar R2, profil publik, pengaturan, teman + lapor, kontak darurat akun Hiqeo (Room v4).
   - 5B (kode selesai, menunggu uji manual di emulator/perangkat nyata): WebSocket + presence, komunitas + chat, mute, unread, inbox, push non-SOS, putar video.
   - 5C (kode selesai, menunggu uji manual di perangkat nyata): kirim video chat (kompres H.264, thumbnail, R2).
6. Plus & sisanya (`docs/fase-6-rencana.md`, K16):
   - 6A (kode selesai, menunggu uji manual di emulator): inti Plus (mock billing + Ed25519 + Paywall), guard peta offline, rim avatar, leaderboard, status berteman.
   - 6B (kode selesai, menunggu uji manual di emulator): cuaca Siap Naik (Open-Meteo), segmen riwayat, backup cloud, Strava.
   - 6C (kode selesai, menunggu uji manual di emulator): Kartu Pendakian (Canvas, foto latar EXIF-safe, berbagi PNG via FileProvider); diperluas di Batch 5 audit UI.
7. Polish & Panduan Pemula (`docs/fase-7-polish-rencana.md`; kode selesai, menunggu uji manual di emulator): 7A gerbang Plus release + fallback WebGL, 7B Panduan Pemula + kompresi aset panduan, 7C unread persisten + badge navbar + pemisah unread + sorotan sebutan.
8. Polish UI (`docs/fase-8-ui-rencana.md`; kode selesai, menunggu uji di HP fisik): 8A tema + splash + ikon Lucide, 8B komponen Prism bersama, 8C tab utama + Beranda, 8D alur inti, 8E layar sekunder. Paritas Flutter: batch Beranda, Peta, Tracking, Sosial, dan Profil beserta sub-halamannya (kode selesai, menunggu uji di HP fisik).

## Perintah

Windows tanpa `java` di PATH: set `JAVA_HOME` ke JBR Android Studio dulu.

Bila Gradle gagal dengan `Unable to establish loopback connection` (sandbox memblokir socket AF_UNIX `Selector` JDK), set `JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:\nonexistent_uds_dir"`.

APK untuk dipasang manual di HP: `app/build/outputs/apk/dev/debug/app-dev-debug.apk` dari `./gradlew :app:assembleDevDebug`. Jangan kirim berkas dari `app/build/intermediates/` (hasil tombol Run) atau `*-release-unsigned.apk` (belum ditandatangani). `android.injected.testOnly=false` dan `android.buildOnlyTargetAbi=false` di `gradle.properties` menjaga APK jalur Run tetap bisa dipasang; peringatan "experimental" untuk opsi kedua disengaja.

Untuk menilai kelancaran di HP, pakai `app/build/outputs/apk/dev/release/app-dev-release.apk` dari `./gradlew :app:assembleDevRelease` (ditandatangani kunci debug, bisa menimpa APK debug tanpa menghapus data). APK debug tidak pernah dikompilasi oleh Android dan membuka ulang semua berkas dex di setiap start, jadi jauh lebih lambat daripada versi rilis.

Jangan menulis `/*` di dalam komentar Kotlin (misalnya path `` `/v1/friends/*` ``). Kotlin mendukung komentar blok bersarang sehingga sisa berkas ikut jadi komentar.

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio1/jbr"
./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint
```
