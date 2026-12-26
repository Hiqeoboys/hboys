# Audit UI tersisa: Android native

Tanggal: 23 Desember 2026. Cabang `feat/android-native`, commit `0fe36d7`.

Audit ini hanya membaca kode; tidak ada kode aplikasi yang diubah. Pembandingnya adalah kode Flutter di `../app/lib/`. Tidak ada build, tes, atau pemeriksaan di emulator/HP selama audit, jadi temuan yang bergantung pada tampilan nyata ditandai **[cek di HP]**.

Lokasi berkas relatif terhadap `app/src/main/kotlin/id/nama/hiqeo/`. Nomor baris merujuk ke commit di atas.

**Status 23 Desember 2026:** Batch 1 (Keselamatan), Batch 2 (Kesan pertama dan jalan buntu), Batch 3 (Penyeragaman komponen), Batch 4 (Polish layar sekunder), dan Batch 5 (Kartu dan berbagi) selesai di kode, menunggu uji di HP fisik. Baris yang terkait di bawah sudah diperbarui.

**Status 24 Desember 2026:** Batch 6A (Kelola Langganan dan Verifikasi Pelajar), 6B (peta riwayat layar penuh), dan 6C (video Rekap) selesai di kode, menunggu uji di HP fisik. Dengan ini Batch 6 selesai di kode.

**Status 25 Desember 2026:** Batch 7 (login Google, kinerja HP low-end, perpindahan tab, unduhan peta) selesai di kode, menunggu uji di HP fisik.

**Status 25 Desember 2026 (2):** Batch 8 (Lacak, Beranda, Analitik, Riwayat, Kartu, Profil publik, dan Cuaca Rute) selesai di kode, menunggu uji di HP fisik.

**Status 26 Desember 2026:** Batch 10 (kartu cuaca Beranda, pemuatan, bingkai paket, centang admin, dan saringan Riwayat) selesai di kode, menunggu pemasangan backend dan uji di HP fisik. Kerangka bertonal dari Batch 2 sampai 5 diganti `HiqeoLoading`, dan tombol SOS di header Beranda dihapus.

## Ringkasan

- **Tidak ada rute stub.** Ke-30 rute di `ui/HiqeoNavHost.kt` membuka layar sungguhan. Yang belum ada adalah fitur Flutter tertentu (bagian 2).
- **Area terlemah adalah Keselamatan** (sudah dikerjakan di Batch 1). SOS, overlay SOS sekitar, Kontak Darurat, dan slider geser belum ikut batch paritas terakhir.
- **Satu temuan bukan soal tampilan, tetapi paling mendesak:** menekan Back saat hitung mundur SOS membuat SOS tidak pernah terkirim, tanpa pemberitahuan. Lihat K-1 (sudah diperbaiki).
- **Sisa komponen stok Material 3 terkumpul di satu layar:** Kontak Darurat (sudah diganti).
- **Lengkapi Profil** adalah layar pertama pengguna baru, dan tampilannya paling jauh dari Flutter (sudah dikerjakan di Batch 2).

### Temuan yang perlu didahulukan

| Kode | Temuan | Lokasi |
|---|---|---|
| K-1 (selesai) | Back saat hitung mundur menghancurkan `SosViewModel`. `countdownJob` ikut batal, sehingga SOS tidak terkirim dan pengguna tidak diberi tahu. Tidak ada `BackHandler` di layar ini. | `feature/safety/ui/SosViewModel.kt:146`, `feature/safety/ui/SosScreen.kt` |
| K-2 (selesai) | Back saat SOS aktif mematikan sirene dan senter tanpa konfirmasi (`onCleared()`). SOS di server tetap aktif dan bisa dibuka lagi. Flutter memakai `PopScope` dengan dialog "Matikan SOS?". | `feature/safety/ui/SosViewModel.kt:304` |
| K-3 (selesai) | Teks putih di atas `warning` pada tema gelap hanya berkontras 3,16:1 (batas 4,5:1) di pil SOS Lacak Live. Merah tetap `#B82934` yang sudah dipakai di tempat lain memberi 6,17:1. | `feature/tracking/ui/LiveTrackingScreen.kt:244` |
| K-4 (selesai) | Layar Estimasi kosong total, tanpa tombol kembali, selama rute belum termuat. Bila gunung atau jalur tidak ada di katalog, layar tetap kosong selamanya. | `feature/preparation/ui/EstimasiScreen.kt:103`, `PreparationViewModel.kt:198` |
| K-5 (selesai) | Peta Mapbox tidak punya penanganan gagal muat. Tanpa sinyal dan tanpa paket offline, peta kosong tanpa penjelasan. | `feature/map/ui/TrailMapLayers.kt:59` |

## 1. Inventaris layar dan sub-komponen

Status: `Belum Ada UI / Stub`, `Masih Polos`, `Perlu Polish Lanjutan`, `Sudah Matang`. Baris berstatus `Sudah Matang` tetap mencantumkan celah kecil bila ada.

### 1.1 Kerangka aplikasi

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| Navigasi dan navbar kaca: `ui/HiqeoNavHost.kt`, `ui/nav/` | Sudah Matang | Batch 4: `KontakDarurat` dan `ProfilPublik` terdaftar di `backgroundPageFor`; ketukan tab bergetar. **[cek di HP]** | Rendah |
| Splash dan mulai aplikasi: `MainActivity.kt` | Perlu Polish Lanjutan | Batch 2: izin notifikasi ditawarkan setelah masuk akun, dan sesi aktif membuka Lacak Live satu kali. Bila GPS atau izin lokasi mati saat aplikasi dibuka, pemberitahuannya baru terlihat di tab Lacak. Tema bisa berkedip satu frame bila pilihan pengguna berbeda dari sistem **[cek di HP]**. | Sedang |
| Snackbar global: `ui/components/HiqeoOverlays.kt` | Sudah Matang | Batch 3: `SnackbarEffect` mewajibkan callback pengosong, dan pesan dikosongkan tepat saat tampil. | Rendah |
| Sheet: `GlassSheetHost`, `HiqeoSheet` | Sudah Matang | Batch 3: satu gaya. `HiqeoSheet` kini isi berjudul di dalam `GlassSheetHost`, sehingga snackbar tampil di atas tirainya. **[cek di HP]** | Rendah |
| Dialog: `HiqeoDialog` | Sudah Matang | Batch 3: satu dialog dengan tombol bertumpuk 52 dp dan varian destruktif. `HiqeoAlertDialog` dihapus. | Rendah |
| State kosong: `HiqeoStateView`, `PlusEmptyState` | Sudah Matang | Dua komponen untuk kebutuhan yang sama, dengan gaya sedikit berbeda. | Rendah |

### 1.2 Beranda, Notifikasi, dan Persiapan

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| Beranda: `feature/home/ui/BerandaScreen.kt` | Sudah Matang | Batch 4: tarik-untuk-segarkan, kartu tanpa sesi membuka tab Lacak, dan tombol Panduan memakai Plus Jakarta Sans. **[cek di HP]** | Rendah |
| Kartu cuaca Beranda | Sudah Matang | Batch 8: berganti sendiri tiap 3 detik tanpa titik penanda (menggantikan geser manual Batch 4). Batch 4: gunung yang direncanakan di halaman pertama, dan keadaan memuat serta gagal. Angka karangan Flutter dihapus. **[cek di HP]** | Rendah |
| Notifikasi: `feature/notifications/ui/NotificationsScreen.kt` | Sudah Matang | Batch 2: tamu mendapat tombol "Masuk". Batch 3: kerangka baris dan `HiqeoPullToRefresh`. Item tanpa tujuan tidak memberi respons saat diketuk. | Rendah |
| Siap Naik: `feature/preparation/ui/SiapNaikScreen.kt` | Sudah Matang | Header dibuat sendiri (21 sp), bukan `BackTopBar`. `OpenCanvasChip` menggandakan `HiqeoChip`. | Rendah |
| Sheet Pilih gunung & jalur (`MountainPicker`) | Sudah Matang | Batch 4: kolom cari dan saringan provinsi yang sama dengan tab Peta. **[cek di HP]** | Rendah |
| Estimasi: `feature/preparation/ui/EstimasiScreen.kt` | Sudah Matang | Batch 2: kerangka saat memuat dan keadaan "Jalur tidak ditemukan" (K-4). Pemilih jam masih `TimePickerDialog` Material 3, sama seperti Flutter. | Rendah |
| Cuaca Rute: `feature/weather/ui/CuacaRuteScreen.kt` | Sudah Matang | Batch 3: label kartu mesh dan sumbu grafik 11 sp. **[cek di HP]** | Rendah |

### 1.3 Peta

