# Rencana Batch 6: Fitur Plus dan Riwayat

Status: K1 sampai K14 dikonfirmasi (2026-12-24). 6A dan 6B selesai di kode, menunggu uji di HP fisik. 6C belum dikerjakan. Cabang: `feat/android-native`.

## Context

Batch 1 sampai 5 audit UI selesai di kode. Empat fitur Flutter masih belum ada di Android native: Kelola Langganan beserta riwayatnya, Verifikasi Pelajar, Peta Riwayat layar penuh, dan video Rekap 9:16. Akibatnya sekarang:

- Paket Pelajar tampil di Paywall tanpa cara membuktikan status pelajar.
- "Kelola Langganan" langsung melempar pengguna ke Play Store. Tanggal berlaku dan masa tenggang tidak punya halaman.
- Rute di Detail Riwayat hanya bisa dilihat di kotak setinggi 232 dp.
- Rekap hanya bisa dibagikan sebagai gambar.

Hasil yang dituju: keempat fitur berjalan dengan kontrak backend yang ada, ditambah satu endpoint baru yang disetujui pengguna. Room tetap di v4. Setiap sub-tahap bisa diuji sendiri di HP.

## 1. Keputusan

### Sudah dijawab (2026-12-24)

| # | Keputusan | Akibat |
|---|---|---|
| K1 | Encoder video: **Media3 Transformer** | Dua dependensi baru, `media3-transformer` dan `media3-effect` 1.9.2 |
| K2 | Isi video: **rute di atas peta seperti Flutter** | Butuh internet, kecuali petanya sudah tersimpan |
| K3 | Dokumen pelajar: **foto dan PDF**, maksimal 5 MB | Pemilih berkas dan pratinjau PDF ikut dibuat |
| K4 | Profil Publik: **rute ditambah di backend**, awal dan akhir dipotong di server | Aturan "backend tidak diubah" dikecualikan untuk satu endpoint ini saja |

### Nilai bawaan, disetujui bersama rencana (2026-12-24)

| # | Keputusan | Alasan |
|---|---|---|
| K5 | Peta di video memakai **Mapbox Snapshotter**, bukan ubin Esri seperti Flutter. Susunan videonya tetap mengikuti Flutter. | Mapbox sudah terpasang, sudah menerima area peta dari fitur lain, dan bisa membaca paket offline. Esri menambah satu pihak ketiga yang menerima lokasi rute. Ini menyimpang dari Flutter. |
| K6 | Endpoint rute terpisah, bukan menempelkan titik ke `recent_hikes`. | Satu profil memuat 10 sesi, masing-masing sampai 10.000 titik. Endpoint terpisah juga tidak menyalakan tombol di Flutter tanpa disengaja. |
| K7 | Potongan privasi: titik dalam radius 300 sampai 600 m dari awal dan akhir rute dibuang. Radius berbeda per sesi, dihitung dari HMAC dengan rahasia server. Berlaku untuk jogging dan pendakian. Rute impor Strava tidak dibuka ke orang lain sama sekali (ditambahkan saat 6B dikerjakan: ketentuan API Strava melarangnya). | Radius tetap bisa ditebak pusatnya dari beberapa rute. Pendakian ikut dipotong karena rekaman sering lupa dihentikan sampai rumah. |
| K8 | Paket Pelajar tidak bisa dibeli sebelum terverifikasi. Tombolnya menjadi "Verifikasi Pelajar", sama seperti Flutter. | Server belum memeriksa status pelajar saat pembelian. Wajib ditambah di server sebelum Play Billing dipasang. |
| K9 | Sakelar cadangan cloud tetap satu tempat di Pengaturan. Kelola Langganan menampilkan statusnya dan membuka bagian itu. | Flutter punya dua salinan sakelar yang bisa berbeda isi. |
| K10 | Status riwayat langganan dihitung di HP dari tanggal, bukan dari kolom `status`. | Tabelnya hanya ditulis lewat panel admin, jadi "active" bisa sudah basi. |
| K11 | Data pengajuan pelajar tidak disimpan di cache. | Isinya nama lengkap dan nomor induk. Status terverifikasi tetap terbaca offline dari profil. |
| K12 | Video 1080 × 1920, 30 fps, 6 detik, H.264, tanpa suara. | Flutter 720 × 1280, 24 fps, 4,5 detik, juga tanpa suara. Tidak ada musik berlisensi di aset; pengguna menambah musik di aplikasi tujuan. |
| K13 | Tidak ikut: kartu Perangkat dan ekspor GPX dari halaman Kelola Flutter. | Tidak diminta. Dicatat di audit. Teks Paywall yang menyebut "ekspor GPX" dihapus karena fiturnya belum ada di Android. |
| K14 | Peta kecil di Detail Riwayat tetap memakai WebView. | Sudah stabil dan terhubung ke grafik elevasi. |

