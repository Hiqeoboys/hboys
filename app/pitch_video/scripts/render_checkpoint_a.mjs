import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = path.join(PITCH_DIR, 'project');
const OUT_DIR = path.join(PITCH_DIR, 'renders', 'checkpoint_a');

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
  const res = spawnSync(cmd, args, { cwd, stdio: 'inherit', env: process.env, shell: isWinCmd });
  if (res.error) throw res.error;
  if (res.status !== 0) throw new Error(`Command failed (${res.status}): ${cmd} ${args.join(' ')}`);
}

function maxInputMtimeMs(srcHtml) {
  const deps = [
    srcHtml,
    path.join(PROJECT_DIR, 'assets', 'shared', 'config.js'),
    path.join(PROJECT_DIR, 'assets', 'shared', 'cinematic_3d.js'),
    path.join(PROJECT_DIR, 'assets', 'shared', 'dot_matrix.js'),
    path.join(PROJECT_DIR, 'assets', 'shared', 'styles.css'),
    path.join(PROJECT_DIR, 'assets', 'footage', 'fitur3_info.png'),
  ];
  let maxM = 0;
  for (const d of deps) {
    if (fs.existsSync(d)) {
      const m = fs.statSync(d).mtimeMs;
      if (m > maxM) maxM = m;
    }
  }
  return maxM;
}

function renderVariant({ htmlName, baseOutName, showTextOverlay }) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const srcHtml = path.join(PROJECT_DIR, `${htmlName}.html`);
  const tmpName = `tmp_render_chkA_${htmlName}_${showTextOverlay ? 'text' : 'clean'}.html`;
  const tmpPath = path.join(PROJECT_DIR, tmpName);
  const outMp4 = path.join(OUT_DIR, `${baseOutName}_${showTextOverlay ? 'with_text' : 'clean'}.mp4`);
  const rawMp4 = outMp4.replace(/\.mp4$/i, '.raw.mp4');
  const varsPath = outMp4.replace(/\.mp4$/i, '.vars.json');

  if (fs.existsSync(tmpPath)) fs.rmSync(tmpPath, { force: true });
  if (fs.existsSync(varsPath)) fs.rmSync(varsPath, { force: true });
  if (fs.existsSync(rawMp4)) fs.rmSync(rawMp4, { force: true });

  if (fs.existsSync(outMp4) && fs.statSync(outMp4).size > 50000 && fs.statSync(outMp4).mtimeMs > maxInputMtimeMs(srcHtml)) {
    console.log(`[Skip Fresh] ${path.basename(outMp4)}`);
    return outMp4;
  }

  fs.copyFileSync(srcHtml, tmpPath);
  fs.writeFileSync(varsPath, JSON.stringify({ brandName: 'Hiqeo', showTextOverlay }, null, 2), 'utf8');

  const hfBin = path.join(PITCH_DIR, 'node_modules', 'hyperframes', 'bin', 'hyperframes.mjs');

  try {
    console.log(`\n=== Rendering ${htmlName} (1080x1920 @ 30fps, overlay=${showTextOverlay}) ===`);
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
  return outMp4;
}

function muxAudio(videoPath, audioM4aPath, outPath) {
  runCmd(
    'ffmpeg',
    ['-y', '-i', videoPath, '-i', audioM4aPath, '-c:v', 'copy', '-c:a', 'copy', '-shortest', '-movflags', '+faststart', outPath],
    PITCH_DIR
  );
}

function concatVideos(videoPaths, outPath) {
  const listFile = path.join(OUT_DIR, 'concat_list_chkA.txt');
  fs.writeFileSync(listFile, videoPaths.map((p) => `file '${p.replace(/\\/g, '/').replace(/'/g, "'\\''")}'`).join('\n'), 'utf8');
  try {
    runCmd('ffmpeg', ['-y', '-f', 'concat', '-safe', '0', '-i', listFile, '-c', 'copy', '-movflags', '+faststart', outPath], PITCH_DIR);
  } finally {
    if (fs.existsSync(listFile)) fs.rmSync(listFile, { force: true });
  }
}

function main() {
  refreshWindowsPath();

  const requiredAudio = path.join(OUT_DIR, 'preview_checkpoint_a_audio.m4a');
  if (!fs.existsSync(requiredAudio)) {
    runCmd(process.execPath, [path.join(__dirname, 'generate_checkpoint_a_audio.mjs')], PITCH_DIR);
  }

  const jobs = [
    { htmlName: 'scene00_masalah', baseOutName: 'scene00_masalah', audioM4a: 'scene00_masalah_audio.m4a', finalName: 'scene00_masalah.mp4' },
    { htmlName: 'scene01_logo', baseOutName: 'scene01_logo', audioM4a: 'scene01_logo_audio.m4a', finalName: 'scene01_logo.mp4' },
    { htmlName: 'scene03_peta', baseOutName: 'scene03_peta', audioM4a: 'scene03_peta_audio.m4a', finalName: 'scene03_peta.mp4' },
    { htmlName: 'scene04_info', baseOutName: 'scene04_info', audioM4a: 'scene04_info_audio.m4a', finalName: 'scene04_info.mp4' },
  ];

  const textSilentList = [];
  for (const job of jobs) {
    const textVid = renderVariant({ htmlName: job.htmlName, baseOutName: job.baseOutName, showTextOverlay: true });
    renderVariant({ htmlName: job.htmlName, baseOutName: job.baseOutName, showTextOverlay: false });
    muxAudio(textVid, path.join(OUT_DIR, job.audioM4a), path.join(OUT_DIR, job.finalName));
    textSilentList.push(textVid);
  }

  // Concat Checkpoint A preview (Scene 0 + Scene 1 + Scene 3 + Scene 4 = 86s)
  const tmpSilentA = path.join(OUT_DIR, 'preview_checkpoint_a_silent.tmp.mp4');
  const finalPreviewA = path.join(OUT_DIR, 'preview_checkpoint_a_with_audio.mp4');
  concatVideos(textSilentList, tmpSilentA);
  muxAudio(tmpSilentA, path.join(OUT_DIR, 'preview_checkpoint_a_audio.m4a'), finalPreviewA);
  if (fs.existsSync(tmpSilentA)) fs.rmSync(tmpSilentA, { force: true });

  // Concat full seamless arc S0 -> S1 -> S2 (existing portrait verified) -> S3 -> S4 = 103s
  const s2Text = path.join(PITCH_DIR, 'renders', 'portrait_preview', 'scene02_rute_portrait_with_text.mp4');
  const fullArcM4a = path.join(OUT_DIR, 'preview_s0_to_s4_full_arc_audio.m4a');
  if (fs.existsSync(s2Text) && fs.existsSync(fullArcM4a)) {
    const tmpSilentArc = path.join(OUT_DIR, 'preview_full_arc_silent.tmp.mp4');
    const finalArc = path.join(OUT_DIR, 'preview_s0_to_s4_full_arc.mp4');
    concatVideos([textSilentList[0], textSilentList[1], s2Text, textSilentList[2], textSilentList[3]], tmpSilentArc);
    muxAudio(tmpSilentArc, fullArcM4a, finalArc);
    if (fs.existsSync(tmpSilentArc)) fs.rmSync(tmpSilentArc, { force: true });
  }

  console.log('\n[Done] Checkpoint A deliverables ready in:', OUT_DIR);
}

main();
