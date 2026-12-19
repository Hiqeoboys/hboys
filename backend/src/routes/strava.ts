import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import { isActivePlus, type PlusProfileLike } from '../utils/plus.js';
import {
  getSessionDistanceErrorMessage,
  isValidSessionDistance,
  SESSION_DISTANCE_TOO_SHORT_CODE,
} from '../utils/sessionDistance.js';
import type { AppDeps } from './deps.js';

export const FREE_STRAVA_IMPORT_LIMIT = 3;

const isoDatetimeSchema = z
  .string()
  .min(8)
  .max(64)
  .refine((v) => Number.isFinite(Date.parse(v)), {
    message: 'Format timestamp ISO tidak valid.',
  });

const stravaImportSchema = z
  .object({
    id: z.string().min(1).max(128).optional(),
    local_uuid: z.string().max(128).nullable().optional(),
    external_key: z.string().min(3).max(200),
    source_format: z.enum(['gpx', 'tcx', 'fit', 'oauth']).default('gpx'),
    activity_type: z.enum(['hiking', 'jogging']).default('hiking'),
    mountain_name: z.string().max(160).nullable().optional(),
    trail_name: z.string().max(160).nullable().optional(),
    distance_m: z.number().finite().min(0),
    moving_seconds: z.number().int().min(1),
    elevation_gain_m: z.number().finite().min(0).default(0),
    elevation_loss_m: z.number().finite().min(0).default(0),
    max_elevation_m: z.number().finite().min(0).default(0),
    calories: z.number().finite().min(0).nullable().optional(),
    avg_pace_sec_per_km: z.number().finite().min(0).nullable().optional(),
    route_points: z.array(z.unknown()).max(10000).optional(),
    route_polyline_b64: z.string().max(512_000).nullable().optional(),
    started_at: isoDatetimeSchema,
    ended_at: isoDatetimeSchema,
  })
  .strict();

interface ProfileQuotaRow extends PlusProfileLike {
  [key: string]: unknown;
  strava_import_count: number | null;
}

interface StravaTokenRow {
  [key: string]: unknown;
  user_id: string;
  athlete_id: number | string | null;
  athlete_name: string | null;
  access_token: string;
  refresh_token: string;
  expires_at: string | Date;
}

function buildQuotaSnapshot(profile: ProfileQuotaRow | undefined) {
  const isUnlimited = profile ? isActivePlus(profile) : false;
  const usedCount = Math.max(0, Number(profile?.strava_import_count ?? 0));
  return {
    isUnlimited,
    usedCount,
    limit: isUnlimited ? null : FREE_STRAVA_IMPORT_LIMIT,
    remaining: isUnlimited ? null : Math.max(0, FREE_STRAVA_IMPORT_LIMIT - usedCount),
  };
}

function isOauthConfigured(deps: AppDeps): boolean {
  return Boolean(deps.env.STRAVA_CLIENT_ID && deps.env.STRAVA_CLIENT_SECRET);
}

async function signOauthState(
  userId: string,
  secret: string,
  redis: RedisLike,
): Promise<string> {
  const jti = randomBytes(16).toString('hex');
  const exp = Math.floor(Date.now() / 1000) + 600;
  await redis.set(`strava:oauth:state:${jti}`, userId, 'EX', 600);
  const payload = Buffer.from(JSON.stringify({ uid: userId, jti, exp }), 'utf8').toString(
    'base64url',
  );
  const sig = createHmac('sha256', `strava-oauth-state:${secret}`)
    .update(payload)
    .digest('base64url');
  return `${payload}.${sig}`;
}

async function verifyAndConsumeOauthState(
  state: string,
  secret: string,
  redis: RedisLike,
): Promise<string | null> {
  const parts = state.split('.');
  if (parts.length !== 2) return null;
  const [payload, sig] = parts;
  const expectedSig = createHmac('sha256', `strava-oauth-state:${secret}`)
    .update(payload)
    .digest('base64url');
  const a = Buffer.from(sig);
  const b = Buffer.from(expectedSig);
  if (a.length !== b.length || !timingSafeEqual(a, b)) return null;
  try {
    const parsed = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8')) as {
      uid?: string;
      jti?: string;
      exp?: number;
    };
    if (!parsed.uid || !parsed.jti || typeof parsed.exp !== 'number') return null;
    if (parsed.exp < Math.floor(Date.now() / 1000)) return null;
    const key = `strava:oauth:state:${parsed.jti}`;
    const storedUid = await redis.get(key);
    if (!storedUid || storedUid !== parsed.uid) return null;
    const deleted = await redis.del(key);
    if (deleted !== 1) return null;
    return parsed.uid;
  } catch {
    return null;
  }
}

