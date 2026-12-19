import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import { cacheDelPrefix, type RedisLike } from '../redis/client.js';
import { signAccessToken } from '../services/jwt.js';
import type { OAuthVerifier } from '../services/oauth.js';
import type { R2Service } from '../services/r2.js';
import { dispatchSosWhatsApp } from '../services/whatsapp.js';
import { processWorkerJob } from '../worker.js';

interface RecordedQuery {
  sql: string;
  params?: unknown[];
}

function createMockContext(opts: {
  userRole?: 'user' | 'moderator' | 'admin';
  isPlus?: boolean;
  plusPlanId?: string;
  plusExpiresAt?: string | null;
  initialStravaCount?: number;
} = {}) {
  const queries: RecordedQuery[] = [];
  const kv = new Map<string, string>();
  const jobs: string[] = [];
  const published: Array<{ channel: string; message: string }> = [];
  const stravaImports = new Map<string, string>();
  let stravaCount = opts.initialStravaCount ?? 0;
  let dbHealthy = true;

  const userId = '11111111-1111-4111-8111-111111111111';
  const communityId = '22222222-2222-4222-8222-222222222222';
  const postId = '33333333-3333-4333-8333-333333333333';

  const db: DbPoolLike = {
    async query<T extends Record<string, unknown>>(
      sql: string,
      params?: unknown[],
    ): Promise<QueryOutput<T>> {
      queries.push({ sql, params });
      if (sql.includes('SELECT 1 AS ok')) {
        if (!dbHealthy) throw new Error('DB down');
        return { rows: [{ ok: 1 } as unknown as T], rowCount: 1 };
      }
      if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
        return {
          rows: [
            {
              id: userId,
              email: 'pendaki@ui.ac.id',
              username: 'pendaki_test',
              full_name: 'Pendaki Uji',
              role: opts.userRole ?? 'user',
              is_plus: opts.isPlus ?? true,
              plus_plan_id: opts.plusPlanId ?? 'annual',
              plus_expires_at:
                opts.plusExpiresAt === undefined
                  ? new Date(Date.now() + 86_400_000).toISOString()
                  : opts.plusExpiresAt,
              strava_import_count: stravaCount,
              is_official: false,
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('FROM public.strava_imports') && sql.includes('external_key')) {
        const key = String(params?.[1] ?? '');
        const existingId = stravaImports.get(key);
        return {
          rows: existingId ? ([{ hike_session_id: existingId }] as unknown as T[]) : [],
          rowCount: existingId ? 1 : 0,
        };
      }
      if (sql.includes('INSERT INTO public.strava_imports')) {
        const sid = String(params?.[1] ?? '');
        const key = String(params?.[2] ?? '');
        stravaImports.set(key, sid);
        return { rows: [], rowCount: 1 };
      }
      if (sql.includes('strava_import_count = coalesce(strava_import_count, 0) + 1')) {
        stravaCount++;
        return { rows: [{ strava_import_count: stravaCount } as unknown as T], rowCount: 1 };
      }
      if (sql.includes('FROM public.r2_upload_events')) {
        return { rows: [{ hourly_count: 0, daily_bytes: '0' } as unknown as T], rowCount: 1 };
      }
      if (sql.includes('INSERT INTO public.jejak_posts')) {
        return {
          rows: [{ id: postId, author_id: userId, caption: params?.[1] } as unknown as T],
          rowCount: 1,
        };
      }
      if (sql.includes('FROM public.jejak_posts jp')) {
        return {
          rows: [
            {
              id: postId,
              author_id: userId,
              caption: 'Puncak Cerah',
              mountain_id: 'merbabu',
              mountain_name: 'Gunung Merbabu',
              trail_name: 'Via Selo',
              hike_session_id: null,
              visibility: 'public',
              likes_count: 3,
              comments_count: 1,
              created_at: new Date().toISOString(),
              username: 'pendaki_test',
              full_name: 'Pendaki Uji',
              avatar_url: null,
              is_official: false,
              is_plus: true,
              plus_plan_id: 'annual',
              plus_expires_at: new Date(Date.now() + 86_400_000).toISOString(),
              viewer_liked: false,
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('FROM public.jejak_post_media')) {
        return { rows: [], rowCount: 0 };
      }
      if (sql.includes('FROM public.user_device_locations') && sql.includes('ST_DWithin')) {
        return {
          rows: [{ user_id: '44444444-4444-4444-8444-444444444444', distance_m: 1200 } as unknown as T],
          rowCount: 1,
        };
      }
      if (sql.includes('FROM public.anonymous_device_registrations') && sql.includes('ST_DWithin')) {
        return { rows: [], rowCount: 0 };
      }
      if (sql.includes('FROM public.community_members cm') && sql.includes('JOIN public.communities')) {
        return {
          rows: [{ community_name: 'Pendaki Nusantara', sender_name: 'Pendaki Uji', avatar_url: null } as unknown as T],
          rowCount: 1,
        };
      }
      if (sql.includes('SELECT user_id FROM public.community_members')) {
        return {
          rows: [{ user_id: '55555555-5555-4555-8555-555555555555' } as unknown as T],
          rowCount: 1,
        };
      }
      if (sql.includes('INSERT INTO public.community_messages')) {
        return {
          rows: [{ id: '66666666-6666-4666-8666-666666666666', created_at: new Date().toISOString() } as unknown as T],
          rowCount: 1,
        };
      }
      if (sql.includes('INSERT INTO public.sos_events')) {
        return { rows: [{ id: params?.[0] ?? '' } as unknown as T], rowCount: 1 };
      }
      if (sql.includes('FROM public.hike_sessions') && sql.includes('count(*)')) {
        return { rows: [{ cnt: 0 } as unknown as T], rowCount: 1 };
      }
      return { rows: [], rowCount: 0 };
    },
  };

  const redis: RedisLike = {
    async get(k) {
      return kv.get(k) ?? null;
    },
    async set(k, v) {
      kv.set(k, v);
      return 'OK';
    },
    async del(...keys) {
      let c = 0;
      for (const k of keys) if (kv.delete(k)) c++;
      return c;
    },
    async ping() {
      return 'PONG';
    },
    async lpush(_key, ...vals) {
      jobs.push(...vals);
      return jobs.length;
    },
    async publish(channel, message) {
      published.push({ channel, message });
      return 1;
    },
    async keys(pattern) {
      const prefix = pattern.replace(/\*$/, '');
      return [...kv.keys()].filter((k) => k.startsWith(prefix));
    },
  };

  const r2: R2Service = {
    isConfigured: () => true,
    async presignPut(input) {
      const objectKey = `${input.kind}/${input.userId}/mock.webp`;
      return {
        uploadUrl: `https://r2.example.com/presigned/${objectKey}`,
        publicUrl: `https://cdn.hiqeo.app/${objectKey}`,
        objectKey,
        bucketTier: 'public' as const,
        headers: { 'Content-Type': input.contentType, 'Cache-Control': 'public, max-age=31536000, immutable' },
      };
    },
    async presignGet(objectKey) {
      return `https://r2.example.com/get/${objectKey}`;
    },
    async deleteObjects() {},
    isSafePublicUrl: (u) => u.startsWith('https://cdn.hiqeo.app/'),
  };

  const oauth: OAuthVerifier = {
    async verifyGoogleIdToken() {
      throw new Error('not needed in route mock');
    },
    async verifyAppleIdToken() {
      throw new Error('not needed in route mock');
    },
    async exchangeGoogleCode() {
      throw new Error('not needed in route mock');
    },
  };

  return {
    env: loadEnv({ NODE_ENV: 'test', R2_PUBLIC_BASE_URL: 'https://cdn.hiqeo.app' }),
    db,
    redis,
    r2,
    oauth,
    queries,
    jobs,
    published,
    userId,
    communityId,
    kv,
    setDbHealthy(healthy: boolean) {
      dbHealthy = healthy;
    },
  };
}

test('GET /health reports DB and Redis status', async () => {
  const ctx = createMockContext();
  const app = await buildApp(ctx);

  const okRes = await app.inject({ method: 'GET', url: '/health' });
  assert.equal(okRes.statusCode, 200);
  assert.equal(okRes.json().ok, true);

  ctx.setDbHealthy(false);
  const badRes = await app.inject({ method: 'GET', url: '/health' });
  assert.equal(badRes.statusCode, 503);
  await app.close();
});

test('Jejak upload-url enforces active Plus tier & posts validate <= 300 words + feed excludes reporter reports', async () => {
  const freeCtx = createMockContext({ isPlus: false, plusPlanId: 'free' });
  const freeApp = await buildApp(freeCtx);
  const freeToken = await signAccessToken(
    { id: freeCtx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    freeCtx.env,
  );

  const blocked = await freeApp.inject({
    method: 'POST',
    url: '/v1/jejak/upload-url',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: { contentType: 'image/webp', bytes: 1024 },
  });
  assert.equal(blocked.statusCode, 403);
  await freeApp.close();

  const plusCtx = createMockContext({ isPlus: true, plusPlanId: 'annual' });
  const plusApp = await buildApp(plusCtx);
  const plusToken = await signAccessToken(
    { id: plusCtx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    plusCtx.env,
  );

  const presignRes = await plusApp.inject({
    method: 'POST',
    url: '/v1/jejak/upload-url',
    headers: { authorization: `Bearer ${plusToken}` },
    payload: { contentType: 'image/webp', bytes: 1024 },
  });
  assert.equal(presignRes.statusCode, 200);
  assert.ok(presignRes.json().uploadUrl.startsWith('https://r2.example.com/'));

  const longCaption = Array.from({ length: 301 }, (_, i) => `kata${i}`).join(' ');
  const tooLongRes = await plusApp.inject({
    method: 'POST',
    url: '/v1/jejak/posts',
    headers: { authorization: `Bearer ${plusToken}` },
    payload: { caption: longCaption },
  });
  assert.equal(tooLongRes.statusCode, 400);
  assert.equal(tooLongRes.json().code, 'CAPTION_WORD_LIMIT_EXCEEDED');

  const okPostRes = await plusApp.inject({
    method: 'POST',
    url: '/v1/jejak/posts',
    headers: { authorization: `Bearer ${plusToken}` },
    payload: { caption: 'Pendakian pagi via Selo cerah sekali.' },
  });
  assert.equal(okPostRes.statusCode, 201);

  const feedRes = await plusApp.inject({
    method: 'GET',
    url: '/v1/jejak/feed',
    headers: { authorization: `Bearer ${plusToken}` },
  });
  assert.equal(feedRes.statusCode, 200);
  assert.equal(feedRes.json().items.length, 1);
  assert.ok(plusCtx.queries.some((q) => q.sql.includes('NOT EXISTS') && q.sql.includes('jejak_post_reports')));
  await plusApp.close();
});

test('SOS enforces strict 5km PostGIS query and rejects (0,0) coordinates', async () => {
  const ctx = createMockContext();
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );

  const badCoord = await app.inject({
    method: 'POST',
    url: '/v1/sos/activate',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: '77777777-7777-4777-8777-777777777777',
      lat: 0,
      lon: 0,
      sos_mode: 'nearby',
    },
  });
  assert.equal(badCoord.statusCode, 400);

  const okSos = await app.inject({
    method: 'POST',
    url: '/v1/sos/activate',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: '77777777-7777-4777-8777-777777777777',
      lat: -7.454,
      lon: 110.44,
      accuracy_m: 12,
      sos_mode: 'nearby',
      mountain_name: 'Gunung Merbabu',
    },
  });
  assert.equal(okSos.statusCode, 200);
  assert.equal(okSos.json().nearbyCount, 1);
  assert.ok(ctx.queries.some((q) => q.sql.includes('ST_DWithin') && q.sql.includes('5000.0')));
  assert.ok(ctx.jobs.some((j) => j.includes('"type":"fcm_sos"')));
  assert.ok(ctx.jobs.some((j) => j.includes('"type":"whatsapp_sos"')));
  await app.close();
});

test('Community @mention message dispatches FCM worker job ONLY (zero user_notifications insert)', async () => {
  const ctx = createMockContext({ isPlus: true, plusPlanId: 'student_alam' });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'student_alam' },
    ctx.env,
  );

  const res = await app.inject({
    method: 'POST',
    url: `/v1/communities/${ctx.communityId}/messages`,
    headers: { authorization: `Bearer ${token}` },
    payload: {
      message_type: 'text',
      content: 'Halo @teman siap berangkat?',
      mentioned_user_ids: ['55555555-5555-4555-8555-555555555555'],
    },
  });
  assert.equal(res.statusCode, 201);
  assert.equal(ctx.published.length, 1);
  assert.ok(ctx.jobs.some((j) => j.includes('"type":"fcm_community_message"')));
  assert.equal(
    ctx.queries.some((q) => q.sql.includes('INSERT INTO public.user_notifications')),
    false,
  );
  await app.close();
});

test('Hike sync saves all hikes and evaluates leaderboard_eligible strictly', async () => {
  const ctx = createMockContext({ isPlus: false, plusPlanId: 'free' });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  const res = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: 'hike-1',
      activity_type: 'hiking',
      distance_m: 6000,
      moving_seconds: 7200,
      reached_summit: true,
      trail_distance_m: 6000,
      start_distance_m: 120,
      summit_distance_m: 80,
      route_points: [
        [-7.5, 110.4, 1500],
        [-7.446, 110.4, 2900],
      ],
      started_at: new Date(Date.now() - 8_000_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(res.statusCode, 200);
  assert.equal(res.json().synced[0].leaderboard_eligible, true);
  await app.close();
});

test('Hike sync invalidates all leaderboard Redis caches, excludes strava source, and Ultima enters leaderboard', async () => {
  const ctx = createMockContext({
    isPlus: true,
    plusPlanId: 'ultima',
    plusExpiresAt: null,
  });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'ultima' },
    ctx.env,
  );

  // Seed Redis cache entries for multiple categories/periods
  await ctx.redis.set('leaderboard:mountains:yearly', JSON.stringify({ entries: [] }), 'EX', 60);
  await ctx.redis.set('leaderboard:distance:all', JSON.stringify({ entries: [] }), 'EX', 60);
  await ctx.redis.set('leaderboard:elevation:monthly', JSON.stringify({ entries: [] }), 'EX', 60);

  const hikeRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: 'offline-ultima-1',
      local_uuid: 'offline-ultima-uuid-1',
      source: 'hiqeo',
      activity_type: 'hiking',
      mountain_id: 'semeru',
      mountain_name: 'Gunung Semeru',
      distance_m: 14500,
      moving_seconds: 18000,
      max_elevation_m: 3676,
      reached_summit: true,
      trail_distance_m: 15000,
      start_distance_m: 100,
      summit_distance_m: 120,
      route_points: [
        [-8.1, 112.9, 2200],
        [-7.97, 112.9, 3676],
      ],
      started_at: new Date(Date.now() - 172_800_000).toISOString(),
      ended_at: new Date(Date.now() - 150_000_000).toISOString(),
    },
  });
  assert.equal(hikeRes.statusCode, 200);
  assert.equal(hikeRes.json().synced[0].leaderboard_eligible, true);
  assert.equal(ctx.kv.has('leaderboard:mountains:yearly'), false);
  assert.equal(ctx.kv.has('leaderboard:distance:all'), false);
  assert.equal(ctx.kv.has('leaderboard:elevation:monthly'), false);

  // Leaderboard query includes Ultima lifetime expiry exemption and source = 'hiqeo'
  const lbRes = await app.inject({
    method: 'GET',
    url: '/v1/leaderboard?category=elevation&period=all_time',
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(lbRes.statusCode, 200);
  const lbSql = ctx.queries.find((q) => q.sql.includes('FROM public.hike_sessions hs'))?.sql ?? '';
  assert.ok(lbSql.includes("hs.source = 'hiqeo'"));
  assert.ok(lbSql.includes("'ultima'"));
  assert.ok(lbSql.includes("'student_annual'"));
  assert.ok(lbSql.includes('p.plus_expires_at IS NULL'));

  // Strava source synced through hikes/sync must stay excluded from leaderboard
  const stravaSyncRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: 'strava-synced-1',
      source: 'strava',
      activity_type: 'hiking',
      distance_m: 9000,
      moving_seconds: 9000,
      reached_summit: true,
      trail_distance_m: 9000,
      start_distance_m: 20,
      summit_distance_m: 20,
      started_at: new Date(Date.now() - 10_000_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(stravaSyncRes.statusCode, 200);
  assert.equal(stravaSyncRes.json().synced[0].leaderboard_eligible, false);
  await app.close();
});

test('POST /v1/strava/import enforces 3x quota for Free users and is unlimited for Plus', async () => {
  const freeCtx = createMockContext({ isPlus: false, plusPlanId: 'free' });
  const freeApp = await buildApp(freeCtx);
  const freeToken = await signAccessToken(
    { id: freeCtx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    freeCtx.env,
  );

  for (let i = 1; i <= 3; i++) {
    const res = await freeApp.inject({
      method: 'POST',
      url: '/v1/strava/import',
      headers: { authorization: `Bearer ${freeToken}` },
      payload: {
        external_key: `gpx_key_${i}`,
        source_format: 'gpx',
        activity_type: 'hiking',
        trail_name: `Lari Pagi #${i}`,
        distance_m: 4200,
        moving_seconds: 1800,
        elevation_gain_m: 85,
        started_at: new Date(Date.now() - 3_600_000).toISOString(),
        ended_at: new Date().toISOString(),
      },
    });
    assert.equal(res.statusCode, 201);
    assert.equal(res.json().usedCount, i);
    assert.equal(res.json().remaining, 3 - i);
  }

  // 4th unique import for Free user must be blocked with 403 STRAVA_IMPORT_LIMIT_REACHED
  const fourthRes = await freeApp.inject({
    method: 'POST',
    url: '/v1/strava/import',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      external_key: 'gpx_key_4',
      source_format: 'gpx',
      activity_type: 'jogging',
      trail_name: 'Impor Keempat',
      distance_m: 5000,
      moving_seconds: 2100,
      started_at: new Date(Date.now() - 3_600_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(fourthRes.statusCode, 403);
  assert.equal(fourthRes.json().code, 'STRAVA_IMPORT_LIMIT_REACHED');
  await freeApp.close();

  // Paid Ultima user can import well beyond 3x without limit
  const ultimaCtx = createMockContext({
    isPlus: true,
    plusPlanId: 'ultima',
    plusExpiresAt: null,
    initialStravaCount: 10,
  });
  const ultimaApp = await buildApp(ultimaCtx);
  const ultimaToken = await signAccessToken(
    { id: ultimaCtx.userId, role: 'user', is_plus: true, plus_plan_id: 'ultima' },
    ultimaCtx.env,
  );
  const ultimaRes = await ultimaApp.inject({
    method: 'POST',
    url: '/v1/strava/import',
    headers: { authorization: `Bearer ${ultimaToken}` },
    payload: {
      external_key: 'fit_ultima_11',
      source_format: 'fit',
      activity_type: 'hiking',
      trail_name: 'Pendakian Ultima',
      distance_m: 12000,
      moving_seconds: 14000,
      elevation_gain_m: 1100,
      started_at: new Date(Date.now() - 18_000_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(ultimaRes.statusCode, 201);
  assert.equal(ultimaRes.json().isUnlimited, true);
  assert.equal(ultimaRes.json().remaining, null);
  await ultimaApp.close();
});

test('Expired JWT -> 401 -> refresh token rotation -> idempotent hike sync & SCAN Redis invalidation', async () => {
  const ctx = createMockContext({
    isPlus: true,
    plusPlanId: 'student_annual',
    plusExpiresAt: new Date(Date.now() + 86_400_000).toISOString(),
  });
  let scanCalls = 0;
  ctx.redis.scan = async (cursor, _m, pattern) => {
    scanCalls++;
    const prefix = pattern.replace(/\*$/, '');
    const matched = [...ctx.kv.keys()].filter((k) => k.startsWith(prefix));
    return ['0', cursor === '0' ? matched : []];
  };

  // Seed refresh token & hike deduplication store inside mock DB
  const syncedRows = new Map<string, { id: string; local_uuid: string }>();
  const origQuery = ctx.db.query.bind(ctx.db);
  ctx.db.query = async <T extends Record<string, unknown>>(sql: string, params?: unknown[]) => {
    if (sql.includes('FROM public.auth_refresh_tokens rt')) {
      return {
        rows: [
          {
            token_id: 'rt-1',
            user_id: ctx.userId,
            role: 'user',
            is_plus: true,
            plus_plan_id: 'student_annual',
          } as unknown as T,
        ],
        rowCount: 1,
      };
    }
    if (sql.includes('SELECT id, local_uuid') && sql.includes('FROM public.hike_sessions')) {
      return {
        rows: [...syncedRows.values()] as unknown as T[],
        rowCount: syncedRows.size,
      };
    }
    if (sql.includes('INSERT INTO public.hike_sessions')) {
      const id = String(params?.[0] ?? '');
      const localUuid = String(params?.[8] ?? id);
      syncedRows.set(localUuid, { id, local_uuid: localUuid });
      return { rows: [], rowCount: 1 };
    }
    return origQuery<T>(sql, params);
  };

  const app = await buildApp(ctx);
  // Seed expired token via very old iat/exp using SignJWT directly
  const { SignJWT } = await import('jose');
  const expiredToken = await new SignJWT({
    role: 'user',
    isPlus: true,
    plusPlan: 'student_annual',
  })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(ctx.userId)
    .setIssuer(ctx.env.JWT_ISSUER)
    .setAudience(ctx.env.JWT_AUDIENCE)
    .setIssuedAt(Math.floor(Date.now() / 1000) - 3600)
    .setExpirationTime(Math.floor(Date.now() / 1000) - 1800)
    .sign(new TextEncoder().encode(ctx.env.JWT_ACCESS_SECRET));

  const unauthSync = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${expiredToken}` },
    payload: { id: 'offline-h1', distance_m: 3000, moving_seconds: 1800, started_at: '2026-12-12T00:00:00Z', ended_at: '2026-12-12T00:30:00Z' },
  });
  assert.equal(unauthSync.statusCode, 401);

  const refreshRes = await app.inject({
    method: 'POST',
    url: '/v1/auth/refresh',
    payload: { refreshToken: 'valid-refresh-token-longer-than-16-chars' },
  });
  assert.equal(refreshRes.statusCode, 200);
  const freshToken = refreshRes.json().accessToken as string;
  assert.ok(freshToken);

  await ctx.redis.set('leaderboard:mountains:yearly', JSON.stringify({ entries: [{ rank_pos: 9 }] }), 'EX', 60);
  await ctx.redis.set('leaderboard:distance:yearly', JSON.stringify({ entries: [{ rank_pos: 9 }] }), 'EX', 60);
  await ctx.redis.set('leaderboard:elevation:yearly', JSON.stringify({ entries: [{ rank_pos: 9 }] }), 'EX', 60);

  const body = {
    id: 'offline-h1',
    local_uuid: '550e8400-e29b-41d4-a716-446655440099',
    source: 'hiqeo',
    activity_type: 'hiking',
    mountain_id: 'prau',
    mountain_name: 'Gunung Prau',
    distance_m: 6200,
    moving_seconds: 7200,
    max_elevation_m: 2565,
    reached_summit: true,
    trail_distance_m: 6000,
    start_distance_m: 80,
    summit_distance_m: 50,
    route_points: [
      [-7.2, 109.9, 1900],
      [-7.144, 109.9, 2565],
    ],
    started_at: new Date(Date.now() - 7_200_000).toISOString(),
    ended_at: new Date().toISOString(),
  };

  const sync1 = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freshToken}` },
    payload: body,
  });
  assert.equal(sync1.statusCode, 200);
  assert.equal(sync1.json().synced[0].leaderboard_eligible, true);
  assert.ok(scanCalls >= 1);
  assert.equal(ctx.kv.has('leaderboard:mountains:yearly'), false);
  assert.equal(ctx.kv.has('leaderboard:distance:yearly'), false);
  assert.equal(ctx.kv.has('leaderboard:elevation:yearly'), false);

  // Idempotent replay with altered client id but identical local_uuid reuses existing id
  const sync2 = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freshToken}` },
    payload: { ...body, id: 'offline-h1-retry-diff-id' },
  });
  assert.equal(sync2.statusCode, 200);
  assert.equal(sync2.json().synced[0].id, 'offline-h1');

  // Verify SCAN helper directly with multi-page cursor
  let page = 0;
  await ctx.redis.set('leaderboard:test:1', '1', 'EX', 60);
  await ctx.redis.set('leaderboard:test:2', '2', 'EX', 60);
  await cacheDelPrefix(
    {
      ...ctx.redis,
      async scan() {
        page++;
        return page === 1 ? ['1', ['leaderboard:test:1']] : ['0', ['leaderboard:test:2']];
      },
    },
    'leaderboard:test:',
  );
  assert.equal(ctx.kv.has('leaderboard:test:1'), false);
  assert.equal(ctx.kv.has('leaderboard:test:2'), false);
  await app.close();
});

test('POST /v1/strava/import enforces strict 3x quota under 5 concurrent requests', async () => {
  const ctx = createMockContext({
    isPlus: false,
    plusPlanId: 'free',
    initialStravaCount: 2,
  });
  // Serialize transaction execution to simulate PostgreSQL SELECT ... FOR UPDATE row locking
  let lockChain: Promise<void> = Promise.resolve();
  ctx.db.connect = async () => {
    let release!: () => void;
    const prev = lockChain;
    lockChain = new Promise<void>((res) => {
      release = res;
    });
    await prev;
    return {
      async query(sql: string, params?: unknown[]) {
        if (sql === 'BEGIN' || sql === 'COMMIT' || sql === 'ROLLBACK') {
          return { rows: [], rowCount: 0 };
        }
        return ctx.db.query(sql, params);
      },
      release() {
        release();
      },
    } as never;
  };

  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  const responses = await Promise.all(
    Array.from({ length: 5 }, (_, idx) =>
      app.inject({
        method: 'POST',
        url: '/v1/strava/import',
        headers: { authorization: `Bearer ${token}` },
        payload: {
          external_key: `race_key_${idx}`,
          source_format: 'gpx',
          activity_type: 'hiking',
          trail_name: `Race #${idx}`,
          distance_m: 3200,
          moving_seconds: 1500,
          started_at: '2026-12-12T01:00:00.000Z',
          ended_at: '2026-12-12T01:25:00.000Z',
        },
      }),
    ),
  );

  const created = responses.filter((r) => r.statusCode === 201);
  const blocked = responses.filter((r) => r.statusCode === 403);
  assert.equal(created.length, 1);
  assert.equal(blocked.length, 4);
  for (const r of blocked) {
    assert.equal(r.json().code, 'STRAVA_IMPORT_LIMIT_REACHED');
  }
  await app.close();
});

