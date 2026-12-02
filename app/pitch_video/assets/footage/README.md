# Panduan Footage & Screenshot Asli Hiqeo (`pitch_video/assets/footage/`)

Folder ini disiapkan untuk menampung rekaman layar (`.mp4`) atau tangkapan layar (`.png`) langsung dari aplikasi **Hiqeo** di HP agar tampilan di dalam mockup HP saat video pitch 100% seragam dengan demo produk asli.

> Semua file di bawah bersifat **opsional namun sangat disarankan** (khususnya untuk tampilan peta 2D Topografi & Satelit Mapbox offline pada Fitur 2). Jika file tidak tersedia, seluruh scene tetap bisa dirender penuh memakai komponen UI HTML/CSS 1:1 dan terrain Three.js dari file `.gpx` asli Hiqeo.

## Spesifikasi Teknis Rekaman / Screenshot
- **Tema aplikasi:** Mode Gelap (**Obsidian** `#080B12`) agar menyatu mulus dengan komposisi pitch.
- **Orientasi:** Portrait asli HP (misalnya `1080x2340` atau `1080x2400`, rasio ~9:19.5).
- **FPS rekaman video:** `30 fps` atau `60 fps` (H.264 `.mp4`, tanpa audio).
- **Kebersihan layar:** Aktifkan **Mode Pesawat / Offline** saat merekam Fitur 2; pastikan tidak ada notifikasi chat pribadi masuk saat merekam.

## Daftar File yang Disarankan

| Nama File Target | Fitur | Format & Durasi | Konten yang Direkam / Ditangkap |
| --- | --- | --- | --- |
| `fitur2_peta_2d_topografi.mp4` (atau `.png`) | Fitur 2 (Peta Offline) | MP4 5–8 dtk (atau PNG) | Layar `MapPage` dalam mode **2D Outdoors / Topografi** (mode pesawat aktif), menampilkan rute gunung, panel bawah `TrailMapBottomPanel`, dan pin Pos 1–Puncak. |
| `fitur2_peta_3d.mp4` | Fitur 2 (Peta Offline) | MP4 5–8 dtk | Layar `MapPage` setelah mengetuk tombol **2D -> 3D** dan mengorbit terrain gunung (dapat dipadukan dengan animasi Three.js di komposisi). |
| `fitur2_peta_satelit.mp4` (atau `.png`) | Fitur 2 (Peta Offline) | MP4 5–8 dtk (atau PNG) | Layar `MapPage` setelah mengetuk tombol **Satelit** (`MapboxStyles.SATELLITE_STREETS`) sehingga citra kontur satelit dan pin pos terlihat jelas. |
| `fitur1_tracking_ref.png` *(opsional)* | Fitur 1 (Rute Jalur) | PNG | Screenshot layar `TrackingPage` (kartu `WAKTU BERGERAK`, `Kecepatan Vertikal`, `Elevasi Maks`) dan/atau panel `DirectionsPanel` saat kondisi keluar jalur untuk referensi presisi 1:1. |
| `fitur3_info_cuaca_estimasi_ref.png` *(opsional)* | Fitur 3 (Info Gunung) | PNG | Screenshot layar `MountainDetailPage` (kartu `INFORMASI JALUR`), `RouteWeatherPage` (`Cuaca rute`), dan `RouteEstimatePage` (`Estimasi & itinerary`) untuk referensi 1:1. |
