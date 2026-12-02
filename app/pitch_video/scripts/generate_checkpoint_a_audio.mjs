import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const OUT_DIR = path.join(PITCH_DIR, 'renders', 'checkpoint_a');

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

function addStampThump(buf, impactSec, amp = 0.55) {
  const sIdx = Math.round(impactSec * SR);
  const len = Math.round(0.24 * SR);
  let p = 0;
  const rand = mulberry32(818);
  const svf = createSVF();
  for (let k = 0; k < len; k++) {
    const dt = k / SR;
    p += (TWO_PI * lerp(175, 48, Math.min(1, dt / 0.055))) / SR;
    const thud = Math.tanh(Math.sin(p) * 1.8) * Math.exp(-dt * 24);
    const crisp = svf.step(rand() * 2 - 1, 920, 1.4).band * Math.exp(-dt * 68);
    addStereo(buf, sIdx + k, (thud * 0.8 + crisp * 0.35) * amp, 0);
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

function addPadChord(buf, startSec, endSec, notes) {
  for (let nIdx = 0; nIdx < notes.length; nIdx++) {
    const note = notes[nIdx];
    const sIdx = Math.round((startSec + nIdx * 0.018) * SR);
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
      pOct += (TWO_PI * note.f * 2) / SR;
      const atk = clamp(dt / 0.14, 0, 1);
      const tail = Math.exp(-dt * 0.22);
      const endFade = rem < 0.28 ? clamp(rem / 0.28, 0, 1) : 1;
      const shimmer = 0.18 * Math.sin(pOct) * Math.min(1, dt / 0.6);
      const val = (Math.sin(pA) * 0.52 + Math.sin(pB) * 0.48 + shimmer) * atk * tail * endFade * note.a;
      addStereo(buf, idx, val, note.pan);
    }
  }
}

function addMistBed(buf, brightMixFn, vacCheckFn) {
  const randL = mulberry32(113);
  const randR = mulberry32(227);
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
    const vac = vacCheckFn ? vacCheckFn(t) : 1;
    const fL = lerp(210 + Math.sin(t * 0.5) * 70, 680 + Math.sin(t * 0.35) * 120, bright);
    const fR = lerp(245 + Math.cos(t * 0.43) * 75, 760 + Math.cos(t * 0.30) * 120, bright);
    const oL = svfL.step(pL * 3.8, fL, lerp(2.3, 1.1, bright));
    const oR = svfR.step(pR * 3.8, fR, lerp(2.3, 1.1, bright));
    dPhase += (TWO_PI * 52) / SR;
    const drone = Math.sin(dPhase) * 0.028 * (1 - bright * 0.75) * vac;
    buf.L[i] += oL.band * lerp(0.052, 0.038, bright) * vac + drone;
    buf.R[i] += oR.band * lerp(0.052, 0.038, bright) * vac + drone;
  }
}