function mapStravaSportToActivityType(sportType: string | undefined): 'hiking' | 'jogging' {
  const s = (sportType ?? '').trim().toLowerCase();
  if (s === 'run' || s === 'trailrun' || s === 'virtualrun' || s === 'walk') {
    return 'jogging';
  }
  return 'hiking';
}

function encodePolylinePointsToB64(latlng: Array<[number, number]>): string | null {
  if (latlng.length === 0) return null;
  const simplified = latlng.map(([lat, lon]) => ({ lat, lon }));
  return Buffer.from(JSON.stringify(simplified), 'utf8').toString('base64');
}

async function getValidStravaAccessToken(deps: AppDeps, userId: string): Promise<string | null> {
  const res = await deps.db.query<StravaTokenRow>(
    `SELECT user_id, athlete_id, athlete_name, access_token, refresh_token, expires_at
     FROM public.strava_oauth_tokens
     WHERE user_id = $1`,
    [userId],
  );
  const tokenRow = res.rows[0];
  if (!tokenRow) return null;

  const expiresMs =
    tokenRow.expires_at instanceof Date
      ? tokenRow.expires_at.getTime()
      : Date.parse(String(tokenRow.expires_at));
  if (Number.isFinite(expiresMs) && expiresMs > Date.now() + 60_000) {
    return tokenRow.access_token;
  }

  if (!isOauthConfigured(deps)) return null;
  const refreshResp = await fetch('https://www.strava.com/oauth/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      client_id: deps.env.STRAVA_CLIENT_ID,
      client_secret: deps.env.STRAVA_CLIENT_SECRET,
      grant_type: 'refresh_token',
      refresh_token: tokenRow.refresh_token,
    }),
  });
  if (!refreshResp.ok) return null;
  const refreshed = (await refreshResp.json()) as {
    access_token?: string;
    refresh_token?: string;
    expires_at?: number;
  };
  if (!refreshed.access_token || !refreshed.refresh_token || !refreshed.expires_at) {
    return null;
  }

  const nextExpires = new Date(refreshed.expires_at * 1000).toISOString();
  await deps.db.query(
    `UPDATE public.strava_oauth_tokens
     SET access_token = $2, refresh_token = $3, expires_at = $4::timestamptz, updated_at = now()
     WHERE user_id = $1`,
    [userId, refreshed.access_token, refreshed.refresh_token, nextExpires],
  );
  return refreshed.access_token;
}

