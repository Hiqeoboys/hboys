// Menyalin katalog GPX bundel Flutter ke aset native, beserta pemetaan jalur ke berkas GeoJSON.
// Jalankan ulang setiap kali generated_gpx_catalog.g.dart atau trail_geojson_registry.dart berubah:
//   node tools/sync-gpx-catalog.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const domain = join(root, '..', 'app', 'lib', 'features', 'map', 'domain');
const source = join(domain, 'generated_gpx_catalog.g.dart');
const registry = readFileSync(join(domain, 'trail_geojson_registry.dart'), 'utf8');
const geojsonByTrail = Object.fromEntries(
  [...registry.matchAll(/'([a-z0-9_]+)':\s*'assets\/geojson\/([^']+)'/g)].map((m) => [m[1], m[2]]),
);
const target = join(root, 'app', 'src', 'main', 'assets', 'catalog', 'gpx_catalog.json');

const dart = readFileSync(source, 'utf8');
const body = dart.slice(dart.indexOf('kGeneratedGpxCatalog'));
const entries = body.split('GeneratedGpxTrailEntry(').slice(1);

const str = (block, name) => {
  const match = block.match(new RegExp(`${name}: '((?:[^'\\\\]|\\\\.)*)'`));
  if (!match) throw new Error(`Field ${name} tidak ditemukan`);
  return match[1].replace(/\\'/g, "'");
};
const num = (block, name) => {
  const match = block.match(new RegExp(`${name}: (-?[0-9.]+)`));
  if (!match) throw new Error(`Field ${name} tidak ditemukan`);
  return Number(match[1]);
};

const trails = entries.map((block) => ({
  mountainId: str(block, 'mountainId'),
  mountainName: str(block, 'mountainName'),
  province: str(block, 'province'),
  trailId: str(block, 'trailId'),
  trailName: str(block, 'trailName'),
  gpxFilename: str(block, 'gpxAssetPath').split('/').pop(),
  geojson: geojsonByTrail[str(block, 'trailId')] ?? null,
  distanceM: num(block, 'distanceM'),
  elevationGainM: num(block, 'elevationGainM'),
  maxElevationM: num(block, 'maxElevationM'),
  south: num(block, 'south'),
  west: num(block, 'west'),
  north: num(block, 'north'),
  east: num(block, 'east'),
  previewPoints: [...block.matchAll(/LatLng\((-?[0-9.]+), (-?[0-9.]+)\)/g)].map((m) => [
    Number(m[1]),
    Number(m[2]),
  ]),
}));

const mapped = trails.filter((t) => t.geojson).length;
if (Object.keys(geojsonByTrail).length !== mapped) throw new Error('Ada GeoJSON yang tidak cocok dengan jalur katalog');
writeFileSync(target, `${JSON.stringify({ trails }, null, 1)}\n`);
console.log(`${trails.length} jalur (${mapped} ber-GeoJSON) ditulis ke ${target}`);
