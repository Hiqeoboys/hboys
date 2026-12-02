import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const CHK_A_DIR = path.join(PITCH_DIR, 'renders', 'checkpoint_a');
const OUT_DIR = path.join(PITCH_DIR, 'renders', 'checkpoint_b');

const SR = 48000;
const TWO_PI = Math.PI * 2;

function refreshWindowsPath() {
  if (process.platform !== 'win32') return;
  try {
    const out = execFileSync(
      'powershell.exe',
      [
        '-NoProfile',
        '-Command',
        '[System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")',
      ],
      { encoding: 'utf8' }
    ).trim();
    if (out) process.env.PATH = out;
  } catch {
    // Fallback
  }
}

function clamp(v, lo, hi) {
  return v < lo ? lo : v > hi ? hi : v;
}

function lerp(a, b, t) {
  return a + (b - a) * t;
}

function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function createSVF() {
  let low = 0;
  let band = 0;
  return {
    step(x, freqHz, q = 1.2) {
      const f = clamp(2 * Math.sin((Math.PI * clamp(freqHz, 20, SR * 0.42)) / SR), 0.001, 1.4);
      const damp = 1 / clamp(q, 0.4, 12.0);
      low += f * band;
      const high = x - low - damp * band;
      band += f * high;
      return { low, band, high };
    },
  };
}

function createBuf(durationSec) {
  const numSamples = Math.round(SR * durationSec);
  return { durationSec, numSamples, L: new Float64Array(numSamples), R: new Float64Array(numSamples) };
}

function addStereo(buf, idx, val, pan = 0) {
  if (idx < 0 || idx >= buf.numSamples) return;
  const angle = (clamp(pan, -1, 1) + 1) * 0.25 * Math.PI;
  buf.L[idx] += val * Math.cos(angle);
  buf.R[idx] += val * Math.sin(angle);
}

function addTick(buf, startSec, pitchHz, amp, pan = 0) {
  const sIdx = Math.round(startSec * SR);
  const len = Math.round(0.05 * SR);
  let p = 0;
  let sp = 0;
  for (let k = 0; k < len; k++) {
    const dt = k / SR;
    p += (TWO_PI * lerp(pitchHz * 1.3, pitchHz, Math.min(1, dt / 0.007))) / SR;
    sp += (TWO_PI * (pitchHz * 0.24)) / SR;
    const env = Math.min(1, dt / 0.001) * Math.exp(-dt * 95);
    addStereo(buf, sIdx + k, (Math.sin(p) * 0.72 + Math.sin(sp) * 0.35) * env * amp, pan);
  }
}

function addWhoosh(buf, startSec, endSec, peakSec, fStart, fPeak, fEnd, panStart, panEnd, amp, seed) {
  const sIdx = Math.round(startSec * SR);
  const eIdx = Math.round(endSec * SR);
  const rand = mulberry32(seed);
  const svf = createSVF();
  for (let idx = sIdx; idx <= eIdx; idx++) {
    const t = idx / SR;
    const u = (t - startSec) / (endSec - startSec);
    const pU = (peakSec - startSec) / (endSec - startSec);
    const env = u < pU ? Math.pow(u / Math.max(0.001, pU), 2.1) : Math.exp(-((u - pU) / Math.max(0.001, 1 - pU)) * 3.8);
    const freq = u < pU ? lerp(fStart, fPeak, u / pU) : lerp(fPeak, fEnd, (u - pU) / (1 - pU));
    const filt = svf.step((rand() * 2 - 1) * 1.4, freq, 2.3).band;
    addStereo(buf, idx, filt * env * amp, lerp(panStart, panEnd, u));
  }
}

