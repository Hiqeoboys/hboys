import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import { signAccessToken } from '../services/jwt.js';
import type { OAuthVerifier } from '../services/oauth.js';
import type { R2Service } from '../services/r2.js';

interface AuditRecord {
  adminId: string;
  action: string;
  targetTable: string;
  targetId: string;
  beforeSnapshot: Record<string, unknown> | null;
  afterSnapshot: Record<string, unknown> | null;
  ipAddress: string | null;
  userAgent: string | null;
}

interface SecurityEventRecord {
  eventType: string;
  severity: string;
  riskScore: number;
  ipAddress: string | null;
  userId: string | null;
  targetEndpoint: string;
  evidenceSummary: string;
}

interface AppErrorRecord {
  source: string;
  level: string;
  errorCode: string | null;
  message: string;
  stackTrace: string | null;
  metadata: Record<string, unknown>;
}

function createAdminMonitorMockContext(opts: {
  actorId?: string;
  actorRole?: 'user' | 'moderator' | 'admin';
  targetUserId?: string;
} = {}) {
  const actorId = opts.actorId ?? 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const targetUserId = opts.targetUserId ?? 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  const kv = new Map<string, string>();
  const auditLogs: AuditRecord[] = [];
  const securityEvents: SecurityEventRecord[] = [];
  const appErrors: AppErrorRecord[] = [];
  const executedAdminSql: Array<{ sql: string; params?: unknown[] }> = [];
  let targetProfileRole: 'user' | 'moderator' | 'admin' = 'user';
  let targetRevokedAfter: string | null = null;

  const makePool = (recordAdminSql: boolean): DbPoolLike => ({
    async query<T extends Record<string, unknown>>(
      sql: string,
      params?: unknown[],
    ): Promise<QueryOutput<T>> {
      if (recordAdminSql) {
        executedAdminSql.push({ sql, params });
      }

      // Auth profile lookup
      if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
        const uid = String(params?.[0] ?? '');
        if (uid === actorId) {
          return {
            rows: [
              {
                id: actorId,
                email: 'ops@hiqeo.app',
                username: 'ops_admin',
                full_name: 'Ops Admin',
                role: opts.actorRole ?? 'admin',
                is_plus: true,
                plus_plan_id: 'lifetime',
                plus_expires_at: null,
                is_official: true,
                sessions_revoked_after: null,
                strava_import_count: 0,
              } as unknown as T,
            ],
            rowCount: 1,
          };
        }
        if (uid === targetUserId) {
          return {
            rows: [
              {
                id: targetUserId,
                email: 'hiker@example.com',
                username: 'hiker_one',
                full_name: 'Hiker One',
                role: targetProfileRole,
                is_plus: false,
                plus_plan_id: 'free',
                plus_expires_at: null,
                is_official: false,
                sessions_revoked_after: targetRevokedAfter,
                strava_import_count: 0,
              } as unknown as T,
            ],
            rowCount: 1,
          };
        }
        return { rows: [], rowCount: 0 };
      }

      // Admin audit log insert
      if (sql.includes('INSERT INTO public.admin_audit_logs')) {
        auditLogs.push({
          adminId: String(params?.[0] ?? ''),
          action: String(params?.[1] ?? ''),
          targetTable: String(params?.[3] ?? ''),
          targetId: String(params?.[4] ?? ''),
          beforeSnapshot: params?.[5] ? (JSON.parse(String(params[5])) as Record<string, unknown>) : null,
          afterSnapshot: params?.[6] ? (JSON.parse(String(params[6])) as Record<string, unknown>) : null,
          ipAddress: params?.[7] ? String(params[7]) : null,
          userAgent: params?.[8] ? String(params[8]) : null,
        });
        return { rows: [], rowCount: 1 };
      }

      // Security event insert
      if (sql.includes('INSERT INTO public.security_events')) {
        securityEvents.push({
          eventType: String(params?.[0] ?? ''),
          severity: String(params?.[1] ?? ''),
          riskScore: Number(params?.[2] ?? 0),
          ipAddress: params?.[3] ? String(params[3]) : null,
          userId: params?.[5] ? String(params[5]) : null,
          targetEndpoint: String(params?.[7] ?? ''),
          evidenceSummary: String(params?.[9] ?? ''),
        });
        return { rows: [{ id: 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee' } as unknown as T], rowCount: 1 };
      }

      // App error log insert
      if (sql.includes('INSERT INTO public.app_error_logs')) {
        appErrors.push({
          source: String(params?.[0] ?? ''),
          level: String(params?.[1] ?? ''),
          errorCode: params?.[2] ? String(params[2]) : null,
          message: String(params?.[3] ?? ''),
          stackTrace: params?.[4] ? String(params[4]) : null,
          metadata: params?.[14] ? (JSON.parse(String(params[14])) as Record<string, unknown>) : {},
        });
        return { rows: [{ id: 'ffffffff-ffff-4fff-8fff-ffffffffffff' } as unknown as T], rowCount: 1 };
      }

      // Blocked IP insert
      if (sql.includes('INSERT INTO public.blocked_ips')) {
        return {
          rows: [
            {
              id: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
              expires_at: String(params?.[4] ?? new Date(Date.now() + 3600_000).toISOString()),
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }

      // Revoke sessions updates
      if (sql.includes('SET sessions_revoked_after = $2::timestamptz')) {
        targetRevokedAfter = String(params?.[1] ?? new Date().toISOString());
        return { rows: [], rowCount: 1 };
      }
      if (sql.includes('UPDATE public.auth_refresh_tokens') && sql.includes('SET revoked_at = now()')) {
        return { rows: [], rowCount: 3 };
      }

      // Security event handle lookup + update
      if (sql.includes('FROM public.security_events') && sql.includes('FOR UPDATE')) {
        return {
          rows: [
            {
              id: String(params?.[0]),
              event_type: 'honeypot_hit',
              severity: 'high',
              status: 'open',
              mitigated_action: null,
              handler_notes: null,
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('UPDATE public.security_events')) {
        return {
          rows: [
            {
              id: String(params?.[0]),
              event_type: 'honeypot_hit',
              severity: 'high',
              status: String(params?.[1] ?? 'mitigated'),
              mitigated_action: 'marked_handled',
              handler_notes: params?.[2] ?? null,
              handled_by: actorId,
              handled_at: new Date().toISOString(),
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }

      // Admin DB explorer profiles list & detail & update
      if (sql.includes('FROM "public"."profiles"') && sql.includes('ORDER BY')) {
        return {
          rows: [
            {
              id: targetUserId,
              username: 'hiker_one',
              full_name: 'Hiker One',
              email: 'hiker@example.com',
              role: targetProfileRole,
              is_plus: false,
              plus_plan_id: 'free',
              plus_expires_at: null,
              is_official: false,
              stats_visibility: 'everyone',
              student_verified_at: null,
              student_verification_method: null,
              student_institution_domain: null,
              last_seen_at: null,
              created_at: '2026-12-01T00:00:00.000Z',
              updated_at: '2026-12-01T00:00:00.000Z',
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('FROM "public"."profiles"') && sql.includes('FOR UPDATE')) {
        return {
          rows: [
            {
              id: targetUserId,
              username: 'hiker_one',
              full_name: 'Hiker One',
              email: 'hiker@example.com',
              role: targetProfileRole,
              is_plus: false,
              plus_plan_id: 'free',
              password_hash: 'should-be-redacted-if-ever-present',
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('UPDATE "public"."profiles"')) {
        targetProfileRole = 'moderator';
        return {
          rows: [
            {
              id: targetUserId,
              username: 'hiker_one',
              full_name: 'Hiker One',
              email: 'hiker@example.com',
              role: 'moderator',
              is_plus: true,
              plus_plan_id: 'annual',
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }

      // Admin DB explorer soft delete on jejak_posts
      if (sql.includes('FROM "public"."jejak_posts"') && sql.includes('FOR UPDATE')) {
        return {
          rows: [
            {
              id: String(params?.[0]),
              author_id: targetUserId,
              caption: 'Spam post',
              is_hidden: false,
              deleted_at: null,
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('UPDATE "public"."jejak_posts"')) {
        return {
          rows: [
            {
              id: String(params?.[0]),
              author_id: targetUserId,
              caption: 'Spam post',
              is_hidden: true,
              deleted_at: new Date().toISOString(),
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }

      // Admin DB explorer typed confirm hard delete via SECURITY DEFINER RPC (zero direct table DELETE)
      if (sql.includes('public.admin_delete_allowlisted_row')) {
        const tbl = String(params?.[0] ?? '');
        const rowId = String(params?.[1] ?? '');
        const adminId = String(params?.[2] ?? '');
        const deletedSnapshot = { id: 42, term: 'badword', category: 'profanity', match_mode: 'exact' };
        auditLogs.push({
          adminId,
          action: 'db.row_deleted',
          targetTable: tbl,
          targetId: rowId,
          beforeSnapshot: deletedSnapshot,
          afterSnapshot: null,
          ipAddress: params?.[4] ? String(params[4]) : null,
          userAgent: params?.[5] ? String(params[5]) : null,
        });
        return { rows: [{ deleted_row: deletedSnapshot } as unknown as T], rowCount: 1 };
      }

      // Password login query (return empty so login fails for spray test)
      if (sql.includes('WHERE lower(email) = lower($1)')) {
        return { rows: [], rowCount: 0 };
      }

      return { rows: [], rowCount: 0 };
    },
  });

  const db = makePool(false);
  const adminDb = makePool(true);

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
    async lpush() {
      return 1;
    },
    async publish() {
      return 1;
    },
  };

  const r2: R2Service = {
    isConfigured: () => false,
    async presignPut() {
      throw new Error('not needed');
    },
    async presignGet() {
      throw new Error('not needed');
    },
    async deleteObjects() {},
    isSafePublicUrl: () => true,
  };

  const oauth: OAuthVerifier = {
    async verifyGoogleIdToken() {
      throw new Error('not needed');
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
    ADMIN_DATABASE_URL: 'postgresql://hiqeo_admin_panel:secret@127.0.0.1:5432/hiqeo',
  });

  return {
    env,
    db,
    adminDb,
    redis,
    r2,
    oauth,
    kv,
    actorId,
    targetUserId,
    auditLogs,
    securityEvents,
    appErrors,
    executedAdminSql,
  };
}

test('ADMIN_DATABASE_URL rejects superuser postgres role at env load time', () => {
  assert.throws(
    () =>
      loadEnv({
        NODE_ENV: 'production',
        DATABASE_URL: 'postgresql://hiqeo_app:pass@127.0.0.1:5432/hiqeo',
        ADMIN_DATABASE_URL: 'postgresql://postgres:superpass@127.0.0.1:5432/hiqeo',
        REDIS_URL: 'redis://127.0.0.1:6379',
        JWT_ACCESS_SECRET: 'a'.repeat(36),
        JWT_REFRESH_SECRET: 'b'.repeat(36),
        ACADEMIC_EMAIL_PEPPER: 'c'.repeat(24),
        SOS_SIGNING_SECRET: 'd'.repeat(24),
        CORS_ALLOWED_ORIGINS: 'https://hiqeo.app',
      }),
    /superuser/,
  );
});

test('Admin DB Explorer enforces allowlist, parameterized queries, masking, RBAC, and atomic redacted audit', async () => {
  const ctx = createAdminMonitorMockContext({ actorRole: 'admin' });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    adminDb: ctx.adminDb,
    adminDbIsolated: true,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  const adminToken = await signAccessToken(
    { id: ctx.actorId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );

  // 1. Metadata exposes isolated pool status and excludes secret tables
  const metaRes = await app.inject({
    method: 'GET',
    url: '/v1/admin/db/tables',
    headers: { authorization: `Bearer ${adminToken}` },
  });
  assert.equal(metaRes.statusCode, 200);
  const metaJson = metaRes.json() as {
    roleIsolation: string;
    maxRowsPerRequest: number;
    excludedTables: string[];
  };
  assert.equal(metaJson.roleIsolation, 'dedicated_pool');
  assert.equal(metaJson.maxRowsPerRequest, 100);
  assert.ok(metaJson.excludedTables.includes('auth_refresh_tokens'));
  assert.ok(metaJson.excludedTables.includes('admin_audit_logs'));

  // 2. Non-allowlisted / sensitive / SQLi table names are strictly rejected
  for (const badTable of ['auth_refresh_tokens', 'admin_audit_logs', 'profiles;DROP TABLE profiles']) {
    const blocked = await app.inject({
      method: 'GET',
      url: `/v1/admin/db/tables/${encodeURIComponent(badTable)}/rows`,
      headers: { authorization: `Bearer ${adminToken}` },
    });
    assert.equal(blocked.statusCode, 403);
    assert.equal(blocked.json().code, 'TABLE_NOT_ALLOWLISTED');
  }

  // 3. List sensitive table (profiles) clamps limit <= 100, masks email, uses params, and logs db.read_sensitive
  const sqliSearchBlocked = await app.inject({
    method: 'GET',
    url: `/v1/admin/db/tables/profiles/rows?q=${encodeURIComponent("hiker' OR 1=1--")}`,
    headers: { authorization: `Bearer ${adminToken}` },
  });
  assert.equal(sqliSearchBlocked.statusCode, 400);
  assert.equal(sqliSearchBlocked.json().code, 'SQLI_PAYLOAD_REJECTED');

  const listRes = await app.inject({
    method: 'GET',
    url: `/v1/admin/db/tables/profiles/rows?limit=9999&q=${encodeURIComponent("O'Brien_%")}`,
    headers: {
      authorization: `Bearer ${adminToken}`,
      'user-agent': 'HiqeoAdminTest/1.0',
    },
  });
  assert.equal(listRes.statusCode, 200);
  const listBody = listRes.json() as { limit: number; rows: Array<Record<string, unknown>> };
  assert.equal(listBody.limit, 100);
  assert.equal(listBody.rows[0]?.email, 'hi***@example.com');
  assert.equal(listBody.rows[0]?.password_hash, undefined);
  assert.ok(ctx.auditLogs.some((a) => a.action === 'db.read_sensitive' && a.targetTable === 'profiles'));

  // Confirm raw search input was NEVER interpolated into SQL
  const selectCall = ctx.executedAdminSql.find((q) => q.sql.includes('FROM "public"."profiles"'));
  assert.ok(selectCall);
  assert.equal(selectCall.sql.includes("O'Brien"), false);
  assert.ok(selectCall.sql.includes('ILIKE $1'));

  // 4. Reject disallowed column update (password_hash) and self-demotion
  const badColRes = await app.inject({
    method: 'PATCH',
    url: `/v1/admin/db/tables/profiles/rows/${ctx.targetUserId}`,
    headers: { authorization: `Bearer ${adminToken}` },
    payload: { values: { password_hash: 'hacked' } },
  });
  assert.equal(badColRes.statusCode, 400);
  assert.equal(badColRes.json().code, 'DISALLOWED_COLUMNS');

  const selfDemoteRes = await app.inject({
    method: 'PATCH',
    url: `/v1/admin/db/tables/profiles/rows/${ctx.actorId}`,
    headers: { authorization: `Bearer ${adminToken}` },
    payload: { values: { role: 'user' } },
  });
  assert.equal(selfDemoteRes.statusCode, 400);
  assert.equal(selfDemoteRes.json().code, 'SELF_ROLE_CHANGE_FORBIDDEN');

  // 5. Valid update on profiles records redacted before/after snapshot in admin_audit_logs
  const patchRes = await app.inject({
    method: 'PATCH',
    url: `/v1/admin/db/tables/profiles/rows/${ctx.targetUserId}`,
    headers: {
      authorization: `Bearer ${adminToken}`,
      'user-agent': 'HiqeoAdminTest/1.0',
    },
    payload: {
      values: { role: 'moderator', is_plus: true, plus_plan_id: 'annual' },
      reason: 'Promosi moderator lapangan',
    },
  });
  assert.equal(patchRes.statusCode, 200);
  const updateAudit = ctx.auditLogs.find((a) => a.action === 'db.row_updated');
  assert.ok(updateAudit);
  assert.equal(updateAudit.targetTable, 'profiles');
  assert.equal(updateAudit.beforeSnapshot?.password_hash, '[REDACTED]');
  assert.equal(updateAudit.afterSnapshot?.role, 'moderator');
  assert.equal(updateAudit.userAgent, 'HiqeoAdminTest/1.0');

  // 6. Soft-delete on jejak_posts & typed-confirmation hard-delete on blocked_terms
  const postId = '11111111-2222-4333-8444-555555555555';
  const softDelRes = await app.inject({
    method: 'DELETE',
    url: `/v1/admin/db/tables/jejak_posts/rows/${postId}`,
    headers: { authorization: `Bearer ${adminToken}` },
    payload: { reason: 'Konten melanggar pedoman komunitas' },
  });
  assert.equal(softDelRes.statusCode, 200);
  assert.equal(softDelRes.json().mode, 'soft');
  assert.ok(ctx.auditLogs.some((a) => a.action === 'db.row_soft_deleted' && a.targetId === postId));

  const badConfirmRes = await app.inject({
    method: 'DELETE',
    url: '/v1/admin/db/tables/blocked_terms/rows/42',
    headers: { authorization: `Bearer ${adminToken}` },
    payload: { reason: 'Duplikat kata', confirm_text: 'WRONG' },
  });
  assert.equal(badConfirmRes.statusCode, 400);
  assert.equal(badConfirmRes.json().code, 'CONFIRMATION_MISMATCH');

  const okConfirmRes = await app.inject({
    method: 'DELETE',
    url: '/v1/admin/db/tables/blocked_terms/rows/42',
    headers: { authorization: `Bearer ${adminToken}` },
    payload: { reason: 'Duplikat kata', confirm_text: 'DELETE blocked_terms:42' },
  });
  assert.equal(okConfirmRes.statusCode, 200);
  assert.equal(okConfirmRes.json().mode, 'hard');
  assert.ok(ctx.auditLogs.some((a) => a.action === 'db.row_deleted' && a.targetTable === 'blocked_terms'));

  // 7. Moderator role is denied from Database Explorer
  const modCtx = createAdminMonitorMockContext({ actorRole: 'moderator' });
  const modApp = await buildApp({
    env: modCtx.env,
    db: modCtx.db,
    redis: modCtx.redis,
    r2: modCtx.r2,
    oauth: modCtx.oauth,
    logger: false,
  });
  const modToken = await signAccessToken(
    { id: modCtx.actorId, role: 'moderator', is_plus: false, plus_plan_id: 'free' },
    modCtx.env,
  );
  const modRes = await modApp.inject({
    method: 'GET',
    url: '/v1/admin/db/tables',
    headers: { authorization: `Bearer ${modToken}` },
  });
  assert.equal(modRes.statusCode, 403);
  assert.equal(modRes.json().code, 'ADMIN_ONLY');

  await Promise.all([app.close(), modApp.close()]);
});

test('Telemetry error ingest scrubs secrets/PII and enforces strict validation & rate limits', async () => {
  const ctx = createAdminMonitorMockContext();
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  // Reject spoofed backend source
  const spoofRes = await app.inject({
    method: 'POST',
    url: '/v1/telemetry/errors',
    payload: { source: 'backend', level: 'fatal', message: 'spoofed' },
  });
  assert.equal(spoofRes.statusCode, 400);

  // Valid Flutter crash report with secret/PII gets scrubbed before DB insert
  const ingestRes = await app.inject({
    method: 'POST',
    url: '/v1/telemetry/errors',
    payload: {
      source: 'flutter',
      level: 'fatal',
      error_code: 'GPS_STREAM_CRASH',
      message:
        'Auth failed for user@hiqeo.app phone +6281234567890 with Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijklmnop',
      stack_trace: 'at track.dart:42?X-Amz-Signature=deadbeef12345',
      route: '/tracking',
      platform: 'android',
      app_version: '2.4.0',
      metadata: {
        access_token: 'super-secret-token',
        screen: 'tracking_active',
      },
    },
  });
  assert.equal(ingestRes.statusCode, 202);
  assert.equal(ctx.appErrors.length, 1);
  const saved = ctx.appErrors[0];
  assert.equal(saved.source, 'flutter');
  assert.equal(saved.message.includes('user@hiqeo.app'), false);
  assert.equal(saved.message.includes('081234567890'), false);
  assert.equal(saved.message.includes('eyJhbGci'), false);
  assert.equal(saved.stackTrace?.includes('deadbeef12345'), false);
  assert.equal(saved.metadata.access_token, '[REDACTED]');
  assert.equal(saved.metadata.screen, 'tracking_active');

  await app.close();
});

test('Security monitor detects honeypots, injection probes, credential stuffing, GPS anomalies, and enforces IP block + session revocation', async () => {
  const ctx = createAdminMonitorMockContext({ actorRole: 'admin' });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  const adminToken = await signAccessToken(
    { id: ctx.actorId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );
  const userToken = await signAccessToken(
    { id: ctx.targetUserId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  // 1. Honeypot hit
  const hpRes = await app.inject({
    method: 'GET',
    url: '/.env',
    remoteAddress: '198.51.100.10',
  });
  assert.equal(hpRes.statusCode, 404);
  assert.ok(ctx.securityEvents.some((e) => e.eventType === 'honeypot_hit' && e.severity === 'high'));

  // 2. SQLi / SSRF probe detection
  await app.inject({
    method: 'GET',
    url: '/v1/catalog/mountains?q=rinjani%27%20OR%201=1--',
    remoteAddress: '198.51.100.11',
  });
  assert.ok(ctx.securityEvents.some((e) => e.eventType === 'injection_probe' && e.severity === 'critical'));

  // 3. Credential stuffing across 5 distinct accounts from one IP
  for (let i = 1; i <= 5; i++) {
    await app.inject({
      method: 'POST',
      url: '/v1/auth/password',
      remoteAddress: '198.51.100.12',
      payload: { email: `victim${i}@example.com`, password: 'wrongpassword' },
    });
  }
  assert.ok(
    ctx.securityEvents.some(
      (e) => e.eventType === 'auth_bruteforce' && e.severity === 'critical' && e.riskScore >= 90,
    ),
  );

  // 4. Hiqeo domain GPS speed anomaly
  const now = Date.now();
  const gpsRes = await app.inject({
    method: 'POST',
    url: '/v1/hikes/sync',
    remoteAddress: '198.51.100.13',
    headers: { authorization: `Bearer ${userToken}` },
    payload: {
      id: 'spoof-gps-1',
      activity_type: 'hiking',
      distance_m: 15_000,
      moving_seconds: 600,
      started_at: new Date(now - 700_000).toISOString(),
      ended_at: new Date(now - 60_000).toISOString(),
    },
  });
  assert.equal(gpsRes.statusCode, 400);
  assert.equal(gpsRes.json().code, 'HIKE_SESSION_SPEED_UNREALISTIC');
  assert.ok(ctx.securityEvents.some((e) => e.eventType === 'gps_speed_anomaly'));

  // 5. Quick IR action: Block offending IP temporarily -> immediately blocks subsequent requests with 403
  const ownIpBlock = await app.inject({
    method: 'POST',
    url: '/v1/admin/monitoring/actions/block-ip',
    remoteAddress: '203.0.113.1',
    headers: { authorization: `Bearer ${adminToken}` },
    payload: { ip_address: '203.0.113.1', duration_minutes: 60, reason: 'Self block test' },
  });
  assert.equal(ownIpBlock.statusCode, 400);
  assert.equal(ownIpBlock.json().code, 'CANNOT_BLOCK_OWN_IP');

  const blockRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/monitoring/actions/block-ip',
    remoteAddress: '203.0.113.1',
    headers: { authorization: `Bearer ${adminToken}` },
    payload: {
      ip_address: '198.51.100.10',
      duration_minutes: 60,
      reason: 'Scanning /.env honeypot',
    },
  });
  assert.equal(blockRes.statusCode, 201);
  assert.ok(ctx.auditLogs.some((a) => a.action === 'security.ip_blocked'));

  const blockedAttempt = await app.inject({
    method: 'GET',
    url: '/v1/catalog/mountains',
    remoteAddress: '198.51.100.10',
  });
  assert.equal(blockedAttempt.statusCode, 403);
  assert.equal(blockedAttempt.json().code, 'IP_TEMPORARILY_BLOCKED');

  // 6. Quick IR action: Revoke all sessions -> immediately rejects existing valid user JWT with 401 SESSION_REVOKED
  const revokeRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/monitoring/actions/revoke-sessions',
    remoteAddress: '203.0.113.1',
    headers: { authorization: `Bearer ${adminToken}` },
    payload: {
      user_id: ctx.targetUserId,
      reason: 'Indikasi manipulasi GPS berulang',
    },
  });
  assert.equal(revokeRes.statusCode, 200);
  assert.equal(revokeRes.json().revokedTokens, 3);
  assert.ok(ctx.auditLogs.some((a) => a.action === 'security.sessions_revoked'));

  const revokedUserReq = await app.inject({
    method: 'GET',
    url: '/v1/hikes',
    remoteAddress: '203.0.113.99',
    headers: { authorization: `Bearer ${userToken}` },
  });
  assert.equal(revokedUserReq.statusCode, 401);
  assert.equal(revokedUserReq.json().code, 'SESSION_REVOKED');

  // 7. Quick IR action: Mark security event handled
  const handleRes = await app.inject({
    method: 'PATCH',
    url: '/v1/admin/monitoring/events/eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee/handle',
    remoteAddress: '203.0.113.1',
    headers: { authorization: `Bearer ${adminToken}` },
    payload: { status: 'mitigated', notes: 'IP sudah diblokir 1 jam' },
  });
  assert.equal(handleRes.statusCode, 200);
  assert.ok(ctx.auditLogs.some((a) => a.action === 'security.event_handled'));

  await app.close();
});