test('Exceptional conditions: malformed timestamps, wrong types, and oversized polylines return 400 without 500 leaks', async () => {
  const ctx = createMockContext({ isPlus: true, plusPlanId: 'annual' });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );

  const badHike = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: 'bad-ts-1',
      distance_m: 1200,
      moving_seconds: 300,
      started_at: 'not-a-timestamp',
      ended_at: '2026-12-12T01:00:00Z',
    },
  });
  assert.equal(badHike.statusCode, 400);

  const badStrava = await app.inject({
    method: 'POST',
    url: '/v1/strava/import',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      external_key: 'bad-poly',
      distance_m: 1200,
      moving_seconds: 300,
      route_polyline_b64: 'x'.repeat(600_000),
      started_at: '2026-12-12T00:00:00Z',
      ended_at: '2026-12-12T00:10:00Z',
    },
  });
  assert.equal(badStrava.statusCode, 400);

  const badSos = await app.inject({
    method: 'POST',
    url: '/v1/sos/activate',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: '77777777-7777-4777-8777-777777777777',
      lat: -7.454,
      lon: 110.44,
      battery_pct: -1,
      created_at: 'invalid-date',
    },
  });
  assert.equal(badSos.statusCode, 400);
  await app.close();
});

test('SOS batch notification insert, nearby distance_m FCM payload, and WhatsApp sms/whatsapp contact dispatch', async () => {
  const ctx = createMockContext();
  const nearbyUid1 = '44444444-4444-4444-8444-444444444444';
  const nearbyUid2 = '55555555-5555-4555-8555-555555555555';
  const ecUid = '66666666-6666-4666-8666-666666666666';

  const origQuery = ctx.db.query.bind(ctx.db);
  ctx.db.query = async <T extends Record<string, unknown>>(sql: string, params?: unknown[]) => {
    if (sql.includes('FROM public.user_device_locations') && sql.includes('ST_DWithin')) {
      return {
        rows: [
          { user_id: nearbyUid1, distance_m: 842.4 } as unknown as T,
          { user_id: nearbyUid2, distance_m: 3150.7 } as unknown as T,
        ],
        rowCount: 2,
      };
    }
    if (sql.includes('FROM public.anonymous_device_registrations') && sql.includes('ST_DWithin')) {
      return { rows: [], rowCount: 0 };
    }
    if (sql.includes('FROM public.emergency_contacts') && sql.includes("contact_kind = 'hiqeo_account'")) {
      return {
        rows: [{ contact_user_id: ecUid } as unknown as T],
        rowCount: 1,
      };
    }
    return origQuery<T>(sql, params);
  };

  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );

  const sosRes = await app.inject({
    method: 'POST',
    url: '/v1/sos/activate',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: '88888888-8888-4888-8888-888888888888',
      lat: -7.454,
      lon: 110.44,
      accuracy_m: 10,
      battery_pct: 42,
      sos_mode: 'solo_hike',
      local_time_hhmm: '07:45',
      mountain_name: 'Gunung Merbabu',
    },
  });
  assert.equal(sosRes.statusCode, 200);

  // Batch insert via unnest: exactly 1 insert for emergency contacts and 1 insert for nearby users
  const notifInserts = ctx.queries.filter((q) => q.sql.includes('INSERT INTO public.user_notifications'));
  assert.equal(notifInserts.length, 2);
  assert.ok(notifInserts.every((q) => q.sql.includes('unnest($1::uuid[])')));

  const fcmJobRaw = ctx.jobs.find((j) => j.includes('"type":"fcm_sos"'));
  assert.ok(fcmJobRaw);
  const fcmJob = JSON.parse(fcmJobRaw!) as {
    nearbyRecipients?: Array<{ userId: string; distanceM: number }>;
    batteryPct?: number | null;
    localTimeHhmm?: string | null;
  };
  assert.equal(fcmJob.batteryPct, 42);
  assert.equal(fcmJob.localTimeHhmm, '07:45');
  assert.deepEqual(fcmJob.nearbyRecipients, [
    { userId: nearbyUid1, distanceM: 842 },
    { userId: nearbyUid2, distanceM: 3151 },
  ]);

  // Verify worker builds snake_case distance_m + sos_id for FCM and WhatsApp queries both sms and whatsapp contacts
  const workerQueries: RecordedQuery[] = [];
  const origFetch = globalThis.fetch;
  const fcmBodies: Array<Record<string, unknown>> = [];
  const waPayloads: Array<Record<string, unknown>> = [];
  globalThis.fetch = (async (url: string | URL, init?: RequestInit) => {
    const u = String(url);
    if (u.includes('oauth2.googleapis.com/token')) {
      return new Response(JSON.stringify({ access_token: 'fcm-tok', expires_in: 3600 }), { status: 200 });
    }
    if (u.includes('fcm.googleapis.com')) {
      fcmBodies.push(JSON.parse(String(init?.body ?? '{}')));
      return new Response(JSON.stringify({ name: 'ok' }), { status: 200 });
    }
    if (u.includes('graph.facebook.com')) {
      waPayloads.push(JSON.parse(String(init?.body ?? '{}')));
      return new Response(JSON.stringify({ messages: [{ id: 'wamid.1' }] }), { status: 200 });
    }
    return new Response('{}', { status: 404 });
  }) as typeof fetch;

  try {
    const { generateKeyPairSync } = await import('node:crypto');
    const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
    const workerEnv = {
      ...ctx.env,
      FCM_PROJECT_ID: 'hiqeo-test',
      FCM_CLIENT_EMAIL: 'fcm@hiqeo-test.iam.gserviceaccount.com',
      FCM_PRIVATE_KEY: pem,
      WHATSAPP_PHONE_NUMBER_ID: '123456',
      WHATSAPP_ACCESS_TOKEN: 'wa-test-token',
    };
    const workerDb: DbPoolLike = {
      async query<T extends Record<string, unknown>>(sql: string, params?: unknown[]) {
        workerQueries.push({ sql, params });
        if (sql.includes('SET push_dispatched_at = now()')) {
          return { rows: [{ id: '88888888-8888-4888-8888-888888888888' } as unknown as T], rowCount: 1 };
        }
        if (sql.includes('FROM public.user_fcm_tokens')) {
          const requestedIds = (params?.[0] as string[] | undefined) ?? [];
          const rows = requestedIds
            .filter((uid) => uid === ecUid || uid === nearbyUid1)
            .map((uid) => ({
              user_id: uid,
              token: uid === ecUid ? 'fcm-token-ec' : 'fcm-token-nearby-1',
            }));
          return { rows: rows as unknown as T[], rowCount: rows.length };
        }
        if (sql.includes('SET whatsapp_dispatched_at = now()')) {
          return {
            rows: [
              {
                id: '88888888-8888-4888-8888-888888888888',
                author_id: ctx.userId,
                lat: -7.454,
                lon: 110.44,
                mountain_name: 'Gunung Merbabu',
                area_label: null,
                sender_name: 'Pendaki Uji',
              } as unknown as T,
            ],
            rowCount: 1,
          };
        }
        if (sql.includes('FROM public.emergency_contacts') && sql.includes("contact_kind = 'phone'")) {
          assert.ok(sql.includes("channel IN ('whatsapp', 'sms')"));
          return {
            rows: [{ id: 'ec-phone-1', phone_e164: '+6281234567890', name: 'Ibu' } as unknown as T],
            rowCount: 1,
          };
        }
        return { rows: [], rowCount: 0 };
      },
    };

    await processWorkerJob(JSON.parse(fcmJobRaw!), {
      db: workerDb,
      env: workerEnv,
      r2: ctx.r2,
    });
    assert.equal(fcmBodies.length, 2);
    const ecMsg = fcmBodies.find(
      (b) => ((b.message as Record<string, unknown>).data as Record<string, string>).type === 'sos',
    );
    const nearbyMsg = fcmBodies.find(
      (b) => ((b.message as Record<string, unknown>).data as Record<string, string>).type === 'sos_nearby',
    );
    assert.ok(ecMsg);
    assert.ok(nearbyMsg);
    const fcmData = ((nearbyMsg!.message as Record<string, unknown>).data ?? {}) as Record<string, string>;
    assert.equal(fcmData.sos_id, '88888888-8888-4888-8888-888888888888');
    assert.equal(fcmData.distance_m, '842');
    assert.equal(fcmData.mountain_name, 'Gunung Merbabu');
    assert.equal(fcmData.battery_pct, '42');
    assert.equal(fcmData.sos_time_hhmm, '07:45');

    const waSent = await dispatchSosWhatsApp(workerDb, workerEnv, '88888888-8888-4888-8888-888888888888');
    assert.equal(waSent, 1);
    assert.equal(waPayloads[0].to, '6281234567890');
  } finally {
    globalThis.fetch = origFetch;
  }

  await app.close();
});

