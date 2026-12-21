# Rencana Fase 8: UI & Kosmetik Visual

Status: K1–K18 dikonfirmasi (2026-12-21). Kode 8A–8E selesai, gerbang Gradle hijau (2026-12-22), menunggu uji di HP; lihat bagian 9. Rencana sudah diperiksa dengan skill UI/UX Pro Max (bagian 1.4); K17–K18 berasal dari pemeriksaan itu.

Pemicu: uji di HP fisik setelah Fase 7. Fungsi dan tombol berjalan, tetapi tampilan terasa polos, tidak rapi, dan kosong.

Sumber audit (2026-12-21):

- Flutter: `../app/lib/design/` (tokens, app_theme, typography, system_ui, background, glass, gooey, widgets), `../app/lib/core/ui/prism/` (Hiqeo 2.0 Prism: tema, mesh gradient, DotMatrix, telemetry surface, dock, slider, avatar), `../app/shaders/hiqeo_mesh.frag`, `../app/lib/features/*/presentation/`, `../app/lib/features/home/`, `../app/lib/features/shell/hiqeo_shell.dart`, `../app/lib/app/router.dart`, `../app/assets/{brand,borders}/`, `../app/android/app/src/main/res/` (splash native).
- Tes Dart: `../app/test/unit/{app_background_test, beranda_data_test, hiqeo_animated_4hue_gradient_test}.dart`, `../app/test/widget/{hiqeo_button_test, responsive_theme_contrast_test}.dart`.
- Native: `ui/` (theme, glass, background, nav, components, `HiqeoNavHost.kt`, `BackTopBar.kt`), semua `feature/*/ui/*Screen*.kt`, `MainActivity.kt`, `res/values/themes.xml`, `res/drawable/`.

## 1. Temuan audit

### 1.1 Ukuran lapisan presentasi

- Flutter: ±80.600 baris di berkas `presentation/` + `home/`, ditambah 14.400 baris `design/` + `core/ui/prism/`.
- Native: 9.834 baris di semua berkas UI, termasuk ViewModel.
- Fondasi token sudah di-port 1:1 dan benar: `HiqeoColors`, spacing, radius, metrics, motion, tipografi Plus Jakarta Sans, `VisualEffectPolicy`, blur Haze, navbar kaca + badge.
- Yang belum ada adalah lapisan komponen di atas token dan komposisi layar. Semua layar native merakit langsung dari komponen stok Material 3.

### 1.2 Penyebab tampilan polos dan tidak rapi

Diurutkan dari dampak terbesar di HP fisik.

1. **Beranda masih placeholder Fase 2.** `TabHome` di `HiqeoNavHost.kt` hanya berisi judul + 5 tautan kaca. Ini layar pertama yang dilihat pengguna. Flutter `beranda_page.dart` (1.018 baris + 4 kartu 2.558 baris) berisi:
   - header avatar + sapaan jam + nama + lencana resmi + lonceng notifikasi;
   - judul "Siap Menuju Puncak Berikutnya";
   - grid 2×2: Pendakian Berikutnya, Elevasi Maks (mesh `sunburstSummit` + DotMatrix), Hiking Terakhir (`mintGlacier`), Lihat Kartu;
   - kartu "Fitur Lainnya" yang bisa dibuka, kartu Panduan Pemula, kartu Cuaca Rute.
2. **Bahasa visual Hiqeo 2.0 "Prism" belum di-port sama sekali.** Unsur yang hilang:
   - kisi mikro-titik di latar (spacing 18, radius 0,85, `microDotColor` `#16111827` / `#1AF5F7FA`);
   - kartu gradien mesh 4-hue `HiqeoGradientCard`: 43 ID palet, 33 dipakai di 18 halaman, tinta gelap `#0B1020` di kedua tema;
   - angka besar `DotMatrixText` 5×7 (22 pemakaian);
   - `HiqeoTelemetrySurface` gaya "Open Canvas": tanpa bingkai, kecuali di Beranda, Panduan/Keselamatan, dan Pengaturan yang berbingkai dengan tepi spekular gradien + bayangan lembut;
   - `HiqeoOpenCanvasDivider`.
3. **Ikon hampir tidak ada.**
   - Native hanya punya 14 drawable Lucide, dan hanya 7 berkas Compose yang memanggil `Icon`.
   - Layar native berisi 460 `Text` dan 77 `TextButton`.
   - Flutter memakai 122 ikon Lucide di layar yang sudah di-port: tombol bulat, baris menu, status, cuaca, dan kontrol tracking.
4. **Komponen stok Material 3 menggantikan komponen Hiqeo.**

   | Native | Jumlah | Padanan Flutter |
   |---|---|---|
   | `Button` / `OutlinedButton` | 25 / 38 | `HiqeoButton` pil 56 dp, tekan skala 0,97 + opasitas 0,92 (73 pemakaian) |
   | `BackTopBar` (`IconButton` M3 + judul) | 22 | `HiqeoBackButton` kaca bulat 44 dp + `HiqeoSubpageHeader` |
   | judul `displaySmall`/`headlineSmall` lepas | 5 tab | `HiqeoTabHeader` 30 sp w800, letter-spacing −0,6 |
   | `FilterChip` | 14 | pil kustom |
   | `PrimaryTabRow` (Sosial) | 1 | `GooeySelector` |
   | `Switch` | 3 | `GooeySwitch` |
   | `OutlinedTextField` | 13 | kolom pil kaca + ikon |
   | teks kosong/galat polos | – | `HiqeoStateView` ikon + judul + aksi (14) |

5. **Warna baseline ungu Material 3 bocor.**
   - `HiqeoTheme` memanggil `lightColorScheme()/darkColorScheme().copy(...)` dan hanya mengisi 15 peran.
   - Peran berikut tetap memakai baseline lavender M3: `surfaceContainer*`, `surfaceVariant`, `primaryContainer`, `tertiary*`, `inverse*`, `surfaceTint`, `errorContainer`.
   - Akibatnya tampak di 19 `AlertDialog` (`surfaceContainerHigh`), track `Switch` mati, `ModalBottomSheet` Strava, `DatePicker` onboarding, dan menu.
   - Flutter tidak punya masalah ini: konstruktor `ColorScheme(...)` menurunkan semua `surfaceContainer*` ke `surface`.
6. **Jendela dan splash.**
   - `Theme.Hiqeo` ber-parent `android:Theme.Material.Light.NoActionBar`, jadi cold start berkedip putih, termasuk di mode gelap.
   - Splash Android 12+ memakai ikon launcher di latar putih.
   - Flutter memakai latar Obsidian `#080B12` + `splash_logo.png` (API 31+ `windowSplashScreen*`, `launch_background` di bawahnya), lalu `StartupGateScreen` dengan logo yang sama.
7. **Ikon bilah status salah warna.** `enableEdgeToEdge()` tanpa argumen mengikuti mode gelap sistem, bukan pilihan tema aplikasi. Tema Terang di sistem Gelap membuat ikon status putih di latar terang, sehingga tidak terbaca. Kasus sebaliknya juga terjadi. Flutter `system_ui.dart` mengikuti tema aktif.
8. **Ripple persegi di kartu bulat.**
   - Ada 12 pemanggilan `GlassSurface(Modifier...clickable(...))`: `HistoryScreens:175`, `MountainListScreen:88`, `NotificationsScreen:145`, `ProfileScreens:232`, `FirstAidScreens:74`, `SosScreen:43`, `LeaderboardTab:204,241`, `SocialScreen:237`, `TrackingScreens:73,80`, `HiqeoNavHost:390`.
   - `clickable` terpasang sebelum `clip` di dalam `GlassSurface`, jadi ripple persegi melewati sudut 24–28 dp.
   - Flutter memakai `NoSplash` + highlight `primary` 8%.
9. **Latar tanpa konfigurasi per halaman.** Flutter `kPageBackgroundConfigs`: Track intensitas 0,5 tanpa drift, Peta penuh aura disembunyikan, dan `lainnya` tanpa drift. Native memakai satu latar yang sama di semua layar dan tanpa kisi titik.
10. **Semua kartu native sama.** Semuanya `GlassSurface` putih berbingkai, sehingga daftar terasa seperti tumpukan kotak. Flutter membedakan kartu hero (mesh berwarna), baris telemetri tanpa bingkai, dan grup berbingkai.
11. **Umpan balik sentuh kosong.**
    - Tanpa haptik. Flutter memanggil `HapticFeedback` di 60+ titik: pilih chip/tab, tombol utama, slider.
    - Tanpa snackbar. Flutter memakai 101 `SnackBar`, sedangkan native menulis pesan sebagai `Text` di dalam layout sehingga isi layar melompat.
    - Tanpa pull-to-refresh. Flutter memakai `RefreshIndicator` di 7 halaman.