`WeatherGlanceCard` sudah tidak ada. Penggantinya adalah baris ringkasan di Detail Gunung dan `WeatherGlanceSheet`.

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| Daftar gunung: `feature/map/ui/MountainListScreen.kt` | Sudah Matang | Batch 2: judul kosong tidak lagi bisa menyebut "null". | Rendah |
| Detail Gunung: `MountainDetailScreen.kt` | Sudah Matang | Batch 3: hapus peta memakai gaya destruktif. Header dibuat sendiri (22 sp). | Rendah |
| Sheet ringkas Cuaca dan Estimasi: `RouteGlanceSheets.kt` | Sudah Matang | Batch 4: kerangka saat memuat dan keadaan berikon saat prakiraan belum tersimpan. | Rendah |
| Informasi Jalur: `TrailGuideSection.kt` | Sudah Matang | Tidak ada. | Rendah |
| Pratinjau jalur: `TrailPreviewMap.kt` | Sudah Matang | Batch 2: jalur tetap digambar dengan pil penjelasan saat peta dasar gagal (K-5). **[cek di HP]** | Rendah |
| Peta Jalur: `TrailMapScreen.kt` | Sudah Matang | Batch 2: kartu penjelasan dan "Coba lagi" saat peta gagal (K-5), ikon status bar terang di atas tirai gelap pada tema gelap dan satelit **[cek di HP]**. Batch 4: semua kontrol peta bergetar. | Rendah |
| Panel Petunjuk, Kompas, HUD, info titik | Sudah Matang | Tombol ikon 44 dp. SOS hanya muncul saat petunjuk memakai mode garis lurus. | Rendah |
| Peta 3D cadangan: `Trail3DScreen.kt` | Sudah Matang | Hanya tampil bila token Mapbox kosong. Batch 4: spinner berlabel dan "Coba lagi" pada keadaan gagal dan berhenti. | Rendah |

### 1.4 Lacak dan Analitik

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| Hub Lacak: `feature/tracking/ui/LacakHomeScreen.kt` | Sudah Matang | Tidak ada. | Rendah |
| Lacak Live: `LiveTrackingScreen.kt`, `LiveGauges.kt` | Sudah Matang | Pil SOS kini 6,17:1 dan 48 dp (K-3 selesai). | Rendah |
| Alur izin rekam: `TrackingPermissions.kt` | Sudah Matang | Batch 2: alasan sebelum dialog sistem, "Buka pengaturan" saat ditolak permanen, dan penjelasan langkah perkiraan. Optimasi baterai masih hanya ada di Pengaturan. | Rendah |
| Analitik Lanjutan: `feature/analytics/ui/` | Sudah Matang | Batch 3: Bandingkan segmen memakai sheet kaca. | Rendah |
| Rekap Tahunan: `feature/recap/ui/RecapScreen.kt` | Sudah Matang | Batch 6C: video 9:16 dari hari terberat, dengan peta Topo atau Satelit. | Rendah |

### 1.5 Keselamatan

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| SOS: `feature/safety/ui/SosScreen.kt` | Sudah Matang | Batch 1: penjaga Back, cincin garis, koordinat 5 desimal, elevasi/akurasi/baterai, dan kisi 2 × 2. **[cek di HP]** | Rendah |
| Pesan status di layar SOS | Sudah Matang | Batch 1: judul dan pesan dua baris tetap, pil status jujur, dan tangga status empat baris. | Rendah |
| Slider geser: `SlideToConfirm.kt` | Sudah Matang | Batch 1: tinta mesh, ikon gembok saat nonaktif, dan cincin mengikuti geseran. **[cek di HP]** | Rendah |
| Overlay SOS sekitar: `NearbySosOverlay.kt` | Sudah Matang | Batch 1: modal dengan baris berikon, jarak, koordinat, Salin, dan "Buka di Maps". Tanpa animasi masuk. **[cek di HP]** | Rendah |
| Kontak Darurat, layar dan sheet: `EmergencyContactsScreen.kt` | Sudah Matang | Batch 1: seluruh kontrol Hiqeo, keadaan memuat/kosong/tamu/gagal cari, dan pesan lewat snackbar. | Rendah |
| Panduan Keselamatan (P3K): `FirstAidScreens.kt` | Sudah Matang | Batch 3: kerangka daftar topik, pil SOS dan chip 48 dp. | Rendah |

### 1.6 Sosial

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| Daftar komunitas: `feature/social/ui/SocialScreen.kt` | Sudah Matang | Batch 3: kerangka daftar. Tidak ada pencarian komunitas. Unread hanya titik, tanpa jumlah. | Rendah |
| Leaderboard: `LeaderboardTab.kt` | Sudah Matang | Batch 3: indikator tarik mengikuti muat ulang kategori yang tampil. Batch 4: angka `tabular()`, tombol "Buka Pengaturan", dan haptik kategori. Peringkat sendiri di luar 100 besar tidak bisa ditampilkan karena server tidak mengirimnya. | Rendah |
| Ruang chat: `CommunityChatScreen.kt`, `ChatRoomChrome.kt`, `ChatBubbles.kt`, `ChatComposer.kt` | Sudah Matang | Batch 3: kerangka gelembung dan label "Komunitas" 11 sp. Batch 4: ruang kosong memakai `HiqeoStateView`. | Rendah |
| Sheet chat, penampil, dan pratinjau media: `ChatSheets.kt`, `ChatMedia.kt` | Sudah Matang | Batch 4: "Menunggu jawabanmu di Teman" membuka Teman, dan media yang gagal dimuat punya "Coba lagi" di gelembung maupun penampil. **[cek di HP]** | Rendah |
| Dialog Lapor: `ReportDialog.kt` | Sudah Matang | Batch 3: baris pilihan 48 dp. | Rendah |
| Teman: `FriendsScreen.kt` | Sudah Matang | Batch 2: tamu mendapat "Masuk", catatan Plus mendapat "Lihat Paket". | Rendah |

### 1.7 Profil, Akun, dan Pengaturan

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| Profil: `feature/profile/ui/ProfileScreens.kt` | Sudah Matang | Batch 4: ajakan masuk tamu pindah ke bawah identitas (menggantikan tombol "Masuk" Batch 2), dan "Kartu Pendakian" tanpa sesi membuka dialog penjelasan. | Rendah |
| Profil publik (`PublicProfileScreen`) | Sudah Matang | Batch 2: catatan Plus dan tamu punya tombol. Batch 4: tarik-untuk-segarkan, tombol ke Teman, dan keadaan "Profil tidak ditemukan" yang terpisah dari masalah sinyal. | Rendah |
| Lengkapi Profil: `feature/auth/ProfileOnboardingScreen.kt` | Sudah Matang | Batch 2: Piko yang bereaksi, kartu, ikon kolom, cek username langsung, dan Back yang menawarkan pilihan. **[cek di HP]** | Rendah |
| Akun: `AccountScreen.kt`, `AccountSheets.kt` | Sudah Matang | Tidak ada tanda proses saat keluar, ganti, atau hapus akun; tombol hanya mati. | Rendah |
| Dialog tanggal lahir: `BirthDateDialog.kt` | Sudah Matang | Batch 3: tombol sama dengan `HiqeoDialog`. `DatePicker` Material 3 yang sudah diberi warna; Flutter memakai roda tanggal. | Rendah |
| Pengaturan: `SettingsScreen.kt` | Sudah Matang | Batch 2: tautan privasi disalin bila HP tanpa peramban, dan catatan cadangan mendapat "Lihat Paket". Bagian visibilitas dan cadangan masih hilang tanpa penjelasan bagi tamu. | Rendah |

### 1.8 Riwayat, Pencapaian, Kartu, Strava, dan Plus

| Layar / komponen | Status | Celah spesifik | Prioritas |
|---|---|---|---|
| Daftar Riwayat: `feature/history/ui/HistoryScreens.kt` | Sudah Matang | Batch 4: "Mulai aktivitas" saat kosong. Tombol Strava hilang bagi tamu tanpa penjelasan. | Rendah |
| Detail Riwayat: `HistoryDetailScreen.kt`, `SessionReportSections.kt` | Sudah Matang | Batch 3: label 11 sp, putar ulang dan pemilih segmen 48 dp. Batch 4: "Kembali" saat sesi tidak ditemukan dan "Coba lagi" saat peta berhenti. Batch 6B: tombol perbesar membuka peta layar penuh. | Rendah |
| Peta Riwayat layar penuh: `HistoryMapScreen.kt` | Baru (Batch 6B) | Mapbox, putar ulang, satelit, 3D, zoom, dan panel ringkas. Dibuka dari Detail Riwayat dan Profil Publik. | Rendah |
| Segmen jalur: `SegmentSection.kt` | Sudah Matang | Batch 4: tiap angka punya label dan kolom sendiri, `tabular()`. `DeltaBar` tidak dipakai karena bagian ini tidak punya sesi pembanding (K9). | Rendah |
| Pencapaian: `feature/achievements/ui/AchievementsScreen.kt` | Sudah Matang | Batch 3: sheet kaca, kerangka, dan saringan 48 dp. Batch 4: `HiqeoButton` dan `HiqeoStateView`. Batch 5: "Bagikan Streak" dan "Bagikan Lencana" membuka editor kartu. | Rendah |
| Editor Kartu: `feature/kartu/ui/KartuScreen.kt`, `KartuTools.kt` | Sudah Matang | Batch 5: 14 preset bergambar kecil dari kartu pengguna, 7 rasio, teks, warna, geser dan zoom foto, simpan ke galeri (Batch 8: statistik juga bisa digeser, diperbesar, dan diwarnai bebas), serta kartu Streak dan Lencana. Enam preset dan latar video ditunda (lihat Batch 5). **[cek di HP]** | Rendah |
| Sheet Strava: `feature/strava/ui/StravaImportSheet.kt` | Sudah Matang | Batch 3: sheet kaca, dan daftar bergulir bersama isi sheet sehingga tidak terpotong **[cek di HP]**. Batch 4: kerangka sejak muat pertama, keadaan "Strava belum terhubung", dan tombol "Impor". | Rendah |
| Paywall: `feature/plus/ui/PaywallScreen.kt` | Sudah Matang | Batch 4: isi Syarat dan Privasi lengkap, dan Privasi membuka halaman web. Belum ada halaman web untuk Syarat. Batch 6A: Paket Pelajar meminta verifikasi, dan tab paket 48 dp. | Rendah |
| Kelola Langganan: `feature/plus/ui/ManageSubscriptionScreen.kt` | Baru (Batch 6A) | Status, tanggal, masa tenggang, riwayat, dan tautan Google Play. | Rendah |
| Verifikasi Pelajar: `feature/plus/ui/StudentVerificationScreen.kt` | Baru (Batch 6A) | Email kampus dengan OTP, atau foto/PDF kartu. | Rendah |
| Halaman terkunci dan pemberitahuan Plus: `PlusWidgets.kt` | Sudah Matang | Batch 2: `PlusNotice` punya slot tombol. | Rendah |
| Panduan Pemula: `feature/guides/ui/` | Sudah Matang | Tidak ada. | Rendah |