## 2. Perbandingan encoder

| | Media3 Transformer (dipilih) | MediaCodec + MediaMuxer + EGL | FFmpeg |
|---|---|---|---|
| Dependensi | `transformer` 400 KB, `effect` 314 KB, `muxer` 93 KB (AAR sebelum R8), ditambah Lottie sebagai bawaan `effect` | Tidak ada | Library native besar dan urusan lisensi |
| `minCompileSdk` | 35, aman untuk SDK 36 | - | - |
| Beda perangkat | Ditangani library, termasuk turun resolusi otomatis | Harus ditangani sendiri | - |
| Progres dan batal | `getProgress()` dan `cancel()` | Dibuat sendiri | Dibuat sendiri |
| Animasi Canvas | `CanvasOverlay` di atas gambar latar | Bitmap diunggah ke tekstur GL | Frame ditulis ke berkas |

Risiko dan penanganannya:

- **Memori:** satu gambar latar dan satu bitmap overlay, masing-masing 8,3 MB. Tidak ada frame PNG di penyimpanan seperti di Flutter.
- **Waktu:** 180 frame digambar di CPU. Lamanya baru diketahui setelah diukur di HP.
- **Potret:** secara bawaan Transformer meng-encode dalam posisi lanskap dan menulis metadata rotasi 90°. Dibiarkan begitu karena `setPortraitEncodingEnabled` lebih sering gagal. Hasilnya diperiksa di WhatsApp dan Instagram.
- **Macet:** Transformer berhenti sendiri dengan galat bila tidak ada sampel selama batas waktunya.
- **API belum stabil:** kelasnya bertanda `@UnstableApi`, jadi kodenya dikurung di satu berkas.
- **Ukuran APK:** diukur sebelum dan sesudah, lalu dicatat di dokumen audit.

## 3. Pemetaan kontrak

Room tetap v4. Tidak ada tabel, kolom, atau migrasi baru.

| Endpoint | DTO dan pemakaian | Catatan |
|---|---|---|
| `GET /v1/plus/subscription-history` | `SubscriptionHistoryDto(id, plan_id, plan_title?, status, started_at, expires_at?)` | Maks 50. Cache privat `plus_subscription_history` |
| `GET /v1/plus/student-verification` | `StudentVerificationDto(id, status, verification_method, academic_email_domain?, institution_name?, rejection_reason?, created_at, reviewed_at?)` | `{latest, items}`. Tanpa cache (K11) |
| `POST …/otp/request` | `{email}` menjadi `{ok, domain, expiresInSec}` | Server menjawab `ok` walau email gagal terkirim |
| `POST …/otp/confirm` | `{email, otp}`, 6 digit | Setelah sukses: `PlusRepository.refresh()` |
| `POST …/ktm-upload-url` | `{contentType, bytes}` menjadi `PresignResponse` | `publicUrl` null, memakai `objectKey` |
| `POST …/manual` | `{fullName, institutionName, studentIdNumber?, documentPath, contentType}` | Batas 2–120, 2–160, dan 80 karakter |
| `GET /v1/profiles/{id}` | `RecentHikeDto.has_route` | **Kolom baru.** Bila tidak ada: `false` |
| `GET /v1/profiles/{userId}/hikes/{hikeId}/route` | `{hike: {…kolom recent_hikes}, points: [[lat, lon, ele atau null]]}` | **Endpoint baru** |