12. **Angka telemetri bergoyang.** Tanpa `tnum` (tabular figures), lebar digit timer, jarak, dan pace di Lacak Live berubah tiap detik. Flutter memakai `kHiqeoTabularFigures` untuk semua angka telemetri.
13. **Aset brand belum dibundel.**
    - `logo_light/dark_transparent.webp` dipakai `HiqeoLogo` di Pengaturan dan Akun.
    - `google_g.png` dan `apple_logo.png` dipakai tombol masuk.
    - `splash_logo.png` dipakai splash.
    - `ic_stat_hiqeo.png` adalah ikon notifikasi. Native memakai ikon Lucide `activity`/`users`/`siren`.

### 1.3 Peta halaman

| Area | Flutter (baris) | Unsur visual Flutter | Native (baris) | Celah utama |
|---|---|---|---|---|
| Beranda | `beranda_page` 1.018 + kartu 2.558 | lihat 1.2 no. 1 | `TabHome` ±25 | seluruh layar |
| Peta (daftar) | `mountain_list_page` 760 | `HiqeoTabHeader`, baris telemetri, ikon `lock`/`wifiOff`, refresh, haptik | `MountainListScreen` 102 | header, kolom cari, chip, ikon status, ripple |
| Detail gunung | `mountain_detail_page` 2.212 + `mountain_trail_guide_card` 1.085 | hero `alpenglowRose` + DotMatrix puncak, divider, sheet | `MountainDetailScreen` 186 | hero, baris jalur, 8 `TextButton` |
| Peta jalur / 3D | `map_page` 4.882 + panel 766 + `offline_sheet` 628 | tombol kaca di atas peta, panel bawah, ikon `layers`/`crosshair` | `TrailMapScreen` 180, `Trail3DScreen` 179 | chrome di atas peta |
| Lacak (pilih) | `tracking_picker_page` 455 | 2 mesh (`apricotRidge`, `aquaSprint`) + ikon | `LacakHomeScreen` ±30 | kartu mode |
| Siap Naik | `siap_naik_page` 2.191 | `periwinkleCrest`, checklist ikon, `SwipeToStartSlider` | `SiapNaikScreen` ±65 | kartu pilihan, checklist, slider mulai |
| Lacak Live | `tracking_page` 1.580 | timer mesh (`rosewoodSummit`/`jadePulse`) + DotMatrix, `LivePaceTickGauge`, kontrol bulat | `LiveTrackingScreen` ±220 | hero timer, grid metrik, kontrol |
| SOS | `sos_page` 1.343 | hero `crimsonBeacon`, `ClockwiseRadialTicks`, slider | `SosScreen` 164 | hero, kontak, 6 `OutlinedButton` |
| Sosial | `sosial_page` 231 + tab komunitas 457 + leaderboard 1.204 | header, `GooeySelector`, baris + avatar, `HiqeoStateView`, mesh `leaderboardCrown` | `SocialScreen` 281 + `LeaderboardTab` 265 | selector, baris, state |
| Ruang chat | `community_chat_page` 4.501 + chrome 1.200 | header & composer kaca, sheet | `CommunityChatScreen` 416 | header, composer, 17 `TextButton` |
| Profil | `profil_page` 1.202 | 3 mesh statistik (`irisSilk`, `peachSunrise`, `auroraOrchid`) + DotMatrix, menu berikon | `ProfileScreen` ±200 | statistik, menu tautan teks |
| Pengaturan | `settings_page` 1.477 | grup berbingkai, pemilih tema berikon, switch, logo | `SettingsScreen` 379 | grup, switch, radio |
| Akun / onboarding | `account_page` 1.758, `account_setup_page` 1.052 | tombol Google/Apple berlogo, logo, baris telemetri | `AccountScreen` 120, `ProfileOnboardingScreen` 120 | tombol masuk, `DatePicker` lavender |
| Riwayat | `history_page` 2.532 + tile rute 709 | hero `amberMeadow`/`limeFjord`, DotMatrix, divider | `HistoryScreens` 428 | hero, baris sesi |
| Pencapaian | `achievements_page` 1.290 + `etched_hexagon_badge` 365 | hero `streakPrismAurora`, lencana heksagon | `AchievementsScreen` 149 | hero, grid lencana |
| Paywall | `paywall_page` 1.130 + `plus_widgets` 589 | 4 mesh paket (`plusStarterAmber`…`plusUltimaChampagne`) | `PaywallScreen` 181 | kartu paket |
| Notifikasi, Teman, Profil publik | 515, 653, 1.261 | `HiqeoSubpageHeader`, `HiqeoStateView`, refresh, mesh statistik profil | 160, 252, bagian `ProfileScreens` | header, baris, state |
| Kartu, P3K, Kontak darurat, Panduan | 1.740, 647, 1.189, 703 + 1.018 | chrome editor gelap berikon, grup berbingkai | 136, 116, 341, 284 | header, tombol, chip |
| Splash | native + `startup_gate_screen` 381 | Obsidian + logo | tidak ada | kedip putih |

### 1.4 Pemeriksaan UI/UX Pro Max (aksesibilitas, sentuh, adaptif)

Rencana diperiksa terhadap `references/pro-rules.md` (checklist pra-rilis aplikasi native), quick-reference §1–§3, dan stack `jetpack-compose` skill UI/UX Pro Max.

Pencarian stack Compose untuk `font scale` dan `edge to edge insets` tidak menemukan entri. Poin teks besar dan inset di bawah memakai aturan umum skill (`dynamic-type`, `safe-area-awareness`), bukan hasil database.

Desain sistem baru dari skill **tidak** dibuat: token Flutter adalah sumber kebenaran (CLAUDE.md), dan skill hanya dipakai sebagai pemeriksa kualitas.

- **Kontras teks lulus di kedua tema.** Dihitung dari token, dengan kaca dikomposisikan di atas `background`:

  | Pasangan | Terang | Gelap |
  |---|---|---|
  | `textSecondary` / `background` | 6,74 | 8,00 |
  | `textSecondary` / `glassFillSafe` | 7,46 | 7,25 |
  | `warningText` / `surface` | 6,17 | 8,57 |
  | `successText` / `surface` | 7,13 | 12,26 |
  | `notificationBadge` / `surface` (non-teks, perlu ≥ 3) | 4,98 | 4,57 |

- **Batas kontrol di bawah 3:1** terhadap `background`, sama seperti di Flutter: `hairline` 1,23/1,35, fill `secondary` 1,20/1,43, dan `glassBorder` 1,11/1,91. Aturan Fase 8:
  - garis tipis hanya dekoratif;
  - status terpilih memakai fill `primary` (≥ 12:1);
  - kolom input selalu punya ikon + label/placeholder.
- **Target sentuh.** Token Flutter 44 dp (`HiqeoMetrics.minTouchTarget`), sedangkan pedoman Android 48 dp. `IconButton` M3 sudah 48 dp. Komponen kustom baru (tombol kaca 44 dp, chip, baris, item selector) perlu `Modifier.minimumInteractiveComponentSize()` dan jarak antar target ≥ 8 dp.
- **Teks besar.** Android 14+ menskalakan font secara nonlinear sampai 200%. Yang berisiko:
  - tinggi tetap: `HiqeoButton` 56 dp (Flutter), `SlideToConfirm` 64 dp, navbar 64 dp;
  - judul tab satu baris dengan ellipsis;
  - `DotMatrixText` digambar dalam dp sehingga tidak ikut membesar.
- **Keyboard (IME).** `MainActivity` edge-to-edge + `adjustResize`, tetapi hanya `CommunityChatScreen` yang memakai `imePadding`. Tujuh layar ber-form tanpa inset keyboard: `ProfileOnboardingScreen`, `MountainListScreen`, `EmergencyContactsScreen`, `CommunityInfoScreen`, `FriendsScreen`, `SocialScreen`, `ReportDialog`. Di HP fisik, keyboard bisa menutup kolom bawah atau tombol simpan.
- **Gestur `SlideToConfirm`** (3 pemakaian di `SosScreen`):
  - kenop mulai di x ≈ 20 dp dari tepi kiri, di dalam zona gestur Back sistem. Tanpa `systemGestureExclusion()`, geser dari kiri bisa memicu Back;
  - alternatif tanpa geser hanya ada lewat aksi TalkBack (`semantics onClick`), jadi pengguna biasa tidak punya kontrol ketuk untuk aksi kritis (`gesture-alternative`);
  - status nonaktif memakai `Color.Gray` mentah, bukan token.
