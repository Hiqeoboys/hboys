import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = path.join(PITCH_DIR, 'project');
const OUT_DIR = path.join(PITCH_DIR, 'renders', 'style_test_scene02');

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
    // Fallback to existing PATH
  }
}

function runCmd(cmd, args, cwd = PITCH_DIR) {
  const isWinCmd = process.platform === 'win32' && /\.(cmd|bat)$/i.test(cmd);
  const res = spawnSync(cmd, args, {
    cwd,
    stdio: 'inherit',
    env: process.env,
    shell: isWinCmd,
  });
  if (res.error) throw res.error;
  if (res.status !== 0) {
    throw new Error(`Command failed (${res.status}): ${cmd} ${args.join(' ')}`);
  }
}

function renderVariant({ showTextOverlay, outMp4 }) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const srcHtml = path.join(PROJECT_DIR, 'scene02_rute.html');
  const tmpName = `tmp_render_scene02_${showTextOverlay ? 'text' : 'clean'}.html`;
  const tmpPath = path.join(PROJECT_DIR, tmpName);
  const rawMp4 = outMp4.replace(/\.mp4$/i, '.raw.mp4');
  const varsPath = outMp4.replace(/\.mp4$/i, '.vars.json');

  fs.copyFileSync(srcHtml, tmpPath);
  fs.writeFileSync(
    varsPath,
    JSON.stringify({ brandName: 'Hiqeo', showTextOverlay }, null, 2),
    'utf8'
  );

  const hfBin = path.join(PITCH_DIR, 'node_modules', 'hyperframes', 'bin', 'hyperframes.mjs');

  try {
    console.log(`\n=== Rendering scene02_rute (1920x1080 @ 30fps, overlay=${showTextOverlay}) ===`);
    runCmd(
      process.execPath,
      [
        hfBin,
        'render',
        'project',
        '-c',
        tmpName,
        '-o',
        rawMp4,
        '-f',
        '30',
        '-w',
        '1',
        '-q',
        'looks',
        '--variables-file',
        varsPath,
      ],
      PITCH_DIR
    );

    runCmd(
      'ffmpeg',
      [
        '-y',
        '-i',
        rawMp4,
        '-c:v',
        'libx264',
        '-preset',
        'medium',
        '-crf',
        '14',
        '-pix_fmt',
        'yuv420p',
        '-r',
        '30',
        '-video_track_timescale',
        '15360',
        '-movflags',
        '+faststart',
        '-an',
        outMp4,
      ],
      PITCH_DIR
    );
  } finally {
    if (fs.existsSync(tmpPath)) fs.rmSync(tmpPath, { force: true });
    if (fs.existsSync(varsPath)) fs.rmSync(varsPath, { force: true });
    if (fs.existsSync(rawMp4)) fs.rmSync(rawMp4, { force: true });
  }
}

function main() {
  refreshWindowsPath();

  const withTextMp4 = path.join(OUT_DIR, 'scene02_rute_with_text.mp4');
  const cleanMp4 = path.join(OUT_DIR, 'scene02_rute_clean.mp4');
  const audioM4a = path.join(OUT_DIR, 'scene02_rute_audio.m4a');
  const muxedMp4 = path.join(OUT_DIR, 'scene02_rute_style_test_with_audio.mp4');

  // 1. Ensure audio exists
  if (!fs.existsSync(audioM4a)) {
    runCmd(process.execPath, [path.join(__dirname, 'generate_scene02_audio.mjs')], PITCH_DIR);
  }

  // 2. Render both 1080p video variants sequentially (-w 1 for safe memory usage)
  renderVariant({ showTextOverlay: true, outMp4: withTextMp4 });
  renderVariant({ showTextOverlay: false, outMp4: cleanMp4 });

  // 3. Mux synchronized audio + text video for complete preview
  console.log('\n=== Muxing video + audio into style_test preview ===');
  runCmd(
    'ffmpeg',
    [
      '-y',
      '-i',
      withTextMp4,
      '-i',
      audioM4a,
      '-c:v',
      'copy',
      '-c:a',
      'copy',
      '-shortest',
      '-movflags',
      '+faststart',
      muxedMp4,
    ],
    PITCH_DIR
  );

  console.log('\n[Done] Rendered Scene 2 style test files cleanly in:', OUT_DIR);
}

main();