function addSubSlam(buf, impactSec, startF, endF, tailSec, amp) {
  const sIdx = Math.round(impactSec * SR);
  const len = Math.round(tailSec * SR);
  let p = 0;
  let punchP = 0;
  for (let k = 0; k < len; k++) {
    const dt = k / SR;
    p += (TWO_PI * lerp(startF, endF, 1 - Math.exp(-dt * 7.2))) / SR;
    punchP += (TWO_PI * lerp(220, 56, Math.min(1, dt / 0.045))) / SR;
    const atk = Math.min(1, dt / 0.0025);
    const val = (Math.tanh(Math.sin(p) * 1.5) * Math.exp(-dt * 3.2) * 0.78 + Math.sin(punchP) * Math.exp(-dt * 42) * 0.5) * atk * amp;
    addStereo(buf, sIdx + k, val, 0);
  }
}

function addBell(buf, startSec, freqHz, durSec, amp, pan = 0, detuneCents = 4) {
  const sIdx = Math.round(startSec * SR);
  const len = Math.round(durSec * SR);
  const ratio = Math.pow(2, detuneCents / 1200);
  let p1 = 0;
  let p2 = 0;
  let pH = 0;
  for (let k = 0; k < len; k++) {
    const dt = k / SR;
    p1 += (TWO_PI * freqHz) / SR;
    p2 += (TWO_PI * freqHz * ratio) / SR;
    pH += (TWO_PI * freqHz * 2) / SR;
    const atk = Math.min(1, dt / 0.006);
    const dec = Math.exp(-dt * (2.6 / Math.max(0.4, durSec)));
    const fade = dt > durSec - 0.12 ? clamp((durSec - dt) / 0.12, 0, 1) : 1;
    const val = (Math.sin(p1) * 0.55 + Math.sin(p2) * 0.45 + Math.sin(pH) * 0.14 * Math.exp(-dt * 6)) * atk * dec * fade;
    addStereo(buf, sIdx + k, val * amp, pan);
  }
}

function addPadChord(buf, startSec, endSec, notes, warm = false) {
  for (let nIdx = 0; nIdx < notes.length; nIdx++) {
    const note = notes[nIdx];
    const sIdx = Math.round((startSec + nIdx * 0.02) * SR);
    const eIdx = Math.round(endSec * SR);
    const det = Math.pow(2, 4.5 / 1200);
    let pA = 0;
    let pB = 0;
    let pOct = 0;
    for (let idx = sIdx; idx < eIdx; idx++) {
      const dt = (idx - sIdx) / SR;
      const rem = (eIdx - idx) / SR;
      pA += (TWO_PI * note.f) / SR;
      pB += (TWO_PI * note.f * det) / SR;
      pOct += (TWO_PI * note.f * (warm ? 1.5 : 2)) / SR;
      const atk = clamp(dt / (warm ? 0.35 : 0.14), 0, 1);
      const tail = warm ? Math.min(1, rem / 0.4) : Math.exp(-dt * 0.22);
      const endFade = rem < 0.30 ? clamp(rem / 0.30, 0, 1) : 1;
      const shimmer = 0.16 * Math.sin(pOct) * Math.min(1, dt / 0.5);
      const val = (Math.sin(pA) * 0.52 + Math.sin(pB) * 0.48 + shimmer) * atk * tail * endFade * note.a;
      addStereo(buf, idx, val, note.pan);
    }
  }
}

function addMistBed(buf, brightMixFn, gateFn) {
  const randL = mulberry32(411);
  const randR = mulberry32(823);
  const svfL = createSVF();
  const svfR = createSVF();
  let pL = 0;
  let pR = 0;
  let dPhase = 0;
  for (let i = 0; i < buf.numSamples; i++) {
    const t = i / SR;
    pL = pL * 0.96 + (randL() * 2 - 1) * 0.04;
    pR = pR * 0.96 + (randR() * 2 - 1) * 0.04;
    const bright = brightMixFn ? brightMixFn(t) : 0;
    const gate = gateFn ? gateFn(t) : 1;
    const fL = lerp(215 + Math.sin(t * 0.5) * 65, 680 + Math.sin(t * 0.35) * 110, bright);
    const fR = lerp(248 + Math.cos(t * 0.43) * 70, 760 + Math.cos(t * 0.30) * 110, bright);
    const oL = svfL.step(pL * 3.8, fL, lerp(2.2, 1.1, bright));
    const oR = svfR.step(pR * 3.8, fR, lerp(2.2, 1.1, bright));
    dPhase += (TWO_PI * 52) / SR;
    const drone = Math.sin(dPhase) * 0.025 * (1 - bright * 0.72) * gate;
    buf.L[i] += oL.band * lerp(0.048, 0.036, bright) * gate + drone;
    buf.R[i] += oR.band * lerp(0.048, 0.036, bright) * gate + drone;
  }
}