- **Orientasi tidak dikunci** (Flutter juga tidak). Lanskap dan tablet merentangkan teks selebar layar, tanpa batas lebar baca (`readable-text-measure`).
- **Semantik.** Hanya 3 judul memakai `heading()` dan hanya 6 ikon dekoratif ber-`contentDescription = null`. Komponen baru harus membawa semantik sejak awal: judul, label tombol ikon, dan status terpilih.
- **Loading.** 12 `CircularProgressIndicator` dipakai untuk memuat daftar. Pedoman `progressive-loading` (> 1 detik) menyarankan skeleton; Flutter memakai skeleton di 7 tempat.
- **Back prediktif.** Karena `targetSdk 36`, animasi back prediktif sistem aktif. Transisi fade NavHost dan sheet/dialog belum diuji dengan gestur ini.

## 2. Prinsip Fase 8

- Port bahasa visual, bukan fitur baru. Layar memakai ViewModel dan repositori yang sudah ada. Satu pengecualian: `BerandaViewModel` baru yang hanya membaca.
- Komponen dulu, layar kemudian. Semua gaya tinggal di `ui/components/`. Layar hanya merakit, sehingga perbaikan berikutnya cukup di satu tempat.
- Ubah komponen bersama di tempat bila API-nya bisa dipertahankan. Contoh: `BackTopBar` ditulis ulang mengikuti spesifikasi `HiqeoSubpageHeader` sehingga 22 layar ikut berubah tanpa disentuh.
- Efek mahal mengikuti `VisualEffectPolicy`: blur hanya API 31+, mesh statis, dan drift latar mati saat reduce motion.
- Batasan tetap berlaku:
  - fokus `ui/`, `ui/theme/`, `res/`, dan `feature/*/ui/`;
  - `domain/`, `data/`, kontrak API, dan Room v4 tidak berubah;
  - `compileSdk = 36`, `minSdk = 26`;
  - `../app/README.md`, `settings.gradle.kts`, dan `gradle/gradle-daemon-jvm.properties` tidak disentuh.

## 3. Pemecahan tahap

| Tahap | Isi | Perkiraan |
|---|---|---|
| 8A | Fondasi: skema warna penuh, jendela + splash, bilah status, ripple, latar per halaman + kisi titik, `tnum`, ikon, aset brand | ±400 baris Kotlin + ±110 XML ikon + aset |
| 8B | Komponen bersama `ui/components/` | ±1.200 baris |
| 8C | 5 tab utama: Beranda, Peta, Lacak, Sosial, Profil | ±1.500 baris |
| 8D | Alur inti: Siap Naik, Lacak Live, Detail Gunung, chrome Peta Jalur/3D, SOS, P3K, Kontak Darurat, overlay SOS sekitar | ±1.500 baris |
| 8E | Layar sekunder: Riwayat, Pencapaian, Kartu, Paywall, Akun + onboarding, Pengaturan, Notifikasi, Teman, Profil publik, Leaderboard, Chat + Info, Panduan, Strava, kartu cuaca | ±1.500 baris |

8A dan 8B tidak mengubah tata letak layar, hanya rasa global. Hasil 8A langsung terlihat di semua layar: dialog tanpa lavender, tanpa kedip putih, bilah status benar, ripple rapi, dan ikon tersedia.

Setiap tahap adalah satu commit (aset biner di commit terpisah, seperti 7B). Setiap tahap wajib lolos gerbang Gradle di bagian 6 dan uji manual di HP fisik sebelum tahap berikutnya dimulai.

## 4. Rencana per tahap

### 8A: Fondasi

1. **Skema warna penuh** (`ui/theme/HiqeoTheme.kt`).
   - Isi semua peran `ColorScheme` dari `HiqeoColors`, mengikuti default konstruktor Flutter `ColorScheme`:
     - semua `surfaceContainer*`, `surfaceBright`, `surfaceDim` = `surface`;
     - `surfaceVariant` dan `primaryContainer` = `secondary`;
     - `onPrimaryContainer` dan `onSurfaceVariant` mengikuti teks;
     - `tertiary*` = `primary`/`onPrimary`;
     - `inverseSurface` = `textPrimary`, `inverseOnSurface` = `surface` (snackbar);
     - `surfaceTint` = `Transparent` (tanpa tint elevasi);
     - `errorContainer` dari `warning`.
   - Tes memastikan tidak ada peran yang sama dengan nilai baseline M3.
2. **Jendela dan splash** (K9).
   - Ganti `Theme.Hiqeo` ke parent gelap dengan `windowBackground` `#080B12`.
   - Tambah `values-v31/themes.xml`: `windowSplashScreenBackground` + `windowSplashScreenAnimatedIcon` = `@drawable/splash_logo`.
   - Tambah `drawable/launch_background.xml` (layer-list warna + logo) untuk API < 31.
   - Salin `splash_logo.png` 5 densitas dari `../app/android/app/src/main/res/`.
   - Tanpa `androidx.core:core-splashscreen`.
3. **Bilah status** (`MainActivity.kt`, satu blok).
   - Panggil `enableEdgeToEdge(SystemBarStyle.auto(..., detectDarkMode = { dark }))` ulang saat `dark` berubah, lewat `DisposableEffect` di `setContent`.
   - Ini satu-satunya perubahan di luar `ui/` pada 8A (lihat K16).
4. **Ripple dan klik kartu.**
   - `HiqeoTheme` menyediakan `LocalRippleConfiguration` dengan warna `textPrimary` dan alfa tekan 0,08 (setara highlight Flutter 8%). Lihat K7.
   - `GlassSurface` mendapat parameter `onClick: (() -> Unit)? = null`. `clickable` dipasang setelah `clip`.
   - Ganti 12 pemanggilan di 1.2 no. 8.
5. **Angka tabular.** `HiqeoTypography.kt` mendapat `TextStyle.tabular()` (`fontFeatureSettings = "tnum"`). Dipakai mulai 8C/8D di angka telemetri.
6. **Latar** (`ui/background/AppBackground.kt`).
   - Kisi mikro-titik digambar sekali lewat `drawWithCache`.
   - Port `PageBackgroundConfig` (intensitas, izin drift, terlihat).
   - `HiqeoNavHost` memilih konfigurasi dari rute aktif: Lacak/Live 0,5 tanpa drift, Peta Jalur tersembunyi, lainnya 1,0.
   - Port kasus `app_background_test.dart`.
7. **Ikon** (K1).
   - Skrip `tools/sync-lucide-icons.mjs` mengubah SVG Lucide (ISC) menjadi VectorDrawable dengan stroke 1,8, gaya sama dengan 14 berkas yang ada.
   - Menghasilkan ±110 `res/drawable/ic_lucide_*.xml` sesuai daftar 122 nama yang dipakai Flutter di layar yang sudah di-port.
   - Skrip gagal bila ada nama yang tidak ditemukan.
8. **Aset brand** (K10). Salin:
   - `logo_light/dark_transparent.webp` → `res/drawable-nodpi/`;
   - `google_g.png` dan `apple_logo.png`;
   - `ic_stat_hiqeo.png` 5 densitas.

### 8B: Komponen bersama (`ui/components/`)

- `HiqeoButton(label, onClick, variant = Primary|Secondary|Inverse, leading, loading, enabled)`:
  - `heightIn(min = 56.dp)` (bukan tinggi tetap), `StadiumBorder`, warna dari `_fillFor`/`_foregroundFor` Flutter;
  - label maks 2 baris saat teks besar;
  - tekan skala 0,97 + opasitas 0,92 lewat `graphicsLayer` (batas layout tidak bergeser), durasi `HiqeoMotion.PRESS_MS`, 0 ms saat reduce motion;
  - nonaktif: opasitas 0,6 + semantik `disabled`;
  - `loading` menonaktifkan tombol dan menampilkan spinner 18 dp;
  - haptik `Confirm` hanya untuk varian Primary;
  - port `hiqeo_button_test.dart`.
- `HiqeoIconButton`: kaca bulat dengan visual 44 dp dan area sentuh 48 dp (`minimumInteractiveComponentSize()`). `contentDescription` wajib.
- `BackTopBar` ditulis ulang sesuai `HiqeoSubpageHeader`: padding atas 8 dp, tombol di x=16, jarak 12 dp, judul 18 sp w700 dengan semantik `heading()`, slot `trailing` opsional. API lama tetap, jadi 22 pemanggil ikut berubah.
- `HiqeoTabHeader(title, trailing)`: 30 sp ExtraBold, letter-spacing −0,6, padding 20/14, semantik `heading()`. Judul boleh 2 baris; tidak dipotong ellipsis.
- `Modifier.hiqeoContentWidth()` (K18): isi layar dibatasi maks 640 dp di tengah pada lanskap/tablet. Navbar tetap mengikuti lebar layar.
- `HiqeoSkeleton`: baris placeholder dengan pulsa alfa, diam saat reduce motion. Dipakai saat memuat daftar lebih dari ±300 ms. Spinner tetap dipakai untuk aksi tombol.
- Token bayangan di `HiqeoTokens.kt`: kaca 24/8, telemetri 18/−4/6, dan glow mesh. Tidak ada nilai bayangan lepas di layar.
- `TelemetrySurface(framed, onClick, padding = 16, radius = 24)` + `LocalFramedCards`:
  - tanpa bingkai secara default (Open Canvas);
  - versi berbingkai: fill `cardSurface`, tepi 1 dp gradien `cardSpecularTop` → `cardBorderSubtle`, bayangan 18/−4/6.
