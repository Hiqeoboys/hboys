# Rencana Fase 7: Polish & Panduan Pemula

Status: selesai (2026-12-21). Keputusan K1–K16 di bagian 8 dikonfirmasi. Commit: 7A `35d4cd0`, 7B `87b2148` (aset) + `3ad4062` (kode), 7C sesudahnya. Penyimpangan dari rencana dicatat di bagian 10.

Sumber audit (2026-12-21):

- Flutter: `../app/lib/features/guides/{domain/beginner_guide_data.dart, domain/field_sketch_spec.dart, presentation/beginner_guide_page.dart, presentation/widgets/field_sketch_stepper.dart}`, `../app/lib/features/safety/domain/first_aid_data.dart`, `../app/lib/features/social/{data/social_unread_store.dart, presentation/community_chat_page.dart, presentation/chat_room_chrome.dart, presentation/widgets/community_chat_interactions.dart}`, `../app/lib/features/shell/hiqeo_shell.dart`, `../app/lib/features/plus/application/plus_controller.dart`, `../app/assets/guides/`.
- Tes Dart: `../app/test/unit/{guides_and_mute_fix_test, wave2_chat_profile_cache_test, chat_camera_preview_scroll_fix_test}.dart`.
- Native: `ui/HiqeoNavHost.kt`, `ui/StubScreen.kt`, `ui/nav/HiqeoNavBar.kt`, `feature/social/{domain/UnreadRules.kt, domain/ChatRules.kt, data/CommunityRepository.kt, ui/ChatViewModel.kt, ui/CommunityChatScreen.kt}`, `data/AccountPrefs.kt`, `HiqeoApp.kt`, `core/plus/PlusRepository.kt`, `src/{debug,release}/kotlin/.../PlusDevTools.kt`, `feature/safety/ui/FirstAidScreens.kt`, `tools/sync-first-aid.mjs`, `assets/maplibre/{trail_3d_map,history_map}.html`, `feature/map/ui/Trail3DScreen.kt`, `feature/history/ui/HistoryScreens.kt`, semua komentar `shortcut:`.

## 1. Temuan audit

### 1.1 Materi Panduan Pemula (Flutter)

- `beginner_guide_data.dart` (536 baris): 3 bab (`ch1_packing`, `ch2_camp`, `ch3_trail`) dan 9 topik. Delapan topik statis punya 3–4 langkah. Topik `pitch_tent` interaktif (`isInteractiveTent: true`, `steps` kosong).
- Topik tenda dibangun `buildTentPitchingSteps(TentType, TentSizeCategory)`:
  - 4 jenis × 3 ukuran = 12 kombinasi.
  - Langkah per jenis: dome silang 4, dome hub 3, tunnel 3, trekking pole 3. Semuanya ditambah langkah penutup `tentStake45Vs90`.
  - Teks memakai interpolasi (`${size.label}`, `${summary.crewLabel}`, dan sebagainya).
  - `FieldSketchOverlay` (kru, pasak, guyline, ridge pole, tali badai, tag ukuran) dirender sebagai pil di atas gambar yang sama.
- `GuideStep`: `title`, `instruction`, `sketchId`, `tip?`, `warning?`, `overlay?`. Satu langkah selalu terikat ke satu sketsa.
- `FieldSketchId` (`field_sketch_spec.dart`) memetakan enum ke slug `assets/guides/<slug>.webp`:
  - 40 slug dipakai Panduan Pemula.
  - 1 slug `home_beginner_preview` hanya dipakai kartu Beranda Flutter.
  - 37 slug `p3k_*` dan 24 slug `surv_*` dipakai Panduan P3K & Survival.
- Halaman Flutter (`beginner_guide_page.dart`, 703 baris):
  - Chip bab ("Semua" + 3 bab) dan kartu topik yang bisa dibuka-tutup.
  - Pemilih jenis/ukuran tenda dengan ringkasan spesifikasi.
  - Pintasan bawah ke `/siap-naik` dan `/p3k`.
  - Parameter `?topik=` untuk membuka satu topik.
- `field_sketch_stepper.dart` (1.018 baris):
  - `IllustratedStepDeck`: `PageView` langkah dengan tombol sebelum/berikut.
  - `FieldSketchCanvas`: gambar + pil overlay + fallback bila aset hilang.
  - `FieldSketchZoomDialog`: layar penuh, swipe antarlangkah, `InteractiveViewer` pinch/double-tap.
- Logika di Dart memakai interpolasi dan `switch` per ukuran tenda. Ekstraksi regex ke JSON seperti `sync-first-aid.mjs` rapuh untuk kasus ini. Port Kotlin 1:1 lebih aman, dan kasus uji `guides_and_mute_fix_test.dart` bisa dipakai ulang (K1).

### 1.2 Aset `../app/assets/guides/`

Diukur lokal dengan Pillow 13.0 (sudah terpasang, mendukung WebP):