Semua body `.strict()`, dan POST tidak pernah diulang otomatis.

## 4. Sub-tahap

Dikerjakan berurutan, bukan paralel, karena semuanya mengubah `HiqeoNavHost.kt`, `audit-ui-tersisa.md`, dan `CLAUDE.md`. Setiap sub-tahap berakhir dengan satu commit, push, dan daftar uji HP.

### 6A. Kelola Langganan, riwayat, dan Verifikasi Pelajar

**Berkas baru** di `feature/plus/`:

- `domain/SubscriptionHistory.kt`: status Aktif, Seumur hidup, Masa tenggang, Berakhir, Dibatalkan, dan judul paket cadangan.
- `domain/AcademicEmail.kt`: port 1:1 `academic_email_validator.dart`.
- `domain/StudentVerification.kt`: satu fungsi murni dari profil dan pengajuan terakhir ke keadaan layar.
- `data/StudentVerificationRepository.kt`, `ui/ManageSubscriptionScreen.kt`, `ui/StudentVerificationScreen.kt`.

**Berkas diubah:** `PlusApi.kt`, `PlusDtos.kt`, `R2Uploader.kt`, `PaywallScreen.kt`, `GradientCard.kt` (empat palet `Sub*` dari Flutter), `SettingsScreen.kt`, `HiqeoNavHost.kt`, `ProfileScreens.kt`.

**Kelola Langganan** (`KelolaLanggananRoute`), dari atas ke bawah:

1. Kartu mesh status: nama paket, sisa hari dalam `DotMatrixText`, tanggal mulai dan berakhir. Warna mengikuti keadaan aktif, tenggang, berakhir, atau gratis.
2. `PlusGraceWarningCard` saat tenggang atau berakhir.
3. Baris Verifikasi Pelajar beserta statusnya.
4. Baris Cadangan cloud, membuka Pengaturan dengan bagian itu terbuka.
5. Riwayat langganan. Kosong: disembunyikan. Gagal dimuat: "Coba lagi".
6. Tombol bawah: "Kelola di Google Play" bila punya paket, selain itu "Lihat paket".

Pintu masuk: tombol "Kelola Langganan" dan tautan baru di Paywall, serta menu Hiqeo Plus di Profil bila akun pernah berlangganan. Tab paket di Paywall naik dari 44 ke 48 dp.

**Verifikasi Pelajar** (`VerifikasiPelajarRoute`):

| Keadaan | Tampilan |
|---|---|
| Tamu | Ajakan masuk akun |
| Belum diajukan | Pilihan Email kampus atau Foto/PDF kartu |
| Menunggu | Tanggal pengajuan. Form dokumen ditutup, jalur email tetap terbuka |
| Ditolak | Alasan dari admin, lalu form |
| Disetujui | Metode, institusi, dan "Lanjut ke Paket Pelajar" |

- Email: validasi di HP, OTP 6 digit, kirim ulang setelah 60 detik. Email, tahap, dan waktu kirim ulang disimpan di `SavedStateHandle`, karena pengguna pasti berpindah ke aplikasi email. Selalu ada teks "periksa folder spam" dan jalan ke unggah dokumen.
- Foto: kamera sistem atau Photo Picker, lalu `compressChatPhotoWebp` (sisi 1920 px, WebP, tanpa EXIF) dengan batas 5 MiB. Foto mentah dari kamera dihapus setelah diproses.
- PDF: `OpenDocument`, batas 5 MiB diperiksa sebelum dibaca penuh, tanda `%PDF-` diperiksa, dan halaman pertama ditampilkan lewat `PdfRenderer` bawaan Android. PDF berkata sandi ditolak. Layar memberi tahu bahwa PDF dikirim apa adanya beserta metadatanya.
- Unggah: `R2Uploader` dipecah kecil supaya bagian PUT dipakai jalur publik dan privat.
- Kirim gagal karena jaringan: status dimuat ulang dulu sebelum boleh mengirim lagi, karena server tidak mencegah pengajuan ganda.

