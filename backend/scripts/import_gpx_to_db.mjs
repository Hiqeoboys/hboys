import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { basename, join, resolve } from 'node:path';
import { gunzipSync } from 'node:zlib';
import pg from 'pg';

const { Pool } = pg;

function slugifyToken(raw) {
  return raw
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .replace(/_+/g, '_');
}

function toTitleCase(raw) {
  const cleaned = raw.trim().replace(/\s+/g, ' ');
  if (!cleaned) return '';
  return cleaned
    .split(' ')
    .map((part) => {
      if (part === '-') return '-';
      const clean = part.toLowerCase();
      if (!clean) return '';
      return clean[0].toUpperCase() + clean.slice(1);
    })
    .filter(Boolean)
    .join(' ');
}

function parseGpxFilename(fileName) {
  let base = basename(fileName).trim();
  if (base.toLowerCase().endsWith('.gz')) base = base.slice(0, -3);
  const dotIdx = base.lastIndexOf('.');
  if (dotIdx > 0) base = base.slice(0, dotIdx);

  let normalized = base
    .replace(/[_\u2014\u2013]+/g, ' ')
    .replace(/\s+-\s+/g, ' __DASH__ ')
    .replace(/-/g, ' ')
    .replace(/__DASH__/g, '-')
    .replace(/\s+/g, ' ')
    .trim();

  const viaMatch = /\s+via\s+/i.exec(normalized);
  let rawMountain = normalized;
  let rawTrail = '';
  if (viaMatch && viaMatch.index >= 0) {
    rawMountain = normalized.slice(0, viaMatch.index).trim();
    rawTrail = normalized.slice(viaMatch.index + viaMatch[0].length).trim();
  }

  rawMountain = rawMountain.replace(/^(?:gunung|gn\.?|mt\.?)\s+/i, '').trim();
  rawTrail = rawTrail.replace(/^(?:via|jalur)\s+/i, '').trim();

  const safeMountain = rawMountain || 'gunung';
  const safeTrail = rawTrail || 'utama';
  const mountainId = slugifyToken(safeMountain) || 'gunung';
  const trailSlug = slugifyToken(safeTrail) || 'utama';
  const trailId = `${mountainId}_${trailSlug}`;
  const mountainTitle = toTitleCase(safeMountain);
  const mountainName = /^gunung\s+/i.test(mountainTitle)
    ? mountainTitle
    : `Gunung ${mountainTitle}`;
  const trailTitle = toTitleCase(safeTrail);
  const routeName = /^via\s+/i.test(trailTitle) ? trailTitle : `Via ${trailTitle}`;

  return {
    trailId,
    mountainId,
    mountainName,
    routeName,
    gpxFilename: basename(fileName),
  };
}

function haversineMeters(lat1, lon1, lat2, lon2) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const r = 6371008.8;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return r * 2 * Math.asin(Math.min(1, Math.sqrt(a)));
}

function parseGpxStats(xml) {
  const wptNames = [];
  const wptRe = /<wpt\b[^>]*>([\s\S]*?)<\/wpt>/gi;
  let m;
  while ((m = wptRe.exec(xml)) !== null) {
    const nameMatch = /<name[^>]*>([\s\S]*?)<\/name>/i.exec(m[1]);
    if (nameMatch) {
      const cleanName = nameMatch[1].replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1').trim();
      if (cleanName && !wptNames.includes(cleanName)) wptNames.push(cleanName);
    }
  }

  const pts = [];
  const ptRe = /<(?:trkpt|rtept)\b([^>]*)>([\s\S]*?)<\/(?:trkpt|rtept)>/gi;
  while ((m = ptRe.exec(xml)) !== null) {
    const attrs = m[1];
    const body = m[2];
    const latM = /\blat=["']([^"']+)["']/i.exec(attrs);
    const lonM = /\blon=["']([^"']+)["']/i.exec(attrs);
    if (!latM || !lonM) continue;
    const lat = Number(latM[1]);
    const lon = Number(lonM[1]);
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) continue;
    const eleM = /<ele[^>]*>([^<]+)<\/ele>/i.exec(body);
    const ele = eleM ? Number(eleM[1].trim()) : null;
    pts.push({ lat, lon, ele: ele != null && Number.isFinite(ele) ? ele : null });

    const rptRe = /<gpxx:rpt\b([^>]*)\/?>/gi;
    let rm;
    while ((rm = rptRe.exec(body)) !== null) {
      const rLatM = /\blat=["']([^"']+)["']/i.exec(rm[1]);
      const rLonM = /\blon=["']([^"']+)["']/i.exec(rm[1]);
      if (!rLatM || !rLonM) continue;
      const rLat = Number(rLatM[1]);
      const rLon = Number(rLonM[1]);
      if (Number.isFinite(rLat) && Number.isFinite(rLon)) {
        pts.push({ lat: rLat, lon: rLon, ele: null });
      }
    }
  }

  let distM = 0;
  let maxEle = 0;
  let gainM = 0;
  let lastEle = null;
  for (let i = 0; i < pts.length; i++) {
    if (i > 0) {
      distM += haversineMeters(pts[i - 1].lat, pts[i - 1].lon, pts[i].lat, pts[i].lon);
    }
    const ele = pts[i].ele;
    if (ele != null) {
      if (ele > maxEle) maxEle = ele;
      if (lastEle != null && ele - lastEle > 2.5) {
        gainM += ele - lastEle;
      }
      lastEle = ele;
    }
  }

  const distKm = Math.round((distM / 1000) * 100) / 100;
  const ascentMin = Math.max(30, Math.min(1440, Math.round((Math.max(0.1, distKm) / 5 + gainM / 600) * 60)));
  const descentMin = Math.max(20, Math.min(1200, Math.round(ascentMin * 0.65)));

  return {
    distanceKm: distKm,
    maxElevationM: Math.round(maxEle),
    elevationGainM: Math.round(gainM),
    estimatedAscentMinutes: ascentMin,
    estimatedDescentMinutes: descentMin,
    waypointNames: wptNames,
  };
}