- 102 berkas WebP:
  - 37 `p3k_*` (11,58 MB), sudah dibundel native sejak Fase 4.
  - 65 lainnya (20,40 MB = 19,46 MiB), terdiri dari 41 sketsa Panduan Pemula (11,84 MB, termasuk `home_beginner_preview`) dan 24 `surv_*` (8,56 MB).
- Format seragam:
  - Semua lossy (VP8), RGB, tanpa alfa.
  - Lebar semuanya 1440 px. Ada 60 berkas 1440×966, 4 berkas 1440×1075, dan 1 berkas 1440×804.
  - Ukuran per berkas 201–472 KB.
- Sketsa berisi label tulisan tangan, misalnya "Arah angin" dan "Pintu membelakangi angin". Sampel 720 px q65 masih terbaca, tetapi arsirnya mulai lembut. Di 960 px label setajam tampilan layar penuh ponsel.
- Native sudah me-decode aset dengan downsample `inSampleSize` ke ±1080 px (`FirstAidScreens.decodeAsset`). Jadi resolusi 1440 px tidak pernah tampil penuh.
- Temuan tambahan: native sudah memuat 6 topik Survival di `first_aid.json`, tetapi `stepImages`-nya `null` karena 24 berkas `surv_*` tidak dibundel. `sync-first-aid.mjs` otomatis mengisi slug bila berkasnya ada di `assets/guides` native.
- APK `app-dev-debug.apk` saat ini 127,1 MB. WebP termasuk daftar `noCompress` AAPT, jadi ukuran aset ≈ tambahan byte APK.

### 1.3 Rute stub

- `StubRoute` tinggal satu entri, `PanduanPemula("/panduan-pemula", "Panduan Pemula", 4)`. Entri itu dibuka dari tautan Beranda (`TabHome`) lewat `FullScreenStub`.
- `ui/StubScreen.kt` berisi `StubScreen` (hanya dipakai `FullScreenStub`) dan `BackTopBar` (dipakai hampir semua layar). `BackTopBar` harus tetap ada.
- Beranda native masih `TabHome` berupa daftar tautan. Kartu Beranda Flutter (`beginner_guide_home_card.dart` + `home_beginner_preview.webp`) belum di-port dan di luar fase ini.

### 1.4 Unread komunitas dan badge navbar

- `UnreadTracker` (`UnreadRules.kt`) menyimpan `ReadMark(atMs, messageId)` per ruang di `HashMap` memori, dengan komentar `shortcut:` "tidak bertahan saat proses mati".
  - `CommunityRepository.markRead` memperbarui tracker lalu `POST read` best effort.
  - Bila POST gagal (offline) dan proses mati, titik unread muncul lagi saat aplikasi dibuka.
- Flutter (`SocialUnreadStore`):
  - Menyimpan kursor per ruang di SharedPreferences dengan kunci `hiqeo_last_read_community_u_<uid>_<roomId>` + `hiqeo_last_read_msg_community_u_<uid>_<roomId>`, nilai waktu hanya maju.
  - Saat ganti akun, hanya kunci lama tanpa `u_` yang dibersihkan. Kunci per akun dibiarkan.
- Flutter tidak punya badge di navbar. `hiqeo_shell.dart` mengirim `badgeCounts: const <int, int>{}`. Badge tab Sosial adalah fitur baru native, bukan port.
- `CommunityRepository.list` hanya di-refresh oleh `SocialViewModel` saat tab Sosial dibuka. WS hanya men-subscribe ruang yang sedang dibuka (`realtime.subscribe(communityId)`), jadi navbar butuh pemicu refresh sendiri.
- `CommunityRepository.list` tidak dikosongkan saat logout. Daftar akun lama tetap ada di `StateFlow` sampai `refresh()` berikutnya. Masalah ini sudah ada sebelumnya, tetapi relevan karena badge membaca `list`.
- `HiqeoApp` sudah punya satu titik pembersihan saat akun keluar/berganti (`apiCache.clearPrivate()`, `resetHistoryHydrated`, `clearOfflineSlots`).
- `HiqeoColors.notificationBadge` sudah ada untuk warna titik.

### 1.5 UX ruang chat

- Native belum punya pemisah pesan belum dibaca atau sorotan `@username`. `MessageBubble` merender `dto.content` sebagai `Text` polos.
- Flutter:
  - `computeUnreadMarker` (`social_unread_store.dart`) menghitung `firstUnreadIndex` + `unreadCount` dari kursor awal: mulai setelah `lastReadMessageId` bila ditemukan, lalu pesan orang lain dengan waktu > `lastReadAtUtc`. Kursor kosong (kunjungan pertama) berarti tanpa pemisah.
  - `ChatUnreadDividerPill` menampilkan "1 pesan belum dibaca" / "N pesan belum dibaca". Layar menggulir ke pemisah, dan pemisah hilang saat pengguna sendiri mengirim pesan.
  - `buildHighlightedMentionSpans` menyorot setiap token regex `(^|\s)(@[A-Za-z0-9_.]{2,32})`, tanpa mengecek keanggotaan.
