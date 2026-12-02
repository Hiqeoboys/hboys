import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = path.join(PITCH_DIR, 'project');
const CHK_A_DIR = path.join(PITCH_DIR, 'renders', 'checkpoint_a');
const OUT_DIR = path.join(PITCH_DIR, 'renders', 'checkpoint_b');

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

function runCapture(cmd, args) {
  return execFileSync(cmd, args, { encoding: 'utf8' }).trim();
}

function maxInputMtimeMs(srcHtml) {
  const srcText = fs.existsSync(srcHtml) ? fs.readFileSync(srcHtml, 'utf8') : '';
  const deps = [
    srcHtml,
    path.join(PROJECT_DIR, 'assets', 'shared', 'config.js'),
    path.join(PROJECT_DIR, 'assets', 'shared', 'cinematic_3d.js'),
    path.join(PROJECT_DIR, 'assets', 'shared', 'styles.css'),
    path.join(PROJECT_DIR, 'assets', 'footage', 'fitur1_tracking_ref.png'),
  ];
  if (srcText.includes('dot_matrix.js')) {
    deps.push(path.join(PROJECT_DIR, 'assets', 'shared', 'dot_matrix.js'));
  }
  let maxM = 0;
  for (const d of deps) {
    if (fs.existsSync(d)) {
      const m = fs.statSync(d).mtimeMs;
      if (m > maxM) maxM = m;
    }
  }
  return maxM;
}

