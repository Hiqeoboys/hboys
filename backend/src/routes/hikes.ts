import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { cacheDelPrefix, cacheGetJson, cacheSetJson, enqueueJob } from '../redis/client.js';
import {
  computeHikeLeaderboardEligibility,
  hasFullPlusSocial,
  isActivePlus,
  verifyRouteTrackForLeaderboard,
} from '../utils/plus.js';
import {
  getSessionDistanceErrorMessage,
  isValidSessionDistance,
  MIN_HIKING_DISTANCE_EXCLUSIVE_M,
  SESSION_DISTANCE_TOO_SHORT_CODE,
} from '../utils/sessionDistance.js';
import { officialSql } from '../utils/visibility.js';
import type { AppDeps } from './deps.js';
import { FREE_STRAVA_IMPORT_LIMIT } from './strava.js';

const isoDatetimeSchema = z
  .string()
  .min(8)
  .max(64)
  .refine((v) => Number.isFinite(Date.parse(v)), {
    message: 'Format timestamp ISO tidak valid.',
  });

const ALL_LEADERBOARD_CACHE_KEYS = [
  'leaderboard:mountains:all',
  'leaderboard:mountains:yearly',
  'leaderboard:mountains:monthly',
  'leaderboard:mountains:weekly',
  'leaderboard:distance:all',
  'leaderboard:distance:yearly',
  'leaderboard:distance:monthly',
  'leaderboard:distance:weekly',
  'leaderboard:elevation:all',
  'leaderboard:elevation:yearly',
  'leaderboard:elevation:monthly',
  'leaderboard:elevation:weekly',
];

const hikeSessionSchema = z
  .object({
    id: z.string().min(1).max(128),
    local_uuid: z.string().max(128).nullable().optional(),
    mountain_id: z.string().max(120).nullable().optional(),
    mountain_name: z.string().max(160).nullable().optional(),
    trail_id: z.string().max(120).nullable().optional(),
    trail_name: z.string().max(160).nullable().optional(),
    activity_type: z.enum(['hiking', 'jogging']).default('hiking'),
    source: z.enum(['hiqeo', 'strava']).default('hiqeo'),
    distance_m: z.number().finite().min(0).max(250_000),
    moving_seconds: z.number().int().min(60).max(604_800),
    elevation_gain_m: z.number().finite().min(0).max(15_000).default(0),
    elevation_loss_m: z.number().finite().min(0).max(15_000).default(0),
    max_elevation_m: z.number().finite().min(0).max(8_850).default(0),
    calories: z.number().finite().min(0).max(50_000).nullable().optional(),
    steps: z.number().int().min(0).max(500_000).nullable().optional(),
    avg_pace_sec_per_km: z.number().finite().min(0).nullable().optional(),
    reached_summit: z.boolean().default(false),
    trail_distance_m: z.number().finite().min(0).max(250_000).nullable().optional(),
    start_distance_m: z.number().finite().min(0).max(250_000).nullable().optional(),
    summit_distance_m: z.number().finite().min(0).max(250_000).nullable().optional(),
    route_points: z.array(z.unknown()).max(10000).optional(),
    route_polyline_b64: z.string().max(512_000).nullable().optional(),
    started_at: isoDatetimeSchema,
    ended_at: isoDatetimeSchema,
  })
  .strict();