- Native `ChatViewModel.onLatestVisible()` dipanggil begitu `firstVisibleItemIndex == 0`. Saat ruang dibuka, posisi awal adalah pesan terbaru, sehingga kursor langsung maju sebelum pemisah sempat dihitung. Kursor awal harus diambil sebelum `markRead` pertama.

### 1.6 `shortcut:` sementara Fase 5–6

Delapan komentar `shortcut:` di `src/main`:

| Berkas | Isi | Penilaian |
|---|---|---|
| `core/plus/PlusRepository.kt:64` | Token Ed25519 tidak dicabut saat akun login bukan Plus, supaya token uji bisa dipakai di akun gratis | **Tidak terkunci ke debug.** Di release, token tetap disimpan walau akun bukan Plus. Flutter (`syncAccountPlus`) mencabutnya bila `!isPlus`, berganti akun, atau subjek berbeda. Native baru mencabut untuk subjek berbeda. Risiko saat ini rendah karena release belum punya penerbit token (billing mock), tetapi harus ditutup sebelum billing nyata. |
| `feature/social/domain/UnreadRules.kt:66` | Penanda baca hanya di memori | Diselesaikan di 7B |
| `ui/glass/VisualEffectPolicy.kt:40` | Baterai dibaca sekali saat start tanpa histeresis | `PowerProfileManager` sudah ada. Kecil, tetapi bukan prioritas (K14) |
| `ui/nav/HiqeoNavBar.kt:52` | Animasi lensa morph disederhanakan | Polish desain, di luar fase |
| `feature/tracking/application/TrackingController.kt:370`, `feature/achievements/data/AchievementSyncer.kt:53` | Berat 65 kg / tinggi 170 cm default | Butuh port `body_metrics_store.dart` + UI. Fitur baru, di luar fase |
| `feature/map/offline/OfflinePackRepository.kt:71` | Unduhan peta tanpa foreground service | Butuh WorkManager/FGS, di luar fase |
| `feature/history/data/HistoryHydrator.kt:55` | Fallback `route_points` | Bergantung backend, di luar fase |

Guardrail debug lain yang sudah benar:

- `PlusDevTools` versi `src/release` tidak membawa seed, kunci dev, atau penerbit.
- Tombol "Aktifkan Plus uji" hanya tampil bila `canIssueTestToken` (`const false` di release).
- `allowMocked`/`rejectMocked` GPS memakai `BuildConfig.DEBUG`.

### 1.7 Backlog kecil lain

- Cache streak lokal: tidak perlu. `AchievementEngine` sudah menghitung streak mingguan/bulanan dari sesi Room (offline). Server hanya menerima hasilnya.
- Fallback WebGL:
  - `trail_3d_map.html` dan `history_map.html` memanggil `new maplibregl.Map(...)` (MapLibre GL JS 4.7.1) tanpa `try/catch`. Bila WebGL tidak tersedia (GPU di-blocklist, WebView lama di Android 8–9), konstruktor melempar galat dan layar tetap gelap tanpa pesan.
  - Native sudah menangani renderer mati (`onRenderProcessGone`, teks `map_3d_stopped`) dan `webglcontextlost`, tetapi tidak menangani kegagalan inisialisasi.
  - Perbaikannya kecil: `try/catch` + satu tipe pesan bridge baru.

## 2. Estimasi ukuran aset

Diukur dengan Pillow (`LANCZOS`, `method=6`) pada seluruh berkas, bukan sampel:

| Setelan | 65 berkas non-P3K (asli 20,40 MB) | 37 `p3k_*` (asli 11,58 MB) | Total 102 berkas (asli 31,98 MB) |
|---|---|---|---|
| Mentah (tanpa ubah) | 20,40 MB | 11,58 MB | 31,98 MB |
| Lebar 1440, q80 | 8,89 MB (−56%) | – | – |
| Lebar 1080, q75 | 4,87 MB (−76%) | – | – |
| **Lebar 960, q70** | **3,84 MB (−81%)** | **2,22 MB (−81%)** | **6,06 MB (−81%)** |
| Lebar 800, q70 | 2,83 MB (−86%) | 1,64 MB | 4,47 MB |
| Lebar 800, q65 | 2,69 MB (−87%) | – | – |
| Lebar 720, q70 | 2,35 MB (−88%) | – | – |
| Lebar 720, q65 | 2,24 MB (−89%) | 1,30 MB | 3,54 MB |
| Lebar 720, q60 | 2,13 MB (−90%) | – | – |

Rincian 720 q65: Panduan Pemula 1,26 MB, Survival 0,98 MB. Untuk 960 q70, perkiraan proporsional adalah Panduan Pemula ±2,2 MB dan Survival ±1,7 MB.

Dampak ke APK untuk rekomendasi K2 + K3 + K4 (960 q70):

- Tambah 64 berkas baru (40 Panduan + 24 Survival): ±3,8 MB.
- Ganti 37 `p3k_*`: 11,58 → 2,22 MB, hemat 9,36 MB.
- Neto: APK **turun ±5,5 MB** (127,1 → ±121,6 MB) walau 64 gambar ditambahkan.
- Bila bundel mentah: APK naik +20,4 MB.

