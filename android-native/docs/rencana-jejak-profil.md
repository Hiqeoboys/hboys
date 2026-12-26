# Rencana: Jejak di Sosial dan Profil baru

Status: dikonfirmasi 2026-12-25; kode selesai, migrasi 0027 dan backend sudah jalan di produksi, menunggu uji HP. K1 sampai K8 sesuai rekomendasi, kecuali **K5** (komentar ikut, dengan hapus dan sembunyikan) dan **K7** (blokir dikerjakan sekarang, juga lewat laporan). Cabang: `feat/android-native`.

## 0. Ringkasan

- **Backend Jejak sudah ada.** Membuat postingan, linimasa, suka, komentar, laporan, dan hapus sudah tersedia di `../backend/src/routes/jejak.ts`. Kontraknya juga sudah dipetakan di Flutter (`jejak_service.dart`), tetapi tidak pernah dipakai layar mana pun.
- **Tiga hal belum ada**, dan ketiganya dibutuhkan permintaan ini:
  1. Daftar Jejak milik satu pengguna. Tanpa ini, tab Jejak di Profil sendiri maupun profil orang lain tidak bisa diisi.
  2. Setelan menyembunyikan Jejak di tingkat akun.
  3. Statistik sesi (jarak, waktu, elevasi) di data postingan. Linimasa hanya mengirim `hike_session_id`.
- **Backend diubah** untuk ketiga hal itu, ditambah hapus dan sembunyikan komentar serta blokir pengguna (1.4). Izinnya lewat K1, K5, dan K7.
- **Room tetap v4.** Jejak adalah data server; halaman pertama cukup disimpan di `OfflineGetCache`.
- **Riwayat pindah ke Profil.** Layar mandirinya dihapus, dan tidak ada fitur yang menjadi buntu (bagian 4).

Yang tidak bisa dipastikan dari repo: apakah tabel dan rute Jejak sudah terpasang di server produksi. Periksa sebelum J1 dipasang.

## 1. Audit backend dan kontrak data

Sumber: `../backend/src/routes/{jejak,profiles,media,friends}.ts` dan `../backend/postgres/init/01_schema.sql`. Tes backend yang ada dijalankan ulang untuk memastikan titik awalnya sehat: 48 dari 48 lulus.

### 1.1 Yang sudah ada

| Endpoint | Isi dan aturan |
|---|---|
| `POST /v1/jejak/posts` | `caption` wajib (1 sampai 4000 karakter, maks 300 kata), `mountainId?`, `mountainName?`, `trailName?`, `hikeSessionId?`, `visibility` `public` atau `friends`, `media` maks 5 |
| `POST /v1/jejak/upload-url` | Izin unggah foto/video. Hanya Plus |
| `GET /v1/jejak/feed` | `limit` 1 sampai 40, `cursor`, `mountainId`, `scope` `all` atau `friends`. Diurutkan `jejakRanker`, bukan menurut waktu |
| `POST` dan `DELETE /v1/jejak/posts/{id}/like` | Suka dan batal suka |
| `GET` dan `POST /v1/jejak/posts/{id}/comments` | Komentar 1 sampai 500 karakter |
| `POST /v1/jejak/posts/{id}/report` | Postingan hilang dari linimasa pelapor. Lima laporan menyembunyikannya otomatis |
| `DELETE /v1/jejak/posts/{id}` | Pemilik, admin, atau moderator. Media di R2 ikut dihapus |

Semua endpoint butuh akun. Tabel `jejak_posts`, `jejak_post_media`, `jejak_post_likes`, `jejak_post_comments`, dan `jejak_post_reports` sudah ada, termasuk indeks `(author_id, created_at desc)` yang dibutuhkan daftar per pengguna.

### 1.2 Privasi saat ini

| Setelan | Ada? | Yang diatur |
|---|---|---|
| `jejak_posts.visibility` | Ada, per postingan | `public` atau `friends`. Tidak bisa diubah setelah terkirim |
| `profiles.stats_visibility` | Ada, per akun | Statistik, riwayat, dan rute di profil publik. **Tidak** memengaruhi Jejak |
| Setelan Jejak per akun | **Tidak ada** | - |
| Blokir pengguna | **Tidak ada** di backend | Yang ada hanya bisukan komunitas dan laporan |

### 1.3 Kekurangan yang memengaruhi rancangan