function masterWrite(buf, baseName, headFadeSec = 0.04, tailFadeSec = 0.18) {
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

function buildScene00Audio() {
  const buf = createBuf(35.0);
  // Vakum senyap sebelum 5.50s dan sebelum 26.85s + dua denyut akhir 32.45s & 33.25s, lalu sunyi bersih 34.25..35.0s
  addMistBed(
    buf,
    () => 0,
    (t) => {
      if (t < 0.42 || t > 34.20) return 0;
      if ((t >= 5.10 && t <= 5.45) || (t >= 26.45 && t <= 26.82)) return 0.10;
      return t >= 32.45 ? 0.48 : 1.0;
    }
  );

  // 331 dot-matrix rapid ticks (0.65..2.25s)
  for (let i = 0; i < 14; i++) {
    addTick(buf, 0.65 + i * 0.115, lerp(1420, 2320, i / 13), 0.125, lerp(-0.2, 0.2, i / 13));
  }
  addBell(buf, 2.30, 523.25, 0.9, 0.12, -0.1, 3);

  // Impact kartu Tersesat (5.50s) + light sweep (5.95..7.10s)
  addSubSlam(buf, 5.50, 90, 34, 0.95, 0.64);
  addWhoosh(buf, 5.95, 7.15, 6.45, 340, 2200, 400, -0.6, 0.6, 0.20, 595);

  // Cabang jalur cahaya (10.45, 14.30, 18.10s)
  addWhoosh(buf, 10.10, 10.85, 10.45, 220, 1600, 300, 0.0, -0.4, 0.24, 1010);
  addBell(buf, 10.50, 392.0, 1.4, 0.13, -0.35, 5);
  addWhoosh(buf, 13.95, 14.70, 14.30, 220, 1500, 280, -0.3, 0.0, 0.22, 1395);
  addBell(buf, 14.35, 349.23, 1.4, 0.13, 0.0, 5);
  addWhoosh(buf, 17.75, 18.50, 18.10, 220, 1700, 310, 0.0, 0.4, 0.24, 1775);
  addBell(buf, 18.15, 329.63, 1.4, 0.13, 0.35, 5);

  // 7 Hari dot-matrix tension ticks (22.60..25.90s)
  for (let d = 0; d < 7; d++) {
    const td = 22.60 + d * 0.55;
    addSubSlam(buf, td, 84, 42, 0.35, 0.26 + d * 0.03);
    addBell(buf, td, lerp(440, 622.25, d / 6), 0.55, 0.14, lerp(-0.3, 0.3, d / 6), 6);
  }

  // Hilang tujuh hari -> Ditemukan selamat -> Dan sinyal tidak selalu ada + 2 beat halus akhir
  addSubSlam(buf, 26.85, 96, 32, 1.10, 0.70);
  addBell(buf, 29.40, 523.25, 1.85, 0.16, -0.15, 3);
  addBell(buf, 29.45, 659.25, 1.80, 0.14, 0.15, 3);
  addSubSlam(buf, 32.45, 72, 36, 0.48, 0.34);
  addTick(buf, 32.55, 1680, 0.16, 0);
  addSubSlam(buf, 33.25, 66, 34, 0.45, 0.28);

  return masterWrite(buf, 'scene00_masalah_audio', 0.05, 0.55);
}

function buildScene01Audio() {
  const buf = createBuf(9.0);
  const rand = mulberry32(909);
  const svf = createSVF();

  // Statis/crackle tipis 0.05..2.45s
  for (let i = 0; i < Math.round(2.55 * SR); i++) {
    const t = i / SR;
    const crackle = (rand() * 2 - 1) * (rand() > 0.96 ? 0.55 : 0.08);
    const f = svf.step(crackle, 2400, 1.5).high;
    const env = clamp(t / 0.25, 0, 1) * (1 - clamp((t - 2.25) / 0.25, 0, 1));
    buf.L[i] += f * 0.045 * env;
    buf.R[i] += f * 0.045 * env;
  }

  addMistBed(
    buf,
    () => 0,
    (t) => {
      if (t < 0.35) return 0.15;
      if (t >= 2.45 && t <= 2.85) return 0.12;
      return 1.0;
    }
  );

  // Pulsing radar ticks (0.60, 1.32, 2.04)
  addBell(buf, 0.60, 784, 0.55, 0.13, -0.1, 7);
  addBell(buf, 1.32, 740, 0.55, 0.13, 0.1, 7);
  addBell(buf, 2.04, 698, 0.45, 0.12, 0.0, 8);

  // Riser + Impact tepat saat logo terbentuk (4.10s)
  addWhoosh(buf, 2.85, 4.08, 4.02, 260, 2900, 1100, -0.3, 0.3, 0.38, 285);
  addSubSlam(buf, 4.10, 94, 34, 1.05, 0.74);
  addWhoosh(buf, 4.22, 5.20, 4.65, 520, 3200, 720, -0.7, 0.7, 0.22, 422);

  // Soft harmonic chime di tagline "Sinyal boleh hilang. Arah jangan."
  addBell(buf, 5.25, 523.25, 1.2, 0.15, -0.25, 4);
  addBell(buf, 5.52, 587.33, 1.1, 0.14, 0.0, 4);
  addBell(buf, 5.80, 659.25, 1.2, 0.15, 0.25, 4);
  addBell(buf, 6.22, 783.99, 1.6, 0.18, -0.15, 3);
  addBell(buf, 6.55, 1046.5, 1.8, 0.16, 0.15, 4);

  // Push-in glide ke Match Cut Scene 2 (7.35..8.85s)
  addWhoosh(buf, 7.35, 8.75, 8.20, 260, 1650, 240, 0.0, 0.0, 0.24, 735);
  addTick(buf, 8.55, 1640, 0.14, 0.0);

  return masterWrite(buf, 'scene01_logo_audio', 0.04, 0.14);
}

function buildScene03Audio() {
  const buf = createBuf(16.0);
  addMistBed(buf, () => 0.15, () => 1.0);

  // Mode Pesawat & GPS pings
  addTick(buf, 0.35, 2240, 0.22, 0.25);
  addBell(buf, 0.42, 783.99, 0.85, 0.13, 0.25, 3);
  addTick(buf, 0.90, 2640, 0.18, 0.15);
  addWhoosh(buf, 1.30, 1.90, 1.58, 300, 1850, 420, -0.3, 0.3, 0.22, 130);

  const pins = [
    { t: 1.95, f: 523.25, p: -0.35 },
    { t: 2.42, f: 587.33, p: -0.18 },
    { t: 2.88, f: 659.25, p: 0.0 },
    { t: 3.34, f: 783.99, p: 0.18 },
    { t: 3.80, f: 1046.5, p: 0.35 },
  ];
  for (const pn of pins) {
    addTick(buf, pn.t, pn.f * 2.2, 0.17, pn.p);
    addBell(buf, pn.t, pn.f, 0.72, 0.15, pn.p, 3);
  }

  // Spin HP Burgundy -> Satelit
  addWhoosh(buf, 4.38, 5.12, 4.72, 220, 2900, 320, -0.9, 0.9, 0.44, 4401);
  addSubSlam(buf, 4.76, 96, 38, 0.75, 0.56);
  addBell(buf, 5.55, 783.99, 0.80, 0.13, 0.12, 4);
  addBell(buf, 6.10, 880.0, 0.85, 0.13, -0.12, 4);

  // Peta 3D reveal
  addWhoosh(buf, 8.10, 8.65, 8.32, 300, 1950, 380, 0.4, -0.4, 0.28, 810);
  addTick(buf, 9.22, 2450, 0.26, 0.18);
  addWhoosh(buf, 9.55, 10.22, 10.12, 420, 2600, 900, -0.2, 0.2, 0.24, 955);
  addSubSlam(buf, 10.25, 90, 36, 0.85, 0.52);
  addPadChord(buf, 10.25, 15.6, [
    { f: 146.83, pan: -0.16, a: 0.22 },
    { f: 220.0, pan: 0.16, a: 0.18 },
    { f: 369.99, pan: -0.34, a: 0.16 },
    { f: 554.37, pan: 0.36, a: 0.13 },
    { f: 659.25, pan: -0.10, a: 0.11 },
  ]);

  addTick(buf, 13.75, 1760, 0.17, -0.3);
  addTick(buf, 14.10, 1980, 0.18, 0.0);
  addTick(buf, 14.45, 2280, 0.20, 0.3);
  addSubSlam(buf, 14.82, 118, 40, 0.55, 0.38);
  // Zoom-through ke Scene 4
  addWhoosh(buf, 15.18, 15.98, 15.75, 260, 2600, 900, 0, 0, 0.36, 1518);

  return masterWrite(buf, 'scene03_peta_audio', 0.04, 0.14);
}

function buildScene04Audio() {
  const buf = createBuf(26.0);
  addMistBed(
    buf,
    (t) => clamp(t / 0.8, 0, 1),
    (t) => (t >= 7.80 && t <= 8.18 ? 0.14 : 1.0)
  );

  // Light sweep terbuka ke Alpine Frost (0.15..0.85s) + Cuaca pad
  addWhoosh(buf, 0.08, 0.88, 0.45, 420, 3100, 900, -0.5, 0.5, 0.30, 401);
  addSubSlam(buf, 0.72, 86, 38, 0.70, 0.42);
  addPadChord(buf, 0.72, 7.75, [
    { f: 130.81, pan: -0.15, a: 0.18 },
    { f: 196.0, pan: 0.18, a: 0.15 },
    { f: 329.63, pan: -0.32, a: 0.14 },
    { f: 493.88, pan: 0.32, a: 0.11 },
  ]);

  // 3 pin cuaca mini
  addTick(buf, 1.80, 2100, 0.16, -0.25);
  addBell(buf, 1.82, 659.25, 0.7, 0.12, -0.25, 3);
  addTick(buf, 2.55, 2280, 0.16, 0.25);
  addBell(buf, 2.57, 783.99, 0.7, 0.12, 0.25, 3);
  addTick(buf, 3.30, 2480, 0.16, -0.15);
  addBell(buf, 3.32, 987.77, 0.7, 0.12, -0.15, 3);

  // 4B Estimasi Waktu: slider clicks + rolling digits + 5 pos timeline pings
  addSubSlam(buf, 8.20, 92, 36, 0.75, 0.48);
  for (let s = 0; s < 10; s++) {
    addTick(buf, 10.10 + s * 0.28, lerp(1600, 2400, (s % 5) / 4), 0.13, (s % 2 === 0 ? -0.15 : 0.15));
  }
  const etaTimes = [14.15, 14.80, 15.45, 16.10, 16.75];
  const etaFreqs = [523.25, 587.33, 659.25, 783.99, 1046.5];
  for (let i = 0; i < 5; i++) {
    addTick(buf, etaTimes[i], etaFreqs[i] * 2.0, 0.16, -0.22);
    addBell(buf, etaTimes[i], etaFreqs[i], 0.85, 0.14, -0.15, 3);
  }

  // 4C Boarding pass flip + Stempel DIBUKA + Fold back to phone
  addWhoosh(buf, 18.00, 19.25, 18.60, 260, 2700, 380, -0.7, 0.7, 0.34, 1800);
  addTick(buf, 19.65, 2240, 0.16, 0.2);
  addTick(buf, 20.30, 2440, 0.16, -0.2);

  // Stempel tumpul tegas DIBUKA
  addStampThump(buf, 21.85, 0.58);
  addBell(buf, 21.88, 659.25, 1.1, 0.14, 0.0, 4);
  addTick(buf, 22.45, 1960, 0.15, 0.1);
  addTick(buf, 23.05, 2240, 0.17, 0.3);

  // Fold kembali ke HP Burgundy
  addWhoosh(buf, 24.15, 25.35, 24.75, 420, 1800, 280, 0.3, -0.3, 0.26, 2415);
  addSubSlam(buf, 25.35, 84, 36, 0.50, 0.32);

  return masterWrite(buf, 'scene04_info_audio', 0.04, 0.22);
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

  const s0 = buildScene00Audio();
  const s1 = buildScene01Audio();
  const s3 = buildScene03Audio();
  const s4 = buildScene04Audio();

  const previewA = concatAudioList([s0.wavPath, s1.wavPath, s3.wavPath, s4.wavPath], 'preview_checkpoint_a_audio');

  const s2Wav = path.join(PITCH_DIR, 'renders', 'portrait_preview', 'scene02_rute_audio.wav');
  let fullArcAudio = null;
  if (fs.existsSync(s2Wav)) {
    fullArcAudio = concatAudioList([s0.wavPath, s1.wavPath, s2Wav, s3.wavPath, s4.wavPath], 'preview_s0_to_s4_full_arc_audio');
  }

  const allCheck = [s0.wavPath, s1.wavPath, s3.wavPath, s4.wavPath, previewA.outWav];
  if (fullArcAudio) allCheck.push(fullArcAudio.outWav);

  for (const w of allCheck) {
    console.log(`\n[Audio Verify] ${path.basename(w)}`);
    execFileSync('ffmpeg', ['-hide_banner', '-i', w, '-af', 'volumedetect', '-f', 'null', '-'], { stdio: 'inherit' });
  }
}

main();