function zeroOutRange(buf, startSec, endSec) {
  const s = Math.max(0, Math.round(startSec * SR));
  const e = Math.min(buf.numSamples, Math.round(endSec * SR));
  for (let i = s; i < e; i++) {
    buf.L[i] = 0;
    buf.R[i] = 0;
  }
}

function masterWrite(buf, baseName, headFadeSec = 0.04, tailFadeSec = 0.22, hardSilenceRange = null) {
  let maxAbs = 0;
  for (let i = 0; i < buf.numSamples; i++) {
    const t = i / SR;
    const head = Math.min(1, t / headFadeSec);
    const tail = t > buf.durationSec - tailFadeSec ? clamp((buf.durationSec - t) / tailFadeSec, 0, 1) : 1;
    buf.L[i] *= head * tail;
    buf.R[i] *= head * tail;
    const a = Math.max(Math.abs(buf.L[i]), Math.abs(buf.R[i]));
    if (a > maxAbs) maxAbs = a;
  }
  if (maxAbs > 0.88) {
    const g = 0.85 / maxAbs;
    for (let i = 0; i < buf.numSamples; i++) {
      buf.L[i] *= g;
      buf.R[i] *= g;
    }
  }
  if (hardSilenceRange) {
    zeroOutRange(buf, hardSilenceRange[0], hardSilenceRange[1]);
  }

  const rawWav = path.join(OUT_DIR, `${baseName}_raw.wav`);
  const wavPath = path.join(OUT_DIR, `${baseName}.wav`);
  const m4aPath = path.join(OUT_DIR, `${baseName}.m4a`);

  const byteLen = buf.numSamples * 4;
  const out = Buffer.alloc(44 + byteLen);
  out.write('RIFF', 0);
  out.writeUInt32LE(36 + byteLen, 4);
  out.write('WAVE', 8);
  out.write('fmt ', 12);
  out.writeUInt32LE(16, 16);
  out.writeUInt16LE(1, 20);
  out.writeUInt16LE(2, 22);
  out.writeUInt32LE(SR, 24);
  out.writeUInt32LE(SR * 4, 28);
  out.writeUInt16LE(4, 32);
  out.writeUInt16LE(16, 34);
  out.write('data', 36);
  out.writeUInt32LE(byteLen, 40);

  let ptr = 44;
  for (let i = 0; i < buf.numSamples; i++) {
    out.writeInt16LE(Math.round(clamp(buf.L[i], -0.98, 0.98) * 32767), ptr);
    out.writeInt16LE(Math.round(clamp(buf.R[i], -0.98, 0.98) * 32767), ptr + 2);
    ptr += 4;
  }
  fs.writeFileSync(rawWav, out);

  execFileSync(
    'ffmpeg',
    [
      '-y',
      '-hide_banner',
      '-loglevel',
      'error',
      '-i',
      rawWav,
      '-af',
      'highpass=f=28,alimiter=limit=0.84:attack=3:release=60',
      '-ar',
      String(SR),
      '-ac',
      '2',
      '-c:a',
      'pcm_s16le',
      wavPath,
    ],
    { stdio: 'inherit' }
  );

  execFileSync(
    'ffmpeg',
    ['-y', '-hide_banner', '-loglevel', 'error', '-i', wavPath, '-c:a', 'aac', '-b:a', '256k', '-ar', String(SR), '-ac', '2', m4aPath],
    { stdio: 'inherit' }
  );

  fs.rmSync(rawWav, { force: true });
  return { wavPath, m4aPath };
}