**Diperbaiki dari Flutter:** metode email yang salah tampil sebagai "Upload KTM", pengajuan ganda saat masih menunggu, EXIF yang tidak selalu terhapus, dan nomor induk yang terpotong 64 karakter.

**Tes:** kasus `academic_email_validator_test.dart`, status riwayat di batas tanggal, semua keadaan verifikasi, parser DTO, unggah privat tanpa `Authorization` (MockWebServer), dan pemeriksaan PDF.

### 6B. Peta Riwayat layar penuh

**Backend** (`backend/src/routes/profiles.ts`):

- Pemeriksaan `canViewStats` dijadikan satu fungsi yang dipakai kedua endpoint.
- Fungsi murni `trimRouteForPrivacy` di `backend/src/utils/`, dan pembaca `route_polyline_b64` untuk kedua bentuk yang ada: gzip berisi larik dan JSON polos dari Strava. Hasil gzip dibatasi 5 MiB.
- Pemilik melihat rutenya utuh. Orang lain mendapat rute terpotong. Profil tertutup, sesi yang tidak ada, dan rute terlalu pendek dijawab dengan 404 yang sama.
- Tes di `backend/src/tests/`: pemilik, publik, teman, bukan teman, tertutup, dan titik dekat rumah tidak pernah ikut terkirim.

**Native:**

- Logika muat gaya, batas 15 detik, bidang polos, dan coba ulang saat sinyal kembali dipindah dari `TrailMapScreen.kt` ke satu fungsi bersama. Peta Jalur dan layar baru memakai fungsi yang sama. `NorthButton` dan `MapStatusBarIcons` ikut dibuka untuk dipakai ulang.
- `feature/history/ui/HistoryMapScreen.kt`, rute `PetaRiwayat(sessionId, userId?)`. Tanpa `userId`: titik dari Room. Dengan `userId`: dari endpoint baru.
- `RouteReplay` mendapat `positionAt(t)`. Garis yang sudah dilewati digambar dengan `line-trim-offset`, jadi GeoJSON tidak dikirim ulang setiap frame.
- Kontrol kaca: kembali, satelit, 3D, zoom + dan −, utara, dan pil "Lihat rute". Zoom bertombol ada supaya peta bisa dipakai satu tangan dan lewat TalkBack.
- Panel bawah: judul, jarak, elevasi atau pace, durasi, tombol Putar/Jeda, dan penggeser posisi. Putar ulang berjalan sekali saat layar dibuka, kecuali animasi dikurangi.
- Ikon status bar mengikuti terang-gelapnya peta. Pesan peta gagal memakai `mapIssue` dengan teks khusus riwayat.

**Pintu masuk:** tombol perbesar di peta Detail Riwayat, dan baris aktivitas di Profil Publik bila `has_route`. Pesan "belum mendukung WebGL" juga mendapat tombol ini karena Mapbox tidak memakai WebGL.

**Privasi:** visibilitas bawaan semua akun adalah "Semua orang", jadi rute pengguna lama ikut terbuka begitu backend dipasang. Teks Pengaturan diubah menjadi "statistik, riwayat, dan peta rute", dengan keterangan bahwa awal dan akhir rute disembunyikan. **Pemasangan backend ke server dilakukan oleh pengguna**, sebaiknya setelah aplikasi dengan teks baru ini dirilis. Native tetap berjalan dengan server lama: barisnya tidak bisa diketuk.

**Tes:** `positionAt`, pemetaan DTO ke sesi, server tanpa `has_route`, teks masalah peta, dan format panel.

### 6C. Video Rekap 9:16