### 1.9 Pemeriksaan lintas layar

| Hal | Hasil |
|---|---|
| Padding bawah dan navbar kaca | Aman. Tab utama memakai `NavBarReservedHeight`, sub-halaman memakai `safeDrawingPadding` atau `navigationBars`. |
| Kontras teks sekunder | Aman: 6,74:1 di tema terang dan 8,00:1 di tema gelap terhadap latar. |
| Kontras lain | Pil SOS sudah diperbaiki (K-3). `success` sebagai warna isi di tema terang 2,93:1, jadi hanya boleh untuk titik atau ikon yang ditemani teks. |
| Target sentuh | Batch 3: semua yang di bawah 44 dp dinaikkan. Kontrol yang digambar 44 dp tetap, karena Compose memperluas area ketuknya ke 48 dp. Kolom minggu di kartu streak lebarnya sekitar 35 dp karena delapan kolom harus muat di 360 dp. |
| Teks di bawah 11 sp | Batch 3: tidak ada lagi, selain batas bawah teks yang mengecil otomatis (8-9 sp). |
| Haptik | Batch 4: Kontak Darurat, kategori Leaderboard, kontrol peta, dan tab navbar. `HiqeoPillButton` bergetar seperti `HiqeoButton` untuk aksi utama. |
| Tarik-untuk-segarkan | Batch 4: Beranda dan Profil publik. Pencapaian dihitung lokal, jadi tidak wajib. |
| Sisa Material 3 lain | Tidak ditemukan `PrimaryTabRow`, `Switch`, atau `AlertDialog` standar. |

## 2. Fitur dan halaman Flutter yang belum di-port

Ini pekerjaan fitur, bukan polish.

| Fitur | Sumber Flutter | Keadaan di Android |
|---|---|---|
| Kartu Perangkat dan ekspor GPX | `plus/presentation/manage_subscription_page.dart` | Tidak ikut Batch 6 (K13). Bagian lain halaman ini sudah ada. |
| 6 preset kartu dan latar video | `kartu/presentation/` | 14 dari 20 preset ada, dengan latar foto, gradien, atau warna polos. Alasannya ada di Batch 5. |
| Panduan baterai dari layar rekam | `onboarding/permission_onboarding_page.dart` | Izin sudah dijelaskan di alur rekam (Batch 2). Optimasi baterai hanya ada di Pengaturan. |
| Impor `.tcx` dan `.fit` | `strava/domain/strava_file_parser.dart` | GPX saja; keputusan K6. |
| Kamera di dalam chat | `social/presentation/community_camera_page.dart` | Sengaja diganti kamera sistem. |

Tidak perlu di-port:

- `auth/presentation/profile_onboarding_page.dart` dan `showBodyMetricsDialog` tidak dipanggil dari mana pun di Flutter.
- Rute `/plus/leaderboard` (beserta sheet persetujuannya) tidak dituju oleh halaman lain di Flutter. Leaderboard sudah ada di tab Sosial.
- `map/presentation/offline_sheet.dart` sudah tergantikan oleh unduhan di Detail Gunung.
- `glass_diagnostics_page.dart` dan `debug_simulation_panel.dart` hanya alat debug.

## 3. Saran yang lebih baik dari Flutter

1. **Kontak Darurat jangan ditiru (selesai di Batch 1).** Versi Flutter juga memakai form stok. Pakai `HiqeoOutlinedField`, `HiqeoButton`, `SegmentedSelector`, dan avatar di hasil pencarian.
2. **SOS sekali ketuk dari Beranda (selesai di Batch 4).** Di kedua aplikasi SOS tersembunyi di "Fitur Lainnya". Beri ikon tetap di header Beranda.
3. **Kartu cuaca mengikuti gunung yang direncanakan (selesai di Batch 4)** di Siap Naik. Pergantian halamannya otomatis tiap 3 detik sejak Batch 8, atas permintaan pengguna.
4. **Minta izin notifikasi pada saat yang tepat (selesai di Batch 2),** yaitu setelah masuk akun atau saat menambah kontak darurat, dengan satu kalimat alasan.
5. **Setiap pesan buntu diberi tombol (selesai di Batch 2).** Tamu mendapat "Masuk", gerbang Plus mendapat "Lihat Paket", dan petunjuk privasi mendapat "Buka Pengaturan". Cukup tambahkan slot tombol di `PlusNotice`.
6. **Peringkat sendiri selalu terlihat** di bawah Leaderboard, termasuk saat di luar daftar. Diperiksa di Batch 4: `GET /v1/leaderboard` hanya mengirim maksimal 100 entri tanpa peringkat pemanggil, jadi ini butuh perubahan backend.
7. **Satu gaya sheet dan satu gaya dialog (selesai di Batch 3).** Sheet memakai `GlassSheetHost`. Dialog memakai `HiqeoDialog`, bukan `HiqeoAlertDialog`, karena tombol bertumpuk tidak terpotong oleh label panjang atau huruf besar.
8. **Data tubuh untuk kalori.** Flutter punya dialognya tetapi tidak pernah membukanya, dan Android selalu menghitung dengan 170 cm / 65 kg. Tambahkan dua kolom di Akun, atau tulis asumsi itu di dekat angka kalori. Teks di Akun dan Lengkapi Profil yang menyebut tanggal lahir dipakai untuk kalori sudah dikoreksi di Batch 2; datanya sendiri belum ada.
9. **Font "Buka Panduan Lengkap" di Beranda (selesai di Batch 4).** Android tadinya meniru kekeliruan font Flutter; kini memakai Plus Jakarta Sans.
10. **Pemilih preset Kartu berupa gambar kecil (selesai di Batch 5)** dari kartu pengguna sendiri, bukan nama preset.

## 4. Usulan batch pengerjaan

Setiap batch selesai bila perintah Gradle di `CLAUDE.md` hijau dan layarnya sudah dicek di HP fisik pada tema terang dan gelap.

### Batch 1: Keselamatan (Tinggi) — kode selesai, menunggu uji di HP fisik

Berkas: `feature/safety/`, `core/push/PushHandling.kt`, `LiveTrackingScreen.kt`.

- [x] `BackHandler` di SOS untuk hitung mundur dan SOS aktif, dengan dialog "Batalkan SOS?" dan "Matikan SOS?" (K-1, K-2).
- [x] Hero SOS baru: cincin garis, status GPS, koordinat, elevasi, akurasi, baterai. `SlideToConfirm` dipertahankan (bukan `SwipeToStartSlider`) karena punya pengaman gestur Back dan aksi TalkBack.
- [x] Kisi 2 × 2 aksi cepat dengan tanda "Tersalin".
- [x] Overlay SOS sekitar menjadi modal dengan baris berikon, jarak, koordinat, dan "Buka di Maps".
- [x] Kontak Darurat dengan komponen Hiqeo beserta keadaan memuat, kosong, dan tamu.
- [x] Warna pil SOS Lacak Live (K-3).

Ditemukan dan diperbaiki selama pengerjaan:

- Mematikan SOS yang belum mendapat GPS saat sudah masuk akun dan offline membuat aplikasi crash (`SQLiteConstraintException` di antrean SOS).
- Ketukan "Batal" yang tiba tepat setelah hitung mundur habis mengembalikan layar ke siaga, padahal SOS tetap dikirim.
- SOS yang dimatikan saat GPS masih dicari tetap terkirim ke server.
- SOS yang waktu kirimnya habis di HP tetapi sudah diterima server tidak pernah dibatalkan di server. Kini batal selalu dikirim.
- Di HP tanpa WhatsApp, pesan otomatis membuka browser dan menutupi layar SOS. Kini muncul saran kirim SMS.
- Teks permintaan kontak terbalik: "ingin jadi kontak daruratmu" menjadi "ingin menjadikanmu kontak darurat".

Ukuran selesai (terpenuhi): tidak ada lagi impor `Button`, `OutlinedButton`, `TextButton`, `FilterChip`, atau `OutlinedTextField` Material 3 di `feature/safety`. Back saat hitung mundur tidak pernah membatalkan SOS tanpa pemberitahuan.

**[cek di HP]** untuk Batch 1:

1. Geser SOS saat sesi mendaki: cincin mengikuti jari, getar di ambang, dan geser dari tepi kiri tidak memicu Back.
2. Back lewat gestur saat hitung mundur dan saat SOS aktif: dialog muncul, sirene tetap bunyi sampai "Matikan SOS" ditekan.
3. Sirene dan senter sungguhan menyala, lalu mati bersama SOS. Emulator diuji tanpa suara.
4. Dengan akun: status "Terkirim" saat online, dan "Antre" lalu terkirim saat sinyal kembali.
5. Push SOS sekitar dari HP kedua: modal, getar, jarak, dan "Buka di Maps".
6. Pil SOS Lacak Live di luar ruang pada tema gelap.
7. Koordinat dan pesan status terbaca di bawah matahari.
8. "Pilih dari kontak HP" serta undangan akun Hiqeo (Terima/Tolak).

### Batch 2: Kesan pertama dan jalan buntu (Tinggi/Sedang) — kode selesai, menunggu uji di HP fisik

Berkas: `ProfileOnboardingScreen.kt`, `MainActivity.kt`, `EstimasiScreen.kt`, `TrailMapScreen.kt`, `TrackingPermissions.kt`, `FriendsScreen.kt`, `NotificationsScreen.kt`, `ProfileScreens.kt`, `PlusWidgets.kt`, `SettingsScreen.kt`.

- [x] Lengkapi Profil dengan Piko, kartu, ikon kolom, cek username langsung, dan penanganan Back.
- [x] Keadaan memuat dan gagal di Estimasi (K-4) dan peta (K-5).
- [x] Tombol aksi di semua pesan tamu, Plus, dan izin yang ditolak.
- [x] Izin notifikasi pada saat yang tepat; sesi aktif dibuka kembali saat aplikasi dimulai.
- [x] Penjagaan `ActivityNotFoundException` di Pengaturan.

Ditemukan dan diperbaiki selama pengerjaan:

- Flutter mencocokkan `reason` cek username dengan `taken`, `blocked`, dan `invalid_format`, padahal backend mengirim kalimat. Akibatnya username yang sudah dipakai tampil sebagai "gagal mengecek". Android menampilkan kalimat server apa adanya.
- Endpoint cek username tidak mengenal pemiliknya, jadi username milik sendiri dijawab "sudah dipakai". Android menganggapnya tersedia tanpa bertanya.
- Tamu di layar Teman dan Notifikasi memicu permintaan yang pasti gagal. Kini daftar dimuat hanya bila ada akun, dan dimuat ulang saat pengguna kembali dari halaman masuk.
- Bila server menolak pembuatan komunitas karena paket sudah berakhir, pesannya kini membuka gerbang Plus.
- Tanpa sinyal, titik basecamp, pos, dan puncak ikut hilang dari Peta Jalur karena ubinnya menunggu huruf label yang gagal diunduh. Kini huruf label digambar HP sendiri.
- Layar SOS menyuruh tamu masuk akun tanpa menyediakan jalannya. Kini ada baris "Masuk akun" di daftar bawah.

Ukuran selesai (terpenuhi): tidak ada layar kosong tanpa tombol kembali, dan setiap pesan "butuh Plus" atau "masuk dulu" punya tombol.

**[cek di HP]** untuk Batch 2:

1. Akun baru: Piko melihat ke kolom yang diisi, menutup mata saat memilih tanggal, menggeleng saat username ditolak, dan melompat setelah tersimpan.
2. Username yang sudah dipakai, mode pesawat saat mengetik, lalu sinyal kembali: status berubah tanpa mengetik ulang.
3. Keyboard terbuka di layar 360 dp: kolom yang diisi dan tombol simpan tetap terjangkau.
4. Back di Lengkapi Profil: dialog muncul; "Keluar dari akun" kembali ke mode tamu.
5. Mode pesawat dengan jalur yang belum diunduh: garis jalur, kartu "Peta dasar belum tersimpan", dan "Coba lagi". Ulangi dengan jalur yang sudah diunduh: tanpa kartu.
6. Ikon status bar di Peta Jalur pada tema gelap, satelit, dan 3D.
7. Tolak lokasi dua kali saat mulai merekam: "Buka pengaturan" membuka halaman izin yang benar. Ulangi untuk "Perkiraan" dan untuk izin aktivitas fisik.
8. Tawaran notifikasi muncul sekali setelah masuk akun, tidak saat pertama dibuka.
9. Hentikan aplikasi dari daftar aplikasi terbaru saat merekam, lalu buka lagi: Lacak Live terbuka sekali; pindah tab lalu kembali dari layar mati tidak menarik kembali ke sana.
10. Tamu: tombol "Masuk" di Teman, Notifikasi, Profil, dan SOS.

### Batch 3: Penyeragaman komponen (Sedang) — kode selesai, menunggu uji di HP fisik

Berkas: `ui/components/`, lalu pemakainya.

- [x] Satu gaya sheet: Lencana, Strava, dan Bandingkan segmen pindah ke `GlassSheetHost`.
- [x] Satu gaya dialog dengan varian destruktif (hapus peta, akun, kontak, teman, pesan; "Akhiri tanpa simpan").
- [x] `HiqeoSkeleton` menggantikan spinner satu halaman di Pencapaian, Notifikasi, P3K, Sosial, dan chat. (Diganti `HiqeoLoading` di Batch 10.)
- [x] `SnackbarEffect` selalu mengosongkan pesan saat tampil.
- [x] Target sentuh di bawah 44 dp dinaikkan ke 48 dp; teks di bawah 11 sp dinaikkan ke 11 sp.
- [x] `HiqeoPullToRefresh` di Notifikasi dan indikator Leaderboard.

Ditemukan dan diperbaiki selama pengerjaan:

- `GlassSheetHost` tidak bisa ditutup dengan menggeser isi yang bergulir. Kini geseran di ujung atas menurunkan sheet, seperti bottom sheet sistem.
- Daftar Strava bergulir di dalam kolom yang tidak bergulir. Kini seluruh isi sheet bergulir bersama.
- Setelah pesan dikosongkan, tab Sosial akan mengulang pesan "Offline" setiap kali dibuka. Kini hanya tarikan pengguna yang memunculkannya lagi.
- Muat ulang Leaderboard mengganti daftar dengan kerangka. Kini daftar lama tetap tampil di bawah indikator.
- Ikon bumi 9,5 dp di label "Komunitas" ruang chat dihapus; ruangnya dipakai agar teksnya naik ke 11 sp tanpa melebarkan header.

Ukuran selesai (terpenuhi): `ModalBottomSheet(` tidak ada lagi di `app/src/main`.

**[cek di HP]** untuk Batch 3:

1. Sheet Lencana, Strava, dan Bandingkan segmen: blur, geser turun dari gagang dan dari isi, serta baris terakhir di atas bilah gestur.
2. Snackbar saat sheet Strava terbuka: tampil di atas tirai.
3. Dialog hapus peta, akun, kontak, teman, dan pesan: merah terbaca di kedua tema, getar saat dikonfirmasi.
4. Dialog dengan keyboard terbuka (hapus akun, Lapor, buat komunitas) dan dialog tanggal lahir di layar pendek: tombol tetap terjangkau.
5. Pemuatan di Pencapaian, Notifikasi, P3K, Sosial, dan chat pada jaringan lambat: lihat Batch 10.
6. Pesan yang sama dua kali berturut-turut, lalu putar layar: muncul dua kali dan tidak terulang.
7. Tarik untuk segarkan di Notifikasi dan Leaderboard, termasuk pindah kategori saat memuat.
8. Teks 11 sp pada skala huruf 0,9 dan 1,3 di Beranda, Detail Riwayat, Cuaca, dan header chat.

### Batch 4: Polish layar sekunder (Sedang/Rendah) — kode selesai, menunggu uji di HP fisik

Berkas: `BerandaScreen.kt`, `HomeCards.kt`, `SiapNaikScreen.kt`, `Trail3DScreen.kt`, `RouteGlanceSheets.kt`, `MapGlass.kt`, `LeaderboardTab.kt`, `ProfileScreens.kt`, `CommunityChatScreen.kt`, `ChatSheets.kt`, `ChatBubbles.kt`, `MediaViewer.kt`, `AchievementsScreen.kt`, `HistoryScreens.kt`, `HistoryDetailScreen.kt`, `SegmentSection.kt`, `StravaImportSheet.kt`, `PaywallScreen.kt`.

- [x] Beranda: pintasan SOS, tarik-untuk-segarkan, kartu tanpa sesi bisa diketuk, dan kartu cuaca geser manual.
- [x] Pencarian dan saringan provinsi di sheet Pilih gunung & jalur.
- [x] Leaderboard, Profil publik, ajakan masuk tamu, ruang chat kosong, dan media chat yang gagal dimuat.
- [x] Pencapaian, Riwayat, Segmen, dan sheet Strava. Slider geser sudah selesai di Batch 1.
- [x] Haptik di tempat yang tercatat pada 1.9.
- [x] Peta 3D cadangan: tombol coba lagi.
- [x] Isi Syarat dan Privasi di Paywall.

Ditemukan dan diperbaiki selama pengerjaan:

- Kartu cuaca Beranda menampilkan suhu dan peluang hujan karangan (dibawa dari Flutter) sampai prakiraan asli datang, dan terus menampilkannya bila gagal. Kini kosong dengan keterangan.
- Muat ulang profil publik yang gagal akan menghapus profil yang sudah tampil. Kini profil lama dipertahankan dan pesannya lewat snackbar.
- Status pertemanan di profil publik tidak berubah setelah permintaan dijawab di layar Teman. Kini dibaca ulang saat kembali.
- Tombol "Bagikan Streak" berada di kartu yang selalu terang, jadi memakai palet terang di kedua tema.