- `OpenCanvasDivider`.
- `GradientCard(palette, onClick, radius = 26, padding = 20)` + `MeshPalette` (K2, K3):
  - port painter fallback Flutter (elips radial berbobot 5 titik + bloom putih);
  - di-cache `drawWithCache`, tanpa animasi;
  - menyediakan `LocalMeshInk` `#0B1020`/`#1E293B` plus warna chip;
  - bayangan glow mengikuti `_prismGradientGlowShadows`.
- `DotMatrixText(text, dot, color)` (K4):
  - glyph 5×7 `0–9 . , : - spasi` port 1:1, di-cache `drawWithCache`;
  - ukuran titik dikali `LocalDensity.fontScale` (dibatasi 1,6×) agar ikut membesar dengan teks sistem;
  - `contentDescription` berisi teks aslinya beserta satuannya.
- `HiqeoStateView(icon, title, message, action)`: ikon dekoratif, judul `heading()`, aksi `HiqeoButton` Secondary.
- `SegmentedSelector(options, selected, onSelect)` (K5):
  - pil kaca dengan indikator yang bergeser animasi (langsung pindah saat reduce motion);
  - tiap opsi ber-`Role.Tab` + `selected`, tinggi ≥ 48 dp;
  - haptik `SegmentTick`.
- `HiqeoChip` (pil, terpilih = `primary`/`onPrimary`, tinggi ≥ 48 dp area sentuh, `selected` semantics) menggantikan `FilterChip`. Koleksi chip membungkus (`FlowRow`) atau menggulir horizontal dengan label utuh.
- `HiqeoSearchField` (pil kaca, ikon `search`, tombol `x`).
- `HiqeoSwitch` (K6): `Switch` M3 dengan warna `switchTheme` Flutter.
- `MenuRow(icon, title, subtitle, trailing, onClick)` dengan chevron.
- `HiqeoSheet`: `ModalBottomSheet` dengan fill `glassFillSafe`, gagang, dan judul.
- `HiqeoSnackbarHost` + `LocalHiqeoSnackbar` (K8): satu host di `HiqeoNavHost`, di atas navbar dan IME (`WindowInsets.ime.union(navigationBars)`).
- `HiqeoLogo` (webp terang/gelap).
- `Avatar`: tambah `onClick` dan border `surface`. Cincin Plus tetap statis (K11).
- Tes baru: glyph DotMatrix, kontras tinta mesh ≥ 4,5:1 di 4 stop + `ensureBrightGradientStopContrast` (port `hiqeo_animated_4hue_gradient_test` / `responsive_theme_contrast_test`).

### 8C: Tab utama

- **Beranda** (`feature/home/ui/BerandaScreen.kt` + `BerandaViewModel`) menggantikan `TabHome`.
  - Sumber data (semua sudah ada): `TokenStore`, `TrackingRepository.watchSessions()` untuk elevasi maks dan sesi terakhir, `NotificationsRepository` untuk titik lonceng, dan `PlusRepository` untuk kartu tenggang.
  - Port `greetingForHour` + kasus `beranda_data_test.dart`.
  - Layout mengikuti 1.2 no. 1. "Pendakian Berikutnya" dan kartu cuaca mengikuti K12.
  - "Fitur Lainnya" berisi SOS, P3K, Kontak Darurat, Pencapaian, Riwayat, Hiqeo Plus.
  - Halaman ini berbingkai (`LocalFramedCards = true`).
- **Peta**: `HiqeoTabHeader`, `HiqeoSearchField`, `HiqeoChip` provinsi, baris `TelemetrySurface` dengan ikon gunung, pil status unduhan, ikon `lock` saat slot offline terpakai, dan `PullToRefreshBox`.
- **Lacak**: header, 2 `GradientCard` Hiking (`apricotRidge`) dan Jogging (`aquaSprint`) berikon `mountain`/`footprints`, banner sesi berjalan, dan baris Riwayat.
- **Sosial**: header + lonceng, `SegmentedSelector` (Komunitas/Peringkat) menggantikan `PrimaryTabRow`, baris komunitas dengan avatar + titik unread, `HiqeoStateView` untuk tamu/kosong/offline, dan pull-to-refresh.
- **Profil**: header, avatar 72 dp + nama + lencana, 3 `GradientCard` statistik (`irisSilk`, `peachSunrise`, `auroraOrchid`) dengan DotMatrix, lencana tersemat, menu `MenuRow` berikon (K13), dan tombol foto sebagai `HiqeoIconButton`.

### 8D: Alur inti

- **Siap Naik**:
  - langkah gunung → jalur dengan baris berikon;
  - kartu pilihan `periwinkleCrest`;
  - checklist berikon `circleCheck`/`triangleAlert`;
  - tombol mulai memakai `SlideToConfirm` yang sudah ada (gaya `SwipeToStartSlider`);
  - `WeatherGlanceCard` diberi gaya ulang.
- **Lacak Live**:
  - hero timer `rosewoodSummit` (hiking) / `jadePulse` (jogging) dengan DotMatrix tabular;
  - grid metrik `TelemetrySurface` dengan ikon `ruler`/`mountain`/`gauge`/`footprints`;
  - kanvas jejak tanpa bingkai;
  - kontrol bulat berikon `pause`/`play`/`square`;
  - pil SOS `warning`;
  - dialog puncak/basecamp/berhenti memakai `HiqeoButton`.
  - `LivePaceTickGauge` dan `DoubleHelixWave` ditunda (K14).
- **Detail Gunung**: hero `alpenglowRose` dengan elevasi puncak DotMatrix, `OpenCanvasDivider`, baris jalur dengan jarak/elevasi berikon, kartu unduh offline dengan progres, dan aksi utama `HiqeoButton`.
- **Peta Jalur / 3D**: tombol kaca 44 dp (`GlassTier.OverMap`) untuk kembali/lapisan/lokasi, chip lapisan sebagai pil, dan latar disembunyikan.
- **SOS**: hero `crimsonBeacon`, kontak sebagai `MenuRow` berikon `phoneCall`, slide-to-call, dan status antrean berikon `wifiOff`.
- **`SlideToConfirm`** (dipakai SOS dan tombol mulai Siap Naik):
  - `Modifier.systemGestureExclusion()` di jalur geser (API 29+) agar geser dari tepi kiri tidak memicu Back;
  - ketuk kenop/label membuka dialog konfirmasi yang sama dengan jalur TalkBack, sehingga aksi kritis tidak bergantung pada geser saja;
  - haptik saat melewati ambang;
  - `heightIn(min = 64.dp)` dan label maks 2 baris;
  - warna nonaktif dari token (`textSecondary`/`hairline`), bukan `Color.Gray`.
- **P3K**, **Kontak Darurat**, **overlay SOS sekitar**: header baru, `HiqeoButton`, `HiqeoChip`, `HiqeoStateView`, dan grup berbingkai.

### 8E: Layar sekunder

- **Riwayat**: hero `amberMeadow`/`limeFjord` dan baris sesi berikon.
- **Detail riwayat** dan `SegmentSection`: Open Canvas + divider.
- **Pencapaian**: hero `streakPrismAurora` dan grid lencana berikon `award`/`trophy`. Heksagon ukir ditunda (K14).
- **Kartu**: chrome editor gelap berikon (`image`, `palette`, `download`) dan `HiqeoChip` preset. Render kartu tidak berubah.
- **Paywall**: kartu paket dengan 4 palet Plus dan fitur berikon `check`.
- **Akun + onboarding**:
  - tombol Google/Apple dengan logo;
  - `HiqeoLogo`;
  - `DatePicker` otomatis benar setelah 8A; warnanya diselaraskan bila masih perlu.
- **Pengaturan**: grup berbingkai, pemilih tema `sun`/`moon`/`smartphone` dengan `SegmentedSelector`, `HiqeoSwitch`, dan `HiqeoLogo` + versi di kaki.
- **Notifikasi**, **Teman**, **Profil publik**, **Leaderboard**: baris + avatar, `HiqeoStateView`, pull-to-refresh, mesh profil publik (`glacierSapphire`, `coralBlossom`, `emeraldBreeze`), dan peringkat #1 `leaderboardCrown`.
- **Ruang chat + Info komunitas**: header dan composer kaca, aksi pesan lewat `HiqeoSheet` (bukan deretan `TextButton`), dan `HiqeoButton` di Info.
- **Panduan Pemula**, **Strava**, **`WeatherGlanceCard`**: chip, sheet, dan tombol baru.
- Pesan `message` yang kini ditulis sebagai `Text` inline dipindah ke snackbar di layar yang disentuh 8C–8E.
- **Keyboard:** pasang `imePadding()` (atau `windowInsetsPadding(WindowInsets.ime)` di kolom yang menggulir) di 7 layar ber-form dari bagian 1.4. Tombol simpan tetap terlihat saat keyboard terbuka. Mulai di 8C (`MountainListScreen`, `SocialScreen`) dan selesai di 8E.
- **Form:** setiap kolom punya label terlihat (bukan placeholder saja), galat di bawah kolomnya, dan `KeyboardOptions` sesuai jenis isian (telepon untuk kontak darurat, teks untuk username).