function renderMp4Variant({ htmlName, baseOutName, varsObj, suffix }) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const srcHtml = path.join(PROJECT_DIR, `${htmlName}.html`);
  const tmpName = `tmp_render_chkB_${htmlName}_${suffix}.html`;
  const tmpPath = path.join(PROJECT_DIR, tmpName);
  const outMp4 = path.join(OUT_DIR, `${baseOutName}_${suffix}.mp4`);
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
  fs.writeFileSync(varsPath, JSON.stringify(varsObj, null, 2), 'utf8');

  const hfBin = path.join(PITCH_DIR, 'node_modules', 'hyperframes', 'bin', 'hyperframes.mjs');

  try {
    console.log(`\n=== Rendering ${htmlName} [${suffix}] (1080x1920 @ 30fps) ===`);
    runCmd(
      process.execPath,
      [hfBin, 'render', 'project', '-c', tmpName, '-o', rawMp4, '-f', '30', '-w', '1', '-q', 'looks', '--variables-file', varsPath],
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

function renderOverlayAlphaMov() {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const srcHtml = path.join(PROJECT_DIR, 'overlay_tim.html');
  const tmpName = 'tmp_render_chkB_overlay_tim_alpha.html';
  const tmpPath = path.join(PROJECT_DIR, tmpName);
  const outMov = path.join(OUT_DIR, 'overlay_tim.mov');
  const varsPath = path.join(OUT_DIR, 'overlay_tim_alpha.vars.json');
  const pngSeqDir = path.join(OUT_DIR, 'overlay_tim_pngseq');

  if (fs.existsSync(tmpPath)) fs.rmSync(tmpPath, { force: true });
  if (fs.existsSync(varsPath)) fs.rmSync(varsPath, { force: true });
  if (fs.existsSync(pngSeqDir)) fs.rmSync(pngSeqDir, { recursive: true, force: true });

  if (fs.existsSync(outMov) && fs.statSync(outMov).size > 100000 && fs.statSync(outMov).mtimeMs > maxInputMtimeMs(srcHtml)) {
    console.log(`[Skip Fresh] ${path.basename(outMov)}`);
    return outMov;
  }

  fs.copyFileSync(srcHtml, tmpPath);
  fs.writeFileSync(varsPath, JSON.stringify({ chromaKey: false }, null, 2), 'utf8');
  const hfBin = path.join(PITCH_DIR, 'node_modules', 'hyperframes', 'bin', 'hyperframes.mjs');

  try {
    console.log('\n=== Rendering overlay_tim.mov (ProRes 4444 + Alpha Channel) ===');
    runCmd(
      process.execPath,
      [hfBin, 'render', 'project', '-c', tmpName, '-o', outMov, '--format', 'mov', '-f', '30', '-w', '1', '-q', 'looks', '--variables-file', varsPath],
      PITCH_DIR
    );

    const pixFmt = runCapture('ffprobe', [
      '-v',
      'error',
      '-select_streams',
      'v:0',
      '-show_entries',
      'stream=pix_fmt',
      '-of',
      'default=noprint_wrappers=1:nokey=1',
      outMov,
    ]);

    if (!/yuva444p(10|12)le/i.test(pixFmt)) {
      console.log(`[Fallback] overlay_tim.mov pix_fmt=${pixFmt}; rendering transparent png-sequence -> prores_ks 4444`);
      fs.mkdirSync(pngSeqDir, { recursive: true });
      runCmd(
        process.execPath,
        [hfBin, 'render', 'project', '-c', tmpName, '-o', pngSeqDir, '--format', 'png-sequence', '-f', '30', '-w', '1', '--variables-file', varsPath],
        PITCH_DIR
      );
      const firstPng = fs.readdirSync(pngSeqDir).filter((f) => f.endsWith('.png')).sort()[0];
      const padMatch = firstPng ? firstPng.match(/(\d+)\.png$/) : null;
      const prefix = firstPng ? firstPng.slice(0, padMatch.index) : 'frame-';
      const pattern = path.join(pngSeqDir, `${prefix}%0${padMatch ? padMatch[1].length : 5}d.png`);
      runCmd(
        'ffmpeg',
        ['-y', '-framerate', '30', '-i', pattern, '-c:v', 'prores_ks', '-profile:v', '4444', '-pix_fmt', 'yuva444p10le', '-r', '30', outMov],
        PITCH_DIR
      );
    }
  } finally {
    if (fs.existsSync(tmpPath)) fs.rmSync(tmpPath, { force: true });
    if (fs.existsSync(varsPath)) fs.rmSync(varsPath, { force: true });
    if (fs.existsSync(pngSeqDir)) fs.rmSync(pngSeqDir, { recursive: true, force: true });
  }
  return outMov;
}

function muxAudio(videoPath, audioM4aPath, outPath) {
  runCmd(
    'ffmpeg',
    ['-y', '-i', videoPath, '-i', audioM4aPath, '-c:v', 'copy', '-c:a', 'copy', '-shortest', '-movflags', '+faststart', outPath],
    PITCH_DIR
  );
}

function concatVideos(videoPaths, outPath) {
  const listFile = path.join(OUT_DIR, 'concat_list_chkB.txt');
  fs.writeFileSync(listFile, videoPaths.map((p) => `file '${p.replace(/\\/g, '/').replace(/'/g, "'\\''")}'`).join('\n'), 'utf8');
  try {
    runCmd('ffmpeg', ['-y', '-f', 'concat', '-safe', '0', '-i', listFile, '-c', 'copy', '-movflags', '+faststart', outPath], PITCH_DIR);
  } finally {
    if (fs.existsSync(listFile)) fs.rmSync(listFile, { force: true });
  }
}

function main() {
  refreshWindowsPath();
  fs.mkdirSync(OUT_DIR, { recursive: true });

  const audioGenScript = path.join(__dirname, 'generate_checkpoint_b_audio.mjs');
  const reqAudio = path.join(OUT_DIR, 'preview_checkpoint_b_audio.m4a');
  if (!fs.existsSync(reqAudio) || fs.statSync(audioGenScript).mtimeMs > fs.statSync(reqAudio).mtimeMs) {
    runCmd(process.execPath, [audioGenScript], PITCH_DIR);
  }

  // 1. Scene 6 Demo Nyata (with_text + clean + muxed)
  const s6Text = renderMp4Variant({
    htmlName: 'scene06_demo',
    baseOutName: 'scene06_demo',
    varsObj: { brandName: 'Hiqeo', showTextOverlay: true },
    suffix: 'with_text',
  });
  renderMp4Variant({
    htmlName: 'scene06_demo',
    baseOutName: 'scene06_demo',
    varsObj: { brandName: 'Hiqeo', showTextOverlay: false },
    suffix: 'clean',
  });
  muxAudio(s6Text, path.join(OUT_DIR, 'scene06_demo_audio.m4a'), path.join(OUT_DIR, 'scene06_demo.mp4'));

  // 2. Scene 5 Bisnis & Penutup (with_text + clean + muxed)
  const s5Text = renderMp4Variant({
    htmlName: 'scene05_bisnis',
    baseOutName: 'scene05_bisnis',
    varsObj: { brandName: 'Hiqeo', tagline: 'Sinyal boleh hilang. Arah jangan.', showTextOverlay: true },
    suffix: 'with_text',
  });
  renderMp4Variant({
    htmlName: 'scene05_bisnis',
    baseOutName: 'scene05_bisnis',
    varsObj: { brandName: 'Hiqeo', tagline: 'Sinyal boleh hilang. Arah jangan.', showTextOverlay: false },
    suffix: 'clean',
  });
  muxAudio(s5Text, path.join(OUT_DIR, 'scene05_bisnis_audio.m4a'), path.join(OUT_DIR, 'scene05_bisnis.mp4'));

  // 3. Overlay Tim 5D: ProRes 4444 Alpha (.mov) + Versi Hijau Chroma (.mp4)
  renderOverlayAlphaMov();
  renderMp4Variant({
    htmlName: 'overlay_tim',
    baseOutName: 'overlay_tim',
    varsObj: { chromaKey: true },
    suffix: 'chroma',
  });

  // 4. Gabungan Checkpoint B (S6 + S5 = 81s)
  const tmpSilentB = path.join(OUT_DIR, 'preview_checkpoint_b_silent.tmp.mp4');
  concatVideos([s6Text, s5Text], tmpSilentB);
  muxAudio(tmpSilentB, path.join(OUT_DIR, 'preview_checkpoint_b_audio.m4a'), path.join(OUT_DIR, 'preview_checkpoint_b_with_audio.mp4'));
  if (fs.existsSync(tmpSilentB)) fs.rmSync(tmpSilentB, { force: true });

  // 5. Gabungan Seluruh Motion Graphic (S0 -> S1 -> S2 -> S3 -> S4 -> S6 -> S5 = 184s)
  const s0Text = path.join(CHK_A_DIR, 'scene00_masalah_with_text.mp4');
  const s1Text = path.join(CHK_A_DIR, 'scene01_logo_with_text.mp4');
  const s2Text = path.join(PITCH_DIR, 'renders', 'portrait_preview', 'scene02_rute_portrait_with_text.mp4');
  const s3Text = path.join(CHK_A_DIR, 'scene03_peta_with_text.mp4');
  const s4Text = path.join(CHK_A_DIR, 'scene04_info_with_text.mp4');
  const fullM4a = path.join(OUT_DIR, 'preview_full_pitch_motion_audio.m4a');

  if ([s0Text, s1Text, s2Text, s3Text, s4Text, fullM4a].every((p) => fs.existsSync(p))) {
    let s2Use = s2Text;
    let s2NormTmp = null;
    const s2Tbn = runCapture('ffprobe', ['-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=time_base', '-of', 'csv=p=0', s2Text]);
    if (s2Tbn !== '1/15360') {
      s2NormTmp = path.join(OUT_DIR, 's2_norm_15360.tmp.mp4');
      runCmd('ffmpeg', ['-y', '-i', s2Text, '-c:v', 'libx264', '-crf', '14', '-pix_fmt', 'yuv420p', '-r', '30', '-video_track_timescale', '15360', '-an', s2NormTmp], PITCH_DIR);
      s2Use = s2NormTmp;
    }

    const tmpSilentFull = path.join(OUT_DIR, 'preview_full_pitch_silent.tmp.mp4');
    concatVideos([s0Text, s1Text, s2Use, s3Text, s4Text, s6Text, s5Text], tmpSilentFull);
    muxAudio(tmpSilentFull, fullM4a, path.join(OUT_DIR, 'preview_full_pitch_motion.mp4'));
    if (fs.existsSync(tmpSilentFull)) fs.rmSync(tmpSilentFull, { force: true });
    if (s2NormTmp && fs.existsSync(s2NormTmp)) fs.rmSync(s2NormTmp, { force: true });
  }

  console.log('\n[Done] Checkpoint B deliverables ready in:', OUT_DIR);
}

main();