Tidak dikerjakan, beserta alasannya:

- Peringkat sendiri di luar daftar Leaderboard: server tidak mengirimnya.
- `DeltaBar` di Segmen: batang itu menunjukkan lebih cepat atau lebih lambat dari sesi lain, sedangkan detail riwayat hanya memuat satu sesi.
- Tautan web untuk Syarat: alamatnya belum ada di Flutter, backend, maupun Android. Isi Syarat di aplikasi perlu dibaca pemilik produk sebelum rilis.
- Paket Pelajar tetap tampil di Paywall; verifikasinya sudah ada sejak Batch 6A.

Ukuran selesai (terpenuhi): tidak ada lagi keadaan gagal atau kosong tanpa jalan keluar di layar yang tercatat pada batch ini.

**[cek di HP]** untuk Batch 4:

1. (Tombol SOS di header Beranda dihapus di Batch 10; SOS dibuka dari "Fitur Lainnya".)
2. Tarik Beranda ke bawah saat online dan mode pesawat. Geser kartu cuaca ke samping: halaman tidak ikut bergulir dan ketukan membuka gunung yang tampil.
3. Pilih jalur di Siapkan Pendakian, lalu kembali ke Beranda: gunung itu ada di halaman pertama kartu cuaca.
4. Pilih gunung & jalur: cari sambil keyboard terbuka di layar 360 dp, lalu saring provinsi.
5. Tamu di Profil: kartu ajakan masuk beserta tombol Google, dan dialog "Belum ada Kartu Pendakian".
6. Profil publik: tarik untuk segarkan, dan permintaan masuk yang dijawab di Teman mengubah status saat kembali.
7. Foto chat dalam mode pesawat: "Coba lagi" di gelembung dan di penampil bekerja setelah sinyal kembali. Ulangi untuk video.
8. Getaran di tab navbar, kontrol peta, kategori Leaderboard, dan Terima/Tolak/Hapus di Kontak Darurat: terasa sekali per ketukan.
9. Segmen di Detail Riwayat pada skala huruf 0,9 dan 1,3 ke atas.
10. Sheet Strava di layar pendek: belum terhubung, sedang memuat, dan 20 aktivitas.
11. Paywall: Privasi membuka halaman web, dan isi Syarat bisa digulir.
12. Latar Kontak Darurat dan Profil publik saat berpindah layar.

### Batch 5: Kartu dan berbagi (Tinggi) — kode selesai, menunggu uji di HP fisik

Berkas: `feature/kartu/` (`KartuStyle.kt`, `KartuData.kt`, `ShareCardTier.kt`, `CardCanvas.kt`, `KartuRenderer.kt`, `presets/`, `KartuScreen.kt`, `KartuTools.kt`, `KartuViewModel.kt`, `KartuSharer.kt`), `core/media/GallerySaver.kt`, `StatusBarIcons.kt`, `AchievementsScreen.kt`, `ChatMedia.kt`, `ChatMediaSharer.kt`.

5A, mesin dan editor:

- [x] Pemilih preset bergambar, rasio, simpan ke galeri.
- [x] Editor teks, warna, geser, dan zoom.
- [x] Kerangka muat selebar layar dan tanda saat kartu digambar ulang.

5B, isi:

- [x] Sepuluh preset tambahan: Jendela puncak, Editorial, Angka hero, Panel modul, Kokpit, Titik kontrol, Tabel elevasi, Kinetik, Struk, Pita metrik.
- [x] Kartu Streak dan Lencana dengan mesin gambar yang sama.

Keputusan:

- **Dua lapis.** Foto di bawah, semua yang lain di atasnya. Pratinjau menggeser foto langsung di GPU tanpa menggambar ulang teks, dan hasilnya sama dengan berkas ekspor.
- **Simpan ke galeri.** API 29 ke atas memakai `MediaStore` ke `Pictures/Hiqeo` tanpa izin. API 26 sampai 28 memakai pemilih dokumen sistem (`CreateDocument`), bukan `WRITE_EXTERNAL_STORAGE` dengan `maxSdkVersion="28"`, sehingga tidak ada izin baru di manifest dan tidak ada keadaan "izin ditolak".
- **Tata letak editor diubah dari Flutter.** Flutter menumpuk empat baris kontrol di bawah kartu, sehingga kartunya kecil. Di sini satu panel terbuka pada satu waktu, dan pilihan alat serta tombol Simpan dan Bagikan berada di zona ibu jari. Saat mengetik, keduanya disembunyikan supaya kartu tetap terlihat.
- **Zoom punya penggeser** selain cubitan, untuk pemakaian satu tangan dan TalkBack.
- **Judul bawaan adalah nama gunung atau jalur**, bukan kata umum seperti "TRAIL" di Flutter.
- **Thumbnail** bersisi terpanjang 288 px, digambar satu per satu dari salinan foto 480 px, dan hanya saat alat Preset terbuka.

Ditemukan dan diperbaiki selama pengerjaan:

- Flutter mengarang profil ketinggian dan bentuk rute saat sesi tidak punya titik GPS. Di sini bagian itu dikosongkan.
- Di Flutter, menarik foto melewati tepi menyimpan jarak berlebih, sehingga arah balik terasa macet. Di sini posisi disimpan setelah dibatasi.
- Ekspor lanskap Flutter hanya 1080 × 608. Di sini sisi pendek selalu 1080 px.
- Titik puncak di preset Titik kontrol ditempatkan menurut panjang rute, bukan urutan titik GPS.
- Penyimpanan media chat dan kartu kini memakai satu fungsi (`saveToGallery`).

Tidak dikerjakan, beserta alasannya:

- Preset `SpikyTrend`, `SplitAxisStats`, `MicroEditorial`, dan `HairlineLog`: susunan teks dan angkanya mirip preset yang sudah ada.
- Preset `SmokedPanel` dan `PaceDualWave`: kurva "pace" di Flutter diturunkan dari ketinggian, bukan data kecepatan. Porting berarti menampilkan data yang salah.
- Latar video: butuh ekspor video sendiri untuk kartu. Encodernya sudah ada sejak Batch 6C.
- Latar transparan: di Flutter hanya dipakai di dalam ekspor video, tidak bisa dipilih pengguna.
- Matriks 12 × 10 warna, menggeser tulisan, dan mengingat preset terakhir.

Ukuran selesai (terpenuhi di kode): kartu bisa diatur, disimpan, dan dibagikan tanpa keluar dari satu layar, dan tidak ada lagi berbagi teks polos di Pencapaian.

**[cek di HP]** untuk Batch 5:

1. Geser dan cubit foto kamera 12 MP ke atas di semua rasio: halus, tidak keluar kanvas, dan posisi di berkas hasil sama dengan pratinjau.
2. Gulir 14 preset dengan foto terpasang, lalu ganti foto beberapa kali: tidak tersendat dan aplikasi tidak ditutup sistem.
3. Simpan di Android 10 ke atas: kartu muncul di galeri, folder `Pictures/Hiqeo`. Simpan di Android 8 atau 9: pemilih berkas terbuka dan hasilnya terlihat di galeri.
4. Bagikan ke WhatsApp dan Instagram Story: gambar tajam dan tidak terpotong pada rasio 9:16.
5. Panel Teks dengan keyboard terbuka di layar 360 dp: kartu dan kolom yang diketik sama-sama terlihat, dan Back menutup keyboard dulu.
6. Editor dalam posisi lanskap dan pada skala huruf 0,9 dan 1,3.
7. Tema terang: ikon status bar terang di editor, lalu kembali gelap setelah keluar.
8. TalkBack: penggeser zoom, nama warna, dan pilihan preset terbaca.
9. Bagikan Streak dan Bagikan Lencana dari Pencapaian: editor terbuka, dan Back kembali ke Pencapaian.
10. Getaran di pilihan alat, preset, rasio, dan warna: terasa sekali per ketukan.
11. Tanda gambar ulang di sudut kartu: hanya muncul bila prosesnya terasa lama.

### Batch 6: Fitur Plus dan Riwayat (fitur baru)

Rencana dan keputusan K1 sampai K14: `docs/batch-6-rencana.md`.

#### 6A: Kelola Langganan dan Verifikasi Pelajar — kode selesai, menunggu uji di HP fisik

Berkas: `feature/plus/` (`domain/AcademicEmail.kt`, `domain/SubscriptionHistory.kt`, `domain/StudentVerification.kt`, `data/StudentDocument.kt`, `data/StudentVerificationRepository.kt`, `ui/ManageSubscriptionScreen.kt`, `ui/StudentVerificationScreen.kt`, `ui/StudentVerificationViewModel.kt`, `ui/PaywallScreen.kt`), `PlusApi.kt`, `PlusDtos.kt`, `NetworkModule.kt`, `R2Uploader.kt`, `PlusRepository.kt`, `GradientCard.kt`, `SettingsScreen.kt`, `ProfileScreens.kt`, `HiqeoNavHost.kt`.

