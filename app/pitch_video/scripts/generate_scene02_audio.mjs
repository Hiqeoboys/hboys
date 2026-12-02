import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT_DIR = path.resolve(__dirname, '..');
const OUT_DIR = path.join(ROOT_DIR, 'renders', 'style_test_scene02');

const SR = 48000;
const DURATION = 17.0;
const NUM_SAMPLES = Math.round(SR * DURATION);
const TWO_PI = Math.PI * 2;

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

function addStereoSample(L, R, idx, val, pan = 0) {
  if (idx < 0 || idx >= NUM_SAMPLES) return;
  const p = clamp(pan, -1, 1);
  const angle = (p + 1) * 0.25 * Math.PI;
  L[idx] += val * Math.cos(angle);
  R[idx] += val * Math.sin(angle);
}

// Biquad bandpass/lowpass/highpass on sample-by-sample stream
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

function synthAmbientWind(L, R) {
  const randL = mulberry32(101);
  const randR = mulberry32(202);
  const svfL = createSVF();
  const svfR = createSVF();
  let pinkL = 0;
  let pinkR = 0;
  let dronePhase = 0;

  for (let i = 0; i < NUM_SAMPLES; i++) {
    const t = i / SR;
    // Pinkish base noise
    pinkL = pinkL * 0.96 + (randL() * 2 - 1) * 0.04;
    pinkR = pinkR * 0.96 + (randR() * 2 - 1) * 0.04;

    // Obsidian dark mountain wind -> Alpine Frost airy breeze after 12.35s
    const isBright = clamp((t - 12.25) / 1.4, 0, 1);
    const freqL = lerp(240 + Math.sin(t * 0.55) * 90, 680 + Math.sin(t * 0.4) * 140, isBright);
    const freqR = lerp(280 + Math.cos(t * 0.48) * 95, 760 + Math.cos(t * 0.35) * 140, isBright);

    const outL = svfL.step(pinkL * 3.8, freqL, lerp(2.2, 1.1, isBright));
    const outR = svfR.step(pinkR * 3.8, freqR, lerp(2.2, 1.1, isBright));

    const windEnv = lerp(0.065, 0.045, isBright);
    // Vacuum dip right before 5.38s slam
    const vacuum = t >= 5.28 && t <= 5.38 ? 0.12 : 1.0;

    // Deep sub atmosphere (55 Hz, fading out smoothly once Alpine Frost brightens)
    dronePhase += (TWO_PI * 55) / SR;
    const droneFade = 1 - clamp((t - 12.0) / 1.2, 0, 1);
    const drone = Math.sin(dronePhase) * 0.032 * droneFade * vacuum;

    L[i] += outL.band * windEnv * vacuum + drone;
    R[i] += outR.band * windEnv * vacuum + drone;
  }
}

function addMicroTick(L, R, startSec, pitchHz, amp, pan) {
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
    const body = Math.sin(phase) * 0.72 + Math.sin(subPhase) * 0.38;
    addStereoSample(L, R, startIdx + k, body * attack * decay * amp, pan);
  }
}

function addWhoosh(L, R, startSec, endSec, peakSec, fStart, fPeak, fEnd, panStart, panEnd, amp, seed) {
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
    addStereoSample(L, R, idx, filt * env * amp, pan);
  }
}

function addSubSlam(L, R, impactSec, startFreq, endFreq, tailSec, amp) {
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
    const punch = Math.sin(punchPhase) * punchEnv * 0.55;
    addStereoSample(L, R, startIdx + k, (satSub + punch) * attack * amp, 0);
  }
}

function addTonalBell(L, R, startSec, freqHz, durationSec, amp, pan, detuneCents = 5) {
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
    addStereoSample(L, R, startIdx + k, val * amp, pan);
  }
}

function addTensionRiser(L, R, startSec, endSec) {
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
    addStereoSample(L, R, idx, (n * 0.65 + bowed * 0.42) * env * 0.34, stereo);
  }
}

function addFrostChordSwell(L, R, startSec, endSec) {
  // Warm bright C Major 9th chord (C3, G3, E4, B4, D5)
  const notes = [
    { f: 130.81, pan: -0.15, a: 0.24 },
    { f: 196.00, pan: 0.18, a: 0.20 },
    { f: 329.63, pan: -0.35, a: 0.17 },
    { f: 493.88, pan: 0.38, a: 0.14 },
    { f: 587.33, pan: -0.12, a: 0.12 },
  ];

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
      const shimmer = 0.22 * Math.sin(pOct) * Math.min(1, dt / 0.6);
      const val = (Math.sin(pA) * 0.52 + Math.sin(pB) * 0.48 + shimmer) * atk * tail * endFade * note.a;
      addStereoSample(L, R, idx, val, note.pan);
    }
  }
}

function writeWavStereo16(filePath, L, R) {
  const byteLength = NUM_SAMPLES * 4;
  const buf = Buffer.alloc(44 + byteLength);
  buf.write('RIFF', 0);
  buf.writeUInt32LE(36 + byteLength, 4);
  buf.write('WAVE', 8);
  buf.write('fmt ', 12);
  buf.writeUInt32LE(16, 16);
  buf.writeUInt16LE(1, 20); // PCM
  buf.writeUInt16LE(2, 22); // Stereo
  buf.writeUInt32LE(SR, 24);
  buf.writeUInt32LE(SR * 4, 28);
  buf.writeUInt16LE(4, 32);
  buf.writeUInt16LE(16, 34);
  buf.write('data', 36);
  buf.writeUInt32LE(byteLength, 40);

  let ptr = 44;
  for (let i = 0; i < NUM_SAMPLES; i++) {
    const sL = Math.round(clamp(L[i], -0.98, 0.98) * 32767);
    const sR = Math.round(clamp(R[i], -0.98, 0.98) * 32767);
    buf.writeInt16LE(sL, ptr);
    buf.writeInt16LE(sR, ptr + 2);
    ptr += 4;
  }
  fs.writeFileSync(filePath, buf);
}

