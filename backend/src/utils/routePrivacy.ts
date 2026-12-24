import { createHmac } from 'node:crypto';
import { gunzipSync } from 'node:zlib';
import { haversineDistanceM } from './plus.js';

export type RoutePoint = [lat: number, lon: number, ele: number | null];

const MAX_ROUTE_JSON_BYTES = 5 * 1024 * 1024;

function toRoutePoint(item: unknown): RoutePoint | null {
  const o = (item ?? {}) as Record<string, unknown>;
  const [lat, lon, ele] = Array.isArray(item)
    ? item
    : [o.lat, o.lon, o.altitudeM ?? o.ele ?? o.altitude_m ?? o.alt];
  if (typeof lat !== 'number' || typeof lon !== 'number') return null;
  if (!(Math.abs(lat) <= 90) || !(Math.abs(lon) <= 180)) return null;
  if (Math.abs(lat) < 0.0001 && Math.abs(lon) < 0.0001) return null;
  return [lat, lon, typeof ele === 'number' && Number.isFinite(ele) ? ele : null];
}

function toRoutePoints(raw: unknown): RoutePoint[] {
  return Array.isArray(raw) ? raw.map(toRoutePoint).filter((p) => p !== null) : [];
}

/** Aplikasi mengirim gzip berisi `[[lat, lon, ele]]`; impor Strava menyimpan JSON polos `[{lat, lon}]`. */
function decodePolyline(b64: string | null): RoutePoint[] {
  if (!b64) return [];
  try {
    const bytes = Buffer.from(b64, 'base64');
    const gzipped = bytes[0] === 0x1f && bytes[1] === 0x8b;
    const json = gzipped ? gunzipSync(bytes, { maxOutputLength: MAX_ROUTE_JSON_BYTES }) : bytes;
    return toRoutePoints(JSON.parse(json.toString('utf8')));
  } catch {
    return [];
  }
}

/** Dari dua kolom rute dipakai yang titiknya lebih banyak; bila sama, `route_points` karena membawa ketinggian. */
export function readRoute(routePoints: unknown, polylineB64: string | null): RoutePoint[] {
  const points = toRoutePoints(routePoints);
  const polyline = decodePolyline(polylineB64);
  return polyline.length > points.length ? polyline : points;
}

/** 300 sampai 600 m, tetap untuk satu sesi, dan tidak bisa dihitung tanpa rahasia server. */
export function privacyRadiusM(secret: string, sessionId: string): number {
  const digest = createHmac('sha256', secret).update(`route-privacy:${sessionId}`).digest();
  return 300 + (digest.readUInt32BE(0) / 2 ** 32) * 300;
}

/**
 * Membuang semua titik di dalam `radiusM` dari awal dan akhir rute, juga saat rute melewatinya lagi di tengah jalan.
 * Hanya potongan terpanjang yang dikembalikan supaya tidak ada garis lurus yang menyambung lubangnya.
 */
export function trimRouteForPrivacy(points: RoutePoint[], radiusM: number): RoutePoint[] {
  if (points.length < 2) return [];
  const ends = [points[0], points[points.length - 1]];
  let longest: RoutePoint[] = [];
  let run: RoutePoint[] = [];
  for (const p of points) {
    if (ends.some((e) => haversineDistanceM(e[0], e[1], p[0], p[1]) <= radiusM)) {
      run = [];
      continue;
    }
    run.push(p);
    if (run.length > longest.length) longest = run;
  }
  return longest.length >= 2 ? longest : [];
}