| # | Temuan | Penanganan |
|---|---|---|
| A1 | Tidak ada daftar Jejak per pengguna | Endpoint baru (1.4) |
| A2 | Tidak ada setelan Jejak per akun. `PATCH /v1/profiles/me` menolak field asing dengan 400 | Kolom baru (1.4). Aplikasi hanya mengirimnya bila server sudah mengenalnya |
| A3 | Postingan tidak membawa statistik sesi | Objek `session` (1.4) |
| A4 | Foto dan video hanya untuk Plus aktif, tanpa masa tenggang (`HIQEO_PLUS_REQUIRED`) | K3 |
| A5 | `hikeSessionId` harus sudah ada di server, dan dicocokkan hanya dengan `id`, bukan `local_uuid` | Sinkronkan sesi dulu; server ikut mencocokkan `local_uuid` |
| A6 | Sesi Strava bisa ditempel. Ketentuan API Strava membatasi datanya hanya untuk pemilik akun ([API Agreement](https://www.strava.com/legal/api)) | Ditolak di aplikasi dan di server |
| A7 | `POST /v1/jejak/posts` tidak mencegah pengiriman ganda | `withoutSilentRetry()`, dan setelah jaringan putus daftar sendiri dimuat ulang sebelum tombol kirim aktif lagi |
| A8 | URL foto bersifat publik di CDN. Alamatnya acak, tetapi siapa pun yang memegang tautannya bisa membuka foto itu, termasuk foto dari postingan "Teman" atau yang disembunyikan | Tidak diubah di tahap ini. Teks setelan tidak boleh menjanjikan foto terkunci |
| A9 | Komentar tidak bisa dihapus atau dilaporkan satu per satu, dan kueri halamannya mengembalikan yang terlama: komentar setelah 50 pertama tidak pernah tampil | Diperbaiki di 1.4 |
| A10 | Linimasa berhenti di 120 postingan terbaru, dan kursornya berdasarkan skor yang berubah menurut waktu | Aplikasi membuang `id` yang berulang. Cukup untuk peluncuran |
| A11 | Setiap suka atau postingan baru menghapus cache linimasa **semua** pengguna | Dicatat sebagai batas skala, tidak diubah sekarang |

### 1.4 Perubahan backend

Satu migrasi, dan field tambahan yang diabaikan klien lama.

**Migrasi `migrations/0027_jejak_privacy_comments_and_blocks.sql`**, disalin juga ke `postgres/init/01_schema.sql` dan `03_admin_panel_role.sql`: kolom di bawah, `jejak_post_comments.hidden_at` beserta pemicu jumlah komentar (hanya menghitung yang tampil), dan tabel `user_blocks`.

```sql
alter table public.profiles
  add column if not exists jejak_visibility text not null default 'everyone'
  check (jejak_visibility in ('everyone', 'friends', 'none'));

grant select (jejak_visibility) on public.profiles to hiqeo_admin_panel;
```

**Endpoint baru `GET /v1/profiles/{userId}/jejak?limit=20&cursor=`**: terbaru dulu, halaman menurut `(created_at, id)`.

```json
{
  "can_view_jejak": true,
  "items": [{
    "id": "…", "author_id": "…", "caption": "…",
    "mountain_id": "…", "mountain_name": "…", "trail_name": "…",
    "visibility": "public", "likes_count": 3, "viewer_liked": false,
    "is_hidden": false, "created_at": "…",
    "media": [{ "public_url": "…", "media_type": "image", "width": 1440, "height": 1920 }],
    "session": {
      "activity_type": "hiking", "distance_m": 12400, "moving_seconds": 21600,
      "elevation_gain_m": 1130, "max_elevation_m": 3142, "reached_summit": true
    }
  }],
  "nextCursor": "…"
}
```

- `session` bernilai null bila tidak ada sesi, sesinya sudah dihapus, atau sumbernya Strava.
- `is_hidden` hanya bisa bernilai true untuk pemiliknya, supaya postingan yang disembunyikan karena laporan tidak hilang tanpa penjelasan.
- Bila pemilik menutup Jejak, jawabannya `can_view_jejak: false` dengan `items` kosong. Jumlah postingan tidak dibocorkan.

**Perubahan pada endpoint yang ada**

| Endpoint | Perubahan |
|---|---|
| `GET` dan `PATCH /v1/profiles/me` | Field `jejak_visibility`. Setelah berubah, cache `jejak:feed:` dihapus |
| `GET /v1/jejak/feed` | Objek `session` yang sama, dan mengikuti `jejak_visibility` penulis |
| `POST /v1/jejak/posts` | `hikeSessionId` dicocokkan dengan `id` atau `local_uuid`. Sesi Strava ditolak dengan `STRAVA_SESSION_NOT_SHAREABLE` |
| Suka, komentar, laporan, dan baca media | Mengikuti `jejak_visibility` penulis |

**Komentar**

| Endpoint | Aturan |
|---|---|
| `GET /v1/jejak/posts/{id}/comments?before=&limit=` | Halaman terbaru, diurutkan dari yang lama ke yang baru. `is_hidden` hanya bisa true untuk penulis komentar dan pemilik Jejak; orang lain tidak menerima komentar itu |
| `POST /v1/jejak/posts/{id}/comments` | Jawaban berisi data penulis. Paling banyak 30 komentar per 10 menit |
| `DELETE /v1/jejak/posts/{id}/comments/{commentId}` | Hanya penulis komentar (dan moderator) |
| `PUT /v1/jejak/posts/{id}/comments/{commentId}/hidden` `{hidden}` | Hanya pemilik Jejak. Bisa dibatalkan |

**Blokir**

| Endpoint | Aturan |
|---|---|
| `GET /v1/blocks` | Daftar yang diblokir pemanggil |
| `PUT` dan `DELETE /v1/blocks/{userId}` | Memblokir juga menghapus pertemanan dan permintaannya. Membuka blokir tidak mengembalikannya |

| Tempat | Akibat blokir |
|---|---|
| Jejak, komentar, foto, suka | Dua arah: keduanya tidak saling melihat |
| Profil publik | Yang diblokir menerima 404. Yang memblokir melihat nama dan `blocked_by_me`, tanpa isi |
| Pencarian, permintaan teman, permintaan kontak darurat baru | Dua arah, `USER_UNAVAILABLE` |
| Pesan komunitas dan push-nya | Satu arah: hanya yang memblokir berhenti melihat pesan. Ruangnya milik bersama |
| **SOS dan kontak darurat yang sudah ada** | **Tidak terpengaruh.** Keselamatan tidak boleh bergantung pada blokir |

Yang diblokir tidak diberi tahu. Peringkat dan daftar anggota komunitas tidak disaring.

**Satu aturan akses.** Aturan "siapa boleh melihat" sebelumnya disalin di tiga kueri (linimasa, `assertCanAccessJejakPost`, dan `authorizeMediaReadKey`). Sekarang satu potongan SQL bersama di `src/utils/visibility.ts`, supaya setelan baru tidak terlewat di salah satu tempat:

> Pemilik selalu boleh. Orang lain boleh bila tidak ada blokir di antara keduanya, `jejak_visibility` bukan `none`, dan salah satu terpenuhi: postingan `public` dengan akun `everyone`, atau keduanya berteman.

**Urutan pasang:** migrasi, kode backend, lalu aplikasi. Kode backend lama tetap berjalan dengan kolom baru, jadi mundur ke versi lama aman.

### 1.5 Yang bisa dibangun sebelum backend terpasang

| Bagian | Bisa dibangun dan dipakai sekarang | Menunggu backend |
|---|---|---|
| Linimasa Jejak di Sosial | Ya, tanpa angka statistik | Statistik sesi |
| Buat, suka, lapor, hapus | Ya | - |
| Profil baru dan tab Riwayat | Ya, sepenuhnya | - |
| Tab Jejak di Profil sendiri dan orang lain | Kode dan tesnya saja | Isinya |
| Setelan "Visibilitas Jejak" | Kode dan tesnya saja | Tampil hanya bila `GET /v1/profiles/me` mengirim `jejak_visibility` |

Selama endpoint daftar belum ada (404), tab Jejak menulis "Jejak belum tersedia. Coba lagi nanti." Keadaan ini tidak boleh ditampilkan sebagai "Belum ada Jejak", karena isinya memang belum diketahui.

### 1.6 Penyimpanan lokal

Room tetap **v4**.

| Data | Tempat |
|---|---|
| Halaman pertama linimasa dan Jejak sendiri | `OfflineGetCache` privat (`jejak_feed`, `jejak_mine`), ikut terhapus saat akun keluar |
| Jejak orang lain | Tidak disimpan, sama seperti profil publik sekarang |
| Tulisan yang belum dikirim | `SavedStateHandle` |
| Foto pilihan | URI selama layar terbuka |

Room v5 hanya diperlukan bila postingan harus bisa antre tanpa sinyal lalu terkirim sendiri (K8).

## 2. Konsep Jejak di Sosial

Mobbin tidak bisa dipakai (butuh paket berbayar), jadi tidak ada referensi luar yang diklaim di sini. Rancangan disusun dari komponen Hiqeo dan data yang tersedia.

### 2.1 Susunan

```
 Sosial
 ( Jejak )  Komunitas •  Peringkat        GooeySelector, tetap di atas

 ┌─ Bagikan Jejak ────────────────┐
 │ Gunung Prau · 12,4 km · kemarin │       sesi terakhir yang bisa dibagikan
 └────────────────────────────  + ┘

 ◯ Rani  ·  2 jam lalu            ⋯
 Akhirnya sampai, kabutnya baru
 turun pas di puncak.
 ┌───────────────────────────────┐
 │  foto, atau panel statistik   │
 │                          1/3  │
 └───────────────────────────────┘
 Gunung Prau via Patak Banteng
 12,4 km    6 j 00 m    +1.130 m
 ♡ 3
 ───────────────────────────────────
```

- Selektor memakai `GooeySelector` yang sudah ada di Sosial. `SegmentedSelector` adalah selektor yang sama dengan bingkai tambahan. "Leaderboard" menjadi **"Peringkat"** supaya tiga label muat di layar 360 dp.
- Setiap postingan berdiri di kanvas terbuka dengan garis tipis sebagai pemisah, sama seperti daftar Komunitas. Tidak ada kartu di dalam kartu.
- Urutan baca tetap: siapa, cerita, gambar, tempat, angka, suka.

### 2.2 Kartu postingan

| Bagian | Aturan |
|---|---|
| Penulis | `Avatar` dengan bingkai Plus dan lencana resmi. Ketuk membuka profil |
| Caption | 4 baris, lalu "Selengkapnya" |
| Foto | Rasio asli dibatasi 4:5 sampai 1,91:1, dan tingginya sudah pasti sebelum foto dimuat supaya daftar tidak melompat. Lebih dari satu foto: tampil foto pertama dan "1/3". Ketuk membuka penampil layar penuh yang bisa digeser |
| Tanpa foto, dengan sesi | Panel `GradientCard` diam: ApricotRidge untuk pendakian, AquaSprint untuk jogging, dengan jarak dalam `DotMatrixText` |
| Tanpa foto dan sesi | Hanya tulisan |
| Tempat | Nama gunung dan jalur. Ketuk membuka Detail Gunung bila `mountain_id` dikenal |
| Statistik | Tiga angka: jarak, waktu bergerak, dan elevasi (pendakian) atau pace (jogging). Angka yang tidak ada dikosongkan |
| Suka | Berubah seketika, dan kembali bila server menolak |
| Komentar | Jumlah komentar yang tampil. Ketuk membuka layar Komentar (2.5) |
| Menu ⋯ | Milik sendiri: Hapus. Milik orang lain: Laporkan (`ReportDialog`, dengan pilihan blokir) dan Blokir |

Panel statistik penting: pengguna gratis tidak bisa mengunggah foto (K3), jadi inilah tampilan postingan yang paling sering muncul.

Daftar foto tidak digeser di dalam kartu, karena geserannya akan berebut dengan geseran tab di Profil. Peta rute tidak ditampilkan di postingan: titik awal rute bisa menunjukkan rumah.

### 2.3 Membuat Jejak

Rute baru `JejakBaru(sessionId: String? = null)`, satu layar penuh.

1. **Pintu masuk:** baris "Bagikan Jejak" di Sosial, tombol di tab Jejak Profil, dan "Bagikan ke Jejak" di Detail Riwayat.
2. **Sesi** sudah terpilih (terakhir, atau dari Detail Riwayat). Bisa diganti atau dilepas.
3. **Caption** sudah berisi saran dari sesi, misalnya "Pendakian Gunung Prau", dan bisa langsung diubah. Server mewajibkan caption.
4. **Foto** sampai 5 lewat Photo Picker, tanpa izin media. Pengguna gratis melihat sheet Piko Hiqeo Plus saat mengetuknya.
5. **Siapa yang bisa melihat:** Semua orang atau Teman. Bila setelan akun lebih ketat, layar menuliskannya: "Visibilitas Jejak akunmu: Teman. Hanya teman yang bisa melihat."
6. **Bagikan.** Dari sesi terakhir, cukup dua ketukan.

Aturan kirim:

- Sesi disinkronkan dulu lewat `HikeSyncer.flushPending()`. Bila server menolak sesi itu, pengguna diberi tahu dan bisa membagikan tanpa sesi.
- Foto dikompresi dengan `compressChatPhotoWebp` (maks 1920 px, tanpa EXIF dan lokasi), lalu diunggah lewat izin `kind = jejak-media`. Foto yang sudah terunggah tidak diulang saat mencoba lagi.
- Gagal kirim tidak menghapus isian.
- Tanpa sinyal, tombol menjelaskan bahwa postingan butuh internet. Tidak ada janji "akan dikirim nanti".

### 2.4 Keadaan layar

| Keadaan | Tampilan |
|---|---|
| Memuat | `HiqeoLoading` (dulu `HiqeoSkeleton`; diganti di Batch 10) |
| Tamu | Ajakan masuk dengan tombol |
| Kosong | "Belum ada Jejak. Bagikan yang pertama." dengan tombol |
| Tanpa sinyal, ada cache | Isi terakhir dengan keterangan offline |
| Gagal tanpa cache | Pesan galat dan "Coba lagi" |

### 2.5 Komentar

Rute baru `JejakKomentar(postId, ownerId)`: daftar komentar dan kolom tulis di bawah yang ikut naik bersama papan ketik.

| Komentar | Menu ⋯ |
|---|---|
| Tulisan sendiri, di Jejak siapa pun | Hapus (dengan konfirmasi) |
| Tulisan orang lain, di Jejak sendiri | Sembunyikan atau Tampilkan lagi, Laporkan, Blokir |
| Tulisan orang lain, di Jejak orang lain | Laporkan, Blokir |

Komentar yang disembunyikan tetap terlihat redup oleh pemilik Jejak dan penulisnya, dengan keterangan "Disembunyikan pemilik Jejak". Penulisnya diberi tahu apa adanya supaya ia tidak mengira komentarnya masih dibaca orang.

Komentar tidak mengirim notifikasi, sama seperti suka (K15).

## 3. Konsep Profil

### 3.1 Profil sendiri

```
 Profil                               ⚙

              ( foto )
            Nama Lengkap ✓
              @username
          [ Hiqeo Plus · Alam ]             ketuk: Kelola Langganan

 [ 24 Pendakian ][ 312 Km ][ 3.142 mdpl ]   tiga kartu mesh, tetap

 [  Edit Profil  ]   [  Daftar Teman  ]     tombol pil sekunder

 3 Minggu Beruntun         ⬡ ⬡ ⬡   ›        satu baris, ke Pencapaian
 ───────────────────────────────────
     Jejak            Riwayat               tetap di atas saat digulir
    ━━━━━━━
 ← isi tab, bisa digeser →
```

- Enam baris menu dihapus.
- `Edit Profil` membuka layar `Akun`, `Daftar Teman` membuka `TemanRoute`. Keduanya `HiqeoPillButton` sekunder, sama lebar, area sentuh minimal 48 dp.
- "Ritme & Lencana Pilihan" dipadatkan dari satu blok menjadi satu baris (K9). Tidak dihapus, karena Pencapaian punya tombol "Sematkan ke Profil".
- **Tamu:** ajakan masuk menggantikan dua tombol. Tab Jejak berisi ajakan masuk. Tab Riwayat tetap berfungsi penuh karena sesinya ada di HP.
- Di layar 360 × 800 dp, baris tab harus terlihat tanpa menggulir. Bila tidak muat, jarak di bagian identitas yang dikurangi lebih dulu.

### 3.2 Tab

**Jejak (bawaan):** tombol "Bagikan Jejak", lalu postingan sendiri dari yang terbaru dengan komponen yang sama seperti di Sosial, tanpa baris penulis. Bentuknya daftar, bukan kisi foto: postingan tanpa foto akan menjadi kotak kosong di kisi (K11).

**Riwayat:** seluruh isi layar sekarang, yaitu chip Semua/Pendakian/Jogging, tombol Strava, baris total, `SessionRow`, tarik-untuk-segarkan, dan keadaan kosong. Ketuk sesi tetap membuka `RiwayatDetail`. "Kartu hasil paritas Gelombang B" tidak ditemukan sebagai istilah di repo; saya mengartikannya sebagai baris `SessionRow` yang sekarang, dan baris itu dipakai apa adanya.

### 3.3 Profil orang lain

- Header sama, dengan tombol pertemanan di tempat dua tombol tadi. Setelah itu tab **Jejak** dan **Riwayat**.
- Jejak tertutup: "Jejak pengguna ini hanya untuk teman" atau "Jejak pengguna ini disembunyikan", dengan bentuk `PrivateNotice` yang sudah ada.
- Riwayat berisi `recent_hikes`. Server membatasinya 10, jadi judulnya "10 aktivitas terbaru".
- "Laporkan akun" pindah dari dasar halaman ke menu ⋯ di kanan atas, karena dasar halaman kini milik masing-masing tab.

**Blokir:** menu ⋯ berisi Laporkan akun dan Blokir. Dialognya menyebut akibatnya, termasuk bahwa SOS dan kontak darurat tetap berjalan. Dialog laporan punya pilihan "Blokir juga @username" yang tidak tercentang dari awal. Profil yang diblokir hanya menampilkan nama dan tombol "Buka blokir".

### 3.4 Pengaturan

Tepat di bawah "Visibilitas statistik & rute", dengan bentuk yang sama:

> **Visibilitas Jejak**: Semua orang · Teman · Tidak ada
> Berlaku untuk semua Jejak, termasuk yang sudah dibagikan.

"Tidak ada" menyembunyikan Jejak dari semua orang lain. Ketiga labelnya sama persis dengan setelan statistik yang sudah ada. Pengaturan juga mendapat tiga baris baru: **Hiqeo Plus**, **Kontak Darurat** (bagian 4.2), dan **Pengguna yang diblokir**.

### 3.5 Cara kerja header dan tab

- Komponen baru `ui/components/CollapsingPager.kt`, dipakai Profil sendiri dan orang lain. Header menggulung lebih dulu, lalu daftar di tab bergulir. Tiap tab menyimpan posisi gulirnya sendiri. Rumus gulirnya fungsi murni supaya bisa dites.
- `HorizontalPager` sudah dipakai di `StepDeck.kt`, jadi tidak ada dependensi baru.
- `HiqeoTabColumn` tidak bisa dipakai di Profil, karena ia satu `LazyColumn` untuk seluruh halaman.
- `GlassSheetHost` (Strava, Hiqeo Plus) dipasang di tingkat layar, bukan di dalam tab, supaya tidak ikut tergeser dan navbar tetap di atasnya.
- Mode ringan dan gerak dikurangi: pindah tab tanpa animasi, dan garis penanda tidak bergerak.
- TalkBack: baris tab memakai peran `Tab` dengan status terpilih. Geser bukan satu-satunya cara berpindah.
- Tarik-untuk-segarkan membungkus seluruh halaman dan menyegarkan tab yang sedang tampil. Riwayat tetap membaca Room secara langsung dan hanya menarik dari server saat diminta, sama seperti sekarang.

## 4. Peta dampak navigasi

### 4.1 Rute Riwayat

| Lokasi | Sekarang | Menjadi |
|---|---|---|
| `HiqeoNavHost.kt:132, 289, 423` | `RiwayatRoute` | Dihapus |
| `HiqeoNavHost.kt:490`, `LacakHomeScreen.kt:160` | Lacak, baris "Riwayat" | Pindah ke Profil dengan tab Riwayat terbuka |
| `HiqeoNavHost.kt:508` | `ProfileLink.Riwayat` | Dihapus |
| `HistoryScreens.kt:181` | `HistoryListScreen` | Menjadi isi tab, tanpa `BackTopBar` |
| `RiwayatDetail`, `PetaRiwayat`, `Kartu`, `AnalitikRoute`, `RekapRoute` | - | Tidak berubah |

- Beranda dan notifikasi push tidak punya tautan ke Riwayat, jadi tidak ada yang diubah di sana.
- Layar tab tidak menerima argumen rute. Permintaan "buka tab Riwayat" disimpan di `ShellViewModel` dan dipakai sekali, sama seperti `LiveRestore`.
- Tombol Kembali setelah pindah dari Lacak mengikuti perpindahan tab biasa, bukan kembali ke Lacak seperti sekarang.

### 4.2 Akses setelah tombol dihapus

| Fitur | Pintu yang sudah ada | Ditambahkan |
|---|---|---|
| Hiqeo Plus | Beranda "Fitur Lainnya", Akun, dan kartu masa tenggang di Beranda | Badge paket di Profil bisa diketuk (Kelola Langganan). Pengguna gratis melihat pil "Hiqeo Plus" ke Paywall. Baris di Pengaturan |
| Kelola Langganan | Hanya baris Profil dan Paywall | Badge Profil dan baris Pengaturan. **Tanpa ini, fitur nyaris buntu** |
| Akun | - | `Edit Profil`. Tamu masuk lewat ajakan di Profil |
| Daftar Teman | Profil publik, chat, dan push | Tombol di Profil |
| Riwayat | - | Tab di Profil, dan baris di Lacak |
| Kartu Pendakian | Kartu di Beranda, dan "Buat Kartu Bagikan" di Detail Riwayat | - |
| Kontak Darurat | Beranda "Fitur Lainnya", layar SOS, dan push | Baris di Pengaturan, karena petak Beranda berada di dalam bagian yang tertutup |

Kode yang ikut dihapus karena tidak terpakai lagi: `ProfileMenuRow`, `ProfileViewModel.openKartu` beserta dialog "Belum ada Kartu Pendakian", serta `ProfileLink.Riwayat` dan `ProfileLink.Kontak`. Kartu di Beranda sudah menangani keadaan tanpa sesi. `plusMenuSubtitle` beserta tesnya dipertahankan untuk baris Hiqeo Plus di Pengaturan.

Teks yang ikut disesuaikan: kalimat di Pengaturan yang menyebut "halaman Akun" menjadi "Edit Profil di Profil".

## 5. Keputusan

### Sudah dijawab

K5 dan K7 diputuskan berbeda dari rekomendasi: komentar ikut dengan hapus dan sembunyikan, dan blokir dikerjakan sekarang. Rinciannya di 1.4, 2.5, dan 3.3.

| # | Pertanyaan | Rekomendasi | Akibat bila tidak |
|---|---|---|---|
| **K1** | Boleh mengubah backend sesuai 1.4? | **Ya.** Satu kolom, satu endpoint, field tambahan | Tab Jejak di kedua profil dan setelan sembunyikan tidak bisa dibuat |
| **K2** | Privasi Jejak terpisah atau mengikuti "statistik & rute"? | **Terpisah**, bawaan "Semua orang" | Digabung: menutup statistik ikut menutup cerita, dan sebaliknya |
| **K3** | Foto tetap khusus Plus? | **Ya**, mengikuti server. Pengguna gratis memakai tulisan dan panel statistik | Dibuka untuk semua: perlu mengubah aturan dan kuota server, dan biaya penyimpanan naik |
| **K4** | Urutan dan tab bawaan Sosial? | **Jejak, Komunitas, Peringkat**, terbuka di Jejak | Linimasa kosong di awal peluncuran. Bila mengganggu, Komunitas bisa menjadi bawaan. Titik pesan baru tetap terlihat di selektor |
| **K5** | Komentar ikut rilis pertama? | **Tidak**, suka saja. Komentar belum bisa dihapus atau dilaporkan (A9) | Ikut sekarang: tambah perbaikan halaman serta hapus dan lapor komentar di backend |
| **K6** | Video ikut rilis pertama? | **Tidak**, foto saja. Pipa video chat bisa dipakai menyusul | Ikut sekarang: pemutar di linimasa dan kompresi ikut diuji |
| **K7** | Blokir pengguna dikerjakan kapan? | **Pekerjaan terpisah, wajib selesai sebelum rilis publik.** [Kebijakan UGC Google Play](https://support.google.com/googleplay/android-developer/answer/9876937?hl=en) meminta fitur lapor dan blokir di aplikasi sosial, dan kini belum ada blokir di mana pun | Digabung ke sini: cakupannya melebar ke chat, teman, dan profil |
| **K8** | Postingan perlu antre tanpa sinyal? | **Tidak**, Room tetap v4 | Ya: Room v5 dengan tabel antrean, worker, dan migrasi |

### Nilai bawaan, disetujui bersama rencana kecuali Anda keberatan

| # | Keputusan | Alasan |
|---|---|---|
| K9 | Ritme dan lencana menjadi satu baris di header | Lencana yang disematkan harus tetap tampil |
| K10 | Pengaturan mendapat baris Hiqeo Plus dan Kontak Darurat | Pintu yang pasti ada, tidak bergantung pada bagian yang tertutup di Beranda |
| K11 | Jejak di Profil berbentuk daftar | Banyak postingan tidak punya foto |
| K12 | Sesi Strava tidak bisa ditempel | Ketentuan Strava |
| K13 | Statistik sesi yang ditempel tetap tampil walau statistik akun ditutup | Pengguna memilih sesinya sendiri. Layar buat menampilkan angka yang akan terlihat |
| K14 | Peta rute tidak ada di postingan | Titik awal bisa menunjukkan rumah |
| K15 | Suka tidak mengirim notifikasi | Jenis notifikasi dibatasi di database, dan tidak diminta |
| K16 | Postingan tidak bisa diedit | Tidak ada endpoint-nya. Hapus lalu buat ulang |

## 6. Sub-tahap

Semua tahap dikerjakan berurutan atas izin 2026-12-25. Commit setelah J0 menunggu persetujuan.

| Tahap | Isi | Selesai bila |
|---|---|---|
| **J0** Persiapan | Perubahan yang belum di-commit di cabang ini (perbaikan perangkat fisik, `TabHost`, peta offline) di-commit dulu atas izin Anda. Berkasnya sama dengan yang akan disentuh | Gradle penuh hijau sebagai titik awal |
| **J1** Backend | Migrasi 0027, `visibility.ts`, endpoint daftar, `session`, `jejak_visibility`, komentar, dan blokir | Tes baru untuk setiap pasangan setelan × hubungan, `npm test` hijau. **Pemasangan ke server dilakukan Anda** |
| **J2** Data Android | `JejakApi`, DTO, `JejakRepository`, unggah foto, cache | Tes MockWebServer: halaman, suka gagal, 403, 404, kirim ganda |
| **J3** Profil dan Riwayat | `CollapsingPager`, Profil baru, tab Riwayat, `RiwayatRoute` dihapus, akses pengganti, dan baris Pengaturan | Semua baris di 4.1 dan 4.2 dicoba satu per satu |
| **J4** Jejak di Sosial | Tab, kartu postingan, layar buat, komentar, lapor, hapus, "Bagikan ke Jejak" di Detail Riwayat, dan tab Jejak di Profil sendiri | Buat, suka, lapor, dan hapus dicoba dengan dua akun |
| **J5** Profil publik dan privasi | Tab di `PublicProfileScreen`, blokir, dan "Visibilitas Jejak" | Ketiga setelan dicoba sebagai teman, bukan teman, dan pemilik |
| **J6** Penutup | `CLAUDE.md`, `audit-ui-tersisa.md`, dan daftar uji HP | Dokumen cocok dengan kode |

J3 tidak bergantung pada backend, jadi bisa didahulukan bila J1 tertunda. Tab Jejak saat itu menampilkan keadaan "belum tersedia", dan J3 sebaiknya tidak dirilis sebelum J4.

### Verifikasi tiap tahap Android

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio1/jbr"
./gradlew :app:checkDevDebugAarMetadata assembleDevDebug testDevDebugUnitTest lint
```

Ditambah uji di HP: tema terang dan gelap, 360 dp, teks besar, TalkBack, mode ringan, tamu, dan tanpa sinyal.

## 7. Guardrail

- `compileSdk = 36` dan `minSdk = 26` tetap. Tidak ada dependensi baru.
- Tidak disentuh: `../app/README.md`, `android-native/settings.gradle.kts`, dan `android-native/gradle/gradle-daemon-jvm.properties`. Kode Flutter juga tidak diubah.
- Backend hanya berubah sebatas 1.4.
- Tidak ada data contoh di layar mana pun. Data yang tidak ada dikosongkan atau dijelaskan.
- Hanya komponen dan token Hiqeo 2.0 Prism. Ikon baru (misalnya hati untuk suka) lewat `tools/sync-lucide-icons.mjs`. Skrip itu membaca nama ikon dari kode Flutter, jadi perlu daftar tambahan kecil di skripnya.

## 8. Risiko

| Risiko | Penanganan |
|---|---|
| Aplikasi dirilis sebelum backend terpasang | Tab dan setelan membaca kemampuan server, bukan menganggapnya ada |
| Setelan baru terlewat di salah satu jalur baca | Satu aturan akses bersama dan tes setiap kombinasi |
| Header menggulung terasa patah di HP lemah | Diuji dengan APK rilis di HP fisik. Kartu mesh di linimasa selalu diam |
| Foto tersembunyi masih terbuka lewat tautan lama (A8) | Disebut di dokumen. Solusi penuhnya media privat, pekerjaan terpisah |
| Linimasa sepi saat peluncuran | Keadaan kosong mengajak berbagi, dan baris "Bagikan Jejak" selalu ada |