- [x] Halaman Kelola Langganan dan riwayat langganan.
- [x] Verifikasi pelajar lewat email kampus (OTP) atau foto/PDF kartu.
- [x] Pintu masuk dari Paywall, menu Hiqeo Plus di Profil, dan cadangan cloud di Pengaturan.

Keputusan:

- **Status riwayat dihitung dari tanggal**, bukan kolom `status`. Masa tenggang hanya berlaku untuk langganan terbaru.
- **Paket Pelajar ditahan di aplikasi** sampai status pelajar terverifikasi. Server belum memeriksanya, jadi pemeriksaan itu wajib ditambah di server sebelum Play Billing dipasang.
- **Form pengajuan hanya tampil bila status sudah diketahui.** Server tidak mencegah pengajuan ganda, jadi setelah jawaban yang hilang aplikasi memuat ulang status dulu.
- **Saat kartu sedang ditinjau**, form kartu ditutup dan jalur email tetap terbuka.
- **Menu Hiqeo Plus di Profil** membuka Kelola Langganan bila akun pernah berlangganan, selain itu Paywall.

Ditemukan dan diperbaiki selama pengerjaan:

- OkHttp mengirim ulang POST saat koneksi putus, walau server sudah menerimanya; di tes, satu pengajuan terkirim tiga kali. `PlusApi` kini memakai `withoutSilentRetry()`.
- Metode email tampil sebagai "Upload KTM" di Flutter, karena server mengirim `academic_email_otp` sedangkan Flutter mencari `academic_email`.
- Flutter memotong nomor induk di 64 karakter, padahal batas server 80.
- Paywall menyebut "ekspor GPX" yang belum ada di Android; teksnya dihapus.

Tidak dikerjakan, beserta alasannya:

- Kartu Perangkat dan ekspor GPX dari halaman Kelola Flutter (K13).
- Notifikasi saat pengajuan disetujui atau ditolak: server tidak mengirimnya. Status dimuat ulang setiap kali halaman dibuka.
- Pesan chat, laporan, dan POST lain masih bisa dikirim ulang oleh OkHttp seperti temuan di atas. SOS tidak tercatat ganda karena servernya mengenali ID yang sama.

Ukuran selesai (terpenuhi di kode): Paket Pelajar punya jalur verifikasi sampai tuntas, dan setiap keadaan langganan punya halaman beserta langkah berikutnya.

**[cek di HP]** untuk Batch 6A:

1. Kelola Langganan dalam keadaan gratis, aktif, tenggang, dan berakhir, di tema terang dan gelap.
2. "Kelola di Google Play" membuka halaman langganan. Cadangan cloud membuka Pengaturan dengan bagiannya terbuka.
3. Tombol Kembali setelah berpindah antara Paywall, Kelola Langganan, dan Verifikasi Pelajar: tidak berputar-putar.
4. OTP: minta kode, pindah ke aplikasi email, lalu kembali. Isian kode dan hitung mundur masih ada, juga setelah aplikasi ditutup sistem.
5. Kode salah, kode kedaluwarsa, dan email pribadi: pesannya muncul di bawah kolom.
6. Kartu dari kamera, galeri, dan PDF biasa. PDF berkata sandi dan berkas di atas 5 MB ditolak dengan alasan.
7. Mode pesawat di tengah pengiriman kartu: tidak ada pengajuan ganda di panel admin.
8. Setujui dan tolak pengajuan dari panel admin, lalu buka lagi halamannya.
9. Setelah terverifikasi, "Lanjut ke Paket Pelajar" membuka Paywall dengan tab Pelajar terpilih.
10. Skala huruf 0,9 dan 1,3 di layar 360 dp, dan keyboard terbuka di form kartu.

#### 6B: Peta Riwayat layar penuh — kode selesai, menunggu uji di HP fisik

Berkas: `feature/history/ui/HistoryMapScreen.kt`, `HistoryMapViewModel.kt`, `HistoryDetailScreen.kt`, `feature/history/domain/RouteReplay.kt`, `feature/map/ui/MapStyle.kt` (baru, dipindah dari `TrailMapScreen.kt`), `TrailMapLayers.kt`, `TrailPreviewMap.kt`, `MapPanels.kt`, `ProfileScreens.kt`, `SettingsScreen.kt`, `UserDirectory.kt`, `ProfileApi.kt`, `ProfileDtos.kt`, `HiqeoNavHost.kt`. Backend: `routes/profiles.ts`, `utils/routePrivacy.ts`, `tests/hikeRoute.test.ts`.

- [x] Peta layar penuh dari Detail Riwayat, juga saat peta kecil gagal karena HP tidak mendukung WebGL.
- [x] Peta rute dari Profil Publik lewat endpoint baru.
- [x] Teks visibilitas di Pengaturan menyebut peta rute dan bagian yang disembunyikan.

Keputusan:

- **Rute orang lain dipotong di server.** Titik dalam radius 300 sampai 600 m dari awal dan akhir dibuang, juga bila rute melewatinya lagi. Hanya potongan terpanjang yang dikirim, supaya tidak ada garis lurus karangan di lubangnya.
- **Rute impor Strava hanya untuk pemiliknya**, karena ketentuan API Strava melarang datanya ditampilkan ke pengguna lain.
- **Semua penolakan dijawab 404 yang sama**: profil tertutup, bukan teman, sesi tidak ada, Strava, dan rute yang habis terpotong.
- **Rute terpotong tidak menampilkan titik awal, titik akhir, kilometer, atau jam berjalan**, karena garisnya hanya sebagian dan server tidak mengirim waktu per titik. Posisinya berupa persen.
- **Penggeser posisi menggantikan bilah progres Flutter** yang tidak bisa disentuh. Tombol zoom ditambahkan untuk pemakaian satu tangan dan TalkBack.

Tidak dikerjakan, beserta alasannya:

- Ringkasan sesi Strava (tanpa rute) tetap tampil di Profil Publik seperti sebelumnya. Ketentuan Strava yang sama kemungkinan berlaku; ini perilaku lama yang butuh keputusan sendiri.
- `has_route` tidak memeriksa apakah rute habis terpotong, karena itu berarti mengurai 10 rute setiap profil dibuka. Rute yang sangat pendek bisa menampilkan "Rute tidak bisa ditampilkan" setelah diketuk.
- Teks privasi di aplikasi Flutter (iOS) tidak diubah.

**Sebelum memasang backend:** visibilitas bawaan semua akun adalah "Semua orang", jadi rute pengguna lama ikut terbuka, termasuk pengguna Flutter yang teks pengaturannya belum menyebut rute. Rilis aplikasi dengan teks baru lebih dulu. Dengan server lama, baris aktivitas di Profil Publik tidak bisa diketuk.

Ukuran selesai (terpenuhi di kode): rute sesi bisa dilihat layar penuh dari kedua tempat, dan rumah pengguna tidak ikut terkirim ke orang lain.

**[cek di HP]** untuk Batch 6B:

1. Detail Riwayat, lalu tombol perbesar: rute terbingkai penuh, putar ulang berjalan sekali, dan garis yang sudah dilewati lebih terang dari sisanya.
2. Putar, Jeda, dan geser posisi. Penanda mengikuti garis tanpa tersendat, juga pada sesi berjam-jam.
3. Satelit, 3D, zoom + dan −, dua jari memutar peta lalu tombol utara, serta pil "Lihat rute".
4. Ikon status bar dan atribusi Mapbox terbaca di tema terang, tema gelap, dan satelit.
5. Mode pesawat: garis rute tetap tampil di bidang polos, dan peta dimuat lagi saat internet kembali.
6. Setelah backend terpasang: rute di profil orang lain tidak memuat titik awal dan akhirnya. Ulangi dengan visibilitas "Teman" dan "Tidak ada".
7. **Peta Jalur diuji ulang**, termasuk tanpa sinyal, karena kode muat gayanya dipindah.
8. Skala huruf 0,9 dan 1,3 di layar 360 dp, dan TalkBack pada tombol peta serta penggeser.

#### 6C: Video Rekap 9:16 — kode selesai, menunggu uji di HP fisik

Berkas baru: `feature/recap/data/RecapVideoExporter.kt`, `feature/recap/render/RecapVideoFrame.kt`, `RecapRouteMap.kt`. Berkas diubah: `RecapScreen.kt`, `RecapViewModel.kt`, `RecapPoster.kt`, `AnnualRecap.kt`, `RouteReplay.kt`, `KartuSharer.kt`, `TrailMapLayers.kt`. Dependensi baru: `media3-transformer` dan `media3-effect` 1.9.2.

- [x] Video 1080 × 1920, 30 fps, 6 detik, H.264, tanpa suara: rute hari terberat digambar di atas peta.
- [x] Pilihan Topo atau Satelit, sakelar "Sembunyikan lokasi", progres, dan Batalkan.
- [x] Pratinjau hasil, simpan ke `Movies/Hiqeo`, dan bagikan.

Keputusan:

- **Peta dari Mapbox Snapshotter** (K5), bukan ubin Esri seperti Flutter. Daerah yang pernah dibuka bisa dibuat videonya tanpa internet.
- **Teks atribusi digambar sendiri.** Di gambar sesempit ini, kotak atribusi bawaan Mapbox menutupi logonya. Logo tetap digambar oleh Mapbox.
- **Setiap frame digambar pekat.** Media3 mengalikan alfa lapisan dua kali, sehingga tepi garis yang tembus pandang akan menggelap.
- **"Sembunyikan lokasi" menghapus peta, nama tempat, dan ketinggian**, tetapi bentuk rute tetap terlihat seperti di Flutter. Sakelarnya menjelaskan hal ini, dan nilainya sama dengan sakelar poster.
- **Peta gagal dimuat tidak menggagalkan video.** Hasilnya memakai bentuk rute saja, beserta pesannya. Batas tunggu peta 20 detik.
- **Layar dijaga menyala selama ekspor**, dan "Bagikan poster" nonaktif karena membersihkan folder yang sedang ditulisi.
- **Label pembanding, arketipe, dan waktu bergerak di video Flutter tidak dibawa.** Tempatnya dipakai punggungan tahunan, sama dengan poster.

Sudah dicoba di emulator (Android 37, 1344 × 2992) dengan sesi buatan di Gunung Merbabu:

- Topo, Satelit, tersembunyi, batal di tengah, layar mati saat ekspor, dan mode pesawat dengan serta tanpa peta tersimpan.
- Titik rute cocok dengan koordinat Mapbox dengan selisih di bawah 0,1 piksel.
- Berkasnya 180 frame, 6 detik, 2,4 sampai 4,5 MB. Encoder menyimpannya lanskap dengan tanda putar 90°, seperti yang direncanakan.
- Ekspor memakan 13 sampai 80 detik di emulator. Angka ini tidak mewakili HP.

Tidak dikerjakan, beserta alasannya:

- Musik: tidak ada musik berlisensi di aset (K12).
- `setPortraitEncodingEnabled`: lebih sering gagal di HP tertentu daripada tanda putar.

Ukuran APK debug: 126.512.234 byte sebelum, 125.687.355 byte sesudah. Kedua angka tidak bisa dibandingkan langsung, karena yang pertama dikemas bertahap (menyisakan ruang kosong) dan yang kedua dikemas dari awal. Tambahan sebenarnya kecil: AAR yang ditambahkan (`transformer`, `effect`, `muxer`, dan Lottie bawaan `effect`) berjumlah 1,26 MB sebelum diubah menjadi dex.

**Sebelum rilis:** periksa ketentuan Mapbox untuk membagikan gambar peta di dalam video. Dokumentasinya mewajibkan logo dan atribusi pada peta statis; aturan khusus untuk video tidak ditemukan.

Ukuran selesai (terpenuhi di kode): Rekap bisa dibagikan sebagai video, dan lokasi bisa disembunyikan.

**[cek di HP]** untuk Batch 6C:

1. Ekspor Topo, Satelit, dan "Sembunyikan lokasi". Catat lamanya dan apakah HP menjadi panas.
2. Batalkan di tengah, lalu buat lagi. Tidak ada video rusak yang tertinggal.
3. Matikan layar dan pindah aplikasi saat ekspor berjalan.
4. Simpan ke galeri, lalu putar dari galeri. Di Android 8 sampai 9, pemilih berkas sistem yang terbuka.
5. Kirim ke WhatsApp dan Instagram Story: posisi tegak, tepi garis bersih, dan tidak ada teks yang tertutup.
6. Mode pesawat di daerah yang belum pernah dibuka: video tetap jadi dengan bentuk rute, disertai pesannya.
7. Tahun tanpa titik GPS: tombol nonaktif dan alasannya terbaca.
8. Skala huruf 0,9 dan 1,3 di layar 360 dp, dan TalkBack pada progres serta pratinjau.

### Batch 7: Masalah dari uji perangkat fisik (Tinggi) — kode selesai, menunggu uji di HP fisik

Empat masalah yang ditemukan di HP: login Google kembali ke tamu, aplikasi berat di HP low-end, pindah tab ±1 detik, dan peta tidak bisa diunduh. Keputusan yang harus dijaga ada di `CLAUDE.md`, bagian "Perbaikan dari uji perangkat fisik".

Akar masalah dan perbaikannya:

| Masalah | Akar masalah | Perbaikan |
|---|---|---|
| Login Google tetap tamu | `GetCredentialCancellationException` selalu dianggap "pengguna membatalkan" dan dibuang tanpa pesan. Play Services memakai tipe yang sama saat akun ditolak (misalnya `[16]`), jadi pengguna yang sudah memilih akun kembali ke tamu tanpa penjelasan. Celah lain: "Ganti akun" mengeluarkan akun lama lebih dulu, `GET /v1/profiles/me` tanpa profil menghapus sesi, dan kegagalan Keystore menutup aplikasi. Kode `[16]` belum direproduksi di HP; pemicunya biasanya SHA-1 yang belum terdaftar atau One Tap yang sedang ditahan. | Alur tombol `GetSignInWithGoogleOption`, setiap kegagalan menjadi galat berkode yang tampil di semua layar, dan cadangan "Masuk lewat browser". Akun lama baru dilepas setelah akun baru diterima. |
| Berat di HP low-end | Blur, ayunan latar, bayangan ganda, dan mesh aktif terus di hampir semua HP. | Mode ringan otomatis (`VisualEffectPolicy.light`). |
| Pindah tab ±1 detik | `NavHost` membuang dan menyusun ulang layar tab setiap kali pindah, ditambah transisi dan hitung ulang lencana. | Tab tetap terpasang di `TabHost`; tab tujuan langsung tampil. |
| Peta tidak bisa diunduh | `OfflineManager` dipanggil dari thread latar. Mapbox tidak mengirim callback dan tidak melempar galat. | Dipanggil dari main thread, dan unduhan pindah ke `OfflineMapWorker` per jalur. |

Diukur di emulator (API 37, 4 GB, APK rilis, dari ketukan sampai layar berubah):

| | Tab baru dibuka pertama kali | Tab yang sudah pernah dibuka |
|---|---|---|
| Sebelum | 83 sampai 911 ms | 52 sampai 205 ms |
| Sesudah, APK baru dipasang | 102 sampai 316 ms | 35 sampai 83 ms |
| Sesudah, setelah kompilasi profil | 44 sampai 234 ms | 34 sampai 41 ms |

Tab yang dibuka pertama kali setelah aplikasi dinyalakan masih bisa melewati 150 ms. APK debug jauh lebih lambat karena Android tidak mengompilasinya.

Peta diuji dengan Gunung Sumbing, Via Gajah Mungkur: hanya jalur itu yang diunduh, tetap berjalan di latar, berlanjut setelah proses dimatikan, selesai pada 110 MB (sama dengan ukuran yang ditampilkan), lalu terbuka di mode pesawat setelah aplikasi dinyalakan ulang. Gunung Merbabu, Via Selo: internet diputus di 10 MB, unduhan berlanjut dari 10 MB setelah internet kembali, dan selesai pada 41 MB.

Ukuran di layar berasal dari Mapbox. Jalur di gunung yang sama berbagi paket ubin, jadi setelah satu jalur terunduh, jalur lain bisa tertulis "< 1 MB".

Ikut diperbaiki: huruf yang hilang saat mengetik cepat di kolom cari tab Peta, dan teks di belakang kaca yang tembus saat blur mati.

**[cek di HP]** untuk Batch 7. Pakai `app-dev-release.apk`, bukan APK debug:

1. Login Google di HP yang dulu gagal. Bila masih gagal, catat pesan dan kodenya di layar.
2. Batalkan pemilihan akun: tidak ada pesan galat. Matikan internet lalu masuk: ada pesan, dan tetap di layar yang sama.
3. "Masuk lewat browser" setelah Google gagal, sampai kembali ke aplikasi dalam keadaan masuk.
4. Ganti akun Google. Akun lama tetap masuk bila akun baru gagal.
5. Buka aplikasi dalam mode pesawat: akun tetap masuk.
6. Ketuk kelima tab bergantian dengan cepat, di HP low-end dan HP biasa. Posisi gulir setiap tab tidak berubah.
7. Nyalakan Penghemat Baterai saat aplikasi terbuka: blur dan gerak latar berhenti, warna dan susunan kartu tetap sama. Matikan lagi: efek kembali.
8. Buka kolom cari di tab Peta, lalu pindah tab: keyboard tertutup. Tombol Kembali menutup sheet lebih dulu sebelum pindah tab.
9. Gunung dengan dua jalur: unduh satu jalur. Jalur lain tetap "Unduh", dan daftar menampilkan "1 dari 2 jalur".
10. Saat mengunduh: keluar dari halaman, geser aplikasi dari daftar aplikasi terbaru, dan matikan layar. Notifikasi terus berjalan sampai selesai.
11. Matikan internet di tengah unduhan lalu nyalakan lagi: unduhan berlanjut tanpa mulai dari nol.
12. Mode pesawat: buka peta jalur yang sudah diunduh. Ubin Default, satelit, dan 3D tampil.
13. Setelan "Unduh hanya lewat Wi-Fi" di Android 8 sampai 9 dan Android 12 ke atas.

Sebelum rilis:

- Pastikan di Google Cloud Console ada klien OAuth Android untuk setiap applicationId (`id.nama.hiqeo.dev`, `.staging`, dan `id.nama.hiqeo`) dengan SHA-1 kunci yang menandatanganinya. Untuk Play Store, pakai SHA-1 Play App Signing.
- Deklarasikan foreground service `dataSync` di Play Console.

### Batch 8: Lacak, Beranda, Analitik, Riwayat, Kartu, Profil publik, Cuaca (Sedang) — kode selesai, menunggu uji di HP fisik

