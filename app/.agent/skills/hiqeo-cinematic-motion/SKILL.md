---
name: hiqeo-cinematic-motion
description: >-
  Aturan teknis wajib untuk pembuatan, revisi, pratinjau, dan render scene motion
  graphic sinematis di workspace pitch_video/ menggunakan Hyperframes, GSAP,
  Three.js (EffectComposer), dan mixing audio FFmpeg. Aktifkan setiap kali
  membuat atau mengubah komposisi HTML/JS/3D maupun pipeline audio di pitch_video/.
---

# Standar Motion Graphic Sinematis Hiqeo (`pitch_video/`)

Semua scene dan komposisi Hyperframes di `pitch_video/` **wajib** memenuhi lima aturan teknis di bawah ini tanpa pengecualian.

---

## 1. Aset ESM Lokal & Offline Penuh (Dilarang CDN)

Seluruh pustaka (`gsap`, `three`, modul post-processing, font, tile, dan DEM) harus dimuat secara lokal dari folder `pitch_video/vendor/` dan `pitch_video/lib/`. **Dilarang keras** menaruh URL CDN (`cdn.jsdelivr.net`, `unpkg.com`, `esm.sh`, `fonts.googleapis.com`, dll.) atau mengimpor langsung dari `node_modules/` di dalam HTML Hyperframes.

1. Jika paket npm diubah atau diperbarui, jalankan di `pitch_video/`:
   ```powershell
   npm run sync:vendor
   ```
   (Wajib dijalankan manual karena npm v12 dapat melewati skrip `postinstall`.)
2. Di `<head>` komposisi root (`index.html`), muat **classic GSAP** untuk kompatibilitas linter Hyperframes sekaligus **`<script type="importmap">`** untuk modul ESM lokal:
   ```html
   <script src="vendor/gsap/dist/gsap.min.js"></script>
   <script type="importmap">
   {
     "imports": {
       "gsap": "./vendor/gsap/index.js",
       "gsap/": "./vendor/gsap/",
       "three": "./vendor/three/build/three.module.js",
       "three/addons/": "./vendor/three/examples/jsm/"
     }
   }
   </script>
   ```
3. Pada sub-komposisi `<template>` atau modul `<script type="module">`, impor via bare specifier di atas (`import gsap from "gsap";`, `import * as THREE from "three";`) dan helper lokal `./lib/cinematic-post.js`.

---

## 2. Animasi GSAP Deterministik (`hf-seek`)

Hyperframes merender frame secara out-of-order. Setiap animasi GSAP wajib berupa fungsi deterministik dari waktu timeline `t`:

1. Buat timeline dalam keadaan pause:
   ```js
   const tl = gsap.timeline({ paused: true });
   ```
2. Gunakan `tl.fromTo(...)` dengan posisi waktu absolut (detik) agar *seek-back* tidak pernah menggeser state awal:
   ```js
   tl.fromTo(
     "#headline",
     { opacity: 0, y: 24 },
     { opacity: 1, y: 0, duration: 0.45, ease: "power3.out" },
     0.4,
   );
   ```
3. Daftarkan timeline ke `window.__timelines` **setelah** seluruh tween selesai dibangun, lalu sinkronkan secara eksplisit lewat event `hf-seek` menggunakan `tl.time(t)`:
   ```js
   window.__timelines = window.__timelines || {};
   window.__timelines["<composition-id>"] = tl;

   window.addEventListener("hf-seek", (e) => {
     const t = e.detail.time;
     tl.time(t);
   });
   tl.time(0);
   ```
4. **DILARANG:**
   - Memanggil `tl.play()`, `gsap.to(...)` bebas (auto-play), atau `repeat: -1`.
   - Menggunakan `requestAnimationFrame`, `setInterval`, `setTimeout`, `Date.now()`, `performance.now()`, atau `Math.random()` tanpa seed (gunakan PRNG ber-seed seperti `mulberry32`).