export async function registerHikeRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get(
    '/v1/hikes',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const res = await deps.db.query(
        `SELECT id, user_id, mountain_id, mountain_name, trail_id, trail_name,
                activity_type, coalesce(source, 'hiqeo') AS source, local_uuid,
                distance_m, moving_seconds,
                elevation_gain_m, elevation_loss_m, max_elevation_m, calories,
                steps, avg_pace_sec_per_km, reached_summit, trail_distance_m,
                start_distance_m, summit_distance_m, start_tolerance_m,
                summit_tolerance_m, leaderboard_eligible, route_polyline_b64,
                started_at, ended_at, created_at
         FROM public.hike_sessions
         WHERE user_id = $1
         ORDER BY started_at DESC
         LIMIT 200`,
        [request.authUser!.id],
      );
      return { items: res.rows };
    },
  );

  app.post(
    '/v1/hikes/sync',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const payload = z
        .union([
          z.object({ sessions: z.array(hikeSessionSchema).min(1).max(10) }).strict(),
          hikeSessionSchema,
        ])
        .safeParse(request.body);
      if (!payload.success) {
        return reply.code(400).send({
          code: 'INVALID_HIKE_PAYLOAD',
          message: 'Data aktivitas tidak valid atau durasi di bawah 60 detik.',
        });
      }

      const list = 'sessions' in payload.data ? payload.data.sessions : [payload.data];
      const nowMs = Date.now();
      for (const s of list) {
        if (!isValidSessionDistance(s.activity_type, s.distance_m)) {
          return reply.code(400).send({
            code: SESSION_DISTANCE_TOO_SHORT_CODE,
            message: getSessionDistanceErrorMessage(s.activity_type),
          });
        }
        const startedMs = Date.parse(s.started_at);
        const endedMs = Date.parse(s.ended_at);
        if (
          !Number.isFinite(startedMs) ||
          !Number.isFinite(endedMs) ||
          endedMs < startedMs ||
          endedMs > nowMs + 10 * 60_000 ||
          (endedMs - startedMs) / 1000 < s.moving_seconds * 0.9
        ) {
          return reply.code(400).send({
            code: 'INVALID_HIKE_TIMESTAMPS',
            message: 'Rentang waktu mulai dan selesai aktivitas tidak valid.',
          });
        }
        const maxAvgSpeedMps = s.activity_type === 'hiking' ? 4.5 : 7.0;
        if (s.moving_seconds > 0 && s.distance_m / s.moving_seconds > maxAvgSpeedMps) {
          const avgSpeedMps = Number((s.distance_m / s.moving_seconds).toFixed(2));
          await deps.securityMonitor.recordDomainAnomaly({
            eventType: 'gps_speed_anomaly',
            severity: avgSpeedMps > maxAvgSpeedMps * 2 ? 'critical' : 'high',
            riskScore: avgSpeedMps > maxAvgSpeedMps * 2 ? 90 : 78,
            ip: request.trustedIp ?? request.ip,
            userId: request.authUser!.id,
            endpoint: '/v1/hikes/sync',
            userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
            summary: `Kecepatan GPS rata-rata mustahil (${avgSpeedMps} m/s vs batas ${maxAvgSpeedMps} m/s) pada sesi ${s.activity_type} (${s.id}).`,
            metadata: {
              session_id: s.id,
              activity_type: s.activity_type,
              distance_m: s.distance_m,
              moving_seconds: s.moving_seconds,
              avg_speed_mps: avgSpeedMps,
              max_allowed_mps: maxAvgSpeedMps,
            },
          });
          return reply.code(400).send({
            code: 'HIKE_SESSION_SPEED_UNREALISTIC',
            message: 'Kecepatan rata-rata melebihi batas wajar pendakian/jogging.',
          });
        }
        if (
          s.activity_type === 'hiking' &&
          s.moving_seconds >= 300 &&
          s.elevation_gain_m / (s.moving_seconds / 3600) > 2500
        ) {
          const ascentRateMph = Math.round(s.elevation_gain_m / (s.moving_seconds / 3600));
          await deps.securityMonitor.recordDomainAnomaly({
            eventType: 'gps_speed_anomaly',
            severity: 'high',
            riskScore: 80,
            ip: request.trustedIp ?? request.ip,
            userId: request.authUser!.id,
            endpoint: '/v1/hikes/sync',
            userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
            summary: `Laju kenaikan elevasi mustahil (${ascentRateMph} m/jam vs batas 2500 m/jam) pada sesi ${s.id}.`,
            metadata: {
              session_id: s.id,
              elevation_gain_m: s.elevation_gain_m,
              moving_seconds: s.moving_seconds,
              ascent_rate_m_per_hr: ascentRateMph,
            },
          });
          return reply.code(400).send({
            code: 'HIKE_ELEVATION_UNREALISTIC',
            message: 'Laju kenaikan elevasi melebihi batas wajar pendakian.',
          });
        }
      }

      const uid = request.authUser!.id;

      const syncOutcome = await withTransaction(deps.db, async (tx) => {
        const profileRes = await tx.query<{
          is_plus: boolean;
          plus_plan_id: string | null;
          plus_expires_at: string | Date | null;
          strava_import_count: number | null;
        }>(
          `SELECT is_plus, plus_plan_id, plus_expires_at,
                  coalesce(strava_import_count, 0)::int AS strava_import_count
           FROM public.profiles
           WHERE id = $1
           FOR UPDATE`,
          [uid],
        );
        const profile = profileRes.rows[0];
        const isUnlimitedStrava = profile ? isActivePlus(profile) : false;
        const usedStravaCount = Math.max(0, Number(profile?.strava_import_count ?? 0));

        const existingRes = await tx.query<{ id: string; local_uuid: string | null; source?: string | null }>(
          `SELECT id, local_uuid, source
           FROM public.hike_sessions
           WHERE user_id = $1
             AND (id = ANY($2::text[]) OR local_uuid = ANY($3::text[]))`,
          [uid, list.map((s) => s.id), list.map((s) => s.local_uuid ?? s.id)],
        );
        const existingById = new Set(existingRes.rows.map((r) => r.id));
        const existingSourceById = new Map<string, string>();
        const existingIdByLocalUuid = new Map<string, string>();
        for (const r of existingRes.rows) {
          if (r.source) existingSourceById.set(r.id, r.source);
          if (r.local_uuid) existingIdByLocalUuid.set(r.local_uuid, r.id);
        }
        const newUploadsCount = list.filter((s) => {
          const lu = s.local_uuid ?? s.id;
          return !existingById.has(s.id) && !existingIdByLocalUuid.has(lu);
        }).length;

        if (newUploadsCount > 0) {
          const dailyRes = await tx.query<{ cnt: number }>(
            `SELECT count(*)::int AS cnt FROM public.hike_sessions
             WHERE user_id = $1 AND created_at >= now() - interval '24 hours'`,
            [uid],
          );
          const dailyCount = dailyRes.rows[0]?.cnt ?? 0;
          if (dailyCount + newUploadsCount > 15) {
            return {
              rateLimited: true as const,
              stravaLimitReached: false as const,
              synced: [],
              invalidateLeaderboard: false,
              queuedJobs: [] as Array<{ hikeSessionId: string }>,
            };
          }
        }

        const pendingNewStravaKeys = new Set<string>();
        for (const s of list) {
          const lu = s.local_uuid ?? s.id;
          const existingTargetId = existingIdByLocalUuid.get(lu) ?? s.id;
          const isExisting = existingById.has(existingTargetId) || existingIdByLocalUuid.has(lu);
          if (!isExisting && s.source === 'strava') {
            const existingImport = await tx.query<{ hike_session_id: string | null }>(
              `SELECT hike_session_id FROM public.strava_imports
               WHERE user_id = $1 AND external_key = $2 LIMIT 1`,
              [uid, lu],
            );
            if (existingImport.rows.length === 0) {
              pendingNewStravaKeys.add(lu);
            }
          }
        }
        if (
          !isUnlimitedStrava &&
          pendingNewStravaKeys.size > 0 &&
          usedStravaCount + pendingNewStravaKeys.size > FREE_STRAVA_IMPORT_LIMIT
        ) {
          return {
            rateLimited: false as const,
            stravaLimitReached: true as const,
            synced: [],
            invalidateLeaderboard: false,
            queuedJobs: [] as Array<{ hikeSessionId: string }>,
          };
        }

        const synced: Array<{ id: string; leaderboard_eligible: boolean }> = [];
        const queuedJobs: Array<{ hikeSessionId: string }> = [];
        const domainAnomalies: Array<{
          eventType: 'gps_speed_anomaly' | 'leaderboard_manipulation';
          severity: 'medium' | 'high';
          riskScore: number;
          summary: string;
          metadata: Record<string, unknown>;
        }> = [];
        let invalidateLeaderboard = false;

        for (const s of list) {
          const localUuid = s.local_uuid ?? s.id;
          let targetId = existingIdByLocalUuid.get(localUuid) ?? s.id;

          if (!existingById.has(targetId)) {
            const ownerCheck = await tx.query<{ user_id: string }>(
              `SELECT user_id FROM public.hike_sessions WHERE id = $1 LIMIT 1`,
              [targetId],
            );
            if (ownerCheck.rows[0] && ownerCheck.rows[0].user_id !== uid) {
              targetId = `${targetId}_${uid.slice(0, 8)}`;
            }
          }

          const existingSource = existingSourceById.get(targetId);
          const effectiveSource =
            existingSource === 'strava' || s.source === 'strava' ? 'strava' : 'hiqeo';
          const isStrava = effectiveSource === 'strava';

          const baseEligibility = isStrava
            ? { startToleranceM: null, summitToleranceM: null, leaderboardEligible: false }
            : computeHikeLeaderboardEligibility({
                activityType: s.activity_type,
                reachedSummit: s.reached_summit,
                trailDistanceM: s.trail_distance_m,
                startDistanceM: s.start_distance_m,
                summitDistanceM: s.summit_distance_m,
                distanceM: s.distance_m,
              });

          let leaderboardEligible = baseEligibility.leaderboardEligible;
          if (leaderboardEligible) {
            const trackCheck = verifyRouteTrackForLeaderboard({
              routePoints: s.route_points,
              claimedDistanceM: s.distance_m,
              movingSeconds: s.moving_seconds,
              maxElevationM: s.max_elevation_m,
              activityType: s.activity_type,
            });
            if (!trackCheck.valid) {
              leaderboardEligible = false;
              const isTeleport = trackCheck.reason === 'TELEPORT_DETECTED';
              domainAnomalies.push({
                eventType: isTeleport ? 'gps_speed_anomaly' : 'leaderboard_manipulation',
                severity: isTeleport ? 'high' : 'medium',
                riskScore: isTeleport ? 84 : 72,
                summary: isTeleport
                  ? `Lonjakan teleportasi GPS (>15 m/s) terdeteksi pada jejak sesi ${targetId}.`
                  : `Manipulasi payload leaderboard terdeteksi (${trackCheck.reason ?? 'TRACK_MISMATCH'}) pada sesi ${targetId}.`,
                metadata: {
                  session_id: targetId,
                  reason: trackCheck.reason ?? 'UNKNOWN',
                  claimed_distance_m: s.distance_m,
                  track_distance_m: Math.round(trackCheck.trackDistanceM),
                  max_elevation_m: s.max_elevation_m,
                  mountain_name: s.mountain_name ?? null,
                },
              });
            }
          }
          if (leaderboardEligible && s.trail_id) {
            const guideRes = await tx.query<{
              distance_km: number | null;
              max_elevation_m: number | null;
            }>(
              `SELECT distance_km, max_elevation_m
               FROM public.mountain_trail_guides
               WHERE trail_id = $1
               LIMIT 1`,
              [s.trail_id],
            );
            const guide = guideRes.rows[0];
            if (guide) {
              if (
                guide.max_elevation_m != null &&
                guide.max_elevation_m > 0 &&
                s.max_elevation_m > guide.max_elevation_m + 300
              ) {
                leaderboardEligible = false;
                domainAnomalies.push({
                  eventType: 'leaderboard_manipulation',
                  severity: 'high',
                  riskScore: 76,
                  summary: `Klaim elevasi maksimum (${s.max_elevation_m}m) jauh melebihi referensi jalur ${s.trail_id} (${guide.max_elevation_m}m).`,
                  metadata: {
                    session_id: targetId,
                    trail_id: s.trail_id,
                    claimed_max_elevation_m: s.max_elevation_m,
                    guide_max_elevation_m: guide.max_elevation_m,
                  },
                });
              }
              if (
                guide.distance_km != null &&
                guide.distance_km > 0 &&
                s.trail_distance_m != null
              ) {
                const guideDistM = guide.distance_km * 1000;
                if (s.trail_distance_m < guideDistM * 0.5 || s.trail_distance_m > guideDistM * 2.0) {
                  leaderboardEligible = false;
                  domainAnomalies.push({
                    eventType: 'leaderboard_manipulation',
                    severity: 'medium',
                    riskScore: 68,
                    summary: `Klaim trail_distance_m (${s.trail_distance_m}m) menyimpang dari panjang jalur ${s.trail_id} (${Math.round(guideDistM)}m).`,
                    metadata: {
                      session_id: targetId,
                      trail_id: s.trail_id,
                      claimed_trail_distance_m: s.trail_distance_m,
                      guide_distance_m: Math.round(guideDistM),
                    },
                  });
                }
              }
            }
          }

          const eligibility = {
            ...baseEligibility,
            leaderboardEligible,
          };

          const params = [
            targetId,
            uid,
            s.mountain_id ?? null,
            s.mountain_name ?? null,
            s.trail_id ?? null,
            s.trail_name ?? null,
            s.activity_type,
            effectiveSource,
            localUuid,
            s.distance_m,
            s.moving_seconds,
            s.elevation_gain_m,
            s.elevation_loss_m,
            s.max_elevation_m,
            s.calories ?? null,
            s.steps ?? null,
            s.avg_pace_sec_per_km ?? null,
            isStrava ? false : s.reached_summit,
            isStrava ? null : (s.trail_distance_m ?? null),
            isStrava ? null : (s.start_distance_m ?? null),
            isStrava ? null : (s.summit_distance_m ?? null),
            eligibility.startToleranceM,
            eligibility.summitToleranceM,
            eligibility.leaderboardEligible,
            JSON.stringify(s.route_points ?? []),
            s.route_polyline_b64 ?? null,
            s.started_at,
            s.ended_at,
          ];

          const upsertSql = `INSERT INTO public.hike_sessions (
               id, user_id, mountain_id, mountain_name, trail_id, trail_name,
               activity_type, source, local_uuid, distance_m, moving_seconds,
               elevation_gain_m, elevation_loss_m, max_elevation_m, calories, steps,
               avg_pace_sec_per_km, reached_summit, trail_distance_m,
               start_distance_m, summit_distance_m, start_tolerance_m,
               summit_tolerance_m, leaderboard_eligible, route_points,
               route_polyline_b64, started_at, ended_at
             ) VALUES (
               $1, $2, $3, $4, $5, $6,
               $7, $8, $9, $10, $11,
               $12, $13, $14, $15, $16,
               $17, $18, $19,
               $20, $21, $22,
               $23, $24, $25::jsonb,
               $26, $27::timestamptz, $28::timestamptz
             )
             ON CONFLICT (id) DO UPDATE
               SET mountain_id = coalesce(excluded.mountain_id, public.hike_sessions.mountain_id),
                   mountain_name = coalesce(excluded.mountain_name, public.hike_sessions.mountain_name),
                   trail_id = coalesce(excluded.trail_id, public.hike_sessions.trail_id),
                   trail_name = coalesce(excluded.trail_name, public.hike_sessions.trail_name),
                   activity_type = excluded.activity_type,
                   source = CASE WHEN public.hike_sessions.source = 'strava' THEN 'strava' ELSE excluded.source END,
                   distance_m = excluded.distance_m,
                   moving_seconds = excluded.moving_seconds,
                   elevation_gain_m = excluded.elevation_gain_m,
                   elevation_loss_m = excluded.elevation_loss_m,
                   max_elevation_m = excluded.max_elevation_m,
                   calories = coalesce(excluded.calories, public.hike_sessions.calories),
                   steps = coalesce(excluded.steps, public.hike_sessions.steps),
                   avg_pace_sec_per_km = coalesce(excluded.avg_pace_sec_per_km, public.hike_sessions.avg_pace_sec_per_km),
                   reached_summit = CASE WHEN public.hike_sessions.source = 'strava' THEN false ELSE excluded.reached_summit END,
                   trail_distance_m = excluded.trail_distance_m,
                   start_distance_m = excluded.start_distance_m,
                   summit_distance_m = excluded.summit_distance_m,
                   start_tolerance_m = excluded.start_tolerance_m,
                   summit_tolerance_m = excluded.summit_tolerance_m,
                   leaderboard_eligible = CASE WHEN public.hike_sessions.source = 'strava' THEN false ELSE excluded.leaderboard_eligible END,
                   route_points = CASE WHEN jsonb_array_length(excluded.route_points) > 0 THEN excluded.route_points ELSE public.hike_sessions.route_points END,
                   route_polyline_b64 = coalesce(excluded.route_polyline_b64, public.hike_sessions.route_polyline_b64),
                   ended_at = excluded.ended_at
             WHERE public.hike_sessions.user_id = $2`;

          try {
            await tx.query(upsertSql, params);
          } catch (err) {
            const pgErr = err as { code?: string };
            if (pgErr.code === '23505') {
              const dup = await tx.query<{ id: string }>(
                `SELECT id FROM public.hike_sessions
                 WHERE user_id = $1 AND local_uuid = $2 LIMIT 1`,
                [uid, localUuid],
              );
              if (dup.rows[0]) {
                targetId = dup.rows[0].id;
                params[0] = targetId;
                await tx.query(upsertSql, params);
              } else {
                throw err;
              }
            } else {
              throw err;
            }
          }

          if (pendingNewStravaKeys.delete(localUuid)) {
            await tx.query(
              `INSERT INTO public.strava_imports (
                 user_id, hike_session_id, external_key, source_format, activity_name
               ) VALUES ($1, $2, $3, 'gpx', $4)
               ON CONFLICT (user_id, external_key) DO NOTHING`,
              [uid, targetId, localUuid, s.trail_name ?? s.mountain_name ?? 'Aktivitas Strava'],
            );
            await tx.query(
              `UPDATE public.profiles
               SET strava_import_count = coalesce(strava_import_count, 0) + 1
               WHERE id = $1`,
              [uid],
            );
          }

          synced.push({ id: targetId, leaderboard_eligible: eligibility.leaderboardEligible });
          if (!isStrava && s.activity_type === 'hiking') {
            invalidateLeaderboard = true;
          }
          if (eligibility.leaderboardEligible) {
            queuedJobs.push({ hikeSessionId: targetId });
          }
        }

        return {
          rateLimited: false as const,
          stravaLimitReached: false as const,
          synced,
          invalidateLeaderboard,
          queuedJobs,
          domainAnomalies,
        };
      });

      if (syncOutcome.rateLimited) {
        await deps.securityMonitor.recordDomainAnomaly({
          eventType: 'leaderboard_manipulation',
          severity: 'medium',
          riskScore: 65,
          ip: request.trustedIp ?? request.ip,
          userId: uid,
          endpoint: '/v1/hikes/sync',
          userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
          summary: 'Batas sinkronisasi aktivitas harian (>15 sesi/24 jam) terlampaui; indikasi farming sesi leaderboard.',
          metadata: { batch_size: list.length },
        });
        return reply.code(429).send({
          code: 'HIKE_SESSION_DAILY_LIMIT',
          message: 'Batas sinkronisasi aktivitas harian tercapai.',
        });
      }
      if (syncOutcome.stravaLimitReached) {
        return reply.code(403).send({
          code: 'STRAVA_IMPORT_LIMIT_REACHED',
          message:
            'Kuota impor Strava paket Gratis (maksimal 3x) telah habis. Tingkatkan ke Hiqeo Plus untuk impor tanpa batas.',
        });
      }

      for (const anomaly of syncOutcome.domainAnomalies ?? []) {
        await deps.securityMonitor.recordDomainAnomaly({
          eventType: anomaly.eventType,
          severity: anomaly.severity,
          riskScore: anomaly.riskScore,
          ip: request.trustedIp ?? request.ip,
          userId: uid,
          endpoint: '/v1/hikes/sync',
          userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
          summary: anomaly.summary,
          metadata: anomaly.metadata,
        });
      }

      if (syncOutcome.invalidateLeaderboard) {
        await deps.redis.del(...ALL_LEADERBOARD_CACHE_KEYS);
        await cacheDelPrefix(deps.redis, 'leaderboard:');
      }
      for (const job of syncOutcome.queuedJobs) {
        await enqueueJob(deps.redis, {
          type: 'gpx_postprocess',
          hikeSessionId: job.hikeSessionId,
          userId: uid,
        });
      }

      return { ok: true, synced: syncOutcome.synced };
    },
  );

  app.get(
    '/v1/leaderboard',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const q = z
        .object({
          category: z.enum(['mountains', 'distance', 'elevation', 'summits', 'gunung', 'jarak', 'elevasi']).default('mountains'),
          period: z.enum(['yearly', 'monthly', 'weekly', 'all', 'all_time']).default('yearly'),
        })
        .strict()
        .safeParse(request.query);

      let cat = q.success ? q.data.category : 'mountains';
      if (cat === 'summits' || cat === 'gunung') cat = 'mountains';
      if (cat === 'jarak') cat = 'distance';
      if (cat === 'elevasi') cat = 'elevation';

      const rawPeriod = q.success ? q.data.period : 'yearly';
      const period = rawPeriod === 'all_time' ? 'all' : rawPeriod;
      const cacheKey = `leaderboard:${cat}:${period}`;
      const cached = await cacheGetJson<{ entries: unknown[] }>(deps.redis, cacheKey);
      if (cached) return { ...cached, category: cat, period, cached: true };

      const sinceExpr =
        period === 'yearly'
          ? `date_trunc('year', now())`
          : period === 'monthly'
            ? `date_trunc('month', now())`
            : period === 'weekly'
              ? `date_trunc('week', now())`
              : `'-infinity'::timestamptz`;

      const orderExpr =
        cat === 'distance'
          ? 'total_distance_m DESC, mountains_count DESC, p.id ASC'
          : cat === 'elevation'
            ? 'max_elevation_m DESC, mountains_count DESC, p.id ASC'
            : 'mountains_count DESC, total_distance_m DESC, p.id ASC';

      const havingExpr =
        cat === 'distance'
          ? 'HAVING coalesce(sum(hs.distance_m), 0) > 0'
          : cat === 'elevation'
            ? 'HAVING coalesce(max(CASE WHEN coalesce(hs.max_elevation_m, 0) > 0 THEN hs.max_elevation_m ELSE hs.elevation_gain_m END), 0) > 0'
            : 'HAVING count(hs.id) > 0';

      const res = await deps.db.query<{
        user_id: string;
        username: string | null;
        display_name: string | null;
        avatar_url: string | null;
        mountains_count: string;
        total_distance_m: number;
        max_elevation_m: number;
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string | null;
        plus_expires_at: string | null;
      }>(
        `SELECT
           p.id AS user_id,
           p.username,
           coalesce(nullif(btrim(p.full_name), ''), p.username) AS display_name,
           p.avatar_url,
           count(
             DISTINCT coalesce(
               nullif(lower(btrim(hs.mountain_id)), ''),
               nullif(lower(btrim(regexp_replace(coalesce(hs.mountain_name, ''), '^(gunung|gn\\.?)[[:space:]]+', '', 'i'))), ''),
               hs.id
             )
           )::text AS mountains_count,
           coalesce(sum(hs.distance_m), 0)::double precision AS total_distance_m,
           coalesce(max(CASE WHEN coalesce(hs.max_elevation_m, 0) > 0 THEN hs.max_elevation_m ELSE hs.elevation_gain_m END), 0)::double precision AS max_elevation_m,
           ${officialSql('p')} AS is_official,
           p.is_plus,
           p.plus_plan_id,
           p.plus_expires_at::text
         FROM public.hike_sessions hs
         JOIN public.profiles p ON p.id = hs.user_id
         WHERE hs.source = 'hiqeo'
           AND hs.activity_type = 'hiking'
           AND hs.distance_m > $1
           AND hs.reached_summit = true
           AND hs.leaderboard_eligible = true
           AND coalesce(hs.ended_at, hs.started_at) >= ${sinceExpr}
           AND coalesce(p.stats_visibility, 'everyone') = 'everyone'
           AND p.is_plus = true
           AND lower(btrim(coalesce(p.plus_plan_id, ''))) IN (
             'student', 'student_annual', 'student_yearly', 'student_alam',
             'mahasiswa', 'mahasiswa_tahunan', 'pelajar', 'pelajar_tahunan',
             'plus_student', 'plus_student_annual', 'plus_student_yearly', 'hiqeo_plus_student',
             'annual', 'tahunan', 'yearly', 'plus_annual', 'plus_yearly', 'hiqeo_plus_annual',
             'lifetime', 'founding', 'founder', 'ultima', 'plus_ultima',
             'plus_founding', 'lifetime_ultima', 'hiqeo_plus_ultima', 'hiqeo_plus_lifetime'
           )
           AND (
             lower(btrim(coalesce(p.plus_plan_id, ''))) IN (
               'lifetime', 'founding', 'founder', 'ultima', 'plus_ultima',
               'plus_founding', 'lifetime_ultima', 'hiqeo_plus_ultima', 'hiqeo_plus_lifetime'
             )
             OR p.plus_expires_at IS NULL
             OR p.plus_expires_at > now()
           )
         GROUP BY p.id, p.username, p.full_name, p.avatar_url, p.is_official, p.role,
                  p.is_plus, p.plus_plan_id, p.plus_expires_at
         ${havingExpr}
         ORDER BY ${orderExpr}
         LIMIT 100`,
        [MIN_HIKING_DISTANCE_EXCLUSIVE_M],
      );

      const entries = res.rows.map((r, idx) => ({
        rank_pos: idx + 1,
        user_id: r.user_id,
        username: r.username ?? '',
        display_name: r.display_name ?? r.username ?? 'Pendaki Hiqeo',
        avatar_url: r.avatar_url,
        mountains_count: Number(r.mountains_count),
        total_distance_m: r.total_distance_m,
        max_elevation_m: r.max_elevation_m,
        is_official: r.is_official,
        has_plus_rim: hasFullPlusSocial(r),
        plus_plan_id: r.plus_plan_id,
      }));

      await cacheSetJson(deps.redis, cacheKey, { entries }, 60);
      return { entries, category: cat, period, cached: false };
    },
  );
}