Skrip kompresi:

- Bisa dijalankan lokal tanpa dependensi runtime atau Gradle.
- Memakai Python + Pillow yang sudah ada di mesin dev, dan hanya dijalankan saat aset Flutter berubah. Hasilnya di-commit.
- Uji penuh 65 berkas × 7 setelan butuh ±3,5 menit, jadi satu setelan untuk 102 berkas sekitar 1 menit.
- Node tidak punya encoder WebP tanpa paket tambahan (`sharp` tidak terpasang). `cwebp`/ImageMagick juga tidak ada di PATH.

## 3. Pemecahan sub-fase

| Sub-fase | Isi | Alasan urutan |
|---|---|---|
| 7A | Gerbang Plus release + fallback WebGL | Paling kecil dan menyangkut keamanan rilis. Selesai dalam satu commit pendek. |
| 7B | Panduan Pemula (data, aset, layar, rute) + gambar Survival + kompres ulang P3K | Menghapus rute stub terakhir. Diff terbesar karena berisi aset biner. |
| 7C | Penanda baca persisten, badge navbar Sosial, pemisah unread, sorotan sebutan | Saling bergantung (kursor persisten dipakai pemisah dan badge) |

Setiap sub-fase selesai bila `./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint` hijau, ditambah uji manual di emulator, lalu di-commit terpisah.

## 4. Rencana per sub-fase

### 7A: Gerbang Plus release + fallback WebGL

1. `PlusRepository`:
   - Tambah parameter konstruktor utama `keepTokenOnFreeAccount: Boolean`. Konstruktor `@Inject` mengisinya dengan `BuildConfig.DEBUG`.
   - Di `refresh()`, token dicabut bila subjek berbeda (sudah ada), atau bila `!keepTokenOnFreeAccount && user != null && !user.isPlus`. Ini setara `syncAccountPlus` Flutter.
   - Komentar `shortcut:` diganti satu baris alasan.
   - Token tamu (`local-device`) tidak tersentuh, sama seperti Flutter.
2. Verifikasi release tanpa seed dev:
   1. Jalankan `./gradlew :app:assembleDevRelease`.
   2. Pastikan string seed `AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=` dan kunci publik dev tidak ada di `classes*.dex` APK release.
   3. Pastikan `PlusDevTools.canIssueTestToken == false`.
   Perintah ini dicatat di bagian 6, bukan dijadikan task Gradle.
3. WebGL:
   - Di `trail_3d_map.html` dan `history_map.html`, bungkus `new maplibregl.Map(...)` dengan `try/catch`. Saat galat, kirim `{type: 'webglUnavailable'}` lewat bridge yang sudah ada.
   - `Trail3DWebView.Bridge` dan bridge `HistoryScreens` memetakan tipe itu ke callback yang sudah ada untuk renderer mati, tetapi dengan teks baru `map_3d_unsupported`.
   - Di `Trail3DScreen`, teks fallback diberi tombol "Buka peta 2D" (`PetaJalur`).
   - Di riwayat, kotak peta diganti teks.
   - Aset HTML native memang salinan mandiri (tidak ada skrip sinkron), jadi perubahan ini tidak tertimpa.

### 7B: Panduan Pemula

1. `tools/compress-guides.py` (Python + Pillow, hanya untuk dev):
   - Membaca `../app/assets/guides/<slug>.webp` untuk daftar slug yang diturunkan dari `field_sketch_spec.dart`, yaitu 40 Panduan + 24 `surv_*` + 37 `p3k_*`. `home_beginner_preview` dilewati.
   - Memperkecil ke lebar maks 960 px (rasio dijaga, `LANCZOS`) lalu menyimpan WebP q70 `method=6` ke `app/src/main/assets/guides/`.
   - Mencetak ringkasan ukuran sebelum/sesudah.
   - Gagal bila ada slug yang hilang.
2. Jalankan `node tools/sync-first-aid.mjs` ulang. `stepImages` 6 topik Survival terisi otomatis (37 → 61 gambar).
3. Domain (port 1:1):
   - `feature/guides/domain/FieldSketch.kt`: `TentType`, `TentSizeCategory`, `FieldSketchOverlay`, `FieldSketchId` (hanya 40 slug Panduan, karena P3K memakai slug di JSON), `GuideStep`.
   - `feature/guides/domain/BeginnerGuideData.kt`: `BEGINNER_CHAPTERS`, `BEGINNER_GUIDE_TOPICS`, `tentSetupSummary`, `buildTentPitchingSteps`.