---

## 3. Pipeline Three.js Sinematis (`EffectComposer`) & Render `-w 1`

Setiap scene Three.js wajib memakai `EffectComposer` melalui helper lokal [cinematic-post.js](../../../pitch_video/lib/cinematic-post.js) (atau susunan pass yang setara), dan dirender secara deterministik per frame:

1. **Urutan Pass Wajib:**
   - `RenderPass`
   - `BokehPass` *(opsional — aktifkan bila relevan untuk depth-of-field fokus terrain/objek hero)*
   - `UnrealBloomPass` *(bloom halus: `strength` 0.25–0.45, `radius` 0.35–0.55, `threshold` 0.78–0.88)*
   - `OutputPass` *(ACESFilmic tone mapping + konversi sRGB)*
   - `ShaderPass(ChromaticAberrationFilmGrainShader)` *(chromatic aberration tipis `0.0008–0.0018`, film grain deterministik per frame `0.02–0.035` dengan seed `floor(uTime * uFps)`, dan vignette halus)*
2. **Pola Sinkronisasi Scene 3D:**
   ```html
   <script type="module">
     import gsap from "gsap";
     import * as THREE from "three";
     import { createCinematicComposer } from "./lib/cinematic-post.js";

     const width = 1080;
     const height = 1920;
     const fps = 30;

     const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: "high-performance" });
     renderer.setPixelRatio(1);
     renderer.setSize(width, height, false);
     renderer.toneMapping = THREE.ACESFilmicToneMapping;
     renderer.toneMappingExposure = 1.05;

     const composer = createCinematicComposer({
       renderer,
       scene,
       camera,
       width,
       height,
       fps,
       bloom: { strength: 0.34, radius: 0.45, threshold: 0.82 },
       bokeh: { enabled: true, focus: 8.5, aperture: 0.00018, maxblur: 0.005 },
       chromaticStrength: 0.0013,
       grainIntensity: 0.026,
       vignetteStrength: 0.2,
     });

     const state = { camZ: 12, camY: 2.5 };
     const tl = gsap.timeline({ paused: true });
     tl.fromTo(state, { camZ: 12, camY: 2.5 }, { camZ: 7.5, camY: 1.6, duration: 4, ease: "power2.inOut" }, 0);
     window.__timelines = window.__timelines || {};
     window.__timelines["<composition-id>"] = tl;

     function renderAt(t) {
       tl.time(t);
       camera.position.set(0, state.camY, state.camZ);
       camera.lookAt(0, 0, 0);
       composer.renderAt(t);
     }

     window.addEventListener("hf-seek", (e) => {
       renderAt(e.detail.time);
     });
     renderAt(0);
   </script>
   ```
3. **Larangan & Pengaman WebGL:**
   - **DILARANG** `requestAnimationFrame` loop atau `THREE.Clock().getDelta()`. Seluruh animasi kamera, shader uniform, dan partikel dihitung murni dari `t = e.detail.time`.
   - Hindari nilai `NaN` pada shader/material (cegah pembagian nol, pertahankan `roughness >= 0.45` pada permukaan metalik agar bloom tidak pecah).
   - Untuk inisialisasi berat (mesh DEM besar / kompilasi shader), daftarkan promise di `window.__hf.buildReady["<key>"]` atau panggil `e.detail.waitUntil(promise)` secara sinkron di dalam listener `hf-seek`.
4. **Wajib `-w 1` saat Render Hyperframes:**
   - Pratinjau cepat:
     ```powershell
     hyperframes render . -w 1 -q draft -o renders/preview.mp4
     ```
   - Render final video-only (portrait 1080×1920, 30 fps, SDR Rec.709, ≥ 25 Mbps):
     ```powershell
     hyperframes render . -w 1 -f 30 --sdr --video-bitrate 25M --video-frame-format png -o renders/hiqeo_video_only.mp4
     ```

---