test('Leaderboard supports student/annual/ultima across all 3 categories and excludes free/starter', async () => {
  const ctx = createMockContext({ isPlus: true, plusPlanId: 'student_yearly' });
  const origQuery = ctx.db.query.bind(ctx.db);
  ctx.db.query = async <T extends Record<string, unknown>>(sql: string, params?: unknown[]) => {
    if (sql.includes('FROM public.hike_sessions hs')) {
      ctx.queries.push({ sql, params });
      return {
        rows: [
          {
            user_id: ctx.userId,
            username: 'mhs_pendaki',
            display_name: 'Mahasiswa Pendaki',
            avatar_url: null,
            mountains_count: '3',
            total_distance_m: 18500,
            max_elevation_m: 3142,
            is_official: false,
            is_plus: true,
            plus_plan_id: 'student_yearly',
            plus_expires_at: new Date(Date.now() + 86_400_000).toISOString(),
          } as unknown as T,
          {
            user_id: '99999999-9999-4999-8999-999999999999',
            username: 'ultima_pendaki',
            display_name: 'Ultima Pendaki',
            avatar_url: null,
            mountains_count: '5',
            total_distance_m: 42000,
            max_elevation_m: 3676,
            is_official: false,
            is_plus: true,
            plus_plan_id: 'ultima',
            plus_expires_at: null,
          } as unknown as T,
        ],
        rowCount: 2,
      };
    }
    return origQuery<T>(sql, params);
  };

  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'student_yearly' },
    ctx.env,
  );

  for (const cat of ['mountains', 'distance', 'elevation'] as const) {
    const res = await app.inject({
      method: 'GET',
      url: `/v1/leaderboard?category=${cat}&period=yearly`,
      headers: { authorization: `Bearer ${token}` },
    });
    assert.equal(res.statusCode, 200);
    const body = res.json();
    assert.equal(body.category, cat);
    assert.equal(body.entries.length, 2);
    assert.equal(body.entries[0].plus_plan_id, 'student_yearly');
    assert.equal(body.entries[0].has_plus_rim, true);
    assert.equal(body.entries[1].plus_plan_id, 'ultima');
    assert.equal(body.entries[1].has_plus_rim, true);
  }

  const lbQueries = ctx.queries.filter((q) => q.sql.includes('FROM public.hike_sessions hs'));
  assert.equal(lbQueries.length, 3);
  assert.ok(lbQueries[0].sql.includes("'student_yearly'"));
  assert.ok(lbQueries[0].sql.includes("'annual'"));
  assert.ok(lbQueries[0].sql.includes("'ultima'"));
  assert.equal(lbQueries[0].sql.includes("'starter'"), false);
  await app.close();
});