function buildScene06Audio() {
  const buf = createBuf(25.0);
  addMistBed(buf, () => 0.18, (t) => (t < 0.30 || t > 24.55 ? 0 : 1));

  addWhoosh(buf, 0.10, 0.65, 0.35, 320, 1750, 380, -0.3, 0.3, 0.22, 601);
  // Tap UI bersih pada event sentuhan Scene 6
  const taps = [
    { t: 2.60, f: 2240, p: 0.25 },
    { t: 11.40, f: 2420, p: 0.12 },
    { t: 13.80, f: 2620, p: 0.20 },
    { t: 20.40, f: 2150, p: -0.20 },
  ];
  for (const tp of taps) {
    addTick(buf, tp.t, tp.f, 0.22, tp.p);
    addBell(buf, tp.t + 0.02, tp.f * 0.35, 0.55, 0.10, tp.p, 3);
  }

  // Speed-ramp sweep (3.60..6.40) & perpindahan ke layar tracking (16.35..16.95)
  addWhoosh(buf, 3.55, 4.35, 3.90, 260, 2100, 480, -0.4, 0.4, 0.24, 602);
  addSubSlam(buf, 6.40, 88, 36, 0.65, 0.36);
  addWhoosh(buf, 16.25, 17.05, 16.60, 300, 2400, 420, 0.3, -0.3, 0.28, 603);
  addSubSlam(buf, 16.55, 92, 36, 0.72, 0.44);

  addPadChord(buf, 8.60, 16.10, [
    { f: 146.83, pan: -0.2, a: 0.13 },
    { f: 220.0, pan: 0.2, a: 0.11 },
    { f: 329.63, pan: 0.0, a: 0.10 },
  ]);

  return masterWrite(buf, 'scene06_demo_audio', 0.05, 0.35);
}