## 4. Mixing Audio FFmpeg (`pitch_video/assets/audio/`)

Saat berkas audio berlisensi tersedia di `pitch_video/assets/audio/` (`bgm.mp3`, `sfx/*.wav|.mp3`, dan/atau `vo/*.wav`):

1. Pastikan seluruh berkas tercatat sumber dan lisensinya di [LICENSES.md](../../../pitch_video/assets/audio/LICENSES.md).
2. Gunakan FFmpeg untuk mencampur **BGM + SFX (+ VO bila ada)** dengan **sidechain ducking**, **fade in/out rapi**, dan normalisasi loudness target **−14 LUFS integrated, true peak ≤ −1.0 dBTP**, lalu mux ke MP4 final (`AAC 48 kHz 320 kbps`, video di-copy tanpa re-encode):

   **Contoh A — BGM (`bgm.mp3`) + SFX (misal 2 SFX di 1200 ms & 4500 ms) dengan ducking + fade:**
   ```powershell
   $DUR = 240  # durasi total video dalam detik; verifikasi via ffprobe
   $FADE_OUT_START = $DUR - 2.5

   ffmpeg -y `
     -i renders/hiqeo_video_only.mp4 `
     -i assets/audio/bgm.mp3 `
     -i assets/audio/sfx/riser_reveal.wav `
     -i assets/audio/sfx/whoosh_01.wav `
     -filter_complex "
       [1:a]aformat=sample_rates=48000:channel_layouts=stereo,volume=0.35,afade=t=in:st=0:d=1.2,afade=t=out:st=${FADE_OUT_START}:d=2.5[bgm];
       [2:a]aformat=sample_rates=48000:channel_layouts=stereo,adelay=1200|1200,volume=0.90[sfx1];
       [3:a]aformat=sample_rates=48000:channel_layouts=stereo,adelay=4500|4500,volume=0.85[sfx2];
       [sfx1][sfx2]amix=inputs=2:duration=longest:normalize=0,asplit=2[fg_sc][fg_mix];
       [bgm][fg_sc]sidechaincompress=threshold=0.03:ratio=5:attack=25:release=300:makeup=1[bgm_ducked];
       [bgm_ducked][fg_mix]amix=inputs=2:duration=first:normalize=0,loudnorm=I=-14:TP=-1.0:LRA=11,alimiter=limit=-1dB[aout]
     " `
     -map 0:v:0 -map "[aout]" `
     -c:v copy -c:a aac -ar 48000 -b:a 320k -shortest -movflags +faststart `
     renders/hiqeo_final.mp4
   ```

   **Contoh B — BGM + SFX + VO:**
   Gabungkan seluruh track SFX dan VO (masing-masing di-`adelay` ke timestamp adegan dalam milidetik) ke bus `[fg_sc]` & `[fg_mix]`, lalu gunakan `sidechaincompress=threshold=0.025:ratio=6:attack=30:release=350` agar BGM otomatis merunduk rapi setiap kali VO atau SFX utama masuk.

---

## 5. Verifikasi & QC Wajib

Sebelum menyatakan scene atau render selesai:

1. **Check & Lint Offline:**
   ```powershell
   hyperframes check . --json
   ```
   (Untuk satu file scene tertentu sebelum dipasang ke `index.html`: `hyperframes lint <file.html> --json`.)
   Pastikan `0` error dan `0` permintaan jaringan eksternal/CDN.
2. **Uji Stack Lokal:**
   ```powershell
   npm run verify:stack
   ```
3. **Verifikasi Output Render via `ffprobe`:**
   ```powershell
   ffprobe -v error -show_entries format=duration,bit_rate:stream=codec_type,codec_name,width,height,r_frame_rate,pix_fmt,sample_rate -of json renders/hiqeo_final.mp4
   ```
   Pastikan video `h264`, `1080x1920`, `30/1` fps, `yuv420p`, dan bila audio dicampur: `aac`, `48000` Hz.