test('Community mute -> unmute restores notifications and excludes sender tokens (data-only Android)', async () => {
  const ctx = createMockContext({ isPlus: true, plusPlanId: 'annual' });
  const senderId = ctx.userId;
  const memberB = '22222222-2222-4222-8222-222222222202';
  const memberC = '33333333-3333-4333-8333-333333333303';
  const mutedRooms = new Set<string>();

  const origQuery = ctx.db.query.bind(ctx.db);
  ctx.db.query = async <T extends Record<string, unknown>>(sql: string, params?: unknown[]) => {
    if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
      const reqId = String(params?.[0] ?? ctx.userId);
      return {
        rows: [
          {
            id: reqId,
            email: 'pendaki@ui.ac.id',
            username: 'pendaki_test',
            full_name: 'Pendaki Uji',
            role: 'user',
            is_plus: true,
            plus_plan_id: 'annual',
            plus_expires_at: new Date(Date.now() + 86_400_000).toISOString(),
            strava_import_count: 0,
            is_official: false,
          } as unknown as T,
        ],
        rowCount: 1,
      };
    }
    if (sql.includes('DELETE FROM public.chat_notification_mutes')) {
      mutedRooms.delete(`${params?.[0]}:${params?.[1]}:${params?.[2]}`);
      return { rows: [], rowCount: 1 };
    }
    if (sql.includes('INSERT INTO public.chat_notification_mutes')) {
      mutedRooms.add(`${params?.[0]}:${params?.[1]}:${params?.[2]}`);
      return { rows: [], rowCount: 1 };
    }
    if (
      sql.includes('FROM public.chat_notification_mutes') &&
      sql.includes('is_muted = true') &&
      !sql.includes('FROM public.community_members')
    ) {
      const uid = String(params?.[0] ?? '');
      const entries = [...mutedRooms]
        .filter((k) => k.startsWith(`${uid}:`))
        .map((k) => {
          const [, rt, rid] = k.split(':');
          return { room_type: rt, room_id: rid, is_muted: true, muted_until: null, updated_at: new Date().toISOString() };
        });
      return { rows: entries as unknown as T[], rowCount: entries.length };
    }
    if (sql.includes('FROM public.community_members cm') && sql.includes('NOT EXISTS')) {
      const cid = String(params?.[0] ?? '');
      const sid = String(params?.[1] ?? '');
      const all = [senderId, memberB, memberC].filter(
        (uid) => uid !== sid && !mutedRooms.has(`${uid}:community:${cid}`),
      );
      return { rows: all.map((user_id) => ({ user_id })) as unknown as T[], rowCount: all.length };
    }
    if (sql.includes('FROM public.user_fcm_tokens')) {
      const ids = (params?.[0] as string[] | undefined) ?? [];
      const tokenMap: Record<string, string> = {
        [senderId]: 'token-sender-shared',
        [memberB]: 'token-member-b',
        [memberC]: 'token-sender-shared', // shared device token with sender must also be excluded
      };
      const rows = ids.filter((id) => tokenMap[id]).map((id) => ({ user_id: id, token: tokenMap[id] }));
      return { rows: rows as unknown as T[], rowCount: rows.length };
    }
    return origQuery<T>(sql, params);
  };

  const app = await buildApp(ctx);
  const memberBToken = await signAccessToken(
    { id: memberB, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );

  // Mute then unmute community room as member B
  const muteRes = await app.inject({
    method: 'PUT',
    url: '/v1/mutes',
    headers: { authorization: `Bearer ${memberBToken}` },
    payload: { room_type: 'community', room_id: ctx.communityId, is_muted: true },
  });
  assert.equal(muteRes.statusCode, 200);
  assert.equal(mutedRooms.has(`${memberB}:community:${ctx.communityId}`), true);

  const mutesWhileMuted = await app.inject({
    method: 'GET',
    url: '/v1/mutes',
    headers: { authorization: `Bearer ${memberBToken}` },
  });
  assert.equal(mutesWhileMuted.json().mutes.length, 1);

  const unmuteRes = await app.inject({
    method: 'PUT',
    url: '/v1/mutes',
    headers: { authorization: `Bearer ${memberBToken}` },
    payload: { room_type: 'community', room_id: ctx.communityId, is_muted: false },
  });
  assert.equal(unmuteRes.statusCode, 200);
  assert.equal(mutedRooms.has(`${memberB}:community:${ctx.communityId}`), false);

  const mutesAfterUnmute = await app.inject({
    method: 'GET',
    url: '/v1/mutes',
    headers: { authorization: `Bearer ${memberBToken}` },
  });
  assert.equal(mutesAfterUnmute.json().mutes.length, 0);

  // Worker delivers targeted data-only FCM to member B after unmute, excluding sender and shared sender token
  const origFetch = globalThis.fetch;
  const sentFcmPayloads: Array<Record<string, unknown>> = [];
  globalThis.fetch = (async (url: string | URL, init?: RequestInit) => {
    const u = String(url);
    if (u.includes('oauth2.googleapis.com/token')) {
      return new Response(JSON.stringify({ access_token: 'fcm-tok', expires_in: 3600 }), { status: 200 });
    }
    if (u.includes('fcm.googleapis.com')) {
      sentFcmPayloads.push(JSON.parse(String(init?.body ?? '{}')));
      return new Response(JSON.stringify({ name: 'ok' }), { status: 200 });
    }
    return new Response('{}', { status: 404 });
  }) as typeof fetch;

  try {
    const { generateKeyPairSync } = await import('node:crypto');
    const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
    const workerEnv = {
      ...ctx.env,
      FCM_PROJECT_ID: 'hiqeo-test',
      FCM_CLIENT_EMAIL: 'fcm@hiqeo-test.iam.gserviceaccount.com',
      FCM_PRIVATE_KEY: pem,
    };

    await processWorkerJob(
      {
        type: 'fcm_community_message',
        communityId: ctx.communityId,
        communityName: 'Pendaki Nusantara',
        messageId: '77777777-7777-4777-8777-777777777701',
        senderId,
        senderName: 'Pengirim',
        messageType: 'text',
        content: 'Halo setelah unmute!',
        mentionedUserIds: [memberB],
      },
      { db: ctx.db, env: workerEnv, r2: ctx.r2 },
    );

    // Member B is mentioned -> receives exactly 1 push (not 2); sender & shared token receive 0
    assert.equal(sentFcmPayloads.length, 1);
    const msgObj = sentFcmPayloads[0].message as Record<string, unknown>;
    assert.equal(msgObj.token, 'token-member-b');
    assert.equal(msgObj.notification, undefined);
    assert.equal((msgObj.android as Record<string, unknown>).notification, undefined);
    const dataObj = msgObj.data as Record<string, string>;
    assert.equal(dataObj.type, 'community_mention');
    assert.equal(dataObj.sender_id, senderId);
    assert.equal(dataObj.channel_id, 'hiqeo_mentions');
  } finally {
    globalThis.fetch = origFetch;
  }

  await app.close();
});