## 5. Berkas

### Tambah

- `ui/components/`: `HiqeoButton.kt`, `HiqeoIconButton.kt`, `Headers.kt` (`HiqeoTabHeader`), `TelemetrySurface.kt` (+ `OpenCanvasDivider`), `GradientCard.kt` + `MeshPalette.kt`, `DotMatrixText.kt`, `HiqeoStateView.kt`, `SegmentedSelector.kt`, `HiqeoChip.kt`, `HiqeoSearchField.kt`, `HiqeoSwitch.kt`, `MenuRow.kt`, `HiqeoSheet.kt`, `HiqeoSnackbar.kt`, `HiqeoLogo.kt`, `HiqeoSkeleton.kt`, `ContentWidth.kt` (`Modifier.hiqeoContentWidth()`).
- `feature/home/ui/BerandaScreen.kt`, `feature/home/ui/BerandaViewModel.kt`.
- `res/values-v31/themes.xml`, `res/values/colors.xml`, `res/drawable/launch_background.xml`, `res/drawable-*/splash_logo.png`, `res/drawable-*/ic_stat_hiqeo.png`, `res/drawable-nodpi/{hiqeo_logo_light,hiqeo_logo_dark,ic_brand_google,ic_brand_apple}.*`, ±110 `res/drawable/ic_lucide_*.xml`.
- `tools/sync-lucide-icons.mjs`.
- Tes: `ui/theme/HiqeoColorSchemeTest.kt`, `ui/background/PageBackgroundConfigTest.kt`, `ui/components/{DotMatrixGlyphTest, MeshPaletteContrastTest}.kt`, `feature/home/ui/GreetingTest.kt`.

### Ubah

- `ui/theme/{HiqeoTheme, HiqeoTypography, HiqeoColors}.kt` (tambah token Prism: `microDot`, `cardSurface`, `cardSpecularTop`, `cardBorderSubtle`, `accentTeal`).
- `ui/glass/GlassSurface.kt`, `ui/background/AppBackground.kt`, `ui/BackTopBar.kt`, `ui/HiqeoNavHost.kt` (hapus `TabHome`, pasang Beranda, snackbar host, konfigurasi latar), `ui/components/Avatar.kt`.
- `MainActivity.kt` (bilah status), `res/values/themes.xml`, `AndroidManifest.xml` (tema launch bila perlu).
- Semua `feature/*/ui/*Screen*.kt` dan `WeatherGlanceCard.kt`, `SlideToConfirm.kt`, `StravaImportSheet.kt`, `ReportDialog.kt`, `NearbySosOverlay.kt`, `SegmentSection.kt`: hanya composable, ViewModel tidak diubah.
- Bila K10 disetujui: `core/push/HiqeoMessagingService.kt:116` dan `feature/tracking/service/TrackingService.kt:210,256` (hanya id ikon kecil).
- `CLAUDE.md` (ringkasan Fase 8 + roadmap) di akhir 8E.

### Hapus

- `TabHome` di `HiqeoNavHost.kt`.
- Pemanggilan langsung `Button`/`OutlinedButton`/`FilterChip`/`PrimaryTabRow` di layar (diganti komponen Hiqeo).

## 6. Tes dan verifikasi

### Tes unit baru

- `HiqeoColorSchemeTest`: semua peran `ColorScheme` terang/gelap berasal dari `HiqeoColors` dan tidak ada yang sama dengan baseline `lightColorScheme()`/`darkColorScheme()`.
- `PageBackgroundConfigTest`: tabel intensitas/drift/visible per halaman (port `app_background_test.dart`).
- `DotMatrixGlyphTest`: 15 glyph 5×7 sama dengan tabel Dart, dan karakter tak dikenal menjadi spasi.
- `MeshPaletteContrastTest`: tinta `#0B1020` ≥ 4,5:1 terhadap setiap stop setelah `ensureBrightGradientStopContrast`, di semua palet yang di-port.
- `GreetingTest`: batas jam 03/11/15/18 (port `beranda_data_test.dart`).
- `HiqeoButton`: tidak ada tes Compose UI (tanpa dependensi baru). Logika varian warna diuji sebagai fungsi murni.

### Perintah (setiap tahap)

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio1/jbr"
export JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:\nonexistent_uds_dir"  # bila error loopback
./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint
```

### Uji manual di HP fisik (setiap tahap, minimal satu perangkat API 31+ dan, bila ada, satu API < 31)

- Cold start mode terang dan gelap: tanpa kedip putih, splash Obsidian + logo, transisi ke Beranda mulus.
- Tema Terang/Gelap/Ikuti sistem × sistem terang/gelap: ikon bilah status dan navigasi selalu terbaca.
- Dialog, sheet, switch, dan date picker tanpa rona lavender.
- Ripple kartu bulat mengikuti sudut. Tombol pil mengecil saat ditekan. Haptik terasa di chip, tab, dan tombol utama.
- Setiap layar yang disentuh tahap itu di kedua tema:
  - teks di atas kartu mesh terbaca;
  - angka timer tidak bergoyang;
  - tidak ada konten tertutup navbar atau inset gestur;
  - layout tidak melompat saat pesan muncul.
- Baterai < 20% atau perangkat lemah: kaca tanpa blur, mesh tetap tampil, latar diam saat animasi dimatikan.
- TalkBack:
  - tombol ikon punya label dan status terpilih chip/selector diumumkan;
  - judul header bisa dilompati per judul;
  - urutan fokus mengikuti urutan visual;
  - DotMatrix dibacakan sebagai angka + satuan;
  - SOS dan mulai mendaki bisa dijalankan tanpa geser.
- Ukuran teks sistem maksimum (200%) dan tampilan ukuran besar: tombol, kartu Beranda 2×2, navbar, header, dan slider tidak terpotong dan tidak saling tumpang.
- Animasi dimatikan (Opsi developer → skala animasi 0 atau Hapus animasi): tekan, selector, sheet, dan latar langsung berpindah tanpa jeda.
- Area sentuh ≥ 48 dp (cek dengan Accessibility Scanner bila terpasang) dan jarak antar target ≥ 8 dp.
- Navigasi gestur dan 3 tombol: geser slider dari kiri tidak memicu Back, back prediktif menutup sheet/dialog lebih dulu, dan konten tidak tertutup bilah gestur.
- Keyboard terbuka di setiap form: kolom aktif dan tombol simpan tetap terlihat, dan snackbar muncul di atas keyboard.
- Layar kecil (lebar ±360 dp) dan lanskap: tanpa gulir horizontal, dan isi dibatasi lebar baca di lanskap/tablet.

## 7. Risiko

- **Diff besar di ±35 layar.** Callback bisa tertukar. Mitigasi: ViewModel tidak disentuh, satu layar per langkah, dan tes ViewModel yang ada tetap menjadi jaring pengaman.
- **Performa daftar panjang dengan banyak kartu mesh.** Mitigasi: gradien di-cache `drawWithCache` per ukuran, tanpa animasi, dan mesh hanya di kartu hero (bukan di setiap baris).
- **`tnum` bergantung pada font.** Bila Plus Jakarta Sans yang dibundel tidak punya fitur `tnum`, angka tetap proporsional. Dicek di 8A dengan mengukur lebar "1" vs "8". Bila tidak ada, fallback lebar tetap per digit di DotMatrix/timer.
- **Versi Lucide.** Path SVG versi `lucide-static` bisa sedikit berbeda dari font `lucide_icons_flutter` 4.0.5. Dampaknya kosmetik kecil.
- **Splash API 31+.** Ikon dipotong masker lingkaran. `splash_logo.png` Flutter sudah diberi padding zona aman, jadi dipakai apa adanya.
- **APK.** Bertambah ±0,75 MB: `splash_logo` 346 KB, logo 300 KB, `google_g` 32 KB, ikon status 5 KB, ikon vektor 139 KB XML mentah (lebih kecil setelah dikompilasi aapt2).
- **Teks besar vs tata letak Flutter.** Tinggi minimum dan label 2 baris (K17) membuat tampilan pada skala teks besar berbeda dari Flutter, yang memakai tinggi tetap + `FittedBox` mengecil. Ini disengaja demi keterbacaan.

## 8. Keputusan yang perlu dikonfirmasi

- **K1. Sumber ikon.**
  - Rekomendasi: unduh sekali paket npm resmi `lucide-static` (lisensi ISC) ke folder sementara. Skrip `tools/sync-lucide-icons.mjs` mengubah ±110 SVG menjadi VectorDrawable. Hanya XML yang di-commit (hasilnya 139 KB). Tanpa dependensi Gradle/runtime. Unduhan perlu izin saat 8A.
  - Alternatif: `material-icons-extended` (dependensi baru, gaya berbeda dari Flutter) atau pustaka Lucide Compose pihak ketiga (dependensi baru).
- **K2. Mesh gradient.**
  - Rekomendasi: port painter fallback Flutter (radial gradient Canvas) untuk semua API, statis tanpa animasi.
  - Alternatif: port `hiqeo_mesh.frag` ke AGSL `RuntimeShader` (API 33+) dengan fallback, ditambah drift animasi.
- **K3. Cakupan palet.**
  - Rekomendasi: hanya ±24 ID yang dipakai layar yang sudah di-port. Palet Rekap Tahunan, Analitik, Estimasi, Kelola Langganan, dan preset Kartu tidak ikut.
  - Alternatif: tabel lengkap 43 ID.
- **K4. DotMatrixText.**
  - Rekomendasi: di-port dan dipakai untuk angka hero (Beranda, Profil, Detail Gunung, timer Live, Riwayat, Paywall).
  - Alternatif: angka ExtraBold tabular biasa.
- **K5. Selector Sosial/Pengaturan.**
  - Rekomendasi: pil kaca dengan indikator bergeser animasi.
  - Alternatif: port efek metaball `GooeySelector` (RenderEffect API 31+, fallback pil).
- **K6. Switch.**
  - Rekomendasi: `Switch` M3 berwarna Hiqeo.
  - Alternatif: port `GooeySwitch` (365 baris).
- **K7. Umpan balik sentuh.**
  - Rekomendasi: ripple tetap ada tetapi tipis (alfa 0,08, ikut terpotong bentuk), tombol pil memakai skala tekan, dan haptik di komponen bersama.
  - Alternatif: matikan ripple total seperti `NoSplash` Flutter.
- **K8. Snackbar.**
  - Rekomendasi: satu `SnackbarHost` global dan pesan inline dipindah ke snackbar di layar yang disentuh.
  - Alternatif: pertahankan pesan inline.
- **K9. Splash.**
  - Rekomendasi: API platform saja (`values-v31` + `launch_background` < 31), latar Obsidian `#080B12` di kedua tema seperti Flutter, dan salin `splash_logo.png` 5 densitas (346 KB). Tanpa `core-splashscreen`.
  - Alternatif: latar splash mengikuti tema terang/gelap.