4. UI `feature/guides/ui/BeginnerGuideScreen.kt`:
   - `BackTopBar` + `FlowRow` `FilterChip` ("Semua" + 3 bab).
   - `LazyColumn` berisi judul bab + kartu topik `GlassSurface` yang bisa dibuka (`rememberSaveable` id topik terbuka).
   - Topik terbuka berisi deck langkah:
     - `HorizontalPager` (foundation, tanpa dependensi baru).
     - Gambar + pil overlay + judul, instruksi, tip, dan peringatan memakai `InfoCard`.
     - Indikator "Langkah 2 dari 4".
     - Tombol sebelum/berikut ≥ 48 dp dengan label aksesibilitas.
   - Topik tenda: dua baris chip (jenis, ukuran) + ringkasan kru/pasak/guyline. Deck dibangun ulang via `remember(type, size)`.
   - Pintasan bawah: "Siapkan Pendakian" → `SiapNaikRoute`, "Panduan Keselamatan & Survival" → `P3kRoute`.
   - Gambar dekoratif (`contentDescription = null`) karena teks langkah menjelaskan isinya, sama seperti P3K.
   - Gerakan memakai `LocalVisualEffectPolicy.reduceMotion` untuk animasi pager.
5. `ui/components/AssetBitmap.kt`: pindahkan `decodeAsset` + `StepImage` dari `FirstAidScreens.kt` menjadi `AssetImage(path, maxWidth)` bersama, lalu dipakai P3K dan Panduan. Perilaku dijaga, termasuk downsample dan galat `IOException` → null.
6. Navigasi:
   - Tambah `@Serializable data class PanduanPemulaRoute(val topicId: String? = null)` + `composable<PanduanPemulaRoute>`.
   - Tautan Beranda → `nav.navigate(PanduanPemulaRoute())`.
   - Hapus `StubRoute`, `FullScreenStub`, `open(stub)`, `composable<FullScreenStub>`, dan fungsi `StubScreen`.
   - `ui/StubScreen.kt` di-rename (git mv) menjadi `ui/BackTopBar.kt` yang hanya berisi `BackTopBar`.
   - Setelah ini `HiqeoNavHost` tanpa rute stub.

### 7C: Sosial & chat

1. `UnreadRules.kt`:
   - `encodeReadMarks`/`decodeReadMarks` (JSON `{roomId: {"at": ms, "id": msgId?}}`; rusak → peta kosong).
   - `UnreadTracker.snapshot()`, `restore(map)`, `retain(roomIds)`.
   - `computeUnreadMarker(messages, cursor, myUserId)`: port Dart, mengembalikan `UnreadMarker(firstUnreadId, count)` atau null.
   - Komentar `shortcut:` dihapus.
2. `AccountPrefs`: `chatReadMarks(userId)`, `setChatReadMarks(userId, raw)`, `clearChatReadMarks(userId)` dengan kunci `chat_read_marks_<userId>` (pola `chat_mutes_<userId>`).
3. `CommunityRepository` (inject `AccountPrefs`):
   - Saat owner berganti di `refresh()`, tracker di-`restore` dari prefs.
   - `markRead` menulis snapshot ke prefs setelah memperbarui memori, dan sebelum `POST read`.
   - Setiap refresh, `retain` ke komunitas yang saya ikuti supaya data tidak tumbuh tanpa batas.
   - Fungsi baru:
     - `readCursor(roomId)`: gabungan penanda lokal + `last_read_at`/`last_read_message_id` server dari baris terakhir, mana yang lebih baru.
     - `clearForAccountChange()`: mengosongkan `list`, tracker, dan `lastRows`.
4. `HiqeoApp`: di blok akun keluar/berganti, panggil `accountPrefs.clearChatReadMarks(old)` dan `communityRepository.clearForAccountChange()`.
5. Badge navbar:
   - `NavBarItem(label, icon, badge: Boolean = false)`.
   - `HiqeoNavBar` menggambar titik 8 dp `notificationBadge` di pojok ikon. Semantik "Sosial, ada pesan belum dibaca".
   - `ui/ShellViewModel.kt` (`@HiltViewModel`):
     - `socialUnread` = `list.hasAnyUnread`, hanya bila sesi login.
     - `refresh()` best effort, galat diabaikan.
   - `HiqeoNavHost` memanggil `refresh()` lewat `LifecycleStartEffect` (aplikasi ke depan) dan saat `userId` berubah ke non-null.
   - Membuka ruang chat sudah memanggil `publish` lewat `markRead`, jadi titik hilang seketika.
6. Pemisah unread:
   - `ChatViewModel` mengambil `repository.readCursor(communityId)` di `init`, sebelum `markRead` apa pun.
   - Setelah halaman pertama dimuat, `computeUnreadMarker` disimpan di state `unreadDivider`.
   - Pemisah dihapus saat pengguna mengirim pesan.
   - `CommunityChatScreen`:
     - Menyisipkan item pil "N pesan belum dibaca" sebelum pesan belum dibaca pertama (indeks pada daftar terbalik).
     - Menggulir sekali ke pil itu (`scrollToItem`).
     - `onLatestVisible` baru aktif setelah penempatan awal selesai, sehingga kursor hanya maju bila pengguna benar-benar mencapai pesan terbaru.