test('Anonymous device registration, login dedup migration, nearby SOS dispatch, and GPX endpoint', async () => {
  const ctx = createMockContext();
  const anonDevices = new Map<string, { device_id: string; fcm_token: string; lat: number | null; lon: number | null }>();
  const origQuery = ctx.db.query.bind(ctx.db);
  ctx.db.query = async <T extends Record<string, unknown>>(sql: string, params?: unknown[]) => {
    if (sql.includes('SELECT user_id::text AS id FROM public.user_fcm_tokens')) {
      return { rows: [], rowCount: 0 };
    }
    if (sql.includes('INSERT INTO public.anonymous_device_registrations')) {
      const deviceId = String(params?.[0] ?? '');
      anonDevices.set(deviceId, {
        device_id: deviceId,
        fcm_token: String(params?.[1] ?? ''),
        lat: (params?.[2] as number | null) ?? null,
        lon: (params?.[3] as number | null) ?? null,
      });
      return { rows: [], rowCount: 1 };
    }
    if (sql.includes('DELETE FROM public.anonymous_device_registrations')) {
      const tok = String(params?.[0] ?? '');
      const did = params?.[1] ? String(params[1]) : null;
      for (const [k, v] of anonDevices.entries()) {
        if (v.fcm_token === tok || (did && v.device_id === did)) {
          anonDevices.delete(k);
        }
      }
      return { rows: [], rowCount: 1 };
    }
    if (sql.includes('FROM public.anonymous_device_registrations') && sql.includes('ST_DWithin')) {
      return {
        rows: [
          { device_id: 'anon-dev-12345678', fcm_token: 'anon-fcm-token-1', distance_m: 950.2 },
          { device_id: 'anon-dev-dup', fcm_token: 'logged-in-nearby-token', distance_m: 1100.0 },
        ] as unknown as T[],
        rowCount: 2,
      };
    }
    if (sql.includes('FROM public.user_device_locations') && sql.includes('ST_DWithin')) {
      return {
        rows: [{ user_id: '44444444-4444-4444-8444-444444444444', distance_m: 800.0 } as unknown as T],
        rowCount: 1,
      };
    }
    if (sql.includes('SET push_dispatched_at = now()')) {
      return { rows: [{ id: String(params?.[0] ?? '') } as unknown as T], rowCount: 1 };
    }
    if (sql.includes('FROM public.user_fcm_tokens')) {
      const ids = (params?.[0] as string[] | undefined) ?? [];
      const rows = ids.includes('44444444-4444-4444-8444-444444444444')
        ? [{ user_id: '44444444-4444-4444-8444-444444444444', token: 'logged-in-nearby-token' }]
        : [];
      return { rows: rows as unknown as T[], rowCount: rows.length };
    }
    if (sql.includes('FROM public.trail_gpx_files')) {
      const tid = String(params?.[0] ?? '');
      if (tid === 'sagara_sagara') {
        return {
          rows: [
            {
              trail_id: 'sagara_sagara',
              mountain_id: 'sagara',
              gpx_filename: 'SAGARA VIA SAGARA.gpx',
              gpx_content: '<?xml version="1.0"?><gpx version="1.1"></gpx>',
              gpx_version: 2,
              gpx_checksum: 'a'.repeat(64),
              gpx_size_bytes: 47,
              updated_at: new Date().toISOString(),
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      return { rows: [], rowCount: 0 };
    }
    return origQuery<T>(sql, params);
  };

  const app = await buildApp(ctx);
  // Anonymous device can register without auth token
  const anonReg = await app.inject({
    method: 'POST',
    url: '/v1/presence/anonymous-device',
    payload: {
      device_id: 'anon-dev-12345678',
      fcm_token: 'anon-fcm-token-1234567890',
      platform: 'android',
      lat: -7.454,
      lon: 110.44,
      accuracy_m: 15,
    },
  });
  assert.equal(anonReg.statusCode, 200);
  assert.equal(anonDevices.has('anon-dev-12345678'), true);

  // Null Island coordinates rejected
  const nullIslandRes = await app.inject({
    method: 'POST',
    url: '/v1/presence/anonymous-device',
    payload: {
      device_id: 'anon-dev-12345678',
      fcm_token: 'anon-fcm-token-1234567890',
      lat: 0,
      lon: 0,
    },
  });
  assert.equal(nullIslandRes.statusCode, 400);

  // When anonymous device signs in, POST /v1/notifications/fcm-token cleans up anonymous entry
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );
  const loginReg = await app.inject({
    method: 'POST',
    url: '/v1/notifications/fcm-token',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      token: 'anon-fcm-token-1234567890',
      platform: 'android',
      device_id: 'anon-dev-12345678',
    },
  });
  assert.equal(loginReg.statusCode, 200);
  assert.equal(anonDevices.has('anon-dev-12345678'), false);

  // SOS activate includes both logged-in + anonymous nearby devices & worker deduplicates by fcm_token
  const sosRes = await app.inject({
    method: 'POST',
    url: '/v1/sos/activate',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: '99999999-9999-4999-8999-999999999901',
      lat: -7.454,
      lon: 110.44,
      sos_mode: 'nearby',
      mountain_name: 'Gunung Merbabu',
    },
  });
  assert.equal(sosRes.statusCode, 200);
  assert.equal(sosRes.json().nearbyCount, 3);
  assert.equal(sosRes.json().anonymousNearbyCount, 2);

  const sosJob = JSON.parse(ctx.jobs.find((j) => j.includes('"type":"fcm_sos"'))!);
  const origFetch = globalThis.fetch;
  const sosTokensSent: string[] = [];
  globalThis.fetch = (async (url: string | URL, init?: RequestInit) => {
    const u = String(url);
    if (u.includes('oauth2.googleapis.com/token')) {
      return new Response(JSON.stringify({ access_token: 'fcm-tok', expires_in: 3600 }), { status: 200 });
    }
    if (u.includes('fcm.googleapis.com')) {
      const parsed = JSON.parse(String(init?.body ?? '{}')) as { message: { token: string } };
      sosTokensSent.push(parsed.message.token);
      return new Response(JSON.stringify({ name: 'ok' }), { status: 200 });
    }
    return new Response('{}', { status: 404 });
  }) as typeof fetch;

  try {
    const { generateKeyPairSync } = await import('node:crypto');
    const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
    await processWorkerJob(sosJob, {
      db: ctx.db,
      env: {
        ...ctx.env,
        FCM_PROJECT_ID: 'hiqeo-test',
        FCM_CLIENT_EMAIL: 'fcm@hiqeo-test.iam.gserviceaccount.com',
        FCM_PRIVATE_KEY: pem,
      },
      r2: ctx.r2,
    });
    // Duplicate token 'logged-in-nearby-token' sent once; unique anonymous token 'anon-fcm-token-1' sent once.
    assert.deepEqual(sosTokensSent, ['logged-in-nearby-token', 'anon-fcm-token-1']);
  } finally {
    globalThis.fetch = origFetch;
  }

  // GPX catalog API: 200 XML + ETag + 304 Not Modified + 404 unknown
  const gpxOk = await app.inject({ method: 'GET', url: '/v1/catalog/gpx/sagara_sagara' });
  assert.equal(gpxOk.statusCode, 200);
  assert.equal(gpxOk.headers['etag'], `"${'a'.repeat(64)}"`);
  assert.equal(gpxOk.headers['x-gpx-version'], '2');
  assert.ok(gpxOk.body.includes('<gpx version="1.1">'));

  const gpx304 = await app.inject({
    method: 'GET',
    url: '/v1/catalog/gpx/sagara_sagara',
    headers: { 'if-none-match': `"${'a'.repeat(64)}"` },
  });
  assert.equal(gpx304.statusCode, 304);

  const gpx404 = await app.inject({ method: 'GET', url: '/v1/catalog/gpx/unknown_trail' });
  assert.equal(gpx404.statusCode, 404);

  await app.close();
});

test('POST /v1/hikes/sync, /v1/strava/import, and GET /v1/leaderboard enforce minimum session distance', async () => {
  const ctx = createMockContext({ isPlus: false, plusPlanId: 'free' });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );
  const startedAt = new Date(Date.now() - 3_600_000).toISOString();
  const endedAt = new Date().toISOString();

  // Hiking 999m and 1000m rejected with 400 SESSION_DISTANCE_TOO_SHORT
  for (const dist of [999, 1000]) {
    const res = await app.inject({
      method: 'POST',
      url: '/v1/hikes/sync',
      headers: { authorization: `Bearer ${token}` },
      payload: {
        id: `short-hike-${dist}`,
        activity_type: 'hiking',
        distance_m: dist,
        moving_seconds: 900,
        started_at: startedAt,
        ended_at: endedAt,
      },
    });
    assert.equal(res.statusCode, 400);
    assert.equal(res.json().code, 'SESSION_DISTANCE_TOO_SHORT');
  }

  // Hiking 1001m accepted
  const validHike = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: 'valid-hike-1001',
      activity_type: 'hiking',
      distance_m: 1001,
      moving_seconds: 900,
      started_at: startedAt,
      ended_at: endedAt,
    },
  });
  assert.equal(validHike.statusCode, 200);

  // Jogging 499m rejected; 500m accepted
  const shortJog = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: 'short-jog-499',
      activity_type: 'jogging',
      distance_m: 499,
      moving_seconds: 180,
      started_at: startedAt,
      ended_at: endedAt,
    },
  });
  assert.equal(shortJog.statusCode, 400);
  assert.equal(shortJog.json().code, 'SESSION_DISTANCE_TOO_SHORT');

  const validJog = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: 'valid-jog-500',
      activity_type: 'jogging',
      distance_m: 500,
      moving_seconds: 180,
      started_at: startedAt,
      ended_at: endedAt,
    },
  });
  assert.equal(validJog.statusCode, 200);

  // Strava import rejects short hiking (1000m) and short jogging (499m) before DB insert
  const shortStravaHike = await app.inject({
    method: 'POST',
    url: '/v1/strava/import',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      external_key: 'strava_short_hike',
      source_format: 'gpx',
      activity_type: 'hiking',
      trail_name: 'Pendakian Pendek',
      distance_m: 1000,
      moving_seconds: 900,
      started_at: startedAt,
      ended_at: endedAt,
    },
  });
  assert.equal(shortStravaHike.statusCode, 400);
  assert.equal(shortStravaHike.json().code, 'SESSION_DISTANCE_TOO_SHORT');

  const shortStravaJog = await app.inject({
    method: 'POST',
    url: '/v1/strava/import',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      external_key: 'strava_short_jog',
      source_format: 'gpx',
      activity_type: 'jogging',
      trail_name: 'Jogging Pendek',
      distance_m: 499,
      moving_seconds: 180,
      started_at: startedAt,
      ended_at: endedAt,
    },
  });
  assert.equal(shortStravaJog.statusCode, 400);
  assert.equal(shortStravaJog.json().code, 'SESSION_DISTANCE_TOO_SHORT');

  // Leaderboard query explicitly filters hs.distance_m > 1000
  const lbRes = await app.inject({
    method: 'GET',
    url: '/v1/leaderboard?category=mountains&period=yearly',
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(lbRes.statusCode, 200);
  const lbQuery = ctx.queries.find((q) => q.sql.includes('FROM public.hike_sessions hs'));
  assert.ok(lbQuery?.sql.includes('hs.distance_m > $1'));
  assert.equal(lbQuery?.params?.[0], 1000);

  await app.close();
});
