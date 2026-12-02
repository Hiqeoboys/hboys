import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const OUT_DIR = path.join(PITCH_DIR, 'renders', 'portrait_preview');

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

function createStereoBuffer(durationSec) {
  const numSamples = Math.round(SR * durationSec);
  return {
    durationSec,
    numSamples,
    L: new Float64Array(numSamples),
    R: new Float64Array(numSamples),
  };
}

function addStereo(buf, idx, val, pan = 0) {
  if (idx < 0 || idx >= buf.numSamples) return;
  const p = clamp(pan, -1, 1);
  const angle = (p + 1) * 0.25 * Math.PI;
  buf.L[idx] += val * Math.cos(angle);
  buf.R[idx] += val * Math.sin(angle);
}

function addTick(buf, startSec, pitchHz, amp, pan) {
  const startIdx = Math.round(startSec * SR);
  const len = Math.round(0.055 * SR);
  let phase = 0;
  let subPhase = 0;
  for (let k = 0; k < len; k++) {
    const dt = k / SR;
    const f = lerp(pitchHz * 1.35, pitchHz, Math.min(1, dt / 0.008));
    phase += (TWO_PI * f) / SR;
    subPhase += (TWO_PI * (pitchHz * 0.25)) / SR;
    const attack = Math.min(1, dt / 0.0012);
    const decay = Math.exp(-dt * 95);
    const body = Math.sin(phase) * 0.72 + Math.sin(subPhase) * 0.36;
    addStereo(buf, startIdx + k, body * attack * decay * amp, pan);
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
    const peakU = (peakSec - startSec) / (endSec - startSec);
    const env =
      u < peakU
        ? Math.pow(u / Math.max(0.001, peakU), 2.1)
        : Math.exp(-((u - peakU) / Math.max(0.001, 1 - peakU)) * 3.8);
    const freq = u < peakU ? lerp(fStart, fPeak, u / peakU) : lerp(fPeak, fEnd, (u - peakU) / (1 - peakU));
    const pan = lerp(panStart, panEnd, u);
    const noise = (rand() * 2 - 1) * 1.4;
    const filt = svf.step(noise, freq, 2.4).band;
    addStereo(buf, idx, filt * env * amp, pan);
  }
}

function addSubSlam(buf, impactSec, startFreq, endFreq, tailSec, amp) {
  const startIdx = Math.round(impactSec * SR);
  const len = Math.round(tailSec * SR);
  let phase = 0;
  let punchPhase = 0;
  for (let k = 0; k < len; k++) {
    const dt = k / SR;
    const subFreq = lerp(startFreq, endFreq, 1 - Math.exp(-dt * 7.5));
    const punchFreq = lerp(230, 58, Math.min(1, dt / 0.045));
    phase += (TWO_PI * subFreq) / SR;
    punchPhase += (TWO_PI * punchFreq) / SR;
    const attack = Math.min(1, dt / 0.0025);
    const subEnv = Math.exp(-dt * 3.2);
    const punchEnv = Math.exp(-dt * 42.0);
    const satSub = Math.tanh(Math.sin(phase) * 1.5) * subEnv * 0.78;
    const punch = Math.sin(punchPhase) * punchEnv * 0.52;
    addStereo(buf, startIdx + k, (satSub + punch) * attack * amp, 0);
  }
}

function addBell(buf, startSec, freqHz, durationSec, amp, pan, detuneCents = 5) {
  const startIdx = Math.round(startSec * SR);
  const len = Math.round(durationSec * SR);
  const ratio = Math.pow(2, detuneCents / 1200);
  let p1 = 0;
  let p2 = 0;
  let pHarm = 0;
  for (let k = 0; k < len; k++) {
    const dt = k / SR;
    p1 += (TWO_PI * freqHz) / SR;
    p2 += (TWO_PI * freqHz * ratio) / SR;
    pHarm += (TWO_PI * freqHz * 2.0) / SR;
    const atk = Math.min(1, dt / 0.006);
    const dec = Math.exp(-dt * (2.6 / Math.max(0.4, durationSec)));
    const fadeOut = dt > durationSec - 0.12 ? clamp((durationSec - dt) / 0.12, 0, 1) : 1;
    const val = (Math.sin(p1) * 0.55 + Math.sin(p2) * 0.45 + Math.sin(pHarm) * 0.14 * Math.exp(-dt * 6)) * atk * dec * fadeOut;
    addStereo(buf, startIdx + k, val * amp, pan);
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
      const tail = Math.exp(-dt * 0.24);
      const endFade = rem < 0.28 ? clamp(rem / 0.28, 0, 1) : 1;
      const shimmer = 0.20 * Math.sin(pOct) * Math.min(1, dt / 0.6);
      const val = (Math.sin(pA) * 0.52 + Math.sin(pB) * 0.48 + shimmer) * atk * tail * endFade * note.a;
      addStereo(buf, idx, val, note.pan);
    }
  }
}

