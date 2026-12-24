import { isValidSessionDistance } from './sessionDistance.js';

export interface PlusProfileLike {
  is_plus: boolean | null | undefined;
  plus_plan_id: string | null | undefined;
  plus_expires_at: string | Date | null | undefined;
}

export const LIFETIME_PLANS = new Set([
  'lifetime',
  'founding',
  'founder',
  'ultima',
  'plus_ultima',
  'plus_founding',
  'lifetime_ultima',
  'hiqeo_plus_ultima',
  'hiqeo_plus_lifetime',
]);

export const LEADERBOARD_AND_SOCIAL_PLANS = new Set([
  'student',
  'student_annual',
  'student_yearly',
  'student_alam',
  'mahasiswa',
  'mahasiswa_tahunan',
  'pelajar',
  'pelajar_tahunan',
  'plus_student',
  'plus_student_annual',
  'plus_student_yearly',
  'hiqeo_plus_student',
  'annual',
  'tahunan',
  'yearly',
  'plus_annual',
  'plus_yearly',
  'hiqeo_plus_annual',
  ...LIFETIME_PLANS,
]);

export const LIFETIME_PLAN_LIST = [...LIFETIME_PLANS];
export const LEADERBOARD_PLAN_LIST = [...LEADERBOARD_AND_SOCIAL_PLANS];

const KNOWN_ALL_PLUS_PLANS = new Set([
  ...LEADERBOARD_AND_SOCIAL_PLANS,
  'starter',
  'trip_pass_3d',
  'plus_starter',
  'single',
  'single_hike',
  'one_time',
  'ticket',
  '1x',
  'alam_monthly',
  'monthly',
  'monthly_starter',
]);

export const MAX_JEJAK_CAPTION_WORDS = 300;
export const USERNAME_REGEX = /^[a-z0-9_.]{3,20}$/;

export function normalizePlanId(planId: string | null | undefined): string {
  const clean = (planId ?? '').trim().toLowerCase();
  return clean || 'free';
}

export function isLifetimePlan(planId: string | null | undefined): boolean {
  return LIFETIME_PLANS.has(normalizePlanId(planId));
}

export function isActivePlus(profile: PlusProfileLike, now = new Date()): boolean {
  if (!profile.is_plus) return false;
  const plan = normalizePlanId(profile.plus_plan_id);
  if (plan === 'free') return false;
  if (!KNOWN_ALL_PLUS_PLANS.has(plan)) return false;

  // Akun Ultima / Lifetime tidak pernah kedaluwarsa meski kolom expires sempat terisi.
  if (LIFETIME_PLANS.has(plan)) {
    return true;
  }

  if (!profile.plus_expires_at) {
    return true;
  }
  const expiresMs =
    profile.plus_expires_at instanceof Date
      ? profile.plus_expires_at.getTime()
      : Date.parse(profile.plus_expires_at);
  return Number.isFinite(expiresMs) && expiresMs > now.getTime();
}

export function hasFullPlusSocial(profile: PlusProfileLike, now = new Date()): boolean {
  if (!isActivePlus(profile, now)) return false;
  return LEADERBOARD_AND_SOCIAL_PLANS.has(normalizePlanId(profile.plus_plan_id));
}

export function isLeaderboardPlusEligible(profile: PlusProfileLike, now = new Date()): boolean {
  return hasFullPlusSocial(profile, now);
}

export interface HikeEligibilityInput {
  activityType: string;
  reachedSummit: boolean;
  trailDistanceM: number | null | undefined;
  startDistanceM: number | null | undefined;
  summitDistanceM: number | null | undefined;
  distanceM: number;
}

export interface HikeEligibilityOutput {
  startToleranceM: number | null;
  summitToleranceM: number | null;
  leaderboardEligible: boolean;
}

export function clamp(val: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, val));
}

export function computeHikeLeaderboardEligibility(
  input: HikeEligibilityInput,
): HikeEligibilityOutput {
  const trailDist = input.trailDistanceM;
  if (
    input.activityType !== 'hiking' ||
    trailDist == null ||
    !Number.isFinite(trailDist) ||
    trailDist <= 0
  ) {
    return {
      startToleranceM: null,
      summitToleranceM: null,
      leaderboardEligible: false,
    };
  }

  const startToleranceM = clamp(trailDist * 0.12, 150, 1000);
  const summitToleranceM = clamp(trailDist * 0.08, 100, 350);
  const minDistanceM = Math.max(250, trailDist * 0.4);

  const eligible =
    input.reachedSummit === true &&
    input.startDistanceM != null &&
    Number.isFinite(input.startDistanceM) &&
    input.startDistanceM >= 0 &&
    input.startDistanceM <= startToleranceM &&
    input.summitDistanceM != null &&
    Number.isFinite(input.summitDistanceM) &&
    input.summitDistanceM >= 0 &&
    input.summitDistanceM <= summitToleranceM &&
    Number.isFinite(input.distanceM) &&
    isValidSessionDistance(input.activityType, input.distanceM) &&
    input.distanceM >= minDistanceM;

  return {
    startToleranceM,
    summitToleranceM,
    leaderboardEligible: eligible,
  };
}