function buildScene05Audio() {
  const buf = createBuf(56.0);

  // Matikan noise bed secara mutlak pada jeda hening 39.50..41.00s (1.5 dtk hening Scene 5C)
  addMistBed(
    buf,
    (t) => {
      if (t >= 8.0 && t < 20.0) return 0.72;
      if (t >= 44.5) return 0.90;
      return 0.15;
    },
    (t) => {
      if (t < 0.28 || t > 55.55) return 0;
      if (t >= 39.42 && t <= 41.05) return 0;
      return 1.0;
    }
  );

  // 5A Target Pasar (0..8s)
  addSubSlam(buf, 0.45, 86, 36, 0.75, 0.48);
  addBell(buf, 1.25, 587.33, 0.85, 0.14, -0.25, 3);
  addBell(buf, 1.65, 659.25, 0.90, 0.14, 0.25, 3);
  for (let i = 0; i < 8; i++) {
    addTick(buf, 2.05 + i * 0.09, lerp(1400, 2200, i / 7), 0.11, 0);
  }
  addBell(buf, 2.85, 783.99, 1.5, 0.14, 0, 4);

  // 5B Model Pendapatan Hiqeo Plus (8..20s)
  addWhoosh(buf, 7.95, 8.65, 8.28, 380, 2900, 820, -0.5, 0.5, 0.30, 501);
  addPadChord(buf, 8.50, 19.60, [
    { f: 130.81, pan: -0.2, a: 0.15 },
    { f: 196.0, pan: 0.2, a: 0.13 },
    { f: 261.63, pan: -0.3, a: 0.11 },
    { f: 392.0, pan: 0.3, a: 0.09 },
  ], true);

  for (let k = 0; k < 6; k++) addTick(buf, 9.10 + k * 0.20, 1750 + k * 85, 0.13, -0.15);
  for (let k = 0; k < 6; k++) addTick(buf, 11.45 + k * 0.20, 1900 + k * 90, 0.13, 0.0);
  for (let k = 0; k < 6; k++) addTick(buf, 13.80 + k * 0.20, 2050 + k * 95, 0.13, 0.15);
  addBell(buf, 15.60, 783.99, 1.0, 0.16, -0.2, 3);
  addBell(buf, 16.05, 1046.5, 1.1, 0.16, 0.2, 3);

  // 5V Validasi Pengguna Closed Testing (20..35s)
  addSubSlam(buf, 20.15, 88, 36, 0.70, 0.42);
  for (let k = 0; k < 6; k++) {
    addTick(buf, 20.28 + k * 0.18, lerp(1550, 2250, k / 5), 0.13, 0);
  }
  addBell(buf, 21.35, 783.99, 1.2, 0.13, 0, 4);

  // Card 1 (23..26s)
  addWhoosh(buf, 22.90, 23.45, 23.15, 260, 1400, 360, -0.25, 0.25, 0.14, 511);
  for (let i = 0; i < 5; i++) addTick(buf, 23.15 + i * 0.17, 1680 + i * 95, 0.12, -0.15);
  addBell(buf, 24.05, 587.33, 1.1, 0.11, -0.2, 4);

  // Card 2 (26..29s)
  addWhoosh(buf, 25.90, 26.45, 26.15, 260, 1400, 360, 0.25, -0.25, 0.14, 512);
  for (let i = 0; i < 5; i++) addTick(buf, 26.15 + i * 0.17, 1740 + i * 95, 0.12, 0.15);
  addBell(buf, 27.05, 659.25, 1.1, 0.11, 0.2, 4);

  // Card 3 (29..32s)
  addWhoosh(buf, 28.90, 29.45, 29.15, 260, 1400, 360, -0.2, 0.2, 0.14, 513);
  for (let i = 0; i < 5; i++) addTick(buf, 29.15 + i * 0.19, 1800 + i * 95, 0.12, 0);
  addBell(buf, 30.15, 739.99, 1.1, 0.11, 0, 4);

  // Masukan pengguna (32..35s)
  addWhoosh(buf, 31.90, 32.45, 32.15, 300, 1650, 420, -0.3, 0.3, 0.16, 514);
  addTick(buf, 32.15, 1760, 0.15, -0.2);
  addTick(buf, 32.50, 1980, 0.15, 0);
  addTick(buf, 32.85, 2240, 0.16, 0.2);

  // 5C Keunggulan ("Satu ketukan untuk pulang." -> click -> bright sweep -> 1.5s SILENCE at 39.50..41.00)
  addTick(buf, 35.25, 1980, 0.15, -0.2);
  addTick(buf, 35.65, 2100, 0.15, 0.2);
  addTick(buf, 36.05, 2240, 0.16, -0.1);
  addSubSlam(buf, 36.45, 92, 38, 0.65, 0.44);
  addTick(buf, 38.05, 2450, 0.26, 0);
  addWhoosh(buf, 38.15, 39.38, 38.95, 280, 3000, 960, -0.4, 0.4, 0.34, 503);

  // 5E Penutup (41..56s): ambient hangat -> aerial cerah -> swell kartu akhir
  addWhoosh(buf, 44.35, 45.05, 44.70, 320, 2200, 520, -0.3, 0.3, 0.22, 504);
  addPadChord(
    buf,
    44.50,
    55.60,
    [
      { f: 146.83, pan: -0.22, a: 0.16 },
      { f: 220.0, pan: 0.22, a: 0.14 },
      { f: 369.99, pan: -0.34, a: 0.13 },
      { f: 554.37, pan: 0.34, a: 0.11 },
      { f: 739.99, pan: 0.0, a: 0.08 },
    ],
    true
  );
  addWhoosh(buf, 48.85, 49.65, 49.25, 360, 2800, 620, 0, 0, 0.28, 505);
  addSubSlam(buf, 49.45, 92, 34, 1.25, 0.56);
  addBell(buf, 50.15, 739.99, 1.8, 0.15, -0.2, 3);
  addBell(buf, 50.45, 1108.73, 2.1, 0.14, 0.2, 3);

  // Hening mutlak 1.5 detik di akhir Beat 5C (39.50..41.00s)
  return masterWrite(buf, 'scene05_bisnis_audio', 0.05, 0.40, [39.50, 41.00]);
}

