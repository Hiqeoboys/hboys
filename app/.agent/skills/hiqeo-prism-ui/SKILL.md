---
name: hiqeo-prism-ui
description: Pedoman desain Hiqeo Prism UI: mesh shader 4-hue dengan bloom glow, aturan inversi Dark/Light mode kontras tinggi, larangan ghost dots di DotMatrixText, dan standar GooeySelector.
---

# Hiqeo Prism UI Standards

Aturan desain wajib untuk seluruh permukaan bergradien, angka telemetry, dan kontrol pemilih di aplikasi Flutter `nama_app`:

## 1. Engine Mesh 4-Hue + Ambient Bloom Glow (GPU & RAM Safe)
- DILARANG menggunakan `LinearGradient` datar atau `BackdropFilter` untuk kartu gradien utama.
- Gunakan `HiqeoGradientCard` (alias `HiqeoMeshGradientCard`), `HiqeoAnimatedGradientCard`, atau `HiqeoAnimatedGradient` dari `lib/core/ui/prism/hiqeo_prism_theme.dart`.
- Rendering latar ditenagai oleh fragment shader GLSL `shaders/hiqeo_mesh.frag` (4 drifting radial Gaussian light fields + domain warp + satin sheen + proteksi kontras) yang di-cache secara global, dengan fallback `CustomPainter` 4 radial light fields jika shader gagal dimuat.
- Bungkus lapisan animasi hanya dalam `RepaintBoundary` agar anak card (teks, ikon, `DotMatrixText`) tidak ikut di-repaint tiap frame, matikan ticker saat off-screen/background via `TickerMode` & `WidgetsBindingObserver`, dan hormati `MediaQuery.disableAnimationsOf(context)`.
- Tambahkan outer ambient bloom `BoxShadow` sewarna aksen palet (`blurRadius ~26`, opacity `0.26` Mode Gelap, `0.18` Mode Terang) serta specular rim border `1px`.

## 2. Aturan Inversi Ketat Mode Gelap vs Mode Terang (WCAG AA >= 4.5:1)
- **Mode Gelap (Obsidian):** Card gradien WAJIB memakai varian palet **cerah / luminous vivid** dengan ink gelap tegas (`#0B1020` utama, `#1E293B` sekunder).
- **Mode Terang (Alpine Frost):** Card gradien WAJIB memakai varian palet **gelap / deep rich jewel-tone** (tanpa cokelat keruh atau abu-abu kusam) dengan ink putih tajam (`#F8FAFC` utama, `#CBD5E1` sekunder).
- Selalu baca warna teks dan chip di dalam kartu menggunakan `HiqeoGradientCard.foregroundFor(context)`, `HiqeoGradientCard.secondaryForegroundFor(context)`, `HiqeoGradientCard.chipFillFor(context)`, dan `HiqeoGradientCard.chipBorderFor(context)`.

## 3. 100% Palet Unik per Kartu (0 Duplikat)
- Setiap kartu gradien di aplikasi wajib mempunyai entry `HiqeoMeshPaletteId` unik di `HiqeoMeshPaletteSpec.of(...)`.
- DILARANG menggunakan satu `HiqeoMeshPaletteId` pada dua kartu yang berbeda di seluruh `lib/features/`.
- Pastikan `darkModeColors` dan `lightModeColors` masing-masing memiliki tepat 4 warna hex berbeda.

## 4. `DotMatrixText` Tanpa Ghost Dots
- Pixel bit `0` pada glif `DotMatrixText` DILARANG digambar secara default (`showInactiveDots = false`).
- Gambar hanya titik aktif (`1`) yang tajam mengikuti warna kontras tinggi permukaan kartu induk (`#0B1020` di card cerah, `#F8FAFC` di card gelap, atau `colors.primary` pada permukaan non-gradien).

## 5. Kontrol Pemilih `GooeySelector` 1 Baris
- Untuk kontrol pilih-satu sejajar (`Kecepatan tim`, `Beban carrier`, dll.), wajib menggunakan `HiqeoTelemetrySurface` (`borderRadius: HiqeoRadius.pill`) + `GooeySelector<T>` 1 baris (`height: 40`, `outer: 4`, `gap: 4`, label ringkas 1 kata seperti `Ringan`, `Sedang`, `Berat`) dengan interpolasi warna `Color.lerp(colors.textSecondary, colors.onPrimary, state.coverage)` dan `HapticFeedback.selectionClick()`.