function addWindBed(buf, switchSec, vacStart = -1, vacEnd = -1) {
  const randL = mulberry32(101);
  const randR = mulberry32(202);
  const svfL = createSVF();
  const svfR = createSVF();
  let pinkL = 0;
  let pinkR = 0;
  let dronePhase = 0;

  for (let i = 0; i < buf.numSamples; i++) {
    const t = i / SR;
    pinkL = pinkL * 0.96 + (randL() * 2 - 1) * 0.04;
    pinkR = pinkR * 0.96 + (randR() * 2 - 1) * 0.04;

    const isBright = clamp((t - switchSec) / 1.3, 0, 1);
    const freqL = lerp(240 + Math.sin(t * 0.55) * 90, 680 + Math.sin(t * 0.4) * 140, isBright);
    const freqR = lerp(280 + Math.cos(t * 0.48) * 95, 760 + Math.cos(t * 0.35) * 140, isBright);

    const outL = svfL.step(pinkL * 3.8, freqL, lerp(2.2, 1.1, isBright));
    const outR = svfR.step(pinkR * 3.8, freqR, lerp(2.2, 1.1, isBright));
    const vac = vacStart > 0 && t >= vacStart && t <= vacEnd ? 0.12 : 1.0;

    dronePhase += (TWO_PI * 55) / SR;
    const drone = Math.sin(dronePhase) * 0.028 * (1 - isBright * 0.7) * vac;

    buf.L[i] += outL.band * lerp(0.06, 0.042, isBright) * vac + drone;
    buf.R[i] += outR.band * lerp(0.06, 0.042, isBright) * vac + drone;
  }
}

function addTensionRiser(buf, startSec, endSec) {
  const sIdx = Math.round(startSec * SR);
  const eIdx = Math.round(endSec * SR);
  const rand = mulberry32(441);
  const svf = createSVF();
  let pBase = 0;
  let pFifth = 0;
  for (let idx = sIdx; idx <= eIdx; idx++) {
    const u = (idx / SR - startSec) / (endSec - startSec);
    const env = Math.pow(u, 2.35) * (u > 0.96 ? (1 - u) / 0.04 : 1);
    const freqN = lerp(320, 2600, Math.pow(u, 1.8));
    const fBase = lerp(73.42, 146.83, Math.pow(u, 1.6));
    pBase += (TWO_PI * fBase) / SR;
    pFifth += (TWO_PI * fBase * 1.498) / SR;
    const n = svf.step((rand() * 2 - 1) * 1.6, freqN, 3.0).band;
    const bowed = Math.tanh((Math.sin(pBase) + Math.sin(pFifth) * 0.65) * 1.6);
    const stereo = Math.sin(u * Math.PI * 5) * 0.25;
    addStereo(buf, idx, (n * 0.65 + bowed * 0.42) * env * 0.34, stereo);
  }
}