- **K10. Aset brand.**
  - Rekomendasi: salin logo webp, `google_g.png`, `apple_logo.png`, dan `ic_stat_hiqeo.png`.
  - Ikon notifikasi diganti `ic_stat_hiqeo` di 3 baris `setSmallIcon`. Baris itu berada di `core/push` dan `feature/tracking/service`, di luar `ui/`, jadi butuh izin.
  - Alternatif: ikon notifikasi tetap Lucide.
- **K11. Bingkai avatar Plus.**
  - Rekomendasi: cincin statis K14 Fase 6 tetap dipakai. PNG `border_*` (714 KB) dan painter animasi tidak di-port.
  - Alternatif: bundel PNG bingkai per paket.
- **K12. Isi Beranda.**
  - Native tidak menyimpan rencana Siap Naik, jadi "Pendakian Berikutnya" selalu tampil sebagai ajakan "Siapkan pendakian" yang membuka Siap Naik. Tidak ada persistensi baru.
  - Kartu Cuaca Rute Beranda (berputar antar gunung) ditunda karena butuh pemanggilan cuaca multi-jalur.
  - Alternatif: tambah preferensi `solo_plan` di `AppPreferences` (perubahan lapisan data) dan/atau kartu cuaca untuk satu gunung terakhir.
- **K13. Menu Profil.**
  - Rekomendasi: `MenuRow` berikon + chevron.
  - Alternatif: port animasi kertas terlipat 3D `FoldedPaperMenuRow` (422 baris).
- **K14. Ditunda dari Fase 8** (bisa diangkat belakangan): `LivePaceTickGauge`, `DoubleHelixWave`, `ClockwiseRadialTicks`, lencana heksagon ukir, Piko, relief 3D gunung, avatar animasi, dan zoom sketsa layar penuh.
- **K15. Di luar Fase 8** karena merupakan fitur yang belum di-port, bukan masalah visual: Analitik Lanjutan, Rekap Tahunan, Estimasi Rute, halaman Cuaca Rute penuh, Kelola Langganan, Verifikasi Pelajar, editor Kartu Story, kamera komunitas, penampil media layar penuh, peta riwayat layar penuh, kartu kompas peta, panel arah, preset Kartu 5–20, dan onboarding izin bertahap.
- **K16. Urutan, commit, dan batasan.**
  - Urutan 8A → 8E, satu commit per tahap, aset biner di commit terpisah.
  - `compileSdk 36`, `minSdk 26`, Room v4, kontrak API, `domain/`, `data/`, dan ViewModel tidak berubah (kecuali `BerandaViewModel` baru yang hanya membaca).
  - Tanpa dependensi baru. `PullToRefreshBox`, `LocalRippleConfiguration`, dan `SnackbarHost` sudah ada di Material 3 BOM 2026.06.01.
  - Perubahan di luar `ui/`/`res/` terbatas pada `MainActivity` (bilah status), `AndroidManifest` (tema launch), dan K10.
- **K17. Aturan aksesibilitas Android di atas Flutter** (dari pemeriksaan 1.4).
  - Rekomendasi:
    - visual komponen tetap sama dengan Flutter (tombol kaca 44 dp), tetapi area sentuh ≥ 48 dp;
    - tinggi minimum (bukan tetap) dan label 2 baris saat teks besar;
    - `DotMatrixText` ikut `fontScale` (maks 1,6×);
    - `SlideToConfirm` mendapat pengecualian gestur sistem dan alternatif ketuk;
    - `imePadding` di semua form;
    - semantik `heading()`/`selected`/label di komponen baru.
  - Alternatif: ikuti metrik Flutter apa adanya (44 dp, tinggi tetap, slider hanya geser).
- **K18. Lanskap dan tablet.**
  - Rekomendasi: orientasi tetap bebas. Isi layar dibatasi 640 dp di tengah (`hiqeoContentWidth`), dan kartu grid Beranda/Profil tetap 2 kolom.
  - Alternatif: kunci potret di manifest (berbeda dari Flutter), atau biarkan lebar penuh seperti Flutter.

## 9. Catatan pelaksanaan

Diisi saat tahap berjalan: penyimpangan dari rencana, hasil uji di HP fisik, dan commit per tahap.

### 8A