export function haversineDistanceM(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const earthRadiusM = 6_371_008.8;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return earthRadiusM * 2 * Math.asin(Math.min(1, Math.sqrt(a)));
}

export interface RouteTrackVerificationInput {
  routePoints?: unknown[];
  claimedDistanceM: number;
  movingSeconds: number;
  maxElevationM: number;
  activityType: 'hiking' | 'jogging';
}

export interface RouteTrackVerificationResult {
  valid: boolean;
  trackDistanceM: number;
  reason?: string;
}

export function verifyRouteTrackForLeaderboard(
  input: RouteTrackVerificationInput,
): RouteTrackVerificationResult {
  const raw = input.routePoints;
  if (!Array.isArray(raw) || raw.length < 2) {
    return { valid: false, trackDistanceM: 0, reason: 'MISSING_ROUTE_POINTS' };
  }

  const parsed: Array<{ lat: number; lon: number; alt: number | null; tsMs: number | null }> = [];
  for (const item of raw) {
    let lat: unknown;
    let lon: unknown;
    let alt: unknown = null;
    let tsMs: number | null = null;

    if (Array.isArray(item) && item.length >= 2) {
      lat = item[0];
      lon = item[1];
      if (item.length >= 3) alt = item[2];
    } else if (item && typeof item === 'object') {
      const obj = item as Record<string, unknown>;
      lat = obj.lat;
      lon = obj.lon;
      alt = obj.altitudeM ?? obj.ele ?? obj.altitude_m ?? null;
      const rawTs = obj.timestampUtc ?? obj.timestamp_utc ?? obj.timestamp;
      if (typeof rawTs === 'string') {
        const ms = Date.parse(rawTs);
        if (Number.isFinite(ms)) tsMs = ms;
      }
    } else {
      continue;
    }

    if (
      typeof lat !== 'number' ||
      typeof lon !== 'number' ||
      !Number.isFinite(lat) ||
      !Number.isFinite(lon) ||
      lat < -90 ||
      lat > 90 ||
      lon < -180 ||
      lon > 180 ||
      (Math.abs(lat) < 0.0001 && Math.abs(lon) < 0.0001)
    ) {
      continue;
    }

    const parsedAlt = typeof alt === 'number' && Number.isFinite(alt) ? alt : null;
    parsed.push({ lat, lon, alt: parsedAlt, tsMs });
  }

  if (parsed.length < 2) {
    return { valid: false, trackDistanceM: 0, reason: 'INSUFFICIENT_ROUTE_POINTS' };
  }

  let trackDistanceM = 0;
  let maxTrackAlt: number | null = null;
  let altSamples = 0;

  for (let i = 0; i < parsed.length; i++) {
    const pt = parsed[i];
    if (pt.alt != null) {
      altSamples++;
      if (maxTrackAlt === null || pt.alt > maxTrackAlt) {
        maxTrackAlt = pt.alt;
      }
    }
    if (i > 0) {
      const prev = parsed[i - 1];
      const segM = haversineDistanceM(prev.lat, prev.lon, pt.lat, pt.lon);
      trackDistanceM += segM;
      if (prev.tsMs != null && pt.tsMs != null && pt.tsMs > prev.tsMs) {
        const dtSec = (pt.tsMs - prev.tsMs) / 1000;
        if (segM > 150 && segM / dtSec > 15.0) {
          return { valid: false, trackDistanceM, reason: 'TELEPORT_DETECTED' };
        }
      }
    }
  }

  if (trackDistanceM < input.claimedDistanceM * 0.45) {
    return { valid: false, trackDistanceM, reason: 'TRACK_DISTANCE_UNDER_CLAIMED' };
  }
  if (trackDistanceM > Math.max(input.claimedDistanceM * 2.5, input.claimedDistanceM + 1000)) {
    return { valid: false, trackDistanceM, reason: 'TRACK_DISTANCE_OVER_CLAIMED' };
  }
  if (altSamples >= 2 && maxTrackAlt != null && input.maxElevationM > maxTrackAlt + 500) {
    return { valid: false, trackDistanceM, reason: 'ELEVATION_MISMATCH' };
  }

  return { valid: true, trackDistanceM };
}

export function countWords(text: string): number {
  const trimmed = text.trim();
  if (!trimmed) return 0;
  return trimmed.split(/\s+/).length;
}

export function normalizeUsername(raw: string): string {
  const map: Record<string, string> = {
    '0': 'o',
    '1': 'i',
    '3': 'e',
    '4': 'a',
    '5': 's',
    '7': 't',
    '8': 'b',
    '9': 'g',
    '@': 'a',
    '$': 's',
  };
  let out = raw.toLowerCase();
  out = out.replace(/[01345789@$]/g, (ch) => map[ch] ?? ch);
  out = out.replace(/[^a-z0-9]+/g, '');
  out = out.replace(/(.)\1{2,}/g, '$1$1');
  return out;
}