async function main() {
  const targetArg = process.argv[2] ?? '../data_pipeline/gpx';
  const dir = resolve(targetArg);
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    console.error('DATABASE_URL environment variable is required.');
    process.exit(1);
  }

  const files = readdirSync(dir)
    .filter((f) => {
      const lower = f.toLowerCase();
      return (lower.endsWith('.gpx') || lower.endsWith('.gpx.gz')) && statSync(join(dir, f)).isFile();
    })
    .sort();

  if (files.length === 0) {
    console.error(`No .gpx/.gpx.gz files found in ${dir}`);
    process.exit(1);
  }

  const pool = new Pool({ connectionString: databaseUrl });
  let imported = 0;

  try {
    for (const fileName of files) {
      const rawBuf = readFileSync(join(dir, fileName));
      const isGzip = (rawBuf.length >= 2 && rawBuf[0] === 0x1f && rawBuf[1] === 0x8b) || fileName.toLowerCase().endsWith('.gz');
      const gpxContent = (isGzip ? gunzipSync(rawBuf) : rawBuf).toString('utf8');
      const gpxBytes = Buffer.byteLength(gpxContent, 'utf8');
      const checksum = createHash('sha256').update(gpxContent, 'utf8').digest('hex');

      const meta = parseGpxFilename(fileName);
      const stats = parseGpxStats(gpxContent);

      await pool.query(
        `INSERT INTO public.mountain_trail_guides (
           trail_id, mountain_name, route_name, gpx_filename,
           distance_km, max_elevation_m, elevation_gain_m,
           estimated_ascent_minutes, estimated_descent_minutes,
           waypoint_names, gpx_synced_at
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10::jsonb, now())
         ON CONFLICT (trail_id) DO UPDATE
           SET mountain_name = excluded.mountain_name,
               route_name = excluded.route_name,
               gpx_filename = excluded.gpx_filename,
               distance_km = excluded.distance_km,
               max_elevation_m = excluded.max_elevation_m,
               elevation_gain_m = excluded.elevation_gain_m,
               estimated_ascent_minutes = excluded.estimated_ascent_minutes,
               estimated_descent_minutes = excluded.estimated_descent_minutes,
               waypoint_names = excluded.waypoint_names,
               gpx_synced_at = now()`,
        [
          meta.trailId,
          meta.mountainName,
          meta.routeName,
          meta.gpxFilename,
          stats.distanceKm,
          stats.maxElevationM,
          stats.elevationGainM,
          stats.estimatedAscentMinutes,
          stats.estimatedDescentMinutes,
          JSON.stringify(stats.waypointNames),
        ],
      );

      await pool.query(
        `INSERT INTO public.trail_gpx_files (
           trail_id, mountain_id, gpx_filename, gpx_content,
           gpx_version, gpx_checksum, gpx_size_bytes, updated_at
         ) VALUES ($1, $2, $3, $4, 1, $5, $6, now())
         ON CONFLICT (trail_id) DO UPDATE
           SET mountain_id = excluded.mountain_id,
               gpx_filename = excluded.gpx_filename,
               gpx_content = excluded.gpx_content,
               gpx_version = CASE
                 WHEN public.trail_gpx_files.gpx_checksum <> excluded.gpx_checksum
                   THEN public.trail_gpx_files.gpx_version + 1
                 ELSE public.trail_gpx_files.gpx_version
               END,
               gpx_checksum = excluded.gpx_checksum,
               gpx_size_bytes = excluded.gpx_size_bytes,
               updated_at = now()`,
        [meta.trailId, meta.mountainId, meta.gpxFilename, gpxContent, checksum, gpxBytes],
      );

      imported++;
      console.log(`[gpx-import] ${imported}/${files.length}: ${meta.trailId} (${gpxBytes} bytes, sha256:${checksum.slice(0, 12)})`);
    }
  } finally {
    await pool.end();
  }

  console.log(`[gpx-import] Done. Imported ${imported} GPX trail(s).`);
}

main().catch((err) => {
  console.error('[gpx-import] Fatal:', err);
  process.exit(1);
});