Tanpa endpoint, tabel, atau dependensi baru.

| Layar | Perubahan |
|---|---|
| Lacak Live | Ruang kosong di bawah pengukur diisi kartu Langkah dan Kalori. Kartu melebar mengikuti sisa tinggi layar, untuk pendakian dan jogging, siaga maupun merekam. Angka yang belum ada ditulis "--". |
| Beranda | Kartu cuaca berganti sendiri tiap 3 detik tanpa titik penanda. Kartu Panduan Pemula tanpa teks pendamping. |
| Analitik Lanjutan | Susunan, warna, dan jarak mengikuti Flutter: garis modul terpilih, modul berdampingan, dan catatan modul. Satu beda: pita ACWR tampil dengan angka di batas zonanya. Di Flutter pita itu ada di kode tetapi tidak pernah tergambar. |
| Riwayat | Baris sesi tanpa gambar rute, dan detail (hero, putar ulang, medan, split GAP, pemulihan) mengikuti Flutter. Label di bawah 11 sp pada Flutter tetap 11 sp di sini. |
| Editor Kartu | Statistik bisa digeser, dicubit (0,4× sampai 2,5×), dan diwarnai lewat palet atau penggeser Rona, Pekat, Terang. |
| Profil publik | Status berteman menjadi ikon di kanan atas, dan kartu angka tanpa sub-label. |
| Cuaca Rute | Pil hari kosong karena label di baris bergulir mendapat lebar 0 (`GooeySelector(scrollable = true)`). Sudah diperbaiki di komponennya. |

**[cek di HP]** untuk Batch 8:

1. Lacak jogging dan pendakian di layar 360 dp: siaga, mencari GPS, merekam, dan dijeda. Tidak ada ruang kosong besar, dan tombol tidak melompat antar-tahap.
2. Beranda selama 10 detik: kartu cuaca berganti tiap 3 detik dengan halus. Ulangi dengan animasi dimatikan di setelan Android, dan dengan TalkBack.
3. Analitik dengan data asli: ketuk tiap modul, garis dan catatannya ikut berpindah.
4. Detail Riwayat: geser grafik elevasi, putar ulang, ketuk kelopak dan legenda medan, lalu "Semua (N)" pada split.
5. Editor Kartu: geser dan cubit statistik, lalu buka alat Foto dan geser foto. Keduanya tidak saling bergerak. Ketuk dua kali mengembalikan posisi.
6. Warna kustom: geser Rona dari putih, lalu Simpan dan Bagikan. Posisi, ukuran, dan warna di berkas sama dengan pratinjau.
7. Profil teman: ikon status di kanan atas terbaca TalkBack dan membuka Teman.
8. Cuaca Rute: semua hari punya label di tema gelap dan terang, bisa digeser, dan isinya berganti saat dipilih.
9. Skala huruf 1,3 di layar 360 dp untuk semua layar di atas.

### Batch 9: Jejak, Profil baru, dan blokir (fitur baru) — kode dan backend selesai, menunggu uji di HP fisik

Rencana, keputusan, dan kontraknya ada di `docs/rencana-jejak-profil.md`.

- [x] Sosial: tab Jejak (bawaan), Komunitas, dan Peringkat.
- [x] Buat Jejak dari sesi atau galeri, dengan pilihan Semua orang atau Teman.
- [x] Suka, komentar (hapus oleh penulisnya, sembunyikan oleh pemilik Jejak), dan laporan.
- [x] Blokir pengguna dari Jejak, komentar, chat, dan profil, juga sebagai pilihan saat melapor.
- [x] Profil: enam tombol menu dihapus, Edit Profil dan Daftar Teman, tab Jejak dan Riwayat yang bisa digeser.
- [x] Profil publik dengan susunan tab yang sama.
- [x] Pengaturan: Visibilitas Jejak, Pengguna yang diblokir, Hiqeo Plus, dan Kontak darurat.

Sebelum uji:

1. Jalankan migrasi `../backend/migrations/0027_jejak_privacy_comments_and_blocks.sql`, lalu pasang backend. Urutannya tidak boleh dibalik: backend baru tanpa migrasi membuat login gagal.
2. Migrasi dan kueri barunya sudah diuji di PostgreSQL lokal sementara (PGlite 0.6.4, PostgreSQL 19, tanpa PostGIS): data lama utuh, aman dijalankan ulang, dan hasilnya sama dengan `postgres/init/`. Migrasi sudah dijalankan di database produksi (PostgreSQL 16) pada 25 Desember 2026, dan backend baru dipasang pada hari yang sama.
3. Sejak 25 Desember 2026 foto di produksi dibuka dari `https://cdn.hiqeo.com` (bucket `hiqeo`), dan alamat `r2.dev` lama di database sudah diganti. Domain itu wajib menerima TLS 1.2, karena Android 8 dan 9 tidak punya TLS 1.3.

**[cek di HP]** untuk Batch 9, dengan dua akun (A dan B):

1. Profil: geser antara Jejak dan Riwayat, gulir sampai kepalanya terlipat, lalu kembali ke atas. Tarik-untuk-segarkan hanya bekerja saat daftar di puncak.
2. Profil, lalu tab Riwayat: impor Strava, saringan, dan Detail Riwayat tetap berfungsi. Hub Lacak tidak lagi punya tombol Riwayat.
3. A membagikan sesi pendakian tanpa foto, lalu satu Jejak dengan 5 foto (akun Plus). Akun gratis melihat sheet Plus saat menambah foto.
4. Matikan internet tepat setelah menekan Bagikan, nyalakan lagi, lalu tekan Bagikan sekali lagi. Jejaknya hanya satu.
5. B menyukai dan mengomentari Jejak A. Jumlahnya sama di Sosial, Profil publik, dan Komentar.
6. B menghapus komentarnya. A menyembunyikan komentar B, dan akun ketiga tidak melihatnya.
7. A mengubah Visibilitas Jejak ke Teman, lalu Tidak ada. Jejak lama A hilang dari linimasa dan profil di akun B.
8. B melaporkan Jejak A dengan "Blokir juga" menyala. Jejak, komentar, dan pesan chat A hilang di B, dan pertemanannya berakhir. A tidak bisa membuka profil B.
9. B membuka blokir dari Pengaturan, lalu dari profil A.
10. SOS dari A tetap sampai ke B bila B kontak daruratnya, walaupun keduanya saling blokir.
11. Papan ketik di layar Komentar dan Jejak baru tidak menutup kolom isian.
12. Skala huruf 1,3 dan 1,5, tema terang dan gelap, dan TalkBack di tab Profil dan menu titik tiga.
13. Kembali dari layar penuh ke setiap tab, lewat tombol di layar dan tombol Kembali HP: tab tujuan memudar masuk sekali, tanpa berkedip.

### Batch 10: Beranda, pemuatan, dan identitas — kode selesai, menunggu pemasangan backend dan uji di HP fisik

- [x] Beranda: tombol SOS di header dihapus. Kartu cuaca diam, hanya teks dan suhunya yang bergulir, dan jeda 3 detik dihitung setelah gulungan berhenti.
- [x] Semua kerangka bertonal diganti `HiqeoLoading`: polos, baru terlihat setelah 300 ms, dan menyebut apa yang dimuat.
- [x] Katalog, GPX, dan prakiraan yang sudah pernah dibaca tampil tanpa jeda.
- [x] Bingkai avatar mengikuti paket tiap pengguna.
- [x] Centang admin di semua daftar (`officialSql` di backend).
- [x] Saringan Riwayat terbagi rata selebar isi.

Sebelum uji: pasang backend. Tanpa itu centang admin belum muncul di Sosial. Tidak ada migrasi baru.

**[cek di HP]** untuk Batch 10:

1. Beranda selama 20 detik: kartu tidak bergerak, teks dan suhu bergulir halus, dan tiap gunung diam 3 detik penuh. Ulangi dengan animasi Android dimatikan.
2. Suhu minus dan perpindahan dari satu ke dua digit di kartu cuaca.
3. SOS terbuka dari Beranda lewat "Fitur Lainnya".
4. Dari kartu cuaca ke Cuaca Rute, dan dari Beranda ke Peta Gunung: isi langsung tampil tanpa kartu kosong.
5. Jaringan lambat: Sosial, Peringkat, chat, Notifikasi, dan Profil publik hanya menampilkan animasi dan teks memuat.
6. Pratinjau peta di Detail Gunung dan foto Jejak saat dimuat, di kedua tema.
7. Sosial (Jejak, komentar, chat, Peringkat) dan Daftar Teman: akun Pelajar, Tahunan, Ultima, Starter, dan gratis tampil dengan bingkai masing-masing.
8. Akun admin bercentang di Jejak, komentar, chat, Peringkat, Teman, dan Profil publik.
9. Saringan Riwayat di 360 dp, di layar lebar, dan dengan skala huruf 1,3.

Urutan yang disarankan: 1, 2, 3, 4, 5, 6. Batch 3 sebelum 4 supaya layar sekunder langsung memakai komponen yang sudah seragam.

## 5. Batas audit

- Tidak ada pemeriksaan visual di HP. Tampilan blur, tepi layar, gerak, dan skala teks besar belum dinilai.
- Kontras dihitung dari nilai warna di tema, bukan dari tangkapan layar.
- Kesimpulan "tidak dipanggil di Flutter" berasal dari pencarian teks di `../app/lib`.
