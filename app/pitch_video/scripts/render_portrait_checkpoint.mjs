import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = path.join(PITCH_DIR, 'project');
const OUT_DIR = path.join(PITCH_DIR, 'renders', 'portrait_preview');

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

function renderVariant({ sceneName, showTextOverlay, outMp4 }) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const srcHtml = path.join(PROJECT_DIR, `${sceneName}.html`);
  const tmpName = `tmp_render_portrait_${sceneName}_${showTextOverlay ? 'text' : 'clean'}.html`;
  const tmpPath = path.join(PROJECT_DIR, tmpName);
  const rawMp4 = outMp4.replace(/\.mp4$/i, '.raw.mp4');
  const varsPath = outMp4.replace(/\.mp4$/i, '.vars.json');

  fs.copyFileSync(srcHtml, tmpPath);
  fs.writeFileSync(varsPath, JSON.stringify({ brandName: 'Hiqeo', showTextOverlay }, null, 2), 'utf8');

  const hfBin = path.join(PITCH_DIR, 'node_modules', 'hyperframes', 'bin', 'hyperframes.mjs');

  try {
    console.log(`\n=== Rendering ${sceneName} (1080x1920 @ 30fps, overlay=${showTextOverlay}) ===`);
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

function muxAudio(videoPath, audioM4aPath, outPath) {
  runCmd(
    'ffmpeg',
    ['-y', '-i', videoPath, '-i', audioM4aPath, '-c:v', 'copy', '-c:a', 'copy', '-shortest', '-movflags', '+faststart', outPath],
    PITCH_DIR
  );
}

function concatVideos(videoPaths, outPath) {
  const listFile = path.join(OUT_DIR, 'concat_video_list.txt');
  fs.writeFileSync(
    listFile,
    videoPaths.map((p) => `file '${p.replace(/\\/g, '/').replace(/'/g, "'\\''")}'`).join('\n'),
    'utf8'
  );
  try {
    runCmd(
      'ffmpeg',
      ['-y', '-f', 'concat', '-safe', '0', '-i', listFile, '-c', 'copy', '-movflags', '+faststart', outPath],
      PITCH_DIR
    );
  } finally {
    if (fs.existsSync(listFile)) fs.rmSync(listFile, { force: true });
  }
}

function main() {
  refreshWindowsPath();

  const s2AudioM4a = path.join(OUT_DIR, 'scene02_rute_audio.m4a');
  const s3AudioM4a = path.join(OUT_DIR, 'scene03_peta_audio.m4a');
  const fullAudioM4a = path.join(OUT_DIR, 'preview_scene02_scene03_audio.m4a');

  if (!fs.existsSync(s2AudioM4a) || !fs.existsSync(s3AudioM4a) || !fs.existsSync(fullAudioM4a)) {
    runCmd(process.execPath, [path.join(__dirname, 'generate_portrait_audio.mjs')], PITCH_DIR);
  }

  const s2Text = path.join(OUT_DIR, 'scene02_rute_portrait_with_text.mp4');
  const s2Clean = path.join(OUT_DIR, 'scene02_rute_portrait_clean.mp4');
  const s3Text = path.join(OUT_DIR, 'scene03_peta_portrait_with_text.mp4');
  const s3Clean = path.join(OUT_DIR, 'scene03_peta_portrait_clean.mp4');

  renderVariant({ sceneName: 'scene02_rute', showTextOverlay: true, outMp4: s2Text });
  renderVariant({ sceneName: 'scene02_rute', showTextOverlay: false, outMp4: s2Clean });
  renderVariant({ sceneName: 'scene03_peta', showTextOverlay: true, outMp4: s3Text });
  renderVariant({ sceneName: 'scene03_peta', showTextOverlay: false, outMp4: s3Clean });

  // Mux per-scene preview & seamless sample-exact combined preview
  const s2WithAudio = path.join(OUT_DIR, 'scene02_rute_portrait_with_audio.mp4');
  const s3WithAudio = path.join(OUT_DIR, 'scene03_peta_portrait_with_audio.mp4');
  const combinedSilent = path.join(OUT_DIR, 'preview_scene02_scene03_silent.tmp.mp4');
  const combinedWithAudio = path.join(OUT_DIR, 'preview_scene02_scene03_portrait_with_audio.mp4');

  muxAudio(s2Text, s2AudioM4a, s2WithAudio);
  muxAudio(s3Text, s3AudioM4a, s3WithAudio);

  concatVideos([s2Text, s3Text], combinedSilent);
  muxAudio(combinedSilent, fullAudioM4a, combinedWithAudio);
  if (fs.existsSync(combinedSilent)) fs.rmSync(combinedSilent, { force: true });

  console.log('\n[Done] Portrait Checkpoint Deliverables ready in:', OUT_DIR);
}

main();