7. Sorotan sebutan:
   - `ChatRules.kt`: `mentionRanges(text): List<IntRange>` (regex Flutter).
   - `MessageBubble` membangun `AnnotatedString` dengan `SpanStyle(color = colors.primary, fontWeight = SemiBold)`. Kontras `primary` di atas `surface` dan `primary@18%` dicek ≥ 4,5:1 di dua tema. Bila gagal, tambah satu token `mention` di `HiqeoColors`.
   - Sebutan tidak bisa diketuk (K11).

## 5. Berkas

### Tambah

| Berkas | Sub-fase |
|---|---|
| `tools/compress-guides.py` | 7B |
| `app/src/main/assets/guides/` 40 sketsa Panduan + 24 `surv_*` (WebP 960 px q70) | 7B |
| `app/src/main/kotlin/id/nama/hiqeo/feature/guides/domain/FieldSketch.kt` | 7B |
| `app/src/main/kotlin/id/nama/hiqeo/feature/guides/domain/BeginnerGuideData.kt` | 7B |
| `app/src/main/kotlin/id/nama/hiqeo/feature/guides/ui/BeginnerGuideScreen.kt` | 7B |
| `app/src/main/kotlin/id/nama/hiqeo/ui/components/AssetBitmap.kt` | 7B |
| `app/src/main/kotlin/id/nama/hiqeo/ui/ShellViewModel.kt` | 7C |

### Ubah

| Berkas | Sub-fase |
|---|---|
| `core/plus/PlusRepository.kt` | 7A |
| `assets/maplibre/trail_3d_map.html`, `assets/maplibre/history_map.html` | 7A |
| `feature/map/ui/Trail3DScreen.kt`, `feature/history/ui/HistoryScreens.kt`, `res/values/strings.xml` | 7A |
| `assets/guides/p3k_*.webp` (37, kompres ulang), `assets/guides/first_aid.json` (regenerasi) | 7B |
| `feature/safety/ui/FirstAidScreens.kt` (pakai `AssetBitmap`) | 7B |
| `ui/HiqeoNavHost.kt` (rute Panduan; badge + refresh di 7C) | 7B, 7C |
| `ui/StubScreen.kt` → `ui/BackTopBar.kt` (git mv, hapus `StubScreen`) | 7B |
| `feature/social/domain/UnreadRules.kt`, `feature/social/domain/ChatRules.kt` | 7C |
| `data/AccountPrefs.kt`, `feature/social/data/CommunityRepository.kt`, `HiqeoApp.kt` | 7C |
| `feature/social/ui/ChatViewModel.kt`, `feature/social/ui/CommunityChatScreen.kt` | 7C |
| `ui/nav/HiqeoNavBar.kt` | 7C |
| `CLAUDE.md` (keputusan Fase 7, roadmap, inventaris) | 7A–7C |

### Hapus

- `StubRoute`, `FullScreenStub`, dan fungsi `StubScreen`. Tidak ada berkas utuh yang dihapus.

## 6. Tes dan verifikasi

### Tes unit baru/diubah

| Tes | Isi | Sumber kasus |
|---|---|---|
| `core/plus/PlusRepositoryTest` (ubah) | Release (`keepTokenOnFreeAccount = false`): token sah dicabut saat akun login bukan Plus. Debug (`true`): token dipertahankan. Tamu: token `local-device` dipertahankan. | `plus_controller.dart` `syncAccountPlus` |
| `feature/guides/domain/BeginnerGuideDataTest` (baru) | 3 bab dan 9 topik. Topik statis punya 3–5 langkah. Tanpa karakter "—". Tiap `chapterId` valid. Overlay per ukuran (`1 orang`, `2 orang saat tegakkan frame`, ridge pole hanya non-solo, tali badai hanya keluarga). Langkah pertama tunnel `tunnelStep1RearStake`. Langkah terakhir semua kombinasi `tentStake45Vs90`. Semua 12 kombinasi tidak kosong. | `guides_and_mute_fix_test.dart` |
| `feature/guides/domain/BeginnerGuideDataTest` (tes aset, digabung; lihat bagian 10) | Tiap `FieldSketchId` punya berkas `assets/guides/<slug>.webp`. Tiap `.webp` di `assets/guides` dirujuk Panduan atau `first_aid.json` (tanpa aset yatim). Tiap berkas < 150 KB (penjaga agar aset mentah tidak ikut). | baru |
| `feature/safety/domain/FirstAidDataTest` (ubah) | Jumlah gambar langkah 37 → 61. Topik Survival tidak lagi `null`. | `guides_and_mute_fix_test.dart` |
| `feature/social/domain/UnreadRulesTest` (ubah) | Encode/decode penanda pulang-pergi. JSON rusak → kosong. `restore` + `retain`. `computeUnreadMarker`: kursor id, kursor waktu lebih baru mengalahkan id usang, pesan sendiri dilewati, kursor kosong → null. | `wave2_chat_profile_cache_test.dart`, `chat_camera_preview_scroll_fix_test.dart` |
| `feature/social/domain/ChatRulesTest` (ubah) | `mentionRanges`: awal teks, setelah spasi, tidak di tengah kata/email (`a@b.co`), minimal 2 karakter, maksimal 32. | `wave2_chat_profile_cache_test.dart` (`buildHighlightedMentionSpans`) |
| `feature/social/data/CommunityRepositoryTest` (ubah) | Konstruktor + `AccountPrefs`. `markRead` lalu repositori baru dari DataStore yang sama → `hasUnread` tetap false. Ganti akun → penanda akun lama tidak dipakai. `clearForAccountChange` mengosongkan `list`. | baru (perilaku Flutter) |

