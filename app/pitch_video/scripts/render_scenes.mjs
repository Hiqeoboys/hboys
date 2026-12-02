import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = path.join(PITCH_DIR, 'project');

const SCENES = [
  'scene01_intro',
  'scene02_rute',
  'scene03_peta',
  'scene04_info',
  'scene05_bridge_out',
];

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
    if (out) {
      process.env.PATH = out;
    }
  } catch {
    // Fallback to existing PATH
  }
}

function parseArgs(argv) {
  const opts = {
    mode: 'preview',
    scene: null,
    tagline: 'Sinyal boleh hilang. Arah jangan.',
    noConcat: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--mode' && argv[i + 1]) {
      opts.mode = argv[++i];
    } else if (a === '--scene' && argv[i + 1]) {
      opts.scene = argv[++i];
    } else if (a === '--tagline' && argv[i + 1]) {
      opts.tagline = argv[++i];
    } else if (a === '--no-concat') {
      opts.noConcat = true;
    }
  }
  return opts;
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

function buildTempHtml({ sceneName, width, height, footageManifest }) {
  const srcHtmlPath = path.join(PROJECT_DIR, `${sceneName}.html`);
  let html = fs.readFileSync(srcHtmlPath, 'utf8');

  if (width !== 1920 || height !== 1080) {
    const scale = width / 1920;
    html = html
      .replace('content="width=1920, height=1080"', `content="width=${width}, height=${height}"`)
      .replace('data-width="1920"', `data-width="${width}"`)
      .replace('data-height="1080"', `data-height="${height}"`)
      .replace('<html', `<html style="--stage-scale:${scale.toFixed(8)}"`);
  }

  if (sceneName === 'scene03_peta' && footageManifest) {
    if (footageManifest.footage2dType === 'video' && footageManifest.footage2dSrc) {
      html = html.replace(
        '<!-- FOOTAGE_2D_SLOT -->',
        `<video src="${footageManifest.footage2dSrc}" class="clip map-media-el" data-start="0" data-duration="5.5" muted playsinline></video>`
      );
    }
    if (footageManifest.footageSatType === 'video' && footageManifest.footageSatSrc) {
      html = html.replace(
        '<!-- FOOTAGE_SAT_SLOT -->',
        `<video src="${footageManifest.footageSatSrc}" class="clip map-media-el" data-start="12" data-duration="6" muted playsinline></video>`
      );
    }
  }

  const tmpName = `tmp_render_${sceneName}_${width}x${height}.html`;
  const tmpPath = path.join(PROJECT_DIR, tmpName);
  fs.writeFileSync(tmpPath, html, 'utf8');
  return { tmpName, tmpPath };
}

function renderVariant({ sceneName, width, height, showTextOverlay, outMp4, tagline, footageManifest }) {
  fs.mkdirSync(path.dirname(outMp4), { recursive: true });
  const rawMp4 = outMp4.replace(/\.mp4$/i, '.raw.mp4');
  const { tmpName, tmpPath } = buildTempHtml({ sceneName, width, height, footageManifest });
  const varsPath = outMp4.replace(/\.mp4$/i, '.vars.json');

  const variables = {
    brandName: 'Hiqeo',
    tagline,
    showTextOverlay,
    ...(sceneName === 'scene03_peta' && footageManifest ? footageManifest : {}),
  };
  fs.writeFileSync(varsPath, JSON.stringify(variables, null, 2), 'utf8');

  const hfBin = path.join(PITCH_DIR, 'node_modules', 'hyperframes', 'bin', 'hyperframes.mjs');
  try {
    console.log(`\n=== Rendering ${sceneName} (${width}x${height}, overlay=${showTextOverlay}) ===`);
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

    // Final CapCut-ready H.264 yuv420p +faststart + CFR 30fps normalize pass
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
        '16',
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

function concatScenes(fileList, outFullMp4) {
  const listPath = path.join(path.dirname(outFullMp4), 'concat_list.txt');
  const lines = fileList.map((f) => `file '${f.replace(/\\/g, '/').replace(/'/g, "'\\''")}'`);
  fs.writeFileSync(listPath, lines.join('\n'), 'utf8');
  try {
    runCmd(
      'ffmpeg',
      ['-y', '-f', 'concat', '-safe', '0', '-i', listPath, '-c', 'copy', '-movflags', '+faststart', outFullMp4],
      PITCH_DIR
    );
  } finally {
    if (fs.existsSync(listPath)) fs.rmSync(listPath, { force: true });
  }
}

function main() {
  refreshWindowsPath();
  const opts = parseArgs(process.argv.slice(2));

  // Sync assets & footage manifest first
  runCmd('node', ['scripts/prepare_assets.mjs'], PITCH_DIR);
  const manifestPath = path.join(PROJECT_DIR, 'assets', 'data', 'footage_manifest.json');
  const footageManifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));

  const targetScenes = opts.scene ? [opts.scene] : SCENES;
  for (const s of targetScenes) {
    if (!SCENES.includes(s)) {
      throw new Error(`Unknown scene "${s}". Valid: ${SCENES.join(', ')}`);
    }
  }

  if (opts.mode === 'preview') {
    const outDir = path.join(PITCH_DIR, 'renders', 'preview_720p');
    const renderedPaths = [];
    for (const s of targetScenes) {
      const outFile = path.join(outDir, `${s}_with_text.mp4`);
      renderVariant({
        sceneName: s,
        width: 1280,
        height: 720,
        showTextOverlay: true,
        outMp4: outFile,
        tagline: opts.tagline,
        footageManifest,
      });
      renderedPaths.push(outFile);
    }
    if (!opts.scene && !opts.noConcat && renderedPaths.length === SCENES.length) {
      const fullOut = path.join(outDir, 'preview_full_720p.mp4');
      concatScenes(renderedPaths, fullOut);
      console.log(`\nPreview full video ready: ${fullOut}`);
    }
  } else if (opts.mode === 'final') {
    const outDir = path.join(PITCH_DIR, 'renders', 'final_1080p');
    const withTextFiles = [];
    for (const s of targetScenes) {
      const withTextOut = path.join(outDir, `${s}_with_text.mp4`);
      renderVariant({
        sceneName: s,
        width: 1920,
        height: 1080,
        showTextOverlay: true,
        outMp4: withTextOut,
        tagline: opts.tagline,
        footageManifest,
      });
      withTextFiles.push(withTextOut);

      const cleanOut = path.join(outDir, `${s}_clean.mp4`);
      renderVariant({
        sceneName: s,
        width: 1920,
        height: 1080,
        showTextOverlay: false,
        outMp4: cleanOut,
        tagline: opts.tagline,
        footageManifest,
      });
    }
    if (!opts.scene && !opts.noConcat && withTextFiles.length === SCENES.length) {
      const fullOut = path.join(outDir, 'hiqeo_full_with_text_1080p.mp4');
      concatScenes(withTextFiles, fullOut);
      console.log(`\nFinal full compilation ready: ${fullOut}`);
    }
  } else {
    throw new Error(`Invalid --mode "${opts.mode}". Use "preview" or "final".`);
  }
}

main();