function main() {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const L = new Float64Array(NUM_SAMPLES);
  const R = new Float64Array(NUM_SAMPLES);

  // 1. Ambient mountain wind & dark drone
  synthAmbientWind(L, R);

  // 2. GPS telemetry pen ticks (0.50s .. 3.55s)
  const tickTimes = [0.50, 0.88, 1.26, 1.64, 2.02, 2.40, 2.78, 3.16, 3.54];
  tickTimes.forEach((t, idx) => {
    const u = idx / (tickTimes.length - 1);
    addMicroTick(L, R, t, lerp(1620, 2420, u), 0.14, lerp(-0.32, 0.18, u));
  });

  // 3. Tension riser (4.15s..5.32s) -> micro vacuum -> Sub Slam at 5.38s (TERSESAT?)
  addTensionRiser(L, R, 4.15, 5.32);
  addSubSlam(L, R, 5.38, 92, 34, 0.95, 0.72);
  addTonalBell(L, R, 5.38, 622.25, 1.65, 0.12, -0.35, 8);
  addTonalBell(L, R, 5.40, 659.25, 1.60, 0.10, 0.35, 8);

  // 4. Whip-pan whoosh into 3D phone (7.22s..7.72s, peak 7.42s)
  addWhoosh(L, R, 7.22, 7.72, 7.42, 240, 2850, 380, -0.9, 0.9, 0.42, 701);
  addSubSlam(L, R, 7.42, 110, 44, 0.25, 0.32);

  // 5. UI anticipation shimmer + Tactile Glass Click (9.20s) + Ripple Chime
  addWhoosh(L, R, 8.42, 9.18, 9.14, 420, 1900, 900, 0.0, 0.0, 0.12, 845);
  addMicroTick(L, R, 9.16, 1480, 0.16, 0.0);
  addMicroTick(L, R, 9.20, 2550, 0.36, 0.0);
  addSubSlam(L, R, 9.20, 140, 56, 0.18, 0.28);
  addTonalBell(L, R, 9.24, 523.25, 1.35, 0.17, -0.22, 4);
  addTonalBell(L, R, 9.27, 659.25, 1.35, 0.16, 0.18, 4);
  addTonalBell(L, R, 9.31, 987.77, 1.45, 0.15, -0.05, 5);

  // 6. Zoom-through whoosh (9.85s..10.95s, peak 10.55s)
  addWhoosh(L, R, 9.85, 10.95, 10.55, 190, 2100, 240, -0.25, 0.25, 0.44, 985);

  // 7. Radiance uplift + Alpine Frost impact (12.40s) + Major 9th Chord
  addWhoosh(L, R, 11.75, 12.38, 12.34, 460, 3200, 1400, 0.0, 0.0, 0.24, 1175);
  addSubSlam(L, R, 12.40, 88, 36, 0.90, 0.58);
  addFrostChordSwell(L, R, 12.40, 16.95);

  // 8. Kinetic word hits ("Satu" 14.35s, "ketukan." 14.65s, "Pulang." 15.15s)
  addMicroTick(L, R, 14.35, 1820, 0.18, -0.35);
  addMicroTick(L, R, 14.65, 2180, 0.20, -0.18);
  addSubSlam(L, R, 15.15, 115, 42, 0.45, 0.36);
  addTonalBell(L, R, 15.15, 261.63, 1.50, 0.18, -0.25, 3);
  addTonalBell(L, R, 15.15, 523.25, 1.45, 0.14, 0.15, 4);

  // Soft head/tail safety fade & peak normalization before limiter
  let maxAbs = 0;
  for (let i = 0; i < NUM_SAMPLES; i++) {
    const t = i / SR;
    const head = Math.min(1, t / 0.04);
    const tail = t > DURATION - 0.18 ? clamp((DURATION - t) / 0.18, 0, 1) : 1;
    L[i] *= head * tail;
    R[i] *= head * tail;
    const a = Math.max(Math.abs(L[i]), Math.abs(R[i]));
    if (a > maxAbs) maxAbs = a;
  }
  if (maxAbs > 0.88) {
    const gain = 0.85 / maxAbs;
    for (let i = 0; i < NUM_SAMPLES; i++) {
      L[i] *= gain;
      R[i] *= gain;
    }
  }

  const rawWav = path.join(OUT_DIR, 'scene02_rute_audio_raw.wav');
  const finalWav = path.join(OUT_DIR, 'scene02_rute_audio.wav');
  const finalM4a = path.join(OUT_DIR, 'scene02_rute_audio.m4a');

  writeWavStereo16(rawWav, L, R);

  // Mastering chain with FFmpeg alimiter (peak cap ~ -1.5 dBFS)
  execFileSync(
    'ffmpeg',
    [
      '-y',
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
      finalWav,
    ],
    { stdio: 'inherit' }
  );

  execFileSync(
    'ffmpeg',
    ['-y', '-i', finalWav, '-c:a', 'aac', '-b:a', '256k', '-ar', String(SR), '-ac', '2', finalM4a],
    { stdio: 'inherit' }
  );

  fs.rmSync(rawWav, { force: true });

  console.log('\n[Audio] Volume stats check:');
  execFileSync('ffmpeg', ['-hide_banner', '-i', finalWav, '-af', 'volumedetect', '-f', 'null', '-'], {
    stdio: 'inherit',
  });
}

main();