export async function registerStravaRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get(
    '/v1/strava/status',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const profileRes = await deps.db.query<ProfileQuotaRow>(
        `SELECT is_plus, plus_plan_id, plus_expires_at,
                coalesce(strava_import_count, 0)::int AS strava_import_count
         FROM public.profiles
         WHERE id = $1`,
        [uid],
      );
      const tokenRes = await deps.db.query<{ athlete_name: string | null }>(
        `SELECT athlete_name FROM public.strava_oauth_tokens WHERE user_id = $1`,
        [uid],
      );
      const quota = buildQuotaSnapshot(profileRes.rows[0]);
      const oauthToken = tokenRes.rows[0];
      return {
        ...quota,
        oauthConfigured: isOauthConfigured(deps),
        oauthConnected: Boolean(oauthToken),
        athleteName: oauthToken?.athlete_name ?? null,
      };
    },
  );

  app.post(
    '/v1/strava/import',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const parsed = stravaImportSchema.safeParse(request.body);
      if (!parsed.success) {
        return reply.code(400).send({
          code: 'INVALID_STRAVA_PAYLOAD',
          message: 'Format aktivitas Strava tidak valid atau kosong.',
        });
      }

      const body = parsed.data;
      if (!isValidSessionDistance(body.activity_type, body.distance_m)) {
        return reply.code(400).send({
          code: SESSION_DISTANCE_TOO_SHORT_CODE,
          message: getSessionDistanceErrorMessage(body.activity_type),
        });
      }
      const uid = request.authUser!.id;
      const requestedId = body.id?.trim();
      const generatedId = `strava_${Date.now()}_${uid.slice(0, 8)}`;
      const localUuid = body.local_uuid ?? body.external_key;
      const activityTitle = body.trail_name ?? body.mountain_name ?? 'Aktivitas Strava';

      const outcome = await withTransaction(deps.db, async (tx) => {
        const profileRes = await tx.query<ProfileQuotaRow>(
          `SELECT is_plus, plus_plan_id, plus_expires_at,
                  coalesce(strava_import_count, 0)::int AS strava_import_count
           FROM public.profiles
           WHERE id = $1
           FOR UPDATE`,
          [uid],
        );
        const profile = profileRes.rows[0];
        const quota = buildQuotaSnapshot(profile);

        let sessionId = requestedId || generatedId;
        if (requestedId) {
          const existingSession = await tx.query<{ user_id: string; source: string }>(
            `SELECT user_id, source FROM public.hike_sessions WHERE id = $1 LIMIT 1`,
            [requestedId],
          );
          const conflictRow = existingSession.rows[0];
          if (conflictRow && (conflictRow.user_id !== uid || conflictRow.source !== 'strava')) {
            sessionId = generatedId;
          }
        }

        const existingImport = await tx.query<{ hike_session_id: string | null }>(
          `SELECT hike_session_id
           FROM public.strava_imports
           WHERE user_id = $1 AND external_key = $2
           LIMIT 1`,
          [uid, body.external_key],
        );
        if (existingImport.rows.length > 0) {
          return {
            status: 'duplicate' as const,
            sessionId: existingImport.rows[0]?.hike_session_id ?? sessionId,
            quota,
          };
        }

        if (!quota.isUnlimited && quota.usedCount >= FREE_STRAVA_IMPORT_LIMIT) {
          return {
            status: 'limit_reached' as const,
            quota,
          };
        }

        await tx.query(
          `INSERT INTO public.hike_sessions (
             id, user_id, mountain_id, mountain_name, trail_id, trail_name,
             activity_type, local_uuid, distance_m, moving_seconds,
             elevation_gain_m, elevation_loss_m, max_elevation_m, calories, steps,
             avg_pace_sec_per_km, reached_summit, trail_distance_m,
             start_distance_m, summit_distance_m, start_tolerance_m,
             summit_tolerance_m, leaderboard_eligible, source, route_points,
             route_polyline_b64, started_at, ended_at
           ) VALUES (
             $1, $2, null, $3, null, $4,
             $5, $6, $7, $8,
             $9, $10, $11, $12, null,
             $13, false, null,
             null, null, null,
             null, false, 'strava', $14::jsonb,
             $15, $16::timestamptz, $17::timestamptz
           )
           ON CONFLICT (id) DO UPDATE
             SET mountain_name = excluded.mountain_name,
                 trail_name = excluded.trail_name,
                 activity_type = excluded.activity_type,
                 distance_m = excluded.distance_m,
                 moving_seconds = excluded.moving_seconds,
                 elevation_gain_m = excluded.elevation_gain_m,
                 elevation_loss_m = excluded.elevation_loss_m,
                 max_elevation_m = excluded.max_elevation_m,
                 calories = excluded.calories,
                 avg_pace_sec_per_km = excluded.avg_pace_sec_per_km,
                 reached_summit = false,
                 leaderboard_eligible = false,
                 source = 'strava',
                 route_points = excluded.route_points,
                 route_polyline_b64 = excluded.route_polyline_b64,
                 ended_at = excluded.ended_at
           WHERE public.hike_sessions.user_id = $2
             AND public.hike_sessions.source = 'strava'`,
          [
            sessionId,
            uid,
            body.mountain_name ?? null,
            activityTitle,
            body.activity_type,
            localUuid,
            body.distance_m,
            body.moving_seconds,
            body.elevation_gain_m,
            body.elevation_loss_m,
            body.max_elevation_m,
            body.calories ?? null,
            body.avg_pace_sec_per_km ?? null,
            JSON.stringify(body.route_points ?? []),
            body.route_polyline_b64 ?? null,
            body.started_at,
            body.ended_at,
          ],
        );

        await tx.query(
          `INSERT INTO public.strava_imports (
             user_id, hike_session_id, external_key, source_format, activity_name
           ) VALUES ($1, $2, $3, $4, $5)
           ON CONFLICT (user_id, external_key) DO NOTHING`,
          [uid, sessionId, body.external_key, body.source_format, activityTitle],
        );

        await tx.query(
          `UPDATE public.profiles
           SET strava_import_count = coalesce(strava_import_count, 0) + 1
           WHERE id = $1`,
          [uid],
        );

        const nextUsed = quota.usedCount + 1;
        return {
          status: 'imported' as const,
          sessionId,
          quota: {
            isUnlimited: quota.isUnlimited,
            usedCount: nextUsed,
            limit: quota.isUnlimited ? null : FREE_STRAVA_IMPORT_LIMIT,
            remaining: quota.isUnlimited
              ? null
              : Math.max(0, FREE_STRAVA_IMPORT_LIMIT - nextUsed),
          },
        };
      });

      if (outcome.status === 'limit_reached') {
        return reply.code(403).send({
          code: 'STRAVA_IMPORT_LIMIT_REACHED',
          message:
            'Kuota impor Strava paket Gratis (maksimal 3x) telah habis. Tingkatkan ke Hiqeo Plus untuk impor tanpa batas.',
          ...outcome.quota,
        });
      }

      if (outcome.status === 'duplicate') {
        return reply.code(200).send({
          ok: true,
          duplicate: true,
          id: outcome.sessionId,
          ...outcome.quota,
        });
      }

      return reply.code(201).send({
        ok: true,
        duplicate: false,
        id: outcome.sessionId,
        ...outcome.quota,
      });
    },
  );

  app.get(
    '/v1/strava/oauth/start',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      if (!isOauthConfigured(deps)) {
        return reply.code(503).send({
          code: 'STRAVA_OAUTH_NOT_CONFIGURED',
          message:
            'Koneksi Strava OAuth di server belum dikonfigurasi. Kamu tetap bisa mengimpor file .gpx, .tcx, atau .fit dari Strava sekarang.',
        });
      }
      const redirectUri =
        deps.env.STRAVA_REDIRECT_URI ||
        `https://${deps.env.API_DOMAIN}/v1/strava/oauth/callback`;
      const state = await signOauthState(
        request.authUser!.id,
        deps.env.JWT_REFRESH_SECRET,
        deps.redis,
      );
      const url = new URL('https://www.strava.com/oauth/authorize');
      url.searchParams.set('client_id', deps.env.STRAVA_CLIENT_ID);
      url.searchParams.set('response_type', 'code');
      url.searchParams.set('redirect_uri', redirectUri);
      url.searchParams.set('approval_prompt', 'auto');
      url.searchParams.set('scope', 'read,activity:read_all');
      url.searchParams.set('state', state);
      return { authorizeUrl: url.toString() };
    },
  );

  app.get('/v1/strava/oauth/callback', async (request, reply) => {
    reply
      .header('Cache-Control', 'no-store')
      .header('Referrer-Policy', 'no-referrer');
    const q = request.query as { code?: string; state?: string; error?: string };
    if (q.error || !q.code || !q.state) {
      return reply
        .code(400)
        .type('text/html; charset=utf-8')
        .send('<html><body><h3>Koneksi Strava dibatalkan.</h3><p>Silakan kembali ke aplikasi Hiqeo.</p></body></html>');
    }

    const uid = await verifyAndConsumeOauthState(
      q.state,
      deps.env.JWT_REFRESH_SECRET,
      deps.redis,
    );
    if (!uid || !isOauthConfigured(deps)) {
      return reply
        .code(400)
        .type('text/html; charset=utf-8')
        .send('<html><body><h3>Sesi otorisasi Strava tidak valid atau kedaluwarsa.</h3></body></html>');
    }

    const tokenResp = await fetch('https://www.strava.com/oauth/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        client_id: deps.env.STRAVA_CLIENT_ID,
        client_secret: deps.env.STRAVA_CLIENT_SECRET,
        code: q.code,
        grant_type: 'authorization_code',
      }),
    });
    if (!tokenResp.ok) {
      return reply
        .code(502)
        .type('text/html; charset=utf-8')
        .send('<html><body><h3>Gagal menukar token Strava.</h3><p>Silakan coba lagi dari Hiqeo.</p></body></html>');
    }

    const data = (await tokenResp.json()) as {
      access_token?: string;
      refresh_token?: string;
      expires_at?: number;
      athlete?: { id?: number; firstname?: string; lastname?: string };
    };
    if (!data.access_token || !data.refresh_token || !data.expires_at) {
      return reply.code(502).send({ code: 'STRAVA_TOKEN_EXCHANGE_FAILED' });
    }

    const athleteName = [data.athlete?.firstname, data.athlete?.lastname]
      .filter(Boolean)
      .join(' ')
      .trim() || null;

    await deps.db.query(
      `INSERT INTO public.strava_oauth_tokens (
         user_id, athlete_id, athlete_name, access_token, refresh_token, expires_at, scope, updated_at
       ) VALUES ($1, $2, $3, $4, $5, $6::timestamptz, 'read,activity:read_all', now())
       ON CONFLICT (user_id) DO UPDATE
         SET athlete_id = excluded.athlete_id,
             athlete_name = excluded.athlete_name,
             access_token = excluded.access_token,
             refresh_token = excluded.refresh_token,
             expires_at = excluded.expires_at,
             updated_at = now()`,
      [
        uid,
        data.athlete?.id ?? null,
        athleteName,
        data.access_token,
        data.refresh_token,
        new Date(data.expires_at * 1000).toISOString(),
      ],
    );

    return reply
      .type('text/html; charset=utf-8')
      .send(
        '<html><body style="font-family:sans-serif;padding:24px;background:#080B12;color:#F5F7FA">' +
          '<h2>Akun Strava Terhubung</h2>' +
          '<p>Silakan kembali ke aplikasi Hiqeo dan muat ulang daftar aktivitas Strava.</p>' +
          '</body></html>',
      );
  });

  app.get(
    '/v1/strava/activities',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      if (!isOauthConfigured(deps)) {
        return reply.code(503).send({
          code: 'STRAVA_OAUTH_NOT_CONFIGURED',
          message: 'Koneksi Strava OAuth di server belum dikonfigurasi.',
        });
      }
      const accessToken = await getValidStravaAccessToken(deps, request.authUser!.id);
      if (!accessToken) {
        return reply.code(401).send({
          code: 'STRAVA_NOT_CONNECTED',
          message: 'Akun Strava belum terhubung atau token kedaluwarsa.',
        });
      }
      const resp = await fetch('https://www.strava.com/api/v3/athlete/activities?per_page=20', {
        headers: { Authorization: `Bearer ${accessToken}` },
      });
      if (!resp.ok) {
        return reply.code(502).send({
          code: 'STRAVA_UPSTREAM_ERROR',
          message: 'Gagal mengambil daftar aktivitas dari Strava.',
        });
      }
      const rawList = (await resp.json()) as Array<{
        id: number;
        name?: string;
        sport_type?: string;
        type?: string;
        distance?: number;
        moving_time?: number;
        total_elevation_gain?: number;
        start_date?: string;
      }>;
      const items = rawList.map((a) => ({
        activityId: String(a.id),
        externalKey: `strava_activity_${a.id}`,
        name: a.name ?? 'Aktivitas Strava',
        activityType: mapStravaSportToActivityType(a.sport_type ?? a.type),
        distanceM: Number(a.distance ?? 0),
        movingSeconds: Math.max(0, Math.round(Number(a.moving_time ?? 0))),
        elevationGainM: Math.max(0, Number(a.total_elevation_gain ?? 0)),
        startedAt: a.start_date ?? new Date().toISOString(),
      }));
      return { items };
    },
  );

  app.post(
    '/v1/strava/activities/:activityId/import',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ activityId: z.string().regex(/^\d+$/) }).strict().safeParse(request.params);
      if (!params.success) {
        return reply.code(400).send({ code: 'INVALID_STRAVA_ACTIVITY_ID' });
      }
      const uid = request.authUser!.id;
      const preExternalKey = `strava_activity_${params.data.activityId}`;
      const [preProfileRes, preDupRes] = await Promise.all([
        deps.db.query<ProfileQuotaRow>(
          `SELECT is_plus, plus_plan_id, plus_expires_at,
                  coalesce(strava_import_count, 0)::int AS strava_import_count
           FROM public.profiles
           WHERE id = $1`,
          [uid],
        ),
        deps.db.query<{ hike_session_id: string | null }>(
          `SELECT hike_session_id FROM public.strava_imports
           WHERE user_id = $1 AND external_key = $2 LIMIT 1`,
          [uid, preExternalKey],
        ),
      ]);
      const preQuota = buildQuotaSnapshot(preProfileRes.rows[0]);
      if (
        preDupRes.rows.length === 0 &&
        !preQuota.isUnlimited &&
        preQuota.usedCount >= FREE_STRAVA_IMPORT_LIMIT
      ) {
        return reply.code(403).send({
          code: 'STRAVA_IMPORT_LIMIT_REACHED',
          message:
            'Kuota impor Strava paket Gratis (maksimal 3x) telah habis. Tingkatkan ke Hiqeo Plus untuk impor tanpa batas.',
          ...preQuota,
        });
      }

      const accessToken = await getValidStravaAccessToken(deps, uid);
      if (!accessToken) {
        return reply.code(401).send({ code: 'STRAVA_NOT_CONNECTED' });
      }
      const [detailResp, streamResp] = await Promise.all([
        fetch(`https://www.strava.com/api/v3/activities/${params.data.activityId}`, {
          headers: { Authorization: `Bearer ${accessToken}` },
        }),
        fetch(
          `https://www.strava.com/api/v3/activities/${params.data.activityId}/streams?keys=latlng,altitude,time&key_by_type=true`,
          { headers: { Authorization: `Bearer ${accessToken}` } },
        ),
      ]);
      if (!detailResp.ok) {
        return reply.code(502).send({ code: 'STRAVA_ACTIVITY_FETCH_FAILED' });
      }
      const detail = (await detailResp.json()) as {
        id: number;
        name?: string;
        sport_type?: string;
        type?: string;
        distance?: number;
        moving_time?: number;
        elapsed_time?: number;
        total_elevation_gain?: number;
        elev_high?: number;
        calories?: number;
        start_date?: string;
      };
      let latlng: Array<[number, number]> = [];
      let altitude: number[] = [];
      let timeOffsets: number[] = [];
      if (streamResp.ok) {
        const streams = (await streamResp.json()) as {
          latlng?: { data?: Array<[number, number]> };
          altitude?: { data?: number[] };
          time?: { data?: number[] };
        };
        latlng = streams.latlng?.data ?? [];
        altitude = streams.altitude?.data ?? [];
        timeOffsets = streams.time?.data ?? [];
      }

      const startMs = Date.parse(detail.start_date ?? '') || Date.now();
      const movingSec = Math.max(1, Math.round(Number(detail.moving_time ?? detail.elapsed_time ?? 1)));
      const elapsedSec = Math.max(movingSec, Math.round(Number(detail.elapsed_time ?? movingSec)));
      const startedAt = new Date(startMs).toISOString();
      const endedAt = new Date(startMs + elapsedSec * 1000).toISOString();
      const distanceM = Math.max(0, Number(detail.distance ?? 0));
      const routePoints = latlng.map(([lat, lon], idx) => ({
        lat,
        lon,
        altitudeM: typeof altitude[idx] === 'number' ? altitude[idx] : null,
        timestampUtc: new Date(startMs + (timeOffsets[idx] ?? idx) * 1000).toISOString(),
      }));

      const importPayload = {
        external_key: `strava_activity_${detail.id}`,
        source_format: 'oauth' as const,
        activity_type: mapStravaSportToActivityType(detail.sport_type ?? detail.type),
        trail_name: detail.name ?? 'Aktivitas Strava',
        distance_m: distanceM,
        moving_seconds: movingSec,
        elevation_gain_m: Math.max(0, Number(detail.total_elevation_gain ?? 0)),
        elevation_loss_m: 0,
        max_elevation_m: Math.max(0, Number(detail.elev_high ?? 0)),
        calories: detail.calories ?? null,
        avg_pace_sec_per_km: distanceM >= 30 ? movingSec / (distanceM / 1000) : null,
        route_points: routePoints.slice(0, 4000),
        route_polyline_b64: encodePolylinePointsToB64(latlng.slice(0, 4000)),
        started_at: startedAt,
        ended_at: endedAt,
      };

      if (!isValidSessionDistance(importPayload.activity_type, importPayload.distance_m)) {
        return reply.code(400).send({
          code: SESSION_DISTANCE_TOO_SHORT_CODE,
          message: getSessionDistanceErrorMessage(importPayload.activity_type),
        });
      }

      const sessionId = `strava_api_${detail.id}_${uid.slice(0, 8)}`;

      const outcome = await withTransaction(deps.db, async (tx) => {
        const profileRes = await tx.query<ProfileQuotaRow>(
          `SELECT is_plus, plus_plan_id, plus_expires_at,
                  coalesce(strava_import_count, 0)::int AS strava_import_count
           FROM public.profiles
           WHERE id = $1
           FOR UPDATE`,
          [uid],
        );
        const quota = buildQuotaSnapshot(profileRes.rows[0]);
        const existingImport = await tx.query<{ hike_session_id: string | null }>(
          `SELECT hike_session_id
           FROM public.strava_imports
           WHERE user_id = $1 AND external_key = $2
           LIMIT 1`,
          [uid, importPayload.external_key],
        );
        if (existingImport.rows.length > 0) {
          return {
            status: 'duplicate' as const,
            sessionId: existingImport.rows[0]?.hike_session_id ?? sessionId,
            quota,
          };
        }
        if (!quota.isUnlimited && quota.usedCount >= FREE_STRAVA_IMPORT_LIMIT) {
          return { status: 'limit_reached' as const, quota };
        }
        await tx.query(
          `INSERT INTO public.hike_sessions (
             id, user_id, mountain_id, mountain_name, trail_id, trail_name,
             activity_type, local_uuid, distance_m, moving_seconds,
             elevation_gain_m, elevation_loss_m, max_elevation_m, calories, steps,
             avg_pace_sec_per_km, reached_summit, leaderboard_eligible, source,
             route_points, route_polyline_b64, started_at, ended_at
           ) VALUES (
             $1, $2, null, null, null, $3,
             $4, $1, $5, $6,
             $7, 0, $8, $9, null,
             $10, false, false, 'strava',
             $11::jsonb, $12, $13::timestamptz, $14::timestamptz
           )
           ON CONFLICT (id) DO NOTHING`,
          [
            sessionId,
            uid,
            importPayload.trail_name,
            importPayload.activity_type,
            importPayload.distance_m,
            importPayload.moving_seconds,
            importPayload.elevation_gain_m,
            importPayload.max_elevation_m,
            importPayload.calories,
            importPayload.avg_pace_sec_per_km,
            JSON.stringify(importPayload.route_points),
            importPayload.route_polyline_b64,
            importPayload.started_at,
            importPayload.ended_at,
          ],
        );
        await tx.query(
          `INSERT INTO public.strava_imports (
             user_id, hike_session_id, external_key, source_format, activity_name
           ) VALUES ($1, $2, $3, 'oauth', $4)
           ON CONFLICT (user_id, external_key) DO NOTHING`,
          [uid, sessionId, importPayload.external_key, importPayload.trail_name],
        );
        await tx.query(
          `UPDATE public.profiles
           SET strava_import_count = coalesce(strava_import_count, 0) + 1
           WHERE id = $1`,
          [uid],
        );
        const nextUsed = quota.usedCount + 1;
        return {
          status: 'imported' as const,
          sessionId,
          quota: {
            isUnlimited: quota.isUnlimited,
            usedCount: nextUsed,
            limit: quota.isUnlimited ? null : FREE_STRAVA_IMPORT_LIMIT,
            remaining: quota.isUnlimited
              ? null
              : Math.max(0, FREE_STRAVA_IMPORT_LIMIT - nextUsed),
          },
        };
      });

      if (outcome.status === 'limit_reached') {
        return reply.code(403).send({
          code: 'STRAVA_IMPORT_LIMIT_REACHED',
          message:
            'Kuota impor Strava paket Gratis (maksimal 3x) telah habis. Tingkatkan ke Hiqeo Plus untuk impor tanpa batas.',
          ...outcome.quota,
        });
      }

      return {
        ok: true,
        id: outcome.sessionId,
        duplicate: outcome.status === 'duplicate',
        session: {
          ...importPayload,
          id: outcome.sessionId,
        },
        ...outcome.quota,
      };
    },
  );
}
