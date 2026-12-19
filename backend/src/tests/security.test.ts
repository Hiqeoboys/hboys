import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import { rotateRefreshToken, signAccessToken } from '../services/jwt.js';
import type { OAuthVerifier } from '../services/oauth.js';
import type { R2Service } from '../services/r2.js';

function createSecurityMockContext(opts: {
  userId?: string;
  role?: 'user' | 'moderator' | 'admin';
  isPlus?: boolean;
  plusPlanId?: string;
  initialStravaCount?: number;
  corsAllowedOrigins?: string;
  customQuery?: (
    sql: string,
    params: unknown[] | undefined,
    fallback: () => Promise<QueryOutput<Record<string, unknown>>>,
  ) => Promise<QueryOutput<Record<string, unknown>>>;
} = {}) {
  const userId = opts.userId ?? '11111111-1111-4111-8111-111111111111';
  const kv = new Map<string, string>();
  const jobs: string[] = [];
  const published: Array<{ channel: string; message: string }> = [];
  const queries: Array<{ sql: string; params?: unknown[] }> = [];
  const stravaImports = new Map<string, string>();
  let stravaCount = opts.initialStravaCount ?? 0;

  const baseQuery = async <T extends Record<string, unknown>>(
    sql: string,
    params?: unknown[],
  ): Promise<QueryOutput<T>> => {
    queries.push({ sql, params });
    if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
      return {
        rows: [
          {
            id: userId,
            email: 'audit@ui.ac.id',
            username: 'audit_user',
            full_name: 'Audit User',
            role: opts.role ?? 'user',
            is_plus: opts.isPlus ?? false,
            plus_plan_id: opts.plusPlanId ?? 'free',
            plus_expires_at:
              opts.isPlus ? new Date(Date.now() + 86_400_000).toISOString() : null,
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
    if (sql.includes('FROM public.hike_sessions') && sql.includes('count(*)')) {
      return { rows: [{ cnt: 0 } as unknown as T], rowCount: 1 };
    }
    if (sql.includes('FROM public.r2_upload_events')) {
      return { rows: [{ hourly_count: 0, daily_bytes: '0' } as unknown as T], rowCount: 1 };
    }
    return { rows: [], rowCount: 0 };
  };

  const db: DbPoolLike = {
    async query<T extends Record<string, unknown>>(
      sql: string,
      params?: unknown[],
    ): Promise<QueryOutput<T>> {
      if (opts.customQuery) {
        return opts.customQuery(sql, params, () => baseQuery<Record<string, unknown>>(sql, params)) as Promise<QueryOutput<T>>;
      }
      return baseQuery<T>(sql, params);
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
    async lpush(_k, ...vals) {
      jobs.push(...vals);
      return jobs.length;
    },
    async publish(channel, message) {
      published.push({ channel, message });
      return 1;
    },
  };

  const r2: R2Service = {
    isConfigured: () => true,
    async presignPut(input) {
      const objectKey = `${input.kind}/${input.userId}/file.webp`;
      return {
        uploadUrl: `https://r2.example.com/put/${objectKey}`,
        publicUrl: `https://cdn.hiqeo.app/${objectKey}`,
        objectKey,
        bucketTier: 'public' as const,
        headers: { 'Content-Type': input.contentType },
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
      return {
        provider: 'google',
        subject: 'attacker-google-sub',
        email: 'victim@ui.ac.id',
        emailVerified: true,
        fullName: 'Victim',
        avatarUrl: null,
      };
    },
    async verifyAppleIdToken() {
      throw new Error('not needed');
    },
    async exchangeGoogleCode() {
      throw new Error('not needed');
    },
  };

  const env = loadEnv({
    NODE_ENV: 'test',
    R2_PUBLIC_BASE_URL: 'https://cdn.hiqeo.app',
    CORS_ALLOWED_ORIGINS: opts.corsAllowedOrigins ?? '',
    STRAVA_CLIENT_ID: '12345',
    STRAVA_CLIENT_SECRET: 'strava-test-secret',
  });

  return {
    env,
    db,
    redis,
    r2,
    oauth,
    kv,
    jobs,
    published,
    queries,
    userId,
  };
}

test('F-01: /v1/media/get-url, /v1/media/proxy, and /v1/admin/verifications block private KTM & unauthorized media reads', async () => {
  const ctx = createSecurityMockContext({ role: 'moderator' });
  const origQuery = ctx.db.query.bind(ctx.db);
  ctx.db.query = async <T extends Record<string, unknown>>(sql: string, params?: unknown[]) => {
    if (sql.includes('FROM public.student_verifications sv')) {
      return {
        rows: [
          {
            id: '99999999-9999-4999-8999-999999999999',
            user_id: '22222222-2222-4222-8222-222222222222',
            document_path: 'student-verifications/22222222-2222-4222-8222-222222222222/ktm.jpg',
            status: 'pending',
          } as unknown as T,
        ],
        rowCount: 1,
      };
    }
    if (sql.includes('count(*)::int AS count') && sql.includes('student_verifications')) {
      return { rows: [{ count: 1 } as unknown as T], rowCount: 1 };
    }
    return origQuery<T>(sql, params);
  };

  const app = await buildApp(ctx);
  const modToken = await signAccessToken(
    { id: ctx.userId, role: 'moderator', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  // Moderator cannot read private student verification document_path
  const listRes = await app.inject({
    method: 'GET',
    url: '/v1/admin/verifications',
    headers: { authorization: `Bearer ${modToken}` },
  });
  assert.equal(listRes.statusCode, 200);
  assert.equal(listRes.json().verifications[0].document_path, null);
  assert.equal(listRes.json().verifications[0].has_document, true);

  // Private KTM path blocked on both get-url & proxy
  for (const endpoint of ['/v1/media/get-url', '/v1/media/proxy']) {
    const ktmRes = await app.inject({
      method: 'POST',
      url: endpoint,
      headers: { authorization: `Bearer ${modToken}` },
      payload: {
        objectKey: 'student-verifications/22222222-2222-4222-8222-222222222222/ktm.jpg',
      },
    });
    assert.equal(ktmRes.statusCode, 403);
    assert.equal(ktmRes.json().code, 'FORBIDDEN_OBJECT_KEY');

    // Foreign private jejak-media blocked
    const jejakRes = await app.inject({
      method: 'POST',
      url: endpoint,
      headers: { authorization: `Bearer ${modToken}` },
      payload: {
        objectKey: 'jejak-media/22222222-2222-4222-8222-222222222222/secret.webp',
      },
    });
    assert.equal(jejakRes.statusCode, 403);

    // Unvisited community-media blocked
    const commRes = await app.inject({
      method: 'POST',
      url: endpoint,
      headers: { authorization: `Bearer ${modToken}` },
      payload: {
        objectKey: 'community-media/33333333-3333-4333-8333-333333333333/file.webp',
      },
    });
    assert.equal(commRes.statusCode, 403);

    // Path traversal blocked
    const travRes = await app.inject({
      method: 'POST',
      url: endpoint,
      headers: { authorization: `Bearer ${modToken}` },
      payload: { objectKey: 'avatars/../student-verifications/a.jpg' },
    });
    assert.equal(travRes.statusCode, 400);
    assert.equal(travRes.json().code, 'INVALID_OBJECT_KEY');
  }

  // Own/public avatar is allowed on get-url
  const okAvatar = await app.inject({
    method: 'POST',
    url: '/v1/media/get-url',
    headers: { authorization: `Bearer ${modToken}` },
    payload: { objectKey: `avatars/${ctx.userId}.webp` },
  });
  assert.equal(okAvatar.statusCode, 200);
  await app.close();
});

test('F-02 & F-03: /v1/hikes/sync enforces Free 3x Strava limit, blocks source hijack, and verifies GPS tracks/metrics', async () => {
  const ctx = createSecurityMockContext({
    isPlus: false,
    plusPlanId: 'free',
    initialStravaCount: 3,
  });
  const app = await buildApp(ctx);
  const freeToken = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  // 1. Free user with 3 used Strava imports cannot bypass via /v1/hikes/sync
  const stravaBypassRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      id: 'strava-via-sync-4',
      source: 'strava',
      activity_type: 'hiking',
      distance_m: 4000,
      moving_seconds: 3600,
      started_at: new Date(Date.now() - 3_600_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(stravaBypassRes.statusCode, 403);
  assert.equal(stravaBypassRes.json().code, 'STRAVA_IMPORT_LIMIT_REACHED');

  // 2. Rejects impossible elevation > 8850m, future ended_at, and hiking speed > 4.5 m/s
  const futureRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      id: 'future-hike-1',
      distance_m: 5000,
      moving_seconds: 3600,
      started_at: new Date().toISOString(),
      ended_at: new Date(Date.now() + 86_400_000).toISOString(),
    },
  });
  assert.equal(futureRes.statusCode, 400);
  assert.equal(futureRes.json().code, 'INVALID_HIKE_TIMESTAMPS');

  const highEleRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      id: 'everest-plus-1',
      distance_m: 5000,
      moving_seconds: 3600,
      max_elevation_m: 99999,
      started_at: new Date(Date.now() - 4_000_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(highEleRes.statusCode, 400);

  const speedRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      id: 'fast-hike-1',
      activity_type: 'hiking',
      distance_m: 10000,
      moving_seconds: 1800, // 5.55 m/s > 4.5 m/s hiking max
      started_at: new Date(Date.now() - 3_600_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(speedRes.statusCode, 400);
  assert.equal(speedRes.json().code, 'HIKE_SESSION_SPEED_UNREALISTIC');

  // 3. Claims reached_summit with empty route_points -> leaderboard_eligible MUST be false
  const emptyTrackRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      id: 'forged-empty-track',
      activity_type: 'hiking',
      distance_m: 6000,
      moving_seconds: 7200,
      reached_summit: true,
      trail_distance_m: 6000,
      start_distance_m: 10,
      summit_distance_m: 10,
      route_points: [],
      started_at: new Date(Date.now() - 8_000_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(emptyTrackRes.statusCode, 200);
  assert.equal(emptyTrackRes.json().synced[0].leaderboard_eligible, false);

  // 4. Existing Strava session updated with source='hiqeo' remains strava & ineligible
  const origQuery = ctx.db.query.bind(ctx.db);
  ctx.db.query = async <T extends Record<string, unknown>>(sql: string, params?: unknown[]) => {
    if (sql.includes('SELECT id, local_uuid, source')) {
      return {
        rows: [{ id: 'existing-strava-id', local_uuid: 'existing-strava-id', source: 'strava' } as unknown as T],
        rowCount: 1,
      };
    }
    return origQuery<T>(sql, params);
  };
  const hijackRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      id: 'existing-strava-id',
      source: 'hiqeo',
      activity_type: 'hiking',
      distance_m: 6000,
      moving_seconds: 7200,
      reached_summit: true,
      trail_distance_m: 6000,
      start_distance_m: 10,
      summit_distance_m: 10,
      route_points: [
        [-7.5, 110.4],
        [-7.446, 110.4],
      ],
      started_at: new Date(Date.now() - 8_000_000).toISOString(),
      ended_at: new Date().toISOString(),
    },
  });
  assert.equal(hijackRes.statusCode, 200);
  assert.equal(hijackRes.json().synced[0].leaderboard_eligible, false);
  await app.close();
});

test('F-04: /v1/sos/activate rejects foreign sosId collision and enforces 3/15min rate limit', async () => {
  let activeOwner = '22222222-2222-4222-8222-222222222222';
  let hasCollision = true;
  const ctx = createSecurityMockContext({
    customQuery: async (sql, params, fallback) => {
      if (sql.includes('FROM public.sos_events') && sql.includes('WHERE id = $1')) {
        return hasCollision
          ? { rows: [{ id: params?.[0], author_id: activeOwner, push_dispatched_at: null }], rowCount: 1 }
          : { rows: [], rowCount: 0 };
      }
      if (sql.includes('INSERT INTO public.sos_events')) {
        return { rows: [{ id: params?.[0] }], rowCount: 1 };
      }
      return fallback();
    },
  });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  // Foreign sosId collision blocked with 403 and zero jobs dispatched
  const collisionRes = await app.inject({
    method: 'POST',
    url: '/v1/sos/activate',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: '77777777-7777-4777-8777-777777777777',
      lat: -7.454,
      lon: 110.44,
    },
  });
  assert.equal(collisionRes.statusCode, 403);
  assert.equal(collisionRes.json().code, 'SOS_ID_OWNERSHIP_CONFLICT');
  assert.equal(ctx.jobs.length, 0);

  // 4th distinct SOS activation within 15m triggers 429 rate limit
  hasCollision = false;
  for (let i = 1; i <= 3; i++) {
    const okRes = await app.inject({
      method: 'POST',
      url: '/v1/sos/activate',
      headers: { authorization: `Bearer ${token}` },
      payload: {
        id: `88888888-8888-4888-8888-88888888880${i}`,
        lat: -7.454,
        lon: 110.44,
      },
    });
    assert.equal(okRes.statusCode, 200);
  }
  const rateRes = await app.inject({
    method: 'POST',
    url: '/v1/sos/activate',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      id: '88888888-8888-4888-8888-888888888804',
      lat: -7.454,
      lon: 110.44,
    },
  });
  assert.equal(rateRes.statusCode, 429);
  assert.equal(rateRes.json().code, 'SOS_RATE_LIMITED');
  await app.close();
});

test('F-05: Password brute-force lockout, refresh reuse revocation, atomic OAuth exchange, and OAuth conflict guard', async () => {
  let revokeAllCalled = false;
  const ctx = createSecurityMockContext({
    customQuery: async (sql, params, fallback) => {
      if (sql.includes('FROM public.auth_refresh_tokens rt')) {
        return {
          rows: [
            {
              token_id: 'rt-revoked',
              user_id: '11111111-1111-4111-8111-111111111111',
              revoked_at: new Date().toISOString(),
              expires_at: new Date(Date.now() + 86_400_000).toISOString(),
              role: 'user',
              is_plus: false,
              plus_plan_id: 'free',
            },
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('UPDATE public.auth_refresh_tokens') && sql.includes('WHERE user_id = $1')) {
        revokeAllCalled = true;
        return { rows: [], rowCount: 2 };
      }
      if (sql.includes('FROM public.profiles WHERE lower(email) = lower($1)')) {
        return { rows: [{ id: 'victim-uuid' }], rowCount: 1 };
      }
      if (sql.includes('INSERT INTO public.auth_identities') && sql.includes('ON CONFLICT (user_id, provider)')) {
        return { rows: [], rowCount: 0 };
      }
      return fallback();
    },
  });

  // 1. Refresh token reuse revokes all active tokens for user
  const rotated = await rotateRefreshToken(ctx.db, 'replayed-refresh-token-12345', ctx.env);
  assert.equal(rotated, null);
  assert.equal(revokeAllCalled, true);

  const app = await buildApp(ctx);

  // 2. Password brute-force lockout after 5 failures
  for (let i = 0; i < 5; i++) {
    const fail = await app.inject({
      method: 'POST',
      url: '/v1/auth/password',
      payload: { email: 'admin@hiqeo.app', password: 'wrongpassword' },
    });
    assert.equal(fail.statusCode, 401);
  }
  const locked = await app.inject({
    method: 'POST',
    url: '/v1/auth/password',
    payload: { email: 'admin@hiqeo.app', password: 'wrongpassword' },
  });
  assert.equal(locked.statusCode, 429);
  assert.equal(locked.json().code, 'TOO_MANY_LOGIN_ATTEMPTS');

  // 3. OAuth provider conflict returns 409 instead of hijacking email-matched account
  const oauthConflict = await app.inject({
    method: 'POST',
    url: '/v1/auth/google',
    payload: { idToken: 'valid-looking-google-id-token' },
  });
  assert.equal(oauthConflict.statusCode, 409);
  assert.equal(oauthConflict.json().code, 'IDENTITY_PROVIDER_CONFLICT');

  // 4. Atomic OAuth one-time code exchange rejects concurrent double-redemption
  await ctx.redis.set('oauth:code:one-time-code-12345', JSON.stringify({ userId: ctx.userId }), 'EX', 90);
  const [ex1, ex2] = await Promise.all([
    app.inject({ method: 'POST', url: '/v1/auth/oauth/exchange', payload: { code: 'one-time-code-12345' } }),
    app.inject({ method: 'POST', url: '/v1/auth/oauth/exchange', payload: { code: 'one-time-code-12345' } }),
  ]);
  const exCodes = [ex1.statusCode, ex2.statusCode].sort();
  assert.deepEqual(exCodes, [200, 401]);
  await app.close();
});

test('F-06: OTP confirm uses FOR UPDATE lock and backup PUT validates decoded base64 size', async () => {
  let sawForUpdate = false;
  const ctx = createSecurityMockContext({
    isPlus: true,
    plusPlanId: 'annual',
    customQuery: async (sql, _params, fallback) => {
      if (sql.includes('FROM public.academic_email_otps') && sql.includes('FOR UPDATE')) {
        sawForUpdate = true;
        return {
          rows: [
            {
              id: 'otp-1',
              otp_salt: '0123456789abcdef0123456789abcdef',
              otp_hash: '00'.repeat(32),
              attempts: 5,
            },
          ],
          rowCount: 1,
        };
      }
      return fallback();
    },
  });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );

  const otpRes = await app.inject({
    method: 'POST',
    url: '/v1/plus/student-verification/otp/confirm',
    headers: { authorization: `Bearer ${token}` },
    payload: { email: 'student@ui.ac.id', otp: '123456' },
  });
  assert.equal(otpRes.statusCode, 400);
  assert.equal(otpRes.json().code, 'OTP_EXPIRED_OR_LOCKED');
  assert.equal(sawForUpdate, true);

  const oversizeB64 = Buffer.alloc(70000, 0x41).toString('base64');
  const backupRes = await app.inject({
    method: 'PUT',
    url: '/v1/backups/sessions/s-1',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      activity_type: 'hiking',
      started_at: new Date().toISOString(),
      bundle_gzip_b64: oversizeB64,
      bundle_bytes: 100,
    },
  });
  assert.equal(backupRes.statusCode, 400);
  await app.close();
});

test('F-07: Jejak blocks stranger access to private/hidden posts and validates media URLs', async () => {
  const ctx = createSecurityMockContext({ isPlus: true, plusPlanId: 'annual' });
  const app = await buildApp(ctx);
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );
  const privatePostId = '99999999-9999-4999-8999-999999999999';

  const commentRead = await app.inject({
    method: 'GET',
    url: `/v1/jejak/posts/${privatePostId}/comments`,
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(commentRead.statusCode, 404);

  const commentWrite = await app.inject({
    method: 'POST',
    url: `/v1/jejak/posts/${privatePostId}/comments`,
    headers: { authorization: `Bearer ${token}` },
    payload: { content: 'Intip komentar' },
  });
  assert.equal(commentWrite.statusCode, 404);

  const likeWrite = await app.inject({
    method: 'POST',
    url: `/v1/jejak/posts/${privatePostId}/like`,
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(likeWrite.statusCode, 404);

  // Rejects untrusted thumbnailUrl or mismatched publicUrl/objectKey
  const badThumb = await app.inject({
    method: 'POST',
    url: '/v1/jejak/posts',
    headers: { authorization: `Bearer ${token}` },
    payload: {
      caption: 'Foto puncak',
      media: [
        {
          objectKey: `jejak-media/${ctx.userId}/123_abc.webp`,
          publicUrl: `https://cdn.hiqeo.app/jejak-media/${ctx.userId}/123_abc.webp`,
          mediaType: 'image',
          contentType: 'image/webp',
          thumbnailUrl: 'https://evil.example/tracker.png',
        },
      ],
    },
  });
  assert.equal(badThumb.statusCode, 403);
  await app.close();
});

test('F-08 & F-09: Community blocks cross-community reply & external media, Strava OAuth state is single-use, and quota runs before fetch', async () => {
  const ctx = createSecurityMockContext({
    isPlus: true,
    plusPlanId: 'annual',
    customQuery: async (sql, _params, fallback) => {
      if (sql.includes('FROM public.community_members cm') && sql.includes('JOIN public.communities')) {
        return {
          rows: [{ community_name: 'Gunung ID', sender_name: 'Audit', avatar_url: null }],
          rowCount: 1,
        };
      }
      if (sql.includes('FROM public.community_messages m') && sql.includes('m.community_id = $2')) {
        return { rows: [], rowCount: 0 };
      }
      return fallback();
    },
  });
  const app = await buildApp(ctx);
  const plusToken = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );
  const commId = '22222222-2222-4222-8222-222222222222';

  // 1. Cross-community / pre-cutoff reply rejected
  const badReply = await app.inject({
    method: 'POST',
    url: `/v1/communities/${commId}/messages`,
    headers: { authorization: `Bearer ${plusToken}` },
    payload: {
      message_type: 'text',
      content: 'Reply lintas grup',
      reply_to_message_id: '33333333-3333-4333-8333-333333333333',
    },
  });
  assert.equal(badReply.statusCode, 400);
  assert.equal(badReply.json().code, 'INVALID_REPLY_TARGET');

  // 2. Non-R2 external media_url rejected
  const badMedia = await app.inject({
    method: 'POST',
    url: `/v1/communities/${commId}/messages`,
    headers: { authorization: `Bearer ${plusToken}` },
    payload: {
      message_type: 'image',
      media_url: 'https://evil.example/payload.webp',
    },
  });
  assert.equal(badMedia.statusCode, 403);
  assert.equal(badMedia.json().code, 'INVALID_MEDIA_URL');

  // 3. Strava OAuth state is single-use and rejects replay
  const startRes = await app.inject({
    method: 'GET',
    url: '/v1/strava/oauth/start',
    headers: { authorization: `Bearer ${plusToken}` },
  });
  assert.equal(startRes.statusCode, 200);
  const authUrl = new URL(startRes.json().authorizeUrl as string);
  const state = authUrl.searchParams.get('state')!;
  assert.ok(state);

  const origFetch = globalThis.fetch;
  let fetchCalled = 0;
  globalThis.fetch = (async () => {
    fetchCalled++;
    return new Response(
      JSON.stringify({
        access_token: 'st-acc',
        refresh_token: 'st-ref',
        expires_at: Math.floor(Date.now() / 1000) + 3600,
        athlete: { id: 1, firstname: 'A', lastname: 'B' },
      }),
      { status: 200 },
    );
  }) as typeof fetch;

  try {
    const cb1 = await app.inject({
      method: 'GET',
      url: `/v1/strava/oauth/callback?code=authcode&state=${encodeURIComponent(state)}`,
    });
    assert.equal(cb1.statusCode, 200);
    assert.equal(cb1.headers['cache-control'], 'no-store');
    assert.equal(cb1.headers['referrer-policy'], 'no-referrer');

    // Replay same state -> rejected before exchanging token
    const cbReplay = await app.inject({
      method: 'GET',
      url: `/v1/strava/oauth/callback?code=authcode&state=${encodeURIComponent(state)}`,
    });
    assert.equal(cbReplay.statusCode, 400);
    assert.equal(fetchCalled, 1);
  } finally {
    globalThis.fetch = origFetch;
    await app.close();
  }

  // 4. Pre-quota check on /v1/strava/activities/:activityId/import runs before Strava fetch
  const freeCtx = createSecurityMockContext({
    isPlus: false,
    plusPlanId: 'free',
    initialStravaCount: 3,
  });
  const freeApp = await buildApp(freeCtx);
  const freeToken = await signAccessToken(
    { id: freeCtx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    freeCtx.env,
  );
  let upstreamHit = false;
  const origFetch2 = globalThis.fetch;
  globalThis.fetch = (async () => {
    upstreamHit = true;
    return new Response('{}', { status: 200 });
  }) as typeof fetch;
  try {
    const quotaBlock = await freeApp.inject({
      method: 'POST',
      url: '/v1/strava/activities/987654/import',
      headers: { authorization: `Bearer ${freeToken}` },
    });
    assert.equal(quotaBlock.statusCode, 403);
    assert.equal(quotaBlock.json().code, 'STRAVA_IMPORT_LIMIT_REACHED');
    assert.equal(upstreamHit, false);
  } finally {
    globalThis.fetch = origFetch2;
    await freeApp.close();
  }
});

test('F-08 (WS) & F-11/F-14: WS rejects query token, CORS fails closed when empty, prod env requires all secrets', async () => {
  // 1. CORS fails closed when corsAllowedOrigins is empty
  const ctx = createSecurityMockContext({ corsAllowedOrigins: '' });
  const app = await buildApp(ctx);
  const corsRes = await app.inject({
    method: 'OPTIONS',
    url: '/health',
    headers: {
      origin: 'https://evil.example',
      'access-control-request-method': 'GET',
    },
  });
  assert.equal(corsRes.headers['access-control-allow-origin'], undefined);

  // 2. WebSocket rejects ?token=... query string (only Authorization header accepted)
  const token = await signAccessToken(
    { id: ctx.userId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );
  const address = await app.listen({ port: 0, host: '127.0.0.1' });
  const wsUrl = address.replace('http://', 'ws://') + `/v1/ws?token=${encodeURIComponent(token)}`;
  const closeCode = await new Promise<number>((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    ws.addEventListener('close', (ev) => resolve(ev.code));
    ws.addEventListener('error', () => {});
    setTimeout(() => reject(new Error('WS timeout')), 3000);
  });
  assert.equal(closeCode, 4001);
  await app.close();

  // 3. Production env throws when ACADEMIC_EMAIL_PEPPER, SOS_SIGNING_SECRET, or CORS wildcard is insecure
  assert.throws(() =>
    loadEnv({
      NODE_ENV: 'production',
      DATABASE_URL: 'postgresql://u:p@127.0.0.1:5432/hiqeo',
      REDIS_URL: 'redis://127.0.0.1:6379',
      JWT_ACCESS_SECRET: 'a'.repeat(32),
      JWT_REFRESH_SECRET: 'b'.repeat(32),
      CORS_ALLOWED_ORIGINS: 'https://hiqeo.app',
    }),
  );
  assert.throws(() =>
    loadEnv({
      NODE_ENV: 'production',
      DATABASE_URL: 'postgresql://u:p@127.0.0.1:5432/hiqeo',
      REDIS_URL: 'redis://127.0.0.1:6379',
      JWT_ACCESS_SECRET: 'a'.repeat(32),
      JWT_REFRESH_SECRET: 'b'.repeat(32),
      ACADEMIC_EMAIL_PEPPER: 'p'.repeat(32),
      SOS_SIGNING_SECRET: 's'.repeat(32),
      CORS_ALLOWED_ORIGINS: '*',
    }),
  );
});