- Skema warna: `hiqeoColorScheme(colors)` mengisi ke-48 peran M3 1.5 (termasuk 12 peran `*Fixed`). Penyimpangan: `surfaceContainerHighest` = `secondary` (bukan `surface`), karena track `Switch` mati memakai peran itu dan akan hilang di atas kartu putih. `scrim` = Obsidian di kedua tema. `HiqeoColorSchemeTest` memeriksa lewat refleksi bahwa setiap peran berasal dari token Hiqeo.
- Ripple: `RippleConfiguration` hanya mengatur alfa (tekan 0,08); warnanya mengikuti `LocalContentColor`, yang sudah `textPrimary` di atas latar.
- `GlassSurface(onClick, onClickLabel)` memasang `clickable(role = Button)` setelah `clip`. Ke-12 pemanggil di 1.2 no. 8 dipindah ke parameter ini.
- Splash: manifest memberi `MainActivity` tema `Theme.Hiqeo.Launch`; `onCreate` memanggil `setTheme(R.style.Theme_Hiqeo)` sebelum `super.onCreate`. Kedua tema memakai parent gelap `android:Theme.Material.NoActionBar` dan latar `#080B12`.
- Bilah sistem: `enableEdgeToEdge` dipanggil ulang lewat `DisposableEffect(dark)`. Status bar transparan, scrim navigasi 3 tombol memakai nilai bawaan androidx.activity.
- Latar per rute (`backgroundPageFor`): tab Beranda/Lacak/Sosial/Profil seperti `_pageForBranch` Flutter. Penyimpangan: tab Peta native adalah daftar gunung, jadi memakai `PetaDaftar` (Flutter: `petaPenuh`, peta layar penuh). Rute penuh layar yang di Flutter hanya menggambar `HiqeoMicroDotGrid` di atas `canvasColor` (Live, detail gunung, jalur, riwayat, pencapaian, teman, P3K, panduan, Kartu) memakai `PetaPenuh` (tanpa aura, tetap ada kisi titik). Rute yang memanggil `PageBackground(page:)` di Flutter memakai halaman itu (Notifikasi = Beranda, SOS/Akun/Lengkapi Profil = Pengaturan).
- `tnum` tersedia di keempat berkas Plus Jakarta Sans (dicek dari tabel GSUB). `tabular()` sudah dipakai di timer dan metrik Live.
- Ikon notifikasi: ketiga `setSmallIcon` memakai `ic_stat_hiqeo` (Flutter memakai satu ikon untuk semua kanal, termasuk SOS).
- Aset brand disalin ke `drawable-nodpi/` sebagai `hiqeo_logo_light.webp` (untuk tema gelap, seperti `HiqeoLogo` Flutter), `hiqeo_logo_dark.webp`, `ic_brand_google.png`, `ic_brand_apple.png`. Dipakai mulai 8B/8D.
- Ikon Lucide (K1): `lucide-static` 1.94.0 (tarball 8,3 MB, sha512 dicocokkan dengan `npm view dist.integrity`) diekstrak ke folder sementara; hanya `package/icons/*.svg` yang dibaca. `tools/sync-lucide-icons.mjs` mengambil semua `LucideIcons.<nama>` di `../app/lib` (129 nama, semuanya ada di paket) + `arrow-left`, lalu menulis 130 `ic_lucide_*.xml` (139 KB, bukan ±66 KB seperti perkiraan). Elemen `circle`/`ellipse`/`rect`/`line`/`polyline`/`polygon` diubah ke `pathData`; `fill="currentColor"` (titik di `palette` dan sejenisnya) menjadi `fillColor`. Skrip gagal bila nama hilang atau SVG memakai elemen/atribut lain. Dari 14 berkas lama hanya `ic_lucide_siren.xml` berubah (format angka `.707.707`, valid sejak API 24). `LucideIconsTest` mem-parse setiap `pathData` dengan `PathParser` Compose.
- Lint: 0 error. Peringatan naik dari 40 ke 156 karena `UnusedResources` (ikon dan aset brand yang baru dipakai di 8B–8E); `IconDuplicates` (ikon launcher) sudah ada sebelumnya.

### 8B

- Komponen baru di `ui/components/`: `HiqeoButton.kt` (`HiqeoButton`, `HiqeoButtonPair`, `HiqeoIconButton`, `Modifier.pressFeedback`), `HiqeoHeaders.kt` (`HiqeoTabHeader`, `Modifier.hiqeoContentWidth`), `TelemetrySurface.kt` (`TelemetrySurface`, `LocalFramedCards`, `OpenCanvasDivider`), `GradientCard.kt` (`MeshPalette`, `MeshInk`, `GradientCard`), `DotMatrixText.kt`, `HiqeoControls.kt` (`HiqeoStateView`, `SegmentedSelector`, `HiqeoChip`, `HiqeoSearchField`, `HiqeoSwitch`, `MenuRow`), `HiqeoOverlays.kt` (`HiqeoSheet`, `LocalHiqeoSnackbar`, `HiqeoSnackbarHost`, `HiqeoLogo`, `HiqeoSkeleton`). Token bayangan `HiqeoShadow` (telemetri, glow mesh) di `HiqeoTokens.kt`; gaya `HiqeoTabTitle` di `HiqeoTypography.kt`. Bayangan memakai `Modifier.dropShadow` (Compose UI 1.9+).
- `BackTopBar` ditulis ulang sesuai `HiqeoSubpageHeader` (API lama tetap, ditambah `trailing`). Tombol kembali kini `chevron-left` kaca seperti Flutter, jadi `ic_lucide_arrow_left.xml` dihapus dan `tools/sync-lucide-icons.mjs` tidak lagi punya daftar EXTRA (129 ikon).
- `HiqeoSnackbarHost` dipasang sekali di `HiqeoNavHost` (di atas navbar bila tampil, dan di atas IME/bilah navigasi).
- `Avatar` mendapat `onClick` dan tepi `surface` 1,5 dp.
- Penyimpangan:
  - Tidak ada dependensi `ui-test` Compose (K16), jadi `hiqeo_button_test.dart` di-port sebagai tes fungsi murni (`HiqeoButtonTest`: warna varian dan nilai skala/opasitas tekan).
  - `HiqeoSwitch`: posisi mati memakai track `secondary` + tepi/thumb `textSecondary`. `switchTheme` Flutter (track `hairline`, thumb `surface`) hampir tak terlihat di kartu putih (< 3:1).
  - `SegmentedSelector` langsung pindah saat reduce motion (Flutter 150 ms), sesuai rencana.
  - Semua palet mesh cerah, jadi tinta mesh berupa konstanta `MeshInk` (bukan `LocalMeshInk`). `GradientCard` mengisi `LocalContentColor` dengan `MeshInk.primary`.
  - `MenuRow` memakai ubin ikon `secondary` (tanpa kartu lipat mesh; K13). `HiqeoStateView` memakai `TelemetrySurface` berbingkai (bukan gradien `HiqeoGlassCard`).
  - Logo `hiqeo_logo_{light,dark}.webp` diperkecil dari 2048 px ke 512 px (batas `cacheWidth` Flutter): 300 KB menjadi 26 KB, dan `painterResource` tidak lagi men-decode bitmap 16 MB.
  - `GlassSurface` tetap memakai `Modifier.shadow` (token `HiqeoGlass`); belum dipindah ke `dropShadow`.
- Tes: `DotMatrixGlyphTest`, `MeshPaletteContrastTest` (22 palet, tinta ≥ 4,5:1 di 4 stop setelah kalibrasi, `ensureBrightStop`, `orderFourHues`), `HiqeoButtonTest`.
- Belum ada layar yang memakai komponen baru selain `BackTopBar`; pemakaiannya mulai 8C.

### 8C

- Kerangka tab bersama `HiqeoTabColumn` (di `HiqeoHeaders.kt`): `HiqeoTabHeader`, inset sistem, tepi 20 dp, ruang navbar, lebar isi K18, dan `PullToRefreshBox` opsional (indikator di bawah bilah status). `HiqeoTabHeader` mendapat `horizontalPadding`.
- Beranda: `feature/home/ui/BerandaScreen.kt` + `BerandaViewModel` (hanya membaca `TokenStore`, `TrackingRepository`, `NotificationsRepository`). `greetingForHour` di `feature/home/domain/Greeting.kt` dengan `GreetingTest` (port `beranda_data_test.dart`). Rute dipetakan lewat `BerandaLink`. `TabHome` dan string `home_guest`/`home_signed_in` dihapus.
- Profil: `ProfileScreen(onOpen: (ProfileLink) -> Unit, onOpenKartu)`, tiga `GradientCard` statistik (ditumpuk saat `fontScale` > 1,3), lencana sebagai pil, menu `MenuRow` dalam grup berbingkai, dan sheet "Foto profil" (`HiqeoSheet`) yang dibuka dari `HiqeoIconButton`.
- Peta, Lacak, Sosial memakai `HiqeoTabColumn`. Pesan inline Profil, Lacak, dan Sosial pindah ke snackbar lewat `SnackbarEffect` (baru, di `HiqeoOverlays.kt`).
- Sosial: tab Peringkat kini bagian dari daftar yang sama (`LazyListScope.leaderboardItems`), jadi header dan `SegmentedSelector` ikut tergulir. Gaya Leaderboard (8E) sekalian dikerjakan di sini: chip kategori, `HiqeoStateView`, peringkat #1 `leaderboardCrown`, dan baris Open Canvas. Pull-to-refresh memuat ulang komunitas atau peringkat sesuai tab.
- Penyimpangan:
  - Beranda tidak punya kartu masa tenggang Plus: Flutter juga tidak menampilkannya di Beranda.
  - Peta tanpa pull-to-refresh dan tanpa ikon `lock`: katalog dibaca dari aset lokal, dan status slot offline hanya ada di `PlusOfflineMapGuard` (ViewModel daftar tidak diubah, K16). Kunci tetap muncul saat membuka/mengunduh di Detail Gunung.
  - `HiqeoSheet` tidak lagi menerima `SheetState` (tipe eksperimental M3); sheet selalu terbuka penuh (`skipPartiallyExpanded`).

### 8D

