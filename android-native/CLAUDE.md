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

## Stack

Kotlin 2.4 (built-in Kotlin AGP 9), AGP 9.5, Gradle 9.7, Compose BOM, Navigation Compose (rute type-safe), Hilt + KSP, Retrofit 3 + OkHttp 5 + kotlinx.serialization, Room 2.8, DataStore Preferences, Tink, Credential Manager + `googleid`, AndroidX Browser (Custom Tabs). Tes: JUnit4, Robolectric (hanya untuk Room), OkHttp MockWebServer. Versi ada di `gradle/libs.versions.toml`.

Fase berikutnya: Mapbox Maps SDK + TileStore, MapLibre (WebView dulu, memakai `../app/assets/maplibre/*.html`), FusedLocationProviderClient, SensorManager, foreground service `location`, WorkManager, Firebase Messaging, CameraX, Media3.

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
- Retry hanya untuk GET dan PUT, pada status 408/429/502/503/504 serta IOException. Maksimal 3 percobaan, jeda 250 ms lalu 1000 ms. POST/PATCH/DELETE tidak pernah diulang otomatis.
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

### Endpoint fase berikutnya (inventaris dari `../app/lib`)

- Fase 2: `/v1/catalog/mountains`, `/v1/catalog/mountains/{id}`, `/v1/catalog/gpx/{trailId}`.
- Fase 3: `/v1/hikes`, `/v1/hikes/sync`, `/v1/backups/sessions`.
- Fase 4: `/v1/sos/activate`, `/v1/sos/{id}/cancel`, `/v1/safety/contacts`, `/v1/safety/contacts/{id}`, `/v1/safety/contacts/{id}/respond`.
- Fase 5: `/v1/communities/*`, WebSocket (`subscribe_community`, `unsubscribe_community`), `/v1/jejak/*`, `/v1/friends/*`, `/v1/mutes`, `/v1/reports`, `/v1/notifications/*`, `/v1/presence/heartbeat`, `/v1/media/presign`, `/v1/profiles/{id}`, `/v1/profiles/batch`, `/v1/profiles/lookup`, `/v1/profiles/search`, `/api/achievements/*`, `/api/users/{id}/achievements`.
- Fase 6: `/v1/strava/*`, `/v1/leaderboard`, `/v1/forecast`, Open-Meteo, Mapbox Static.

## Database lokal

Room `hiqeo.db`. Nama tabel, kolom, dan indeks sama dengan drift (`../app/lib/infrastructure/database/app_database.dart`). Tanggal disimpan sebagai teks ISO-8601 UTC, sama seperti drift (`store_date_time_values_as_text`), supaya impor DB Flutter tetap mungkin.

- `sessions`, `track_points` (FK `session_id` cascade), `sos_events`, `emergency_contacts`.
- Tabel mentah drift yang belum dipindah: `session_metadata` (Fase 3), `cached_user_profiles` dan `cached_public_profiles` (Fase 5), `local_hiqeo_emergency_contacts` (Fase 4). Antrean SOS Flutter ada di SharedPreferences dan pindah ke Room di Fase 4.
- DAO dibuat di fase yang memakainya. Skema diekspor ke `app/schemas/`.

## Roadmap

1. Fondasi: Gradle, flavor, klien API + refresh JWT, Room 4 tabel, auth Google/Apple + deep link, onboarding username.
2. Shell 5 tab (`beranda`, `peta`, `lacak`, `grup`, `profil`) + rute penuh layar sebagai stub, design token (warna, Plus Jakarta Sans, glass dengan fallback tanpa blur, motion), port `geo_utils`, katalog gunung + 37 GeoJSON bundel, parser GPX, Mapbox `OfflineManager`/`TileStore` (region `pack_<key>`), tampilan 3D via WebView, cache GET offline.
3. Tracking: foreground service `location`, FusedLocation, barometer/pedometer, port `TrackingEngine` + domain, checkpoint recovery, tabel `session_metadata` (migrasi Room v2), `HikeSyncOutboxWorker` sebagai WorkManager.
4. Safety: SOS tahan 3 detik + hitung mundur + kategori + tangga status, antrean SOS di Room + WorkManager, kontak darurat, P3K, slide-to-call 115/112 (`ACTION_DIAL`), FCM + overlay SOS terdekat.
5. Sosial dan akun: komunitas + WebSocket, jejak, teman, mute, report, notifikasi, presence, CameraX + upload R2, profil, riwayat, pencapaian.
6. Kartu Pendakian (20 preset, PNG 1080×1350, video), Strava, Plus (billing tetap mock, Open-Meteo, Ed25519, recap, leaderboard, verifikasi pelajar, backup cloud, ekspor GPX).

WorkManager punya backoff minimal 10 detik dan tidak bisa dibatasi 300 detik. Rumus Flutter `5·2^n + jitter, maks 300 s` dihitung sendiri lewat `setInitialDelay`. SOS selalu dicoba langsung sebelum masuk antrean.

## Perintah

Windows tanpa `java` di PATH: set `JAVA_HOME` ke JBR Android Studio dulu.

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio/jbr"
./gradlew assembleDevDebug testDevDebugUnitTest lint
```
