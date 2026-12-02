import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PITCH_DIR = path.resolve(__dirname, '..');
const APP_DIR = path.resolve(PITCH_DIR, '..');
const PROJECT_DIR = path.join(PITCH_DIR, 'project');
const ASSETS_OUT = path.join(PROJECT_DIR, 'assets');

function ensureDir(dirPath) {
  fs.mkdirSync(dirPath, { recursive: true });
}

function copyFileClean(src, dst) {
  ensureDir(path.dirname(dst));
  fs.copyFileSync(src, dst);
}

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

function lonToMercX(lon) {
  return (lon + 180) / 360;
}

function latToMercY(lat) {
  const sinLat = Math.sin((lat * Math.PI) / 180);
  return 0.5 - Math.log((1 + sinLat) / (1 - sinLat)) / (4 * Math.PI);
}

function mercYToLat(y) {
  const n = Math.PI - 2 * Math.PI * y;
  return (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)));
}

function mercXToLon(x) {
  return x * 360 - 180;
}

function haversineMeters(a, b) {
  const R = 6371000;
  const toRad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * toRad;
  const dLon = (b.lon - a.lon) * toRad;
  const s =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(a.lat * toRad) * Math.cos(b.lat * toRad) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(s)));
}

function parseGpx(filePath, marginMeters = 2200) {
  const xml = fs.readFileSync(filePath, 'utf8');
  const trkpts = [];
  const trkRe = /<trkpt\s+lat="([^"]+)"\s+lon="([^"]+)"[^>]*>([\s\S]*?)<\/trkpt>/g;
  let m;
  while ((m = trkRe.exec(xml)) !== null) {
    const eleM = m[3].match(/<ele>([^<]+)<\/ele>/);
    trkpts.push({
      lat: Number(m[1]),
      lon: Number(m[2]),
      ele: eleM ? Number(eleM[1]) : 0,
    });
  }

  const wpts = [];
  const wptRe = /<wpt\s+lat="([^"]+)"\s+lon="([^"]+)"[^>]*>([\s\S]*?)<\/wpt>/g;
  while ((m = wptRe.exec(xml)) !== null) {
    const eleM = m[3].match(/<ele>([^<]+)<\/ele>/);
    const nameM = m[3].match(/<name>([^<]+)<\/name>/);
    wpts.push({
      lat: Number(m[1]),
      lon: Number(m[2]),
      ele: eleM ? Number(eleM[1]) : 0,
      name: nameM ? nameM[1].trim() : 'Pos',
    });
  }

  if (trkpts.length < 2) {
    throw new Error(`GPX invalid (trkpts < 2): ${filePath}`);
  }

  const cumDist = [0];
  let elevGain = 0;
  let minEle = trkpts[0].ele;
  let maxEle = trkpts[0].ele;
  let minLat = trkpts[0].lat;
  let maxLat = trkpts[0].lat;
  let minLon = trkpts[0].lon;
  let maxLon = trkpts[0].lon;

  for (let i = 1; i < trkpts.length; i++) {
    const prev = trkpts[i - 1];
    const curr = trkpts[i];
    cumDist.push(cumDist[i - 1] + haversineMeters(prev, curr));
    const dEle = curr.ele - prev.ele;
    if (dEle > 0) elevGain += dEle;
    if (curr.ele < minEle) minEle = curr.ele;
    if (curr.ele > maxEle) maxEle = curr.ele;
    if (curr.lat < minLat) minLat = curr.lat;
    if (curr.lat > maxLat) maxLat = curr.lat;
    if (curr.lon < minLon) minLon = curr.lon;
    if (curr.lon > maxLon) maxLon = curr.lon;
  }

  for (const w of wpts) {
    if (w.ele > maxEle) maxEle = w.ele;
    if (w.ele < minEle) minEle = w.ele;
    if (w.lat < minLat) minLat = w.lat;
    if (w.lat > maxLat) maxLat = w.lat;
    if (w.lon < minLon) minLon = w.lon;
    if (w.lon > maxLon) maxLon = w.lon;
  }

  const totalDistM = cumDist[cumDist.length - 1];
  const midLat = (minLat + maxLat) * 0.5;
  const cosLat = Math.cos((midLat * Math.PI) / 180);
  const spanX = Math.max(1e-6, (maxLon - minLon) * cosLat);
  const spanY = Math.max(1e-6, maxLat - minLat);
  const maxSpan = Math.max(spanX, spanY);

  // Legacy aspect-preserving projection inside [0, 1] x [0, 1]
  const offsetX = (1 - spanX / maxSpan) * 0.5;
  const offsetY = (1 - spanY / maxSpan) * 0.5;
  const project = (lat, lon) => ({
    x: Number((offsetX + ((lon - minLon) * cosLat) / maxSpan).toFixed(5)),
    y: Number((offsetY + (maxLat - lat) / maxSpan).toFixed(5)),
  });

  // Square Web Mercator worldBounds centered on GPX with marginMeters padding
  const rawMinMX = lonToMercX(minLon);
  const rawMaxMX = lonToMercX(maxLon);
  const rawMinMY = latToMercY(maxLat); // North = smaller mercY
  const rawMaxMY = latToMercY(minLat);
  const centerMX = (rawMinMX + rawMaxMX) * 0.5;
  const centerMY = (rawMinMY + rawMaxMY) * 0.5;
  const padMerc = marginMeters / (40075016.686 * cosLat);
  const halfSpanMerc = Math.max(rawMaxMX - rawMinMX, rawMaxMY - rawMinMY) * 0.5 + padMerc;

  const worldBounds = {
    minMercX: centerMX - halfSpanMerc,
    maxMercX: centerMX + halfSpanMerc,
    minMercY: centerMY - halfSpanMerc,
    maxMercY: centerMY + halfSpanMerc,
    minLat: Number(mercYToLat(centerMY + halfSpanMerc).toFixed(6)),
    maxLat: Number(mercYToLat(centerMY - halfSpanMerc).toFixed(6)),
    minLon: Number(mercXToLon(centerMX - halfSpanMerc).toFixed(6)),
    maxLon: Number(mercXToLon(centerMX + halfSpanMerc).toFixed(6)),
  };

  const projectWorld = (lat, lon) => ({
    mapU: Number(((lonToMercX(lon) - worldBounds.minMercX) / (worldBounds.maxMercX - worldBounds.minMercX)).toFixed(6)),
    mapV: Number(((latToMercY(lat) - worldBounds.minMercY) / (worldBounds.maxMercY - worldBounds.minMercY)).toFixed(6)),
  });

  const points = trkpts.map((pt, i) => {
    const p = project(pt.lat, pt.lon);
    const pw = projectWorld(pt.lat, pt.lon);
    return {
      x: p.x,
      y: p.y,
      mapU: pw.mapU,
      mapV: pw.mapV,
      lat: Number(pt.lat.toFixed(6)),
      lon: Number(pt.lon.toFixed(6)),
      ele: Math.round(pt.ele),
      distM: Math.round(cumDist[i]),
      frac: Number((cumDist[i] / totalDistM).toFixed(5)),
    };
  });

  const stops = wpts
    .map((w) => {
      let bestIdx = 0;
      let bestD = Infinity;
      for (let i = 0; i < trkpts.length; i++) {
        const d = haversineMeters(w, trkpts[i]);
        if (d < bestD) {
          bestD = d;
          bestIdx = i;
        }
      }
      const p = project(w.lat, w.lon);
      const pw = projectWorld(w.lat, w.lon);
      return {
        name: w.name,
        ele: Math.round(w.ele),
        x: p.x,
        y: p.y,
        mapU: pw.mapU,
        mapV: pw.mapV,
        lat: Number(w.lat.toFixed(6)),
        lon: Number(w.lon.toFixed(6)),
        distM: Math.round(cumDist[bestIdx]),
        frac: Number((cumDist[bestIdx] / totalDistM).toFixed(5)),
        trackIdx: bestIdx,
        isWater: /air/i.test(w.name),
        isSummit: /puncak/i.test(w.name),
      };
    })
    .sort((a, b) => a.distM - b.distM);

  return {
    totalDistM: Math.round(totalDistM),
    elevGainM: Math.round(elevGain),
    minEle: Math.round(minEle),
    maxEle: Math.round(maxEle),
    worldBounds,
    points,
    stops,
  };
}

function buildMerbabuJson() {
  const gpxPath = path.join(APP_DIR, 'assets', 'gpx', 'MERBABU VIA SUWANTING.gpx');
  const parsed = parseGpx(gpxPath, 2200);
  const firstPt = parsed.points[0];

  const orderedStops = [
    {
      name: 'Basecamp Suwanting',
      shortLabel: 'Basecamp',
      ele: firstPt.ele,
      x: firstPt.x,
      y: firstPt.y,
      mapU: firstPt.mapU,
      mapV: firstPt.mapV,
      lat: firstPt.lat,
      lon: firstPt.lon,
      distM: 0,
      frac: 0,
      trackIdx: 0,
      isBasecamp: true,
      isWater: false,
      isSummit: false,
    },
    ...parsed.stops.map((s) => ({
      ...s,
      shortLabel:
        s.name === 'Puncak Triangulasi'
          ? 'Puncak (3.142 m)'
          : s.name === 'Pos Mata Air'
          ? 'Sumber Air'
          : s.name,
      isBasecamp: false,
    })),
  ];

  return {
    id: 'merbabu_suwanting',
    mountainName: 'Gunung Merbabu',
    routeName: 'Via Suwanting',
    distanceKm: 5.04,
    elevGainM: 1650,
    maxElevationM: 3142,
    basecampElevationM: firstPt.ele,
    worldBounds: parsed.worldBounds,
    pointCount: parsed.points.length,
    points: parsed.points,
    stops: orderedStops,
  };
}

function computeBinaiyaEstimate({ paceFactor, loadSpeedMult, waterMult }) {
  const distM = 18050;
  const gainM = 3281;
  const distKm = distM / 1000;
  const grade = Math.min(0.6, Math.max(0, gainM / distM));
  const naismithHours = distKm / 5.0 + gainM / 600.0;
  const toblerSpeed = 6.0 * Math.exp(-3.5 * Math.abs(grade + 0.05));
  const toblerHours = distKm / toblerSpeed;
  const baseAscentHours = naismithHours * 0.5 + toblerHours * 0.5;
  const effFactor = paceFactor * loadSpeedMult;
  const ascentMovingSec = Math.round((baseAscentHours / effFactor) * 3600);
  const breakMins = Math.min(180, Math.max(5, Math.round((ascentMovingSec / 3600) * 10)));
  const ascentTotalMin = Math.round(ascentMovingSec / 60 + breakMins);
  const descentRatio = Math.min(
    0.85,
    Math.max(0.55, (0.62 + Math.min(0.35, grade) * 0.3) / Math.min(1.0, Math.max(0.8, loadSpeedMult)))
  );
  const descentMin = Math.round((ascentMovingSec * descentRatio) / 60);
  const activeHours = (ascentTotalMin + descentMin) / 60;
  const waterLiters =
    Math.round((activeHours * 0.55 * waterMult + (gainM / 1000) * 0.3) * 2) / 2;

  return {
    ascentTotalMin,
    descentMin,
    summitEtaMin: 360 + ascentTotalMin,
    waterLiters,
  };
}

function buildBinaiyaJson() {
  const gpxPath = path.join(APP_DIR, 'assets', 'gpx', 'BINAIYA VIA PILIANA.gpx');
  const parsed = parseGpx(gpxPath, 1500);
  const firstPt = parsed.points[0];

  const fast = computeBinaiyaEstimate({ paceFactor: 1.25, loadSpeedMult: 1.0, waterMult: 1.0 });
  const slow = computeBinaiyaEstimate({ paceFactor: 0.78, loadSpeedMult: 0.76, waterMult: 1.16 });

  const pickByName = (name) => parsed.stops.find((s) => s.name === name);
  const keyStops = [
    { name: 'Basecamp Piliana', ele: firstPt.ele, frac: 0 },
    pickByName('Pos 1'),
    pickByName('Pos 3'),
    pickByName('Pos 5'),
    pickByName('Puncak Siale'),
  ].filter(Boolean);

  return {
    id: 'binaiya_piliana',
    mountainName: 'Gunung Binaiya',
    routeName: 'Via Piliana',
    distanceKm: 18.0,
    maxElevationM: 3030,
    basecampElevationM: 450,
    elevGainM: 3281,
    totalPosCount: 10,
    curated: {
      status: 'open',
      statusLabel: 'Jalur Buka',
      difficulty: 'Mahir',
      guidePolicy: 'Opsional',
      ticketType: 'Online',
      bookingLabel: 'Booking Online Taman Nasional',
      htmEstimate: 'Rp 25.000',
      htmNote: 'Estimasi, dapat berubah sewaktu-waktu',
      requirements: ['KTP', 'Surat Sehat', 'Booking Online'],
    },
    weather: {
      summitTempC: 9,
      basecampTempC: 24,
      rainChancePct: 35,
      windKmh: 22,
      conditionLabel: 'Berawan lembap di puncak',
    },
    estimates: {
      startClockMin: 360,
      fastLight: {
        pace: 'Cepat',
        load: 'Ringan (< 8 kg)',
        ...fast,
        fitsSunset: true,
        posEtas: keyStops.map((s) => ({
          name: s.name,
          ele: s.ele,
          etaMin: Math.round(360 + fast.ascentTotalMin * s.frac),
        })),
      },
      slowHeavy: {
        pace: 'Santai',
        load: 'Berat (> 14 kg)',
        ...slow,
        fitsSunset: false,
        posEtas: keyStops.map((s) => ({
          name: s.name,
          ele: s.ele,
          etaMin: Math.round(360 + slow.ascentTotalMin * s.frac),
        })),
      },
    },
  };
}

function readMapboxTokenSilent() {
  const envPath = path.join(APP_DIR, '.env');
  if (!fs.existsSync(envPath)) return '';
  const lines = fs.readFileSync(envPath, 'utf8').split(/\r?\n/);
  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    if (line.startsWith('MAPBOX_ACCESS_TOKEN=')) {
      return line.slice('MAPBOX_ACCESS_TOKEN='.length).trim().replace(/^['"]|['"]$/g, '');
    }
  }
  return '';
}

function readPngDimensions(buf) {
  if (buf.length < 24 || buf[0] !== 0x89 || buf[1] !== 0x50) return null;
  return {
    width: buf.readUInt32BE(16),
    height: buf.readUInt32BE(20),
  };
}

async function bakeMerbabuMapbox(worldBounds) {
  const demOutPath = path.join(ASSETS_OUT, 'data', 'merbabu_dem_grid.json');
  const satOutPath = path.join(ASSETS_OUT, 'data', 'merbabu_sat.jpg');
  const token = readMapboxTokenSilent();

  if (!token || !token.startsWith('pk.')) {
    fs.writeFileSync(demOutPath, JSON.stringify({ hasMapbox: false }), 'utf8');
    return { hasMapbox: false, reason: 'missing_token' };
  }

  const zoom = 13;
  const n = 1 << zoom;
  const txMin = Math.floor(worldBounds.minMercX * n);
  const txMax = Math.floor(worldBounds.maxMercX * n);
  const tyMin = Math.floor(worldBounds.minMercY * n);
  const tyMax = Math.floor(worldBounds.maxMercY * n);
  const cols = txMax - txMin + 1;
  const rows = tyMax - tyMin + 1;

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'hiqeo-mbx-'));
  try {
    const satPaths = [];
    const demPaths = [];
    let tileSize = 512;

    for (let ry = 0; ry < rows; ry++) {
      for (let cx = 0; cx < cols; cx++) {
        const tx = txMin + cx;
        const ty = tyMin + ry;

        const demUrl = `https://api.mapbox.com/v4/mapbox.terrain-rgb/${zoom}/${tx}/${ty}@2x.pngraw?access_token=${token}`;
        const satUrl = `https://api.mapbox.com/v4/mapbox.satellite/${zoom}/${tx}/${ty}@2x.jpg90?access_token=${token}`;

        const demRes = await fetch(demUrl);
        if (!demRes.ok) {
          throw new Error(`Terrain tile HTTP ${demRes.status}`);
        }
        const demBuf = Buffer.from(await demRes.arrayBuffer());
        const dims = readPngDimensions(demBuf);
        if (dims && dims.width > 0) tileSize = dims.width;

        const demTileFile = path.join(tmpDir, `dem_${ry}_${cx}.png`);
        fs.writeFileSync(demTileFile, demBuf);
        demPaths.push({ ry, cx, file: demTileFile });

        const satRes = await fetch(satUrl);
        if (!satRes.ok) {
          throw new Error(`Satellite tile HTTP ${satRes.status}`);
        }
        const satBuf = Buffer.from(await satRes.arrayBuffer());
        const satTileFile = path.join(tmpDir, `sat_${ry}_${cx}.jpg`);
        fs.writeFileSync(satTileFile, satBuf);
        satPaths.push({ ry, cx, file: satTileFile });
      }
    }

    const totalPxW = cols * tileSize;
    const totalPxH = rows * tileSize;
    const cropX = Math.max(0, Math.round((worldBounds.minMercX * n - txMin) * tileSize));
    const cropY = Math.max(0, Math.round((worldBounds.minMercY * n - tyMin) * tileSize));
    const rawCropSize = Math.round((worldBounds.maxMercX - worldBounds.minMercX) * n * tileSize);
    const cropSize = Math.min(rawCropSize, totalPxW - cropX, totalPxH - cropY);

    const buildXstackArgs = (tiles, filterTail, outTargetArgs) => {
      const inputs = [];
      const layouts = [];
      for (const item of tiles) {
        inputs.push('-i', item.file);
        layouts.push(`${item.cx * tileSize}_${item.ry * tileSize}`);
      }
      const inTags = tiles.map((_, i) => `[${i}:v]`).join('');
      const filterComplex = `${inTags}xstack=inputs=${tiles.length}:layout=${layouts.join('|')},${filterTail}`;
      return ['-y', '-hide_banner', '-loglevel', 'error', ...inputs, '-filter_complex', filterComplex, ...outTargetArgs];
    };

    // 1. Stitch + crop satellite imagery (1024x1024 JPEG)
    execFileSync(
      'ffmpeg',
      buildXstackArgs(
        satPaths,
        `crop=${cropSize}:${cropSize}:${cropX}:${cropY},scale=1024:1024:flags=lanczos`,
        ['-q:v', '3', satOutPath]
      ),
      { stdio: 'pipe' }
    );

    // 2. Stitch + crop Terrain-RGB (129x129 RGB24 raw stream -> meters JSON)
    const gridSize = 129;
    const rawRgb = execFileSync(
      'ffmpeg',
      buildXstackArgs(
        demPaths,
        `crop=${cropSize}:${cropSize}:${cropX}:${cropY},scale=${gridSize}:${gridSize}:flags=bilinear`,
        ['-f', 'rawvideo', '-pix_fmt', 'rgb24', 'pipe:1']
      ),
      { maxBuffer: 8 * 1024 * 1024 }
    );

    if (rawRgb.length !== gridSize * gridSize * 3) {
      throw new Error(`Unexpected DEM RGB byte count: ${rawRgb.length}`);
    }

    const elevations = new Array(gridSize * gridSize);
    let minEle = Infinity;
    let maxEle = -Infinity;
    for (let i = 0; i < gridSize * gridSize; i++) {
      const r = rawRgb[i * 3];
      const g = rawRgb[i * 3 + 1];
      const b = rawRgb[i * 3 + 2];
      let ele = -10000 + (r * 65536 + g * 256 + b) * 0.1;
      if (!Number.isFinite(ele)) ele = 1200;
      ele = Math.max(500, Math.min(3500, Math.round(ele * 10) / 10));
      elevations[i] = ele;
      if (ele < minEle) minEle = ele;
      if (ele > maxEle) maxEle = ele;
    }

    fs.writeFileSync(
      demOutPath,
      JSON.stringify({
        hasMapbox: true,
        size: gridSize,
        tileCount: cols * rows,
        minEle: Math.round(minEle),
        maxEle: Math.round(maxEle),
        elevations,
      }),
      'utf8'
    );

    return {
      hasMapbox: true,
      tileCount: cols * rows,
      minEle: Math.round(minEle),
      maxEle: Math.round(maxEle),
    };
  } catch (err) {
    fs.writeFileSync(demOutPath, JSON.stringify({ hasMapbox: false }), 'utf8');
    return { hasMapbox: false, reason: String(err?.message || 'mapbox_fetch_failed') };
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

function syncCompetitionAssets() {
  const srcFootageDir = path.join(PITCH_DIR, 'assets', 'footage');
  const dstFootageDir = path.join(ASSETS_OUT, 'footage');
  const dstFramesDir = path.join(dstFootageDir, 'peta_3d_frames');
  ensureDir(srcFootageDir);
  ensureDir(dstFootageDir);

  for (const existing of fs.readdirSync(dstFootageDir)) {
    fs.rmSync(path.join(dstFootageDir, existing), { recursive: true, force: true });
  }
  ensureDir(dstFramesDir);

  const manifest = {
    trackingRef: '',
    footage2d: '',
    footageSat: '',
    fitur3Cuaca: '',
    fitur3Estimasi: '',
    fitur3Info: '',
    demoAlur: '',
    peta3dVideoCfr: '',
    peta3dFrames: {
      dir: 'assets/footage/peta_3d_frames',
      count: 0,
      fps: 24,
      srcStartSec: 2.6,
    },
    logos: {
      likmFest: '',
      ukmLikm: '',
    },
    actor: {
      intro: '',
      outro: '',
    },
  };

  // Resize real 1080x2400 PNG captures cleanly to 720x1600 (exact 9:20 ratio)
  const pngTargets = [
    { src: 'fitur1_tracking_ref.png', dst: 'fitur1_tracking_ref.png', key: 'trackingRef' },
    { src: 'fitur2_peta_2d_topografi.png', dst: 'fitur2_peta_2d_topografi.png', key: 'footage2d' },
    { src: 'fitur2_peta_satelit.png', dst: 'fitur2_peta_satelit.png', key: 'footageSat' },
  ];

  for (const item of pngTargets) {
    const srcPath = path.join(srcFootageDir, item.src);
    if (!fs.existsSync(srcPath)) continue;
    const dstPath = path.join(dstFootageDir, item.dst);
    execFileSync(
      'ffmpeg',
      ['-y', '-hide_banner', '-loglevel', 'error', '-i', srcPath, '-vf', 'scale=720:1600:flags=lanczos', dstPath],
      { stdio: 'pipe' }
    );
    manifest[item.key] = `assets/footage/${item.dst}`;
  }

  // Copy real Fitur 3 card captures cleanly preserving native sharp dimensions
  const fitur3Cards = [
    { src: 'fitur3_cuaca.png', key: 'fitur3Cuaca' },
    { src: 'fitur3_estimasi.png', key: 'fitur3Estimasi' },
    { src: 'fitur3_info.png', key: 'fitur3Info' },
  ];
  for (const card of fitur3Cards) {
    const srcPath = path.join(srcFootageDir, card.src);
    if (!fs.existsSync(srcPath)) continue;
    copyFileClean(srcPath, path.join(dstFootageDir, card.src));
    manifest[card.key] = `assets/footage/${card.src}`;
  }

  const demoSrc = path.join(srcFootageDir, 'fitur_demo_alur.mp4');
  if (fs.existsSync(demoSrc)) {
    manifest.demoAlur = '../assets/footage/fitur_demo_alur.mp4';
  }

  // Normalize VFR HEVC screen recording into deterministic 24fps 540x1200 JPEGs + backup CFR MP4
  const src3d = path.join(srcFootageDir, 'fitur2_peta_3d.mp4');
  if (fs.existsSync(src3d)) {
    const framesPattern = path.join(dstFramesDir, 'f_%04d.jpg');
    execFileSync(
      'ffmpeg',
      [
        '-y',
        '-hide_banner',
        '-loglevel',
        'error',
        '-ss',
        '2.60',
        '-t',
        '6.20',
        '-i',
        src3d,
        '-vf',
        'fps=24,scale=540:1200:flags=lanczos',
        '-q:v',
        '2',
        framesPattern,
      ],
      { stdio: 'pipe' }
    );

    const frameFiles = fs.readdirSync(dstFramesDir).filter((f) => /^f_\d+\.jpg$/i.test(f));
    manifest.peta3dFrames.count = frameFiles.length;

    const cfrOut = path.join(dstFootageDir, 'fitur2_peta_3d_cfr30.mp4');
    execFileSync(
      'ffmpeg',
      [
        '-y',
        '-hide_banner',
        '-loglevel',
        'error',
        '-i',
        src3d,
        '-c:v',
        'libx264',
        '-g',
        '1',
        '-crf',
        '18',
        '-pix_fmt',
        'yuv420p',
        '-r',
        '30',
        '-an',
        cfrOut,
      ],
      { stdio: 'pipe' }
    );
    manifest.peta3dVideoCfr = 'assets/footage/fitur2_peta_3d_cfr30.mp4';
  }

  // Copy optional logos & actor files if present
  const srcLogos = path.join(PITCH_DIR, 'assets', 'logos');
  const dstLogos = path.join(ASSETS_OUT, 'logos');
  ensureDir(srcLogos);
  ensureDir(dstLogos);
  for (const name of fs.readdirSync(srcLogos)) {
    if (name.toLowerCase() === 'readme.md' || name.startsWith('.')) continue;
    const p = path.join(srcLogos, name);
    if (!fs.statSync(p).isFile()) continue;
    copyFileClean(p, path.join(dstLogos, name));
    if (/likm_fest/i.test(name)) manifest.logos.likmFest = `assets/logos/${name}`;
    if (/ukm_likm/i.test(name)) manifest.logos.ukmLikm = `assets/logos/${name}`;
  }

  const srcActor = path.join(PITCH_DIR, 'assets', 'actor');
  ensureDir(srcActor);
  for (const name of fs.readdirSync(srcActor)) {
    if (name.toLowerCase() === 'readme.md' || name.startsWith('.')) continue;
    if (/intro/i.test(name)) manifest.actor.intro = `../assets/actor/${name}`;
    if (/outro/i.test(name)) manifest.actor.outro = `../assets/actor/${name}`;
  }

  return manifest;
}

async function main() {
  refreshWindowsPath();
  ensureDir(PROJECT_DIR);
  ensureDir(ASSETS_OUT);

  // 1. Brand logo (READ-ONLY copy)
  copyFileClean(
    path.join(APP_DIR, 'assets', 'brand', 'hiqeo_logo_foreground.png'),
    path.join(ASSETS_OUT, 'brand', 'hiqeo_logo_foreground.png')
  );

  // 2. Fonts (READ-ONLY copy)
  for (const fontFile of [
    'PlusJakartaSans-Regular.ttf',
    'PlusJakartaSans-Medium.ttf',
    'PlusJakartaSans-Bold.ttf',
    'PlusJakartaSans-ExtraBold.ttf',
  ]) {
    copyFileClean(
      path.join(APP_DIR, 'assets', 'fonts', fontFile),
      path.join(ASSETS_OUT, 'fonts', fontFile)
    );
  }

  // 3. Vendored Three.js ESM files
  copyFileClean(
    path.join(PITCH_DIR, 'node_modules', 'three', 'build', 'three.module.js'),
    path.join(ASSETS_OUT, 'vendor', 'three', 'three.module.js')
  );
  copyFileClean(
    path.join(PITCH_DIR, 'node_modules', 'three', 'build', 'three.core.js'),
    path.join(ASSETS_OUT, 'vendor', 'three', 'three.core.js')
  );

  // 4. GPX normalized JSON data
  const merbabu = buildMerbabuJson();
  const binaiya = buildBinaiyaJson();
  ensureDir(path.join(ASSETS_OUT, 'data'));
  fs.writeFileSync(path.join(ASSETS_OUT, 'data', 'merbabu_suwanting.json'), JSON.stringify(merbabu, null, 2), 'utf8');
  fs.writeFileSync(path.join(ASSETS_OUT, 'data', 'binaiya_piliana.json'), JSON.stringify(binaiya, null, 2), 'utf8');

  // 5. Offline Mapbox DEM + Satellite bake (strictly in-memory token, never printed)
  const mapboxResult = await bakeMerbabuMapbox(merbabu.worldBounds);

  // 6. Real app captures & competition placeholder manifest
  const footageManifest = syncCompetitionAssets();
  fs.writeFileSync(
    path.join(ASSETS_OUT, 'data', 'footage_manifest.json'),
    JSON.stringify(footageManifest, null, 2),
    'utf8'
  );

  console.log('Prepared Hiqeo portrait pitch assets:');
  console.log(`  Merbabu Suwanting: ${merbabu.points.length} trackpoints, ${merbabu.stops.length} stops`);
  console.log(`  Mapbox bake: hasMapbox=${mapboxResult.hasMapbox}` + (mapboxResult.hasMapbox ? ` (tiles=${mapboxResult.tileCount}, ele=${mapboxResult.minEle}..${mapboxResult.maxEle}m)` : ` (${mapboxResult.reason})`));
  console.log(`  Real captures: tracking=${Boolean(footageManifest.trackingRef)}, 2d=${Boolean(footageManifest.footage2d)}, sat=${Boolean(footageManifest.footageSat)}, 3d_frames=${footageManifest.peta3dFrames.count}, f3=(${Boolean(footageManifest.fitur3Cuaca)},${Boolean(footageManifest.fitur3Estimasi)},${Boolean(footageManifest.fitur3Info)}), demoAlur=${Boolean(footageManifest.demoAlur)}`);
}

main();