function finalizeAndMaster(buf, baseName) {
  let maxAbs = 0;
  for (let i = 0; i < buf.numSamples; i++) {
    const t = i / SR;
    const head = Math.min(1, t / 0.04);
    const tail = t > buf.durationSec - 0.18 ? clamp((buf.durationSec - t) / 0.18, 0, 1) : 1;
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

function buildScene02Audio() {
  const buf = createStereoBuffer(17.0);
  addWindBed(buf, 12.25, 5.28, 5.38);

  // Detik 0-3 lebih padat & berenergi: 10 tick menyusuri punggungan
  const ticks = [0.18, 0.52, 0.86, 1.20, 1.54, 1.88, 2.22, 2.56, 2.90, 3.24];
  ticks.forEach((t, i) => addTick(buf, t, lerp(1640, 2480, i / (ticks.length - 1)), 0.145, lerp(-0.3, 0.22, i / 9)));

  // Tension riser -> micro silence -> sub slam TERSESAT? (5.38s)
  addTensionRiser(buf, 4.15, 5.32);
  addSubSlam(buf, 5.38, 92, 34, 0.95, 0.72);
  addBell(buf, 5.38, 622.25, 1.65, 0.12, -0.35, 8);
  addBell(buf, 5.40, 659.25, 1.60, 0.10, 0.35, 8);

  // Burgundy HP whip spin (7.42s)
  addWhoosh(buf, 7.22, 7.72, 7.42, 240, 2850, 380, -0.85, 0.85, 0.42, 701);
  addSubSlam(buf, 7.42, 110, 44, 0.25, 0.30);

  // Ketukan tombol Kembali ke Jalur (9.20s)
  addWhoosh(buf, 8.42, 9.18, 9.14, 420, 1900, 900, 0.0, 0.0, 0.12, 845);
  addTick(buf, 9.16, 1480, 0.16, 0.0);
  addTick(buf, 9.20, 2550, 0.36, 0.0);
  addSubSlam(buf, 9.20, 140, 56, 0.18, 0.28);
  addBell(buf, 9.24, 523.25, 1.35, 0.17, -0.22, 4);
  addBell(buf, 9.27, 659.25, 1.35, 0.16, 0.18, 4);
  addBell(buf, 9.31, 987.77, 1.45, 0.15, -0.05, 5);

  // Dive zoom-through ke medan hijau Merbabu (9.90..10.95s)
  addWhoosh(buf, 9.90, 10.95, 10.50, 190, 2100, 240, -0.25, 0.25, 0.44, 985);

  // Ledakan siang tropis Merbabu (12.40s) + C Major 9th swell
  addWhoosh(buf, 11.75, 12.38, 12.34, 460, 3200, 1400, 0.0, 0.0, 0.24, 1175);
  addSubSlam(buf, 12.40, 88, 36, 0.90, 0.56);
  addPadChord(buf, 12.40, 16.95, [
    { f: 130.81, pan: -0.15, a: 0.23 },
    { f: 196.00, pan: 0.18, a: 0.19 },
    { f: 329.63, pan: -0.35, a: 0.17 },
    { f: 493.88, pan: 0.38, a: 0.14 },
    { f: 587.33, pan: -0.12, a: 0.12 },
  ]);

  // Kinetic hits: "Satu" (14.35s) "ketukan." (14.65s) "Pulang." (15.15s)
  addTick(buf, 14.35, 1820, 0.18, -0.30);
  addTick(buf, 14.65, 2180, 0.20, -0.15);
  addSubSlam(buf, 15.15, 115, 42, 0.45, 0.35);
  addBell(buf, 15.15, 261.63, 1.50, 0.18, -0.22, 3);
  addBell(buf, 15.15, 523.25, 1.45, 0.14, 0.15, 4);

  return finalizeAndMaster(buf, 'scene02_rute_audio');
}

function buildScene03Audio() {
  const buf = createStereoBuffer(16.0);
  addWindBed(buf, 0.0); // Angin gunung cerah -> transisi ruang teknologi

  // Mode Pesawat toggle & fokus GPS aktif (0.35..0.95s)
  addTick(buf, 0.35, 2240, 0.22, 0.25);
  addBell(buf, 0.42, 783.99, 0.85, 0.13, 0.25, 3);
  addTick(buf, 0.90, 2640, 0.18, 0.15);

  // Pull-back ke Peta 2D Asli (1.35..1.90s)
  addWhoosh(buf, 1.32, 1.92, 1.58, 320, 1850, 420, -0.3, 0.3, 0.22, 1320);

  // 5 Sonar pings pos pendakian muncul berurutan
  const pinNotes = [
    { t: 1.95, f: 523.25, pan: -0.35 }, // Basecamp
    { t: 2.42, f: 587.33, pan: -0.18 }, // Pos 1
    { t: 2.88, f: 659.25, pan: 0.0 },   // Pos 2
    { t: 3.34, f: 783.99, pan: 0.18 },  // Pos Mata Air
    { t: 3.80, f: 1046.5, pan: 0.35 },  // Puncak Triangulasi
  ];
  for (const pn of pinNotes) {
    addTick(buf, pn.t, pn.f * 2.2, 0.17, pn.pan);
    addBell(buf, pn.t, pn.f, 0.72, 0.15, pn.pan, 3);
  }

  // Spin-flip Burgundy HP 360° -> Peta Satelit Asli Obsidian (4.40..5.10s)
  addWhoosh(buf, 4.38, 5.12, 4.72, 220, 2900, 320, -0.9, 0.9, 0.44, 4401);
  addSubSlam(buf, 4.76, 98, 38, 0.75, 0.56);

  // Focus pings detail satelit punggungan
  addBell(buf, 5.55, 783.99, 0.80, 0.13, 0.12, 4);
  addBell(buf, 6.10, 880.0, 0.85, 0.13, -0.12, 4);

  // Transisi ke Rekaman Peta 3D (8.18s..10.30s)
  addWhoosh(buf, 8.10, 8.65, 8.32, 300, 1950, 380, 0.4, -0.4, 0.28, 8100);
  addTick(buf, 9.22, 2450, 0.26, 0.18); // Tap tombol 3D
  addWhoosh(buf, 9.55, 10.22, 10.12, 420, 2600, 900, -0.2, 0.2, 0.24, 9550);

  // Reveal medan 3D Merbabu nyata (10.25s) + Chord hangat D Major 9th (harmonious follow from Scene 2!)
  addSubSlam(buf, 10.25, 90, 36, 0.85, 0.52);
  addPadChord(buf, 10.25, 15.92, [
    { f: 146.83, pan: -0.16, a: 0.22 }, // D3
    { f: 220.00, pan: 0.16, a: 0.18 },  // A3
    { f: 369.99, pan: -0.34, a: 0.16 }, // F#4
    { f: 554.37, pan: 0.36, a: 0.13 },  // C#5
    { f: 659.25, pan: -0.10, a: 0.11 }, // E5
  ]);

  // Payoff kinetic hits ("2D." 13.75s, "Satelit." 14.10s, "3D." 14.45s, "Semua offline." 14.85s)
  addTick(buf, 13.75, 1760, 0.17, -0.3);
  addTick(buf, 14.10, 1980, 0.18, 0.0);
  addTick(buf, 14.45, 2280, 0.20, 0.3);
  addSubSlam(buf, 14.85, 118, 40, 0.55, 0.40);
  addBell(buf, 14.85, 587.33, 1.05, 0.16, 0.0, 4);
  addBell(buf, 14.87, 880.00, 1.05, 0.13, 0.2, 4);

  return finalizeAndMaster(buf, 'scene03_peta_audio');
}

function main() {
  refreshWindowsPath();
  fs.mkdirSync(OUT_DIR, { recursive: true });

  const s2 = buildScene02Audio();
  const s3 = buildScene03Audio();

  // Concatenation lossless WAV & AAC 33.0 detik penuh
  const concatWav = path.join(OUT_DIR, 'preview_scene02_scene03_audio.wav');
  const concatM4a = path.join(OUT_DIR, 'preview_scene02_scene03_audio.m4a');

  execFileSync(
    'ffmpeg',
    [
      '-y',
      '-hide_banner',
      '-loglevel',
      'error',
      '-i',
      s2.wavPath,
      '-i',
      s3.wavPath,
      '-filter_complex',
      '[0:a][1:a]concat=n=2:v=0:a=1[a]',
      '-map',
      '[a]',
      '-ar',
      String(SR),
      '-ac',
      '2',
      '-c:a',
      'pcm_s16le',
      concatWav,
    ],
    { stdio: 'inherit' }
  );

  execFileSync(
    'ffmpeg',
    ['-y', '-hide_banner', '-loglevel', 'error', '-i', concatWav, '-c:a', 'aac', '-b:a', '256k', '-ar', String(SR), '-ac', '2', concatM4a],
    { stdio: 'inherit' }
  );

  for (const wav of [s2.wavPath, s3.wavPath, concatWav]) {
    console.log(`\n[Audio Volume Verify] ${path.basename(wav)}`);
    execFileSync('ffmpeg', ['-hide_banner', '-i', wav, '-af', 'volumedetect', '-f', 'null', '-'], {
      stdio: 'inherit',
    });
  }
}

main();