- Dependensi `media3-transformer` dan `media3-effect` di `libs.versions.toml` dengan versi `media3` yang sudah ada.
- `HardestSession` mendapat `sessionId`, dan titik GPS-nya diambil dari `TrackingRepository`.
- `feature/recap/render/RecapVideoFrame.kt`: latar statis dan lapis animasi di Canvas. Susunan Flutter dipertahankan: judul, peta berbingkai, rute yang digambar bertahap, titik berjalan, pil jarak/tanjakan/ketinggian, bilah progres, dan tiga angka tahunan. Huruf dan warnanya mengikuti `RecapPoster.kt`. Isi penting berada di luar 200 px teratas dan terbawah.
- `feature/recap/render/RecapRouteMap.kt`: gambar peta dari Mapbox Snapshotter dan proyeksi Mercator murni. Logo dan atribusi Mapbox tidak boleh tertutup.
- `feature/recap/data/RecapVideoExporter.kt`: Transformer di thread utama, dibungkus coroutine. Batal menghentikan ekspor dan menghapus berkas setengah jadi.
- Tampilan: bagian "Video" di bawah poster, pilihan Topo atau Satelit, sakelar "Sembunyikan lokasi" yang sama dengan poster, progres dalam persen, dan tombol Batalkan.
- Hasil: sheet dengan pemutar yang sudah ada (`rememberChatPlayer`, `ChatPlayerSurface`), Simpan, dan Bagikan. Simpan memakai `saveToGallery` ke `Movies/Hiqeo`, atau `CreateDocument` di API 26–28. Bagikan memakai `KartuSharer` dengan tipe `video/mp4`.
- "Sembunyikan lokasi": tanpa peta, tanpa nama tempat, dan tanpa ketinggian. Bentuk rute tetap tampil seperti di Flutter, dan sakelarnya menjelaskan hal itu.
- Peta gagal dimuat: video tetap dibuat dengan bentuk rute saja, disertai pesan. Sesi tanpa GPS: tombol nonaktif beserta alasannya.

**Tes:** kurva waktu di awal, tengah, dan akhir; proyeksi Mercator; frame `NATIVE` Robolectric; video tersembunyi tidak memuat nama tempat; pembatalan menghapus berkas. Encoder tidak bisa diuji di Robolectric, jadi hanya dibuktikan di HP.

**Perlu diperiksa sebelum rilis:** ketentuan Mapbox untuk membagikan gambar peta dalam video.

## 5. Standar UI

Semua layar memakai `GlassSheetHost`, `HiqeoDialog`, `HiqeoSkeleton`, `HiqeoButton`, `GradientCard`, `HiqeoOutlinedField`, dan `SnackbarEffect`. Angka memakai `tabular()`. Target sentuh minimal 48 dp, teks minimal 11 sp, label form selalu terlihat, dan galat muncul di dekat kolomnya. Diperiksa di 360 dp, kedua tema, dan skala huruf 0,9 serta 1,3.

## 6. Verifikasi

Setiap sub-tahap:

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio1/jbr"
export JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:\nonexistent_uds_dir"
./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint
```

Tambahan untuk 6B: `npm test` di `backend/`.

Setelah itu `audit-ui-tersisa.md` dan `CLAUDE.md` diperbarui, termasuk pengecualian aturan backend (K4), dan `git status` diperiksa agar tidak ada berkas sementara. Tidak disentuh: `../app`, `settings.gradle.kts`, `gradle/gradle-daemon-jvm.properties`, `compileSdk` 36, dan `minSdk` 26.

Uji di HP fisik:

1. **6A:** keempat keadaan langganan; OTP sampai selesai termasuk berpindah ke aplikasi email; foto kamera, foto galeri, PDF biasa, PDF terkunci, dan berkas di atas 5 MB; mode pesawat di tengah unggah.
2. **6B:** rute sendiri dengan dan tanpa sinyal; satelit, 3D, dan zoom; ikon status bar di kedua tema; profil orang lain setelah backend terpasang. Peta Jalur diuji ulang karena kode muat gayanya dipindah.
3. **6C:** ekspor Topo, Satelit, dan tersembunyi; batal di tengah; layar mati saat ekspor; hasil di galeri, WhatsApp, dan Instagram; lama ekspor dicatat.

## 7. Urutan

1. Kerjakan 6A sampai verifikasi hijau, commit, push, lalu berhenti untuk uji HP.
2. Lanjut ke 6B, kemudian 6C, dengan pola yang sama.