UI (Compose) tidak diberi tes instrumentasi, sama seperti fase sebelumnya. Diuji manual.

### Perintah

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio1/jbr"
# Bila galat loopback JDK: export JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:\nonexistent_uds_dir"
./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint

# 7A: release tanpa seed dev
./gradlew :app:assembleDevRelease
unzip -p app/build/outputs/apk/dev/release/app-dev-release-unsigned.apk 'classes*.dex' | grep -c 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8='   # harus 0

# 7B: aset
python tools/compress-guides.py
node tools/sync-first-aid.mjs
```

### Uji manual di emulator

- 7A:
  - Akun gratis + token uji (debug) → gerbang klien tetap terbuka.
  - Peta 3D dan riwayat normal di emulator API 36.
  - Fallback WebGL sulit dipicu di emulator modern. Diuji dengan sementara melempar galat di `initTrail3DMap` (tidak di-commit).
- 7B:
  - Beranda → Panduan Pemula.
  - Chip bab, buka/tutup topik, geser langkah.
  - Ganti jenis/ukuran tenda: pil overlay dan teks berubah.
  - Pintasan ke Siap Naik dan P3K.
  - P3K Survival kini bergambar.
  - TalkBack membaca "Langkah n dari m".
- 7C:
  - Pesan dari akun B dalam keadaan offline. Buka ruang di akun A, tutup paksa aplikasi, lalu buka lagi: titik unread tidak muncul lagi.
  - Badge tab Sosial muncul/hilang.
  - Logout lalu login akun lain: tanpa badge sisa.
  - Pemisah "N pesan belum dibaca" + gulir ke pemisah.
  - `@username` tersorot di gelembung sendiri dan orang lain, di tema gelap dan terang.

## 7. Risiko

- Kompresi lossy dari WebP yang sudah lossy (generasi kedua). Di 960 q70 label sketsa tetap terbaca. Di 720 q65 arsir mulai lembut. Bila zoom layar penuh di-port nanti (K6), resolusi 960 px menjadi batas atas.
- Skrip kompresi bergantung pada Pillow di mesin dev. Bukan dependensi build, dan hasilnya di-commit, jadi CI tidak terpengaruh.
- Diff 7B berisi ±101 berkas biner (±6 MB). Commit dipisah dari kode agar review mudah.
- Badge navbar menambah 2 request (`GET /v1/communities` + `latest-unread`) setiap aplikasi ke depan bagi pengguna login. Bila terlalu sering, bisa dibatasi (misalnya ≥ 60 detik sejak refresh terakhir), tetapi tidak dipasang di awal.
- Menghapus penanda baca saat logout (K8) berarti login ulang mengandalkan kursor server. Pesan yang dibaca offline lalu logout sebelum `POST read` terkirim bisa tampil unread lagi. Kasus ini jarang dan aman.
- Pencabutan token di release (7A) bisa menghapus token sah bila profil akun sementara `is_plus = false` karena galat server. Flutter berperilaku sama. Token bisa dipulihkan lewat `restore()` begitu billing nyata ada.

## 8. Keputusan (dikonfirmasi 2026-12-21)

- K1. Data Panduan Pemula di-port 1:1 ke Kotlin (`BeginnerGuideData.kt`), bukan JSON hasil ekstraksi, karena teks tenda memakai interpolasi per ukuran. Kasus uji Dart dipakai ulang.
- K2. Aset dikompres ulang ke lebar maks 960 px, WebP q70 (65 berkas: 20,40 → 3,84 MB). Alternatif: 800 q70 (2,83 MB), 720 q65 (2,24 MB), atau mentah (20,40 MB).
- K3. Cakupan aset: 40 sketsa Panduan Pemula + 24 `surv_*`, supaya 6 topik Survival P3K yang kini tanpa gambar ikut bergambar. `home_beginner_preview` tidak dibundel karena kartu Beranda Flutter tidak di-port.
- K4. 37 `p3k_*` yang sudah dibundel dikompres ulang dengan setelan yang sama (11,58 → 2,22 MB), sehingga APK neto turun ±5,5 MB.
- K5. Alat kompresi: `tools/compress-guides.py` (Python + Pillow lokal, hasil di-commit). Tanpa dependensi Gradle atau runtime.
- K6. UI Panduan: chip bab, kartu topik, deck langkah `HorizontalPager`, pemilih tenda, dan pintasan Siap Naik/P3K. Zoom layar penuh `FieldSketchZoomDialog` ditunda.
- K7. Rute `PanduanPemulaRoute(topicId: String? = null)`. `StubRoute`/`FullScreenStub`/`StubScreen` dihapus. Beranda tetap `TabHome` dengan tautan biasa.
- K8. Penanda baca persisten di `AccountPrefs` `chat_read_marks_<userId>` (JSON). Dihapus saat keluar/ganti akun sesuai permintaan, berbeda dari Flutter yang menyimpannya per akun. Dipangkas ke komunitas yang diikuti.
- K9. Badge navbar: titik di tab Sosial hanya untuk unread komunitas, tidak untuk notifikasi inbox. Refresh saat aplikasi ke depan dan saat login. Tanpa refresh dari FCM. Ini fitur baru native, karena Flutter tidak punya badge navbar.
- K10. Pemisah unread: pil "N pesan belum dibaca", gulir awal ke pil, dan tandai-baca ditunda sampai pesan terbaru terlihat. Pil hilang saat mengirim pesan atau keluar ruang.
- K11. Sorotan sebutan: semua token `@username` (regex Flutter), warna `primary` + SemiBold, dan tidak bisa diketuk.
- K12. Gerbang Plus: token dicabut di release saat akun login bukan Plus (parameter `keepTokenOnFreeAccount = BuildConfig.DEBUG`). Release diverifikasi tanpa seed dev lewat pemeriksaan dex.
- K13. Fallback WebGL: `try/catch` `new maplibregl.Map` + pesan bridge `webglUnavailable` → teks fallback, ditambah tombol peta 2D di Trail3D.
- K14. Di luar Fase 7: cache streak (tidak perlu), profil tubuh berat/tinggi, histeresis baterai `VisualEffectPolicy`, animasi lensa navbar, unduhan peta di latar, dan `route_points`.
- K15. Urutan dan commit: 7A → 7B → 7C, satu commit per sub-fase. Aset biner 7B di commit terpisah dari kodenya.
- K16. Batasan: `compileSdk = 36`, `minSdk = 26`, Room tetap v4 tanpa migrasi (persistensi lewat `AccountPrefs`/DataStore), tanpa dependensi baru (`HorizontalPager` dari `compose.foundation` yang sudah ada).

## 9. Di luar Fase 7

- Fitur besar dari Fase 6 bagian 9 tetap ditunda:
  - Rekap tahunan + video.
  - Analitik lanjutan/sport science.
  - Estimasi rute.
  - Ekspor TCX/FIT dan GPX.
  - Verifikasi pelajar (OTP/KTM).
  - Riwayat/kelola langganan.
  - Halaman cuaca rute penuh.
  - Leaderboard grup.
  - `peakBadges`.
- Pembayaran Play Billing + endpoint verifikasi backend.
- Kartu Beranda Flutter (pratinjau Panduan, kartu streak).
- Zoom layar penuh sketsa (K6).
- Profil tubuh (berat/tinggi) untuk kalori dan estimasi langkah.
- Tabel Room `cached_user_profiles`/`cached_public_profiles`.
- Preset Kartu lainnya + video.

## 10. Catatan pelaksanaan

- Tes aset tidak dibuat sebagai `GuideAssetsTest` terpisah. Pemeriksaannya ada di `BeginnerGuideDataTest.asetPanduanLengkapTanpaYatimDanSudahDikompres`.
- K11 dan 7C.7: `primary` monokrom (`#182032` terang, `#F4F1EA` gelap), jadi sebutan hanya berbeda ketebalan dari teks biasa. Sebutan dan pil pemisah memakai aksen chat Flutter. Tema gelap memakai `#A7F3D0`. Tema terang memakai `#115E59` (teal-800), karena `#0F766E` dari Flutter hanya 3,39:1 di bubble pesan sendiri. `#115E59` memberi ≥ 4,7:1 di bubble sendiri, 7,58:1 di bubble orang lain, dan 6,75:1 di latar. Warnanya privat di `CommunityChatScreen` (`chatAccent`), tanpa token baru di `HiqeoColors`.
- Pil pemisah digambar di dalam item pesan belum dibaca pertama, bukan item terpisah, agar kunci `LazyColumn` tetap id pesan. Gulir awal: `scrollToItem` lalu mundur ±5/6 tinggi layar, sehingga pil tampil dekat tepi atas pada daftar terbalik.
- Badge navbar: titik 9 dp `notificationBadge` dengan pinggir 1,5 dp `surface`. Badge tidak berubah dari event WebSocket karena WS hanya di-subscribe per ruang yang terbuka. Badge diperbarui saat aplikasi ke depan, saat login, saat tab Sosial di-refresh, dan saat ruang ditandai dibaca.
- Ukuran: aset `assets/guides` di APK turun dari 11,59 MB (38 berkas) ke 6,02 MB (102 berkas). APK debug tetap ±127,1 MB karena 64 sketsa baru ikut dibundel.