- `HiqeoDialog` (di `HiqeoOverlays.kt`) menggantikan `AlertDialog` + `TextButton` di layar 8D: kartu berbingkai dengan ikon opsional, judul, pesan, tombol utama `HiqeoButton`, dan tombol kedua opsional. `onSecondary` dipakai bila tombol kedua menjalankan aksi lain (hapus peta penghalang, akhiri tanpa simpan); Back/ketuk luar selalu `onDismiss`. Dialog puncak dan basecamp memakai `dismissible = false`.
- `SlideToConfirm` ditulis ulang sesuai rencana: `systemGestureExclusion`, ketuk membuka `HiqeoDialog` yang sama dengan jalur TalkBack, haptik `Confirm` satu kali saat melewati ambang 0,85, `heightIn(min = 64.dp)`, label maks 2 baris, warna nonaktif `hairline`/`textSecondary`. Parameter baru `color` dan `icon`.
- Siap Naik: langkah gunung/jalur sebagai `MenuRow` (`mountain_snow`/`route`), kartu pilihan `periwinkleCrest`, checklist berikon dalam grup berbingkai, dan geser untuk mulai (`footprints`) di bawah daftar. Pesan izin lokasi tetap membuka pengaturan lokasi saat diketuk.
- Lacak Live: hero timer `rosewoodSummit`/`jadePulse` (DotMatrix), kanvas jejak tanpa bingkai (rute `textSecondary` 45 %), grid metrik berikon, kontrol bulat jeda/lanjut + selesai, dan pil SOS `warning` di header. Galat/notice pindah ke snackbar. Mode turun memakai hero `rosewoodSummit`.
- Detail Gunung: hero `alpenglowRose` dengan elevasi DotMatrix, jalur dipisah `OpenCanvasDivider`, metrik jarak/naik/waktu berikon, kartu unduh offline berbingkai dengan persentase dan progres, aksi `HiqeoButton` (2D/3D). Kedua prompt (batas slot gratis, data seluler) memakai `HiqeoDialog`.
- Peta Jalur / 3D: `MapTopBar` (tombol kembali kaca 44 dp + pil judul, `GlassTier.OverMap`) dan pil lapisan `HiqeoChip` di atas kaca pekat. Status galat/WebGL memakai `HiqeoStateView`.
- SOS: hero `crimsonBeacon`, hitung mundur DotMatrix (liveRegion assertive), kategori `HiqeoChip`, telepon 115/112 sebagai `SlideToConfirm` berikon `phone_call`, kontak WhatsApp sebagai `MenuRow`, status antrean berikon `wifi_off`/`circle_check`. `InfoCard` kini berbingkai dengan ikon dan dipakai juga oleh Kontak Darurat dan P3K.
- P3K: chip kategori `HiqeoChip`, topik sebagai `MenuRow` dalam grup berbingkai, langkah bernomor dengan gambar bersudut bulat.
- Kontak Darurat: kontak dalam kartu berbingkai dengan ubin ikon dan tombol hapus `HiqeoIconButton`, form dengan label terlihat dan pilihan kanal `HiqeoChip`, `HiqeoButtonPair` untuk permintaan masuk, pesan ke snackbar. `KeyboardType.Phone` sudah ada; kolom menggulir di dalam `safeDrawingPadding` (sudah memuat inset IME), jadi tidak perlu `imePadding` terpisah.
- Overlay SOS sekitar: `GradientCard` `crimsonBeacon` dengan ikon sirene dan `HiqeoButtonPair` (Tutup/Buka di Maps).
- Penyimpangan:
  - Tombol "Batalkan SOS" memakai varian Primary (bukan Inverse) agar kontras di kedua tema.
  - Peta Jalur tidak mendapat tombol lokasi baru: layar native tidak punya aksi lokasi (ViewModel tidak diubah, K16).
  - Selama `busy`, tombol hapus kontak disembunyikan (bukan dinonaktifkan): `HiqeoIconButton` tidak punya status nonaktif.
- Gerbang: hijau, lint 0 error / 105 peringatan (72 `UnusedResources`).

### 8E

- Riwayat: hero `amberMeadow` (atau `limeFjord` bila semua sesi jogging) dengan total jarak DotMatrix dan jumlah aktivitas, baris sesi Open Canvas (bentuk rute atau ikon, metrik jarak/waktu/naik berikon), Strava sebagai `MenuRow`, muat ulang lewat ikon di header, `HiqeoStateView` saat kosong.
- Detail riwayat: grid metrik berbingkai berikon, pil "Mencapai puncak", status peta (WebGL/berhenti/tanpa rute) berikon, tombol Kartu `HiqeoButton` + `share_2`. `SegmentSection` jadi Open Canvas dengan divider dan pil "Terberat"/"Paling stabil".
- Pencapaian: hero `streakPrismAurora` (streak DotMatrix + 8 titik minggu, menggantikan glyph teks), grid lencana 2 kolom berbingkai (`trophy` terbuka / `lock` terkunci, `pin` bila tersemat); ketuk lencana terbuka = sematkan/lepas.
- Kartu: pratinjau bersudut 22 dp dengan bayangan telemetri, preset sebagai `HiqeoChip`, foto latar lewat `MenuRow` (`image_plus`, hapus dengan `trash_2`), tombol bagikan tetap di bawah. Render Kartu tidak berubah.
- Paywall: kartu status + 5 manfaat berikon `check`, kartu paket mesh (`plusStarterAmber`, `plusStudentTeal`, `plusAnnualViolet`, selain itu `plusUltimaChampagne`), `HiqeoStateView` saat harga gagal dimuat.
- Akun: `BackTopBar` (sebelumnya tanpa tombol kembali), tamu melihat `HiqeoLogo` + tombol Google (logo berwarna, Primary) dan Apple (Inverse); akun masuk melihat kartu identitas, menu tautkan Google/ubah profil, tombol "Keluar" Secondary, dan "Hapus akun" sebagai tautan teks warning seperti `account_page.dart`.
- Lengkapi profil: tanpa tombol kembali selama `needsOnboarding` (wajib), label terlihat, `KeyboardOptions` (`Ascii` tanpa koreksi untuk username, `Words` untuk nama), tanggal lahir sebagai `MenuRow`, tombol simpan di luar area gulir.
- Pengaturan: grup berbingkai, tema lewat `SegmentedSelector` (Terang/Gelap/Ikuti sistem), status izin berikon dengan warna sukses/peringatan, `HiqeoSwitch`, kebijakan privasi sebagai `MenuRow`, `HiqeoLogo` + versi di kaki.
- Notifikasi, Teman, Info komunitas: baris Open Canvas dengan avatar/ikon, `HiqeoSearchField`, aksi sebagai `HiqeoChip`, `HiqeoStateView`, `HiqeoDialog`. Form buat/ubah komunitas dan Laporkan pindah ke `HiqeoSheet`.
- Profil publik: identitas + `badge_check` resmi, tiga `GradientCard` statistik (`StatCards`, dipakai bersama Profil), pendakian terbaru Open Canvas, lencana sebagai pil, lapor lewat ikon `shield_alert` di header.
- Ruang chat: ikon bisukan/info di header, pemberitahuan berbingkai, composer kaca (media/rekam sebagai `HiqeoIconButton`, kolom isi, tombol kirim bulat), saran sebutan dengan avatar, aksi pesan dan bisukan lewat `HiqeoSheet`, ulangi/buang sebagai chip. Warna bubble tidak diubah agar kontras sorotan sebutan (7C) tetap ≥ 4,5:1.
- Panduan Pemula, Strava, Cuaca: chip `HiqeoChip`, kartu topik berbingkai dengan chevron, navigasi langkah ikon, tip/peringatan sebagai callout berikon; Strava di `HiqeoSheet` dengan baris Open Canvas; Cuaca berbingkai dengan suhu besar, hari berikutnya per baris, peringatan berikon.
- Keyboard: ketujuh layar ber-form dari 1.4 kini menerima inset IME. Layar penuh memakai `safeDrawingPadding()` (inset `safeDrawing` sudah memuat `ime`), tab memakai `HiqeoTabColumn` (padding dari `safeDrawing`), dan form di sheet mengandalkan inset bawaan `ModalBottomSheet`. Belum diuji di HP fisik.
- Penyimpangan:
  - Kartu tidak memakai chrome editor gelap: layar mengikuti tema agar konsisten dengan latar halaman; pratinjau tetap menampilkan render asli.
  - `SegmentedSelector` belum mendukung ikon, jadi pemilih tema hanya berlabel (tanpa `sun`/`moon`/`smartphone`).
  - Profil publik memakai `mintGlacier` sebagai pengganti `glacierSapphire` (belum di-port dari Flutter).
  - Tidak ada ikon `log-out`/`pencil` di set Lucide yang dihasilkan; "Keluar" mengikuti Flutter (tombol tanpa ikon) dan "Ubah profil" memakai `user`.
  - Tombol aksi yang di Flutter dinonaktifkan selama `busy` kadang disembunyikan (chip/`HiqeoIconButton` tidak punya status nonaktif).
  - `DatePickerDialog` tetap memakai `TextButton` M3 (warna sudah dari skema Hiqeo, 8A).
- Gerbang: hijau, lint 0 error / 80 peringatan (47 `UnusedResources`).