function buildOverlayTimAudio() {
  const buf = createBuf(25.0);
  // SFX ringan saja (tanpa bed musik agar bersih di atas suara presenter)
  addWhoosh(buf, 0.68, 1.25, 0.92, 420, 2100, 540, -0.35, 0.35, 0.22, 911);
  addTick(buf, 0.85, 2240, 0.18, 0);
  addBell(buf, 1.05, 783.99, 0.75, 0.11, 0, 3);

  addWhoosh(buf, 13.08, 13.65, 13.32, 420, 2100, 540, -0.35, 0.35, 0.22, 912);
  addTick(buf, 13.25, 2380, 0.18, 0);
  addBell(buf, 13.45, 880.0, 0.75, 0.11, 0, 3);

  return masterWrite(buf, 'overlay_tim_audio', 0.03, 0.15);
}

function concatAudioList(wavFiles, outBase) {
  const outWav = path.join(OUT_DIR, `${outBase}.wav`);
  const outM4a = path.join(OUT_DIR, `${outBase}.m4a`);
  const inputs = wavFiles.flatMap((w) => ['-i', w]);
  const tags = wavFiles.map((_, i) => `[${i}:a]`).join('');
  execFileSync(
    'ffmpeg',
    [
      '-y',
      '-hide_banner',
      '-loglevel',
      'error',
      ...inputs,
      '-filter_complex',
      `${tags}concat=n=${wavFiles.length}:v=0:a=1[a]`,
      '-map',
      '[a]',
      '-ar',
      String(SR),
      '-ac',
      '2',
      '-c:a',
      'pcm_s16le',
      outWav,
    ],
    { stdio: 'inherit' }
  );
  execFileSync(
    'ffmpeg',
    ['-y', '-hide_banner', '-loglevel', 'error', '-i', outWav, '-c:a', 'aac', '-b:a', '256k', '-ar', String(SR), '-ac', '2', outM4a],
    { stdio: 'inherit' }
  );
  return { outWav, outM4a };
}

function main() {
  refreshWindowsPath();
  fs.mkdirSync(OUT_DIR, { recursive: true });

  const s6 = buildScene06Audio();
  const s5 = buildScene05Audio();
  const tim = buildOverlayTimAudio();

  const chkB = concatAudioList([s6.wavPath, s5.wavPath], 'preview_checkpoint_b_audio');

  const s0Wav = path.join(CHK_A_DIR, 'scene00_masalah_audio.wav');
  const s1Wav = path.join(CHK_A_DIR, 'scene01_logo_audio.wav');
  const s2Wav = path.join(PITCH_DIR, 'renders', 'portrait_preview', 'scene02_rute_audio.wav');
  const s3Wav = path.join(CHK_A_DIR, 'scene03_peta_audio.wav');
  const s4Wav = path.join(CHK_A_DIR, 'scene04_info_audio.wav');

  const allCheck = [s6.wavPath, s5.wavPath, tim.wavPath, chkB.outWav];
  if ([s0Wav, s1Wav, s2Wav, s3Wav, s4Wav].every((p) => fs.existsSync(p))) {
    const full = concatAudioList([s0Wav, s1Wav, s2Wav, s3Wav, s4Wav, s6.wavPath, s5.wavPath], 'preview_full_pitch_motion_audio');
    allCheck.push(full.outWav);
  }

  for (const w of allCheck) {
    console.log(`\n[Audio Verify] ${path.basename(w)}`);
    execFileSync('ffmpeg', ['-hide_banner', '-i', w, '-af', 'volumedetect', '-f', 'null', '-'], { stdio: 'inherit' });
  }
}

main();
