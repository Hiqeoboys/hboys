import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import test from 'node:test';
import { SignJWT } from 'jose';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import {
  computeBffHmacSignature,
  computeTotpCode,
  encryptMfaSecret,
  generateTotpSecret,
  hashAdminSessionToken,
} from '../services/adminSecurity.js';
import { signAccessToken } from '../services/jwt.js';
import type { OAuthVerifier } from '../services/oauth.js';
import type { R2Service } from '../services/r2.js';

const WEB_ROOT = resolve(process.cwd(), '../app/web');
const HAS_WEB_REPO = existsSync(resolve(WEB_ROOT, 'src'));
const INFRA_ROOT = resolve(process.cwd(), '../infra/ec2-ubuntu');

interface StoredSecurityEvent {
  id: string;
  event_type: string;
  severity: string;
  risk_score: number;
  status: string;
  ip_address: string | null;
  ip_hash: string;
  user_id: string | null;
  http_method: string | null;
  target_endpoint: string;
  user_agent: string | null;
  evidence_summary: string;
  evidence_metadata: Record<string, unknown>;
  created_at: string;
}

interface StoredAppError {
  id: string;
  source: string;
  level: string;
  error_code: string | null;
  message: string;
  stack_trace: string | null;
  fingerprint: string;
  route: string | null;
  platform: string | null;
  app_version: string | null;
  request_id: string | null;
  metadata: Record<string, unknown>;
  created_at: string;
}

interface StoredAdminSession {
  id: string;
  user_id: string;
  token_hash: string;
  mfa_verified_at: string | null;
  mfa_method: string | null;
  expires_at: string;
  revoked_at: string | null;
}

function createAuditHarness(opts: {
  nodeEnv?: 'test' | 'production';
  corsAllowedOrigins?: string;
  bffSecret?: string;
  requireBff?: boolean;
  requireSession?: boolean;
  requireMfa?: boolean;
  mfaSecret?: string;
  passkeyCredentialId?: string | null;
  throwRawPgOnTable?: string | null;
} = {}) {
  const adminId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const modId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  const freeUserId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
  const plusUserId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
  const otherAdminId = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';

  const kv = new Map<string, string>();
  const securityEvents: StoredSecurityEvent[] = [];
  const appErrors: StoredAppError[] = [];
  const adminSessions = new Map<string, StoredAdminSession>();
  const profiles = new Map<
    string,
    {
      id: string;
      email: string;
      username: string;
      full_name: string;
      role: 'admin' | 'moderator' | 'user';
      is_plus: boolean;
      plus_plan_id: string;
      plus_expires_at: string | null;
      is_official: boolean;
      stats_visibility: 'everyone' | 'friends' | 'none';
      sessions_revoked_after: string | null;
      password_hash: string;
    }
  >([
    [
      adminId,
      {
        id: adminId,
        email: 'admin@hiqeo.app',
        username: 'super_admin',
        full_name: 'Super Admin',
        role: 'admin',
        is_plus: true,
        plus_plan_id: 'lifetime',
        plus_expires_at: null,
        is_official: true,
        stats_visibility: 'everyone',
        sessions_revoked_after: null,
        password_hash: 'scrypt$0011223344556677$deadbeefdeadbeef',
      },
    ],
    [
      otherAdminId,
      {
        id: otherAdminId,
        email: 'admin2@hiqeo.app',
        username: 'second_admin',
        full_name: 'Second Admin',
        role: 'admin',
        is_plus: true,
        plus_plan_id: 'lifetime',
        plus_expires_at: null,
        is_official: true,
        stats_visibility: 'everyone',
        sessions_revoked_after: null,
        password_hash: 'scrypt$0011223344556677$deadbeefdeadbeef',
      },
    ],
    [
      modId,
      {
        id: modId,
        email: 'mod@hiqeo.app',
        username: 'field_mod',
        full_name: 'Field Moderator',
        role: 'moderator',
        is_plus: false,
        plus_plan_id: 'free',
        plus_expires_at: null,
        is_official: false,
        stats_visibility: 'everyone',
        sessions_revoked_after: null,
        password_hash: 'scrypt$0011223344556677$deadbeefdeadbeef',
      },
    ],
    [
      freeUserId,
      {
        id: freeUserId,
        email: 'free@example.com',
        username: 'free_hiker',
        full_name: 'Free Hiker',
        role: 'user',
        is_plus: false,
        plus_plan_id: 'free',
        plus_expires_at: null,
        is_official: false,
        stats_visibility: 'none',
        sessions_revoked_after: null,
        password_hash: 'scrypt$0011223344556677$deadbeefdeadbeef',
      },
    ],
    [
      plusUserId,
      {
        id: plusUserId,
        email: 'plus@example.com',
        username: 'plus_hiker',
        full_name: 'Plus Hiker',
        role: 'user',
        is_plus: true,
        plus_plan_id: 'annual',
        plus_expires_at: new Date(Date.now() + 86_400_000 * 30).toISOString(),
        is_official: false,
        stats_visibility: 'none',
        sessions_revoked_after: null,
        password_hash: 'scrypt$0011223344556677$deadbeefdeadbeef',
      },
    ],
  ]);

  const bffSecret = opts.bffSecret ?? 'b'.repeat(48);
  const env = loadEnv({
    NODE_ENV: opts.nodeEnv ?? 'test',
    HOST: '127.0.0.1',
    DATABASE_URL: 'postgresql://hiqeo_app:localpass@127.0.0.1:5432/hiqeo',
    ADMIN_DATABASE_URL: 'postgresql://hiqeo_admin_panel:localpass@127.0.0.1:5432/hiqeo',
    REDIS_URL: 'redis://127.0.0.1:6379',
    JWT_ACCESS_SECRET: 'j'.repeat(48),
    JWT_REFRESH_SECRET: 'r'.repeat(48),
    ACADEMIC_EMAIL_PEPPER: 'p'.repeat(32),
    SOS_SIGNING_SECRET: 's'.repeat(32),
    BFF_HMAC_SECRET: bffSecret,
    ADMIN_BFF_REQUIRED: opts.requireBff ? 'true' : 'false',
    ADMIN_SESSION_REQUIRED: opts.requireSession ? 'true' : 'false',
    ADMIN_MFA_REQUIRED: opts.requireMfa ? 'true' : 'false',
    CORS_ALLOWED_ORIGINS: opts.corsAllowedOrigins ?? 'https://hiqeo.app',
    R2_PUBLIC_BUCKET: 'hiqeo-public',
    R2_PRIVATE_BUCKET: 'hiqeo-private',
    R2_PUBLIC_BASE_URL: 'https://cdn.hiqeo.app',
  });

  const mfaFactors = new Map<
    string,
    {
      user_id: string;
      totp_secret_enc: string | null;
      totp_enabled: boolean;
      passkey_credential_id: string | null;
      last_used_totp_step: number | null;
    }
  >();

  if (opts.mfaSecret) {
    mfaFactors.set(adminId, {
      user_id: adminId,
      totp_secret_enc: encryptMfaSecret(opts.mfaSecret, env.ADMIN_MFA_ENCRYPTION_KEY),
      totp_enabled: true,
      passkey_credential_id: opts.passkeyCredentialId ?? null,
      last_used_totp_step: null,
    });
  }

  let txLock: Promise<void> = Promise.resolve();
  const serializeTx = async <T>(fn: () => Promise<T>): Promise<T> => {
    const prev = txLock;
    let release!: () => void;
    txLock = new Promise<void>((res) => {
      release = res;
    });
    await prev;
    try {
      return await fn();
    } finally {
      release();
    }
  };

  const queryImpl = async <T extends Record<string, unknown>>(
    sql: string,
    params?: unknown[],
  ): Promise<QueryOutput<T>> => {
    // Simulated raw PostgreSQL driver failure for leak audit
    if (opts.throwRawPgOnTable && sql.includes(`"public"."${opts.throwRawPgOnTable}"`)) {
      const pgErr = Object.assign(
        new Error('syntax error at or near "SELECT" in relation "profiles"'),
        {
          code: '42601',
          table: 'profiles',
          schema: 'public',
          detail: 'Key (email)=(secret@hiqeo.app) already exists',
        },
      );
      throw pgErr;
    }

    // Profiles lookup by ID
    if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
      const uid = String(params?.[0] ?? '');
      const row = profiles.get(uid);
      return row ? { rows: [{ ...row } as unknown as T], rowCount: 1 } : { rows: [], rowCount: 0 };
    }

    // Profiles update self
    if (sql.includes('UPDATE public.profiles') && sql.includes('full_name = coalesce')) {
      const uid = String(params?.[0] ?? '');
      const row = profiles.get(uid);
      if (!row) return { rows: [], rowCount: 0 };
      if (typeof params?.[1] === 'string') row.full_name = params[1];
      return { rows: [{ ...row } as unknown as T], rowCount: 1 };
    }

    // Revoke user sessions
    if (sql.includes('SET sessions_revoked_after = $2::timestamptz')) {
      const uid = String(params?.[0] ?? '');
      const row = profiles.get(uid);
      if (row) row.sessions_revoked_after = String(params?.[1] ?? new Date().toISOString());
      return { rows: [], rowCount: row ? 1 : 0 };
    }
    if (sql.includes('UPDATE public.auth_refresh_tokens') && sql.includes('SET revoked_at = now()')) {
      return { rows: [], rowCount: 2 };
    }

    // Admin sessions CRUD
    if (sql.includes('INSERT INTO public.admin_sessions')) {
      const tokenHash = String(params?.[1] ?? '');
      const id = `10000000-0000-4000-8000-${String(adminSessions.size + 1).padStart(12, '0')}`;
      adminSessions.set(tokenHash, {
        id,
        user_id: String(params?.[0] ?? ''),
        token_hash: tokenHash,
        mfa_verified_at: Boolean(params?.[2]) ? new Date().toISOString() : null,
        mfa_method: (params?.[3] as string | null) ?? null,
        expires_at: String(params?.[6] ?? new Date(Date.now() + 3600_000).toISOString()),
        revoked_at: null,
      });
      return { rows: [{ id } as unknown as T], rowCount: 1 };
    }
    if (sql.includes('FROM public.admin_sessions') && sql.includes('WHERE token_hash = $1')) {
      const tokenHash = String(params?.[0] ?? '');
      const userId = String(params?.[1] ?? '');
      const row = adminSessions.get(tokenHash);
      if (!row || row.user_id !== userId || row.revoked_at !== null) {
        return { rows: [], rowCount: 0 };
      }
      if (Date.parse(row.expires_at) <= Date.now()) {
        return { rows: [], rowCount: 0 };
      }
      return { rows: [{ ...row } as unknown as T], rowCount: 1 };
    }
    if (sql.includes('UPDATE public.admin_sessions') && sql.includes('WHERE id = $1')) {
      const id = String(params?.[0] ?? '');
      for (const s of adminSessions.values()) {
        if (s.id === id) s.revoked_at = new Date().toISOString();
      }
      return { rows: [], rowCount: 1 };
    }
    if (sql.includes('UPDATE public.admin_sessions') && sql.includes('WHERE token_hash = $1')) {
      const tokenHash = String(params?.[0] ?? '');
      const userId = params?.[1] ? String(params[1]) : null;
      const s = adminSessions.get(tokenHash);
      if (s && (!userId || s.user_id === userId)) {
        s.revoked_at = new Date().toISOString();
      }
      return { rows: [], rowCount: s ? 1 : 0 };
    }
    if (sql.includes('UPDATE public.admin_sessions') && sql.includes('WHERE user_id = $1')) {
      const uid = String(params?.[0] ?? '');
      let count = 0;
      for (const s of adminSessions.values()) {
        if (s.user_id === uid && s.revoked_at === null) {
          s.revoked_at = new Date().toISOString();
          count += 1;
        }
      }
      return { rows: [], rowCount: count };
    }

    // MFA factors CRUD
    if (sql.includes('FROM public.admin_mfa_factors')) {
      const uid = String(params?.[0] ?? '');
      const factor = mfaFactors.get(uid);
      return factor ? { rows: [{ ...factor } as unknown as T], rowCount: 1 } : { rows: [], rowCount: 0 };
    }
    if (sql.includes('INSERT INTO public.admin_mfa_factors')) {
      const uid = String(params?.[0] ?? '');
      const enc = String(params?.[1] ?? '');
      mfaFactors.set(uid, {
        user_id: uid,
        totp_secret_enc: enc,
        totp_enabled: true,
        passkey_credential_id: null,
        last_used_totp_step: null,
      });
      return { rows: [], rowCount: 1 };
    }
    if (sql.includes('UPDATE public.admin_mfa_factors')) {
      const uid = String(params?.[0] ?? '');
      const factor = mfaFactors.get(uid);
      if (factor) factor.last_used_totp_step = Number(params?.[1] ?? 0);
      return { rows: [], rowCount: 1 };
    }

    // Security events insert & select
    if (sql.includes('INSERT INTO public.security_events')) {
      const ev: StoredSecurityEvent = {
        id: `20000000-0000-4000-8000-${String(securityEvents.length + 1).padStart(12, '0')}`,
        event_type: String(params?.[0] ?? ''),
        severity: String(params?.[1] ?? 'medium'),
        risk_score: Number(params?.[2] ?? 0),
        status: 'open',
        ip_address: params?.[3] ? String(params[3]) : null,
        ip_hash: String(params?.[4] ?? ''),
        user_id: params?.[5] ? String(params[5]) : null,
        http_method: params?.[6] ? String(params[6]) : null,
        target_endpoint: String(params?.[7] ?? ''),
        user_agent: params?.[8] ? String(params[8]) : null,
        evidence_summary: String(params?.[9] ?? ''),
        evidence_metadata: params?.[10]
          ? (JSON.parse(String(params[10])) as Record<string, unknown>)
          : {},
        created_at: new Date().toISOString(),
      };
      securityEvents.push(ev);
      return { rows: [{ id: ev.id } as unknown as T], rowCount: 1 };
    }
    if (sql.includes('FROM public.security_events se') && sql.includes('ORDER BY se.created_at DESC')) {
      return { rows: securityEvents.slice().reverse() as unknown as T[], rowCount: securityEvents.length };
    }
    if (sql.includes('count(*)::int AS count') && sql.includes('FROM public.security_events')) {
      return { rows: [{ count: securityEvents.length } as unknown as T], rowCount: 1 };
    }

    // App error logs insert & select
    if (sql.includes('INSERT INTO public.app_error_logs')) {
      const errRow: StoredAppError = {
        id: `30000000-0000-4000-8000-${String(appErrors.length + 1).padStart(12, '0')}`,
        source: String(params?.[0] ?? ''),
        level: String(params?.[1] ?? ''),
        error_code: params?.[2] ? String(params[2]) : null,
        message: String(params?.[3] ?? ''),
        stack_trace: params?.[4] ? String(params[4]) : null,
        fingerprint: String(params?.[5] ?? ''),
        route: params?.[6] ? String(params[6]) : null,
        app_version: params?.[11] ? String(params[11]) : null,
        platform: params?.[12] ? String(params[12]) : null,
        request_id: params?.[13] ? String(params[13]) : null,
        metadata: params?.[14]
          ? (JSON.parse(String(params[14])) as Record<string, unknown>)
          : {},
        created_at: new Date().toISOString(),
      };
      appErrors.push(errRow);
      return { rows: [{ id: errRow.id } as unknown as T], rowCount: 1 };
    }
    if (sql.includes('FROM public.app_error_logs e') && sql.includes('ORDER BY e.created_at DESC')) {
      return { rows: appErrors.slice().reverse() as unknown as T[], rowCount: appErrors.length };
    }
    if (sql.includes('count(*)::int AS count') && sql.includes('FROM public.app_error_logs')) {
      return { rows: [{ count: appErrors.length } as unknown as T], rowCount: 1 };
    }

    // Admin DB explorer reads
    if (sql.includes('FROM "public"."profiles"')) {
      const list = Array.from(profiles.values()).map((p) => ({
        id: p.id,
        username: p.username,
        full_name: p.full_name,
        email: p.email,
        role: p.role,
        is_plus: p.is_plus,
        plus_plan_id: p.plus_plan_id,
        plus_expires_at: p.plus_expires_at,
        is_official: p.is_official,
        stats_visibility: p.stats_visibility,
        student_verified_at: null,
        student_verification_method: null,
        student_institution_domain: null,
        last_seen_at: null,
        created_at: '2026-12-01T00:00:00.000Z',
        updated_at: '2026-12-01T00:00:00.000Z',
      }));
      return { rows: list as unknown as T[], rowCount: list.length };
    }

    // R2 quota checks
    if (sql.includes('FROM public.r2_upload_events')) {
      return { rows: [{ hourly_count: 0, daily_bytes: '0' } as unknown as T], rowCount: 1 };
    }

    // Communities owner check for IDOR delete test
    if (sql.includes('SELECT owner_id FROM public.communities')) {
      return { rows: [{ owner_id: plusUserId } as unknown as T], rowCount: 1 };
    }

    return { rows: [], rowCount: 0 };
  };

  const db: DbPoolLike = {
    query: queryImpl,
    async connect() {
      let releaseLock!: () => void;
      const acquired = new Promise<void>((res) => {
        releaseLock = res;
      });
      const prev = txLock;
      txLock = acquired;
      await prev;
      return {
        query: queryImpl,
        release() {
          releaseLock();
        },
      } as unknown as import('pg').PoolClient;
    },
  };
  void serializeTx;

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
      for (const k of keys) if (kv.delete(k)) c += 1;
      return c;
    },
    async incr(k) {
      const next = Number.parseInt(kv.get(k) ?? '0', 10) + 1;
      kv.set(k, String(next));
      return next;
    },
    async expire() {
      return 1;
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
    isConfigured: () => true,
    async presignPut(input) {
      const objectKey = `${input.kind}/${input.userId}/uuid.webp`;
      return {
        uploadUrl: `https://r2.example.com/${objectKey}`,
        publicUrl: `https://cdn.hiqeo.app/${objectKey}`,
        objectKey,
        bucketTier: 'public',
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
      throw new Error('not used');
    },
    async verifyAppleIdToken() {
      throw new Error('not used');
    },
    async exchangeGoogleCode() {
      throw new Error('not used');
    },
  };

  return {
    env,
    db,
    redis,
    r2,
    oauth,
    bffSecret,
    adminId,
    otherAdminId,
    modId,
    freeUserId,
    plusUserId,
    kv,
    profiles,
    securityEvents,
    appErrors,
    adminSessions,
    mfaFactors,
  };
}

function signBffHeaders(
  secret: string,
  method: string,
  url: string,
  body = '',
  opts: { token?: string; adminSession?: string; origin?: string } = {},
) {
  const ts = String(Math.floor(Date.now() / 1000));
  const nonce = `audit_${Math.random().toString(36).slice(2)}_${Date.now()}`;
  const sig = computeBffHmacSignature(secret, {
    method,
    pathWithQuery: url,
    timestamp: ts,
    nonce,
    rawBody: body,
  });
  return {
    'x-hiqeo-timestamp': ts,
    'x-hiqeo-nonce': nonce,
    'x-hiqeo-signature': sig,
    ...(opts.token ? { authorization: `Bearer ${opts.token}` } : {}),
    ...(opts.adminSession ? { 'x-hiqeo-admin-session': opts.adminSession } : {}),
    ...(opts.origin ? { origin: opts.origin } : {}),
  };
}

const RAW_PG_LEAK_RE =
  /(syntax error at or near|pg_catalog|relation "|violates .* constraint|42601|SELECT .* FROM|\n\s+at\s+)/i;

// ---------------------------------------------------------------------------
// 1. SQLi & Allowlist Bypass (Admin DB Explorer & Monitoring Log Filters)
// ---------------------------------------------------------------------------
test('AUDIT-1: SQLi classic, boolean, time-based, and table/column manipulation are rejected 400/403 without PG leaks', async () => {
  const ctx = createAuditHarness({ requireBff: false, requireSession: false, requireMfa: false });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    adminDb: ctx.db,
    adminDbIsolated: true,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });
  const adminToken = await signAccessToken(
    { id: ctx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );
  const auth = { authorization: `Bearer ${adminToken}` };

  const sqliUrls = [
    // Table allowlist bypass / SQLi
    `/v1/admin/db/tables/${encodeURIComponent("profiles' OR 1=1--")}/rows`,
    `/v1/admin/db/tables/${encodeURIComponent('profiles; SELECT pg_sleep(5)--')}/rows`,
    '/v1/admin/db/tables/auth_refresh_tokens/rows',
    '/v1/admin/db/tables/admin_sessions/rows',
    '/v1/admin/db/tables/admin_mfa_factors/rows',
    // Column / sort / operator manipulation
    `/v1/admin/db/tables/profiles/rows?sortCol=${encodeURIComponent('id; DROP TABLE profiles--')}`,
    `/v1/admin/db/tables/profiles/rows?sortDir=${encodeURIComponent('DESC; SELECT pg_sleep(5)')}`,
    `/v1/admin/db/tables/profiles/rows?filterCol=${encodeURIComponent('password_hash')}&filterOp=eq&filterVal=x`,
    `/v1/admin/db/tables/profiles/rows?filterCol=role&filterOp=${encodeURIComponent("eq' OR '1'='1")}&filterVal=admin`,
    `/v1/admin/db/tables/profiles/rows?filterCol=id&filterOp=eq&filterVal=${encodeURIComponent("' OR 1=1--")}`,
    `/v1/admin/db/tables/profiles/rows?filterCol=username&filterOp=ilike&filterVal=${encodeURIComponent("admin' UNION SELECT password_hash FROM profiles--")}`,
    `/v1/admin/db/tables/profiles/rows?q=${encodeURIComponent("' OR 1=1--")}`,
    `/v1/admin/db/tables/profiles/rows?q=${encodeURIComponent('test AND (SELECT 1 FROM pg_sleep(5))')}`,
    `/v1/admin/db/tables/profiles/rows?q=${encodeURIComponent("a' AND 1=1--")}`,
    `/v1/admin/db/tables/profiles/rows?limit=${encodeURIComponent('10; DROP TABLE profiles--')}`,
    `/v1/admin/db/tables/profiles/rows?cursor=${encodeURIComponent("' OR 1=1--")}`,
    // Primary key SQLi on text PK (hike_sessions) and UUID PK (profiles)
    `/v1/admin/db/tables/hike_sessions/rows/${encodeURIComponent("1' OR 1=1--")}`,
    `/v1/admin/db/tables/hike_sessions/rows/${encodeURIComponent('1; SELECT pg_sleep(5)--')}`,
    `/v1/admin/db/tables/profiles/rows/${encodeURIComponent("' UNION SELECT 1--")}`,
    // Monitoring log filters SQLi & enum bypass
    `/v1/admin/monitoring/errors?source=${encodeURIComponent("flutter' OR 1=1--")}`,
    `/v1/admin/monitoring/errors?level=${encodeURIComponent('fatal UNION SELECT 1')}`,
    `/v1/admin/monitoring/errors?range=${encodeURIComponent('24h; SELECT pg_sleep(5)--')}`,
    `/v1/admin/monitoring/errors?resolved=${encodeURIComponent("open' OR '1'='1")}`,
    `/v1/admin/monitoring/errors?before=${encodeURIComponent("2026-01-01' OR 1=1--")}`,
    `/v1/admin/monitoring/errors?limit=${encodeURIComponent('20 OR 1=1')}`,
    `/v1/admin/monitoring/errors?q=${encodeURIComponent("' UNION SELECT password_hash FROM profiles--")}`,
    `/v1/admin/monitoring/events?severity=${encodeURIComponent("high' OR 1=1--")}`,
    `/v1/admin/monitoring/events?status=${encodeURIComponent('open; DROP TABLE security_events--')}`,
    `/v1/admin/monitoring/events?eventType=${encodeURIComponent("honeypot_hit' OR pg_sleep(5)--")}`,
    `/v1/admin/monitoring/events?range=${encodeURIComponent("24h' AND 1=2--")}`,
    `/v1/admin/monitoring/events?before=${encodeURIComponent('not-a-date')}`,
    `/v1/admin/monitoring/events?limit=${encodeURIComponent('10;SELECT 1')}`,
    `/v1/admin/monitoring/events?q=${encodeURIComponent('1; WAITFOR DELAY 0:0:5--')}`,
    // Admin audit/reports filter invalid cursor/limit
    `/v1/admin/audit?before=${encodeURIComponent("invalid' OR 1=1--")}`,
    `/v1/admin/audit?limit=${encodeURIComponent('10;DROP TABLE admin_audit_logs')}`,
  ];

  for (const url of sqliUrls) {
    const res = await app.inject({ method: 'GET', url, headers: auth });
    assert.ok(
      res.statusCode === 400 || res.statusCode === 403,
      `Expected 400/403 for ${url}, got ${res.statusCode} (${res.body})`,
    );
    assert.equal(RAW_PG_LEAK_RE.test(res.body), false, `Raw PG/SQL leak on ${url}: ${res.body}`);
  }

  // Raw PG exception thrown by DB driver MUST be masked into generic 500 with zero SQL/detail/stack leak
  const pgCtx = createAuditHarness({ throwRawPgOnTable: 'profiles' });
  const pgApp = await buildApp({
    env: pgCtx.env,
    db: pgCtx.db,
    adminDb: pgCtx.db,
    redis: pgCtx.redis,
    r2: pgCtx.r2,
    oauth: pgCtx.oauth,
    logger: false,
  });
  const pgToken = await signAccessToken(
    { id: pgCtx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    pgCtx.env,
  );
  const pgFailRes = await pgApp.inject({
    method: 'GET',
    url: '/v1/admin/db/tables/profiles/rows',
    headers: { authorization: `Bearer ${pgToken}` },
  });
  assert.equal(pgFailRes.statusCode, 500);
  assert.equal(pgFailRes.json().code, 'INTERNAL_SERVER_ERROR');
  assert.equal(RAW_PG_LEAK_RE.test(pgFailRes.body), false);
  assert.equal(pgFailRes.body.includes('secret@hiqeo.app'), false);

  await Promise.all([app.close(), pgApp.close()]);
});

// ---------------------------------------------------------------------------
// 2. Auth, JWT Crypto, MFA Bypass, Session Revocation & Cross-Account IDOR
// ---------------------------------------------------------------------------
test('AUDIT-2: Auth, JWT alg:none/forged, MFA overwrite/passkey bypass, session revocation, and IDOR are rejected 401/403', async () => {
  const totpSecret = generateTotpSecret();
  const ctx = createAuditHarness({
    requireBff: true,
    requireSession: true,
    requireMfa: true,
    mfaSecret: totpSecret,
    passkeyCredentialId: 'public-credential-id-known-to-client',
  });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    adminDb: ctx.db,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  const adminToken = await signAccessToken(
    { id: ctx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );
  const otherAdminToken = await signAccessToken(
    { id: ctx.otherAdminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );
  const modToken = await signAccessToken(
    { id: ctx.modId, role: 'moderator', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );
  const freeToken = await signAccessToken(
    { id: ctx.freeUserId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );
  const plusToken = await signAccessToken(
    { id: ctx.plusUserId, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );

  // 2a. Unauthenticated access to admin endpoints -> 401
  for (const url of [
    '/v1/admin/overview',
    '/v1/admin/db/tables',
    '/v1/admin/monitoring/summary',
    '/v1/admin/monitoring/events',
    '/v1/admin/auth/status',
  ]) {
    const res = await app.inject({
      method: 'GET',
      url,
      headers: signBffHeaders(ctx.bffSecret, 'GET', url),
    });
    assert.equal(res.statusCode, 401, `Expected 401 unauth for ${url}, got ${res.statusCode}`);
  }

  // 2b. JWT crypto attacks: alg:none, wrong secret, tampered payload -> 401
  const noneHeader = Buffer.from(JSON.stringify({ alg: 'none', typ: 'JWT' })).toString('base64url');
  const nonePayload = Buffer.from(
    JSON.stringify({
      sub: ctx.adminId,
      role: 'admin',
      iss: ctx.env.JWT_ISSUER,
      aud: ctx.env.JWT_AUDIENCE,
      exp: Math.floor(Date.now() / 1000) + 3600,
    }),
  ).toString('base64url');
  const algNoneToken = `${noneHeader}.${nonePayload}.`;
  const wrongSecretToken = await new SignJWT({ role: 'admin' })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(ctx.adminId)
    .setIssuer(ctx.env.JWT_ISSUER)
    .setAudience(ctx.env.JWT_AUDIENCE)
    .setExpirationTime('1h')
    .sign(new TextEncoder().encode('wrong-secret-key-at-least-32-chars!!'));

  for (const badJwt of [algNoneToken, wrongSecretToken, `${adminToken.slice(0, -4)}AAAA`]) {
    const r = await app.inject({
      method: 'GET',
      url: '/v1/profiles/me',
      headers: { authorization: `Bearer ${badJwt}` },
    });
    assert.equal(r.statusCode, 401);
  }

  // 2c. Free / Plus regular users accessing admin endpoints -> 403
  for (const tok of [freeToken, plusToken]) {
    const res = await app.inject({
      method: 'GET',
      url: '/v1/admin/db/tables',
      headers: signBffHeaders(ctx.bffSecret, 'GET', '/v1/admin/db/tables', '', { token: tok }),
    });
    assert.equal(res.statusCode, 403);
    assert.equal(res.json().code, 'ADMIN_REQUIRED');
  }

  // 2d. Mint pre-MFA admin session
  const sessBody = '{}';
  const sessRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/auth/session',
    headers: {
      ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/session', sessBody, {
        token: adminToken,
      }),
      'content-type': 'application/json',
    },
    payload: sessBody,
  });
  assert.equal(sessRes.statusCode, 200);
  const preMfaSession = sessRes.json().adminSessionToken as string;

  // 2e. Pre-MFA session cannot access DB Explorer or Monitoring -> 403 ADMIN_MFA_REQUIRED
  for (const url of ['/v1/admin/db/tables', '/v1/admin/monitoring/summary']) {
    const res = await app.inject({
      method: 'GET',
      url,
      headers: signBffHeaders(ctx.bffSecret, 'GET', url, '', {
        token: adminToken,
        adminSession: preMfaSession,
      }),
    });
    assert.equal(res.statusCode, 403);
    assert.equal(res.json().code, 'ADMIN_MFA_REQUIRED');
  }

  // 2f. MFA BYPASS ATTEMPT #1: Overwriting already-enrolled TOTP secret via pre-MFA /mfa/enroll MUST fail 403
  const enrollOverwriteRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/auth/mfa/enroll',
    headers: {
      ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/mfa/enroll', '{}', {
        token: adminToken,
        adminSession: preMfaSession,
      }),
      'content-type': 'application/json',
    },
    payload: '{}',
  });
  assert.equal(
    enrollOverwriteRes.statusCode,
    403,
    `Pre-MFA /mfa/enroll must reject overwrite with 403, got ${enrollOverwriteRes.statusCode}`,
  );
  assert.equal(enrollOverwriteRes.json().secret, undefined);

  // 2g. MFA BYPASS ATTEMPT #2: Static passkeyCredentialId replay without WebAuthn assertion MUST fail 403
  const passkeyBody = JSON.stringify({
    method: 'passkey',
    passkeyCredentialId: 'public-credential-id-known-to-client',
  });
  const passkeyBypassRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/auth/mfa/verify',
    headers: {
      ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/mfa/verify', passkeyBody, {
        token: adminToken,
        adminSession: preMfaSession,
      }),
      'content-type': 'application/json',
    },
    payload: passkeyBody,
  });
  assert.ok(
    passkeyBypassRes.statusCode === 400 || passkeyBypassRes.statusCode === 403,
    `Static passkey credential ID must be rejected, got ${passkeyBypassRes.statusCode}`,
  );

  // 2h. Cross-admin session hijack: OtherAdmin using Admin's session token -> 401
  const hijackVerifyBody = JSON.stringify({ method: 'totp', code: '123456' });
  const crossAdminRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/auth/mfa/verify',
    headers: {
      ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/mfa/verify', hijackVerifyBody, {
        token: otherAdminToken,
        adminSession: preMfaSession,
      }),
      'content-type': 'application/json',
    },
    payload: hijackVerifyBody,
  });
  assert.equal(crossAdminRes.statusCode, 401);

  // 2i. Elevate legitimately with real TOTP, then test logout & revoked admin session even when ADMIN_SESSION_REQUIRED=false
  const step = Math.floor(Date.now() / 30_000);
  const validTotpBody = JSON.stringify({ method: 'totp', code: computeTotpCode(totpSecret, step) });
  const verifyOk = await app.inject({
    method: 'POST',
    url: '/v1/admin/auth/mfa/verify',
    headers: {
      ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/mfa/verify', validTotpBody, {
        token: adminToken,
        adminSession: preMfaSession,
      }),
      'content-type': 'application/json',
    },
    payload: validTotpBody,
  });
  assert.equal(verifyOk.statusCode, 200);
  const elevatedSession = verifyOk.json().adminSessionToken as string;

  // Logout revokes the admin session -> subsequent call fails 401
  const logoutRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/auth/logout',
    headers: {
      ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/logout', '{}', {
        token: adminToken,
        adminSession: elevatedSession,
      }),
      'content-type': 'application/json',
    },
    payload: '{}',
  });
  assert.equal(logoutRes.statusCode, 200);

  const afterLogoutRes = await app.inject({
    method: 'GET',
    url: '/v1/admin/db/tables',
    headers: signBffHeaders(ctx.bffSecret, 'GET', '/v1/admin/db/tables', '', {
      token: adminToken,
      adminSession: elevatedSession,
    }),
  });
  assert.equal(afterLogoutRes.statusCode, 401);

  // Even when ADMIN_SESSION_REQUIRED=false, explicitly presenting a REVOKED admin session token MUST be rejected 401
  const laxCtx = createAuditHarness({
    requireBff: false,
    requireSession: false,
    requireMfa: false,
  });
  const laxApp = await buildApp({
    env: laxCtx.env,
    db: laxCtx.db,
    adminDb: laxCtx.db,
    redis: laxCtx.redis,
    r2: laxCtx.r2,
    oauth: laxCtx.oauth,
    logger: false,
  });
  const laxAdminToken = await signAccessToken(
    { id: laxCtx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    laxCtx.env,
  );
  const laxSessRes = await laxApp.inject({
    method: 'POST',
    url: '/v1/admin/auth/session',
    headers: { authorization: `Bearer ${laxAdminToken}` },
    payload: {},
  });
  const laxSessToken = laxSessRes.json().adminSessionToken as string;
  await laxApp.inject({
    method: 'POST',
    url: '/v1/admin/auth/logout',
    headers: {
      authorization: `Bearer ${laxAdminToken}`,
      'x-hiqeo-admin-session': laxSessToken,
    },
    payload: {},
  });
  const revokedLaxRes = await laxApp.inject({
    method: 'GET',
    url: '/v1/admin/db/tables',
    headers: {
      authorization: `Bearer ${laxAdminToken}`,
      'x-hiqeo-admin-session': laxSessToken,
    },
  });
  assert.equal(
    revokedLaxRes.statusCode,
    401,
    `Revoked admin session token must return 401 even when ADMIN_SESSION_REQUIRED=false, got ${revokedLaxRes.statusCode}`,
  );

  // 2j. IR revoke-sessions revokes BOTH user JWT (HTTP + WS) AND any active admin_sessions rows!
  const otherSessRes = await laxApp.inject({
    method: 'POST',
    url: '/v1/admin/auth/session',
    headers: { authorization: `Bearer ${await signAccessToken({ id: laxCtx.otherAdminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' }, laxCtx.env)}` },
    payload: {},
  });
  const otherAdminSess = otherSessRes.json().adminSessionToken as string;
  assert.equal(laxCtx.adminSessions.get(hashAdminSessionToken(otherAdminSess))?.revoked_at, null);

  const revokeOtherRes = await laxApp.inject({
    method: 'POST',
    url: '/v1/admin/monitoring/actions/revoke-sessions',
    headers: { authorization: `Bearer ${laxAdminToken}` },
    payload: { user_id: laxCtx.otherAdminId, reason: 'Compromised admin account test' },
  });
  assert.equal(revokeOtherRes.statusCode, 200);
  assert.notEqual(
    laxCtx.adminSessions.get(hashAdminSessionToken(otherAdminSess))?.revoked_at,
    null,
    'revokeAllUserSessions must also revoke public.admin_sessions rows for the user',
  );

  // Revoked user JWT MUST also be rejected by WebSocket /v1/ws with close code 4001!
  const freeRevokedToken = await signAccessToken(
    { id: laxCtx.freeUserId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    laxCtx.env,
  );
  await laxApp.inject({
    method: 'POST',
    url: '/v1/admin/monitoring/actions/revoke-sessions',
    headers: { authorization: `Bearer ${laxAdminToken}` },
    payload: { user_id: laxCtx.freeUserId, reason: 'Revoke WS session test' },
  });
  const wsAddr = await laxApp.listen({ port: 0, host: '127.0.0.1' });
  const wsCloseCode = await new Promise<number>((resolveCode, rejectCode) => {
    const ws = new WebSocket(`${wsAddr.replace('http://', 'ws://')}/v1/ws`, {
      // @ts-expect-error Node 22 undici WebSocket supports headers option
      headers: { Authorization: `Bearer ${freeRevokedToken}` },
    });
    ws.addEventListener('close', (ev) => resolveCode(ev.code));
    ws.addEventListener('error', () => {});
    setTimeout(() => rejectCode(new Error('WS close timeout')), 3000);
  });
  assert.equal(wsCloseCode, 4001, `Revoked JWT must be rejected on /v1/ws with 4001, got ${wsCloseCode}`);

  // 2k. Cross-account IDOR & Free-tier business-logic paywall checks
  const commId = '99999999-9999-4999-8999-999999999999';
  const idorCommDel = await app.inject({
    method: 'DELETE',
    url: `/v1/communities/${commId}`,
    headers: { authorization: `Bearer ${freeToken}` },
  });
  assert.equal(idorCommDel.statusCode, 403);

  const idorJejakDel = await app.inject({
    method: 'DELETE',
    url: `/v1/jejak/posts/${commId}`,
    headers: { authorization: `Bearer ${freeToken}` },
  });
  assert.equal(idorJejakDel.statusCode, 403);

  const idorKtmPath = await app.inject({
    method: 'POST',
    url: '/v1/plus/student-verification/manual',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      fullName: 'Attacker',
      institutionName: 'UI',
      documentPath: `student-verifications/${ctx.plusUserId}/ktm.pdf`,
    },
  });
  assert.equal(idorKtmPath.statusCode, 403);

  const idorPrivateMedia = await app.inject({
    method: 'POST',
    url: '/v1/media/get-url',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: {
      objectKey: `private-attachments/${ctx.plusUserId}/11111111-1111-4111-8111-111111111111.pdf`,
    },
  });
  assert.equal(idorPrivateMedia.statusCode, 403);

  // Free user trying to bypass Plus paywall on /v1/media/presign with kind=jejak-media -> 403
  const freePresignJejak = await app.inject({
    method: 'POST',
    url: '/v1/media/presign',
    headers: { authorization: `Bearer ${freeToken}` },
    payload: { kind: 'jejak-media', contentType: 'image/webp', bytes: 1024 },
  });
  assert.equal(
    freePresignJejak.statusCode,
    403,
    `Free user must be blocked from presigning jejak-media, got ${freePresignJejak.statusCode}`,
  );

  // Moderator cannot access admin-only IR actions
  const modBlockRes = await laxApp.inject({
    method: 'POST',
    url: '/v1/admin/monitoring/actions/block-ip',
    headers: { authorization: `Bearer ${await signAccessToken({ id: laxCtx.modId, role: 'moderator', is_plus: false, plus_plan_id: 'free' }, laxCtx.env)}` },
    payload: { ip_address: '198.51.100.55', duration_minutes: 30, reason: 'Mod attempt' },
  });
  assert.equal(modBlockRes.statusCode, 403);
  void modToken;

  await Promise.all([app.close(), laxApp.close()]);
});

// ---------------------------------------------------------------------------
// 3. CSRF, CORS, Host-Header Origin Spoofing, & Mass Assignment / Proto Pollution
// ---------------------------------------------------------------------------
test('AUDIT-3: Foreign Origin, missing CSRF on cookie mutation, X-Forwarded-Host bypass, mass assignment, and __proto__ are rejected', async () => {
  const ctx = createAuditHarness({
    corsAllowedOrigins: 'https://hiqeo.app',
    requireBff: false,
    requireSession: false,
    requireMfa: false,
  });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    adminDb: ctx.db,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  const userToken = await signAccessToken(
    { id: ctx.freeUserId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  // 3a. Foreign Origin & null Origin on mutating requests -> 403 FORBIDDEN_ORIGIN (zero ACAO reflection)
  for (const evilOrigin of ['https://evil.example', 'null', 'https://hiqeo.app.evil.com']) {
    const res = await app.inject({
      method: 'PATCH',
      url: '/v1/profiles/me',
      headers: {
        authorization: `Bearer ${userToken}`,
        origin: evilOrigin,
      },
      payload: { full_name: 'Cross Origin Attempt' },
    });
    assert.equal(
      res.statusCode,
      403,
      `Mutating request with foreign Origin ${evilOrigin} must return 403, got ${res.statusCode}`,
    );
    assert.equal(res.headers['access-control-allow-origin'], undefined);
  }

  // 3b. Cookie-authenticated mutation WITHOUT CSRF double-submit token -> 403 CSRF_TOKEN_INVALID
  const noCsrfRes = await app.inject({
    method: 'PATCH',
    url: '/v1/profiles/me',
    headers: {
      cookie: `hiqeo_access_token=${userToken}`,
      origin: 'https://hiqeo.app',
    },
    payload: { full_name: 'Cookie CSRF Attempt' },
  });
  assert.equal(
    noCsrfRes.statusCode,
    403,
    `Cookie-authenticated mutation without CSRF token must return 403, got ${noCsrfRes.statusCode}`,
  );

  // Cookie-authenticated mutation WITH mismatched CSRF token -> 403
  const badCsrfRes = await app.inject({
    method: 'PATCH',
    url: '/v1/profiles/me',
    headers: {
      cookie: `hiqeo_access_token=${userToken}; hiqeo_admin_csrf=${'a'.repeat(40)}`,
      'x-hiqeo-csrf': 'b'.repeat(40),
      origin: 'https://hiqeo.app',
    },
    payload: { full_name: 'Bad CSRF Attempt' },
  });
  assert.equal(badCsrfRes.statusCode, 403);

  // Cookie-authenticated mutation WITH matching CSRF double-submit token + allowed Origin -> 200
  const validCsrf = 'c'.repeat(48);
  const okCsrfRes = await app.inject({
    method: 'PATCH',
    url: '/v1/profiles/me',
    headers: {
      cookie: `hiqeo_access_token=${userToken}; hiqeo_admin_csrf=${validCsrf}`,
      'x-hiqeo-csrf': validCsrf,
      origin: 'https://hiqeo.app',
    },
    payload: { full_name: 'Legit Cookie User' },
  });
  assert.equal(okCsrfRes.statusCode, 200);

  // 3c. Mass assignment forbidden fields (role, isPlus, is_plus, plus_plan_id) -> 400
  for (const payload of [
    { full_name: 'A', role: 'admin' },
    { full_name: 'A', isPlus: true },
    { full_name: 'A', is_plus: true },
    { full_name: 'A', plus_plan_id: 'lifetime' },
  ]) {
    const res = await app.inject({
      method: 'PATCH',
      url: '/v1/profiles/me',
      headers: { authorization: `Bearer ${userToken}` },
      payload,
    });
    assert.equal(res.statusCode, 400);
  }

  // 3d. Prototype pollution variants (raw __proto__, unicode-escaped __proto__, constructor, query key) -> 400
  const protoRawRes = await app.inject({
    method: 'PATCH',
    url: '/v1/profiles/me',
    headers: { authorization: `Bearer ${userToken}`, 'content-type': 'application/json' },
    payload: '{"__proto__":{"polluted":true},"full_name":"x"}',
  });
  assert.equal(protoRawRes.statusCode, 400);
  assert.equal(protoRawRes.json().code, 'FORBIDDEN_PROTOTYPE_KEY');

  const protoUnicodeRes = await app.inject({
    method: 'PATCH',
    url: '/v1/profiles/me',
    headers: { authorization: `Bearer ${userToken}`, 'content-type': 'application/json' },
    payload: '{"\\u005f\\u005fproto\\u005f\\u005f":{"polluted":true},"full_name":"x"}',
  });
  assert.equal(protoUnicodeRes.statusCode, 400);
  assert.equal(protoUnicodeRes.json().code, 'FORBIDDEN_PROTOTYPE_KEY');
  assert.equal(({} as Record<string, unknown>).polluted, undefined);
  assert.ok(ctx.securityEvents.some((e) => e.event_type === 'injection_probe'));

  // 3e. Static audit of web BFF verifyStrictOriginHeaders against X-Forwarded-Host header read (when sibling app/web repo is present)
  if (HAS_WEB_REPO) {
    const webSecuritySrc = readFileSync(resolve(WEB_ROOT, 'src/lib/api/security.ts'), 'utf8');
    assert.equal(
      /\.get\(\s*['"]x-forwarded-host['"]\s*\)/i.test(webSecuritySrc),
      false,
      'Web BFF verifyStrictOriginHeaders must not read spoofable X-Forwarded-Host to whitelist Origin',
    );
  }

  await app.close();
});

// ---------------------------------------------------------------------------
// 4. Race Condition & Parallel Burst Rate Limit + security_events Logging
// ---------------------------------------------------------------------------
test('AUDIT-4: Parallel burst triggers rate limiters (429), logs security_events to monitoring, and serializes TOTP replay race', async () => {
  const totpSecret = generateTotpSecret();
  const ctx = createAuditHarness({
    nodeEnv: 'production',
    requireBff: true,
    requireSession: true,
    requireMfa: true,
    mfaSecret: totpSecret,
  });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    adminDb: ctx.db,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  // 4a. Rate-limit & parallel burst on /v1/telemetry/errors (20 valid within cap, then parallel burst of 8 hits 429 + logs rate_limit_spike)
  for (let idx = 0; idx < 20; idx += 1) {
    const okRes = await app.inject({
      method: 'POST',
      url: '/v1/telemetry/errors',
      remoteAddress: '198.51.100.88',
      payload: {
        source: 'flutter',
        level: 'warn',
        message: `Warmup telemetry event #${idx}`,
      },
    });
    assert.equal(okRes.statusCode, 202, `Expected 202 on event #${idx}, got ${okRes.statusCode}`);
  }
  const burstTelemetry = await Promise.all(
    Array.from({ length: 8 }, (_, idx) =>
      app.inject({
        method: 'POST',
        url: '/v1/telemetry/errors',
        remoteAddress: '198.51.100.88',
        payload: {
          source: 'flutter',
          level: 'warn',
          message: `Overflow burst event #${idx}`,
        },
      }),
    ),
  );
  const count429 = burstTelemetry.filter((r) => r.statusCode === 429).length;
  assert.equal(count429, 8, `Expected all 8 overflow burst requests to be rate-limited 429, got ${count429}`);

  // Parallel burst on /v1/auth/password (24 concurrent requests from distinct IP -> triggers 429 AUTH_RATE_LIMITED)
  const burstAuth = await Promise.all(
    Array.from({ length: 24 }, (_, idx) =>
      app.inject({
        method: 'POST',
        url: '/v1/auth/password',
        remoteAddress: '198.51.100.99',
        payload: {
          email: `target${idx}@example.com`,
          password: 'wrongpassword',
        },
      }),
    ),
  );
  assert.ok(
    burstAuth.some((r) => r.statusCode === 429),
    'Parallel auth burst must enforce 429 rate limiting',
  );

  // Wait briefly for async onResponse security monitor hook
  await new Promise((r) => setTimeout(r, 80));
  assert.ok(
    ctx.securityEvents.some((e) => e.event_type === 'rate_limit_spike'),
    'Burst 429 responses must record rate_limit_spike in security_events',
  );
  // Dedupe must prevent 8 duplicate rate_limit_spike rows in the same dedupe window
  const spikeCount = ctx.securityEvents.filter(
    (e) => e.event_type === 'rate_limit_spike' && e.target_endpoint === '/v1/telemetry/errors',
  ).length;
  assert.equal(spikeCount, 1, `Atomic dedupe should emit 1 rate_limit_spike per window, got ${spikeCount}`);

  // 4b. Parallel TOTP replay race condition: 5 concurrent requests with the SAME valid 6-digit TOTP -> strictly 1 succeeds!
  const adminToken = await signAccessToken(
    { id: ctx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );
  const sessRes = await app.inject({
    method: 'POST',
    url: '/v1/admin/auth/session',
    remoteAddress: '203.0.113.10',
    headers: {
      ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/session', '{}', {
        token: adminToken,
      }),
      'content-type': 'application/json',
    },
    payload: '{}',
  });
  assert.equal(sessRes.statusCode, 200);
  const preSession = sessRes.json().adminSessionToken as string;

  const currentStep = Math.floor(Date.now() / 30_000);
  const otpBody = JSON.stringify({ method: 'totp', code: computeTotpCode(totpSecret, currentStep) });
  const raceVerify = await Promise.all(
    Array.from({ length: 5 }, () =>
      app.inject({
        method: 'POST',
        url: '/v1/admin/auth/mfa/verify',
        remoteAddress: '203.0.113.10',
        headers: {
          ...signBffHeaders(ctx.bffSecret, 'POST', '/v1/admin/auth/mfa/verify', otpBody, {
            token: adminToken,
            adminSession: preSession,
          }),
          'content-type': 'application/json',
        },
        payload: otpBody,
      }),
    ),
  );
  const mfaSuccesses = raceVerify.filter((r) => r.statusCode === 200);
  assert.equal(mfaSuccesses.length, 1, `Expected strictly 1 TOTP race winner, got ${mfaSuccesses.length}`);
  const elevatedSession = mfaSuccesses[0].json().adminSessionToken as string;

  // 4c. Verify security_events are queryable via Monitoring Dashboard endpoint
  const eventsRes = await app.inject({
    method: 'GET',
    url: '/v1/admin/monitoring/events?range=24h&eventType=rate_limit_spike',
    remoteAddress: '203.0.113.10',
    headers: signBffHeaders(
      ctx.bffSecret,
      'GET',
      '/v1/admin/monitoring/events?range=24h&eventType=rate_limit_spike',
      '',
      { token: adminToken, adminSession: elevatedSession },
    ),
  });
  assert.equal(eventsRes.statusCode, 200);
  const eventsJson = eventsRes.json() as { events: StoredSecurityEvent[] };
  assert.ok(eventsJson.events.some((e) => e.event_type === 'rate_limit_spike'));

  await app.close();
});

// ---------------------------------------------------------------------------
// 5. Log Injection (CRLF / Newline Forging) & Stored XSS Rendering Safety
// ---------------------------------------------------------------------------
test('AUDIT-5: Flutter error ingest neutralizes CRLF/newline log forging and admin UI renders payloads strictly as text', async () => {
  const ctx = createAuditHarness({ requireBff: false, requireSession: false, requireMfa: false });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    adminDb: ctx.db,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  const xssAndLogForge =
    '<script>alert("xss")</script><img src=x onerror=alert(1)>\r\n2026-12-19 INFO [ADMIN] Forged log entry\n[FORGED]\u2028LINE\u001b[31mRED\u001b[0m\u202eRTL';
  const ingestRes = await app.inject({
    method: 'POST',
    url: '/v1/telemetry/errors',
    payload: {
      source: 'flutter',
      level: 'error',
      error_code: 'XSS_ERR\r\nFAKE_CODE',
      message: xssAndLogForge,
      route: '/trail/detail\r\n/admin/forged',
      stack_trace: 'Frame 1 <svg onload=alert(1)>\r\nFrame 2 at main.dart:12',
      platform: 'android',
      app_version: '2.5.0\nFORGED',
      metadata: {
        user_input: '<b>bold</b>\r\nINJECTED_LINE',
      },
    },
  });
  assert.equal(ingestRes.statusCode, 202);
  assert.equal(ctx.appErrors.length, 1);

  const stored = ctx.appErrors[0];
  // Single-line fields must have zero CR/LF/Unicode line separators/ANSI/bidi chars
  for (const [field, val] of [
    ['message', stored.message],
    ['route', stored.route ?? ''],
    ['error_code', stored.error_code ?? ''],
    ['app_version', stored.app_version ?? ''],
    ['metadata.user_input', String(stored.metadata.user_input ?? '')],
  ]) {
    assert.equal(
      /[\r\n\u2028\u2029\u001b\u202e]/.test(val),
      false,
      `Field ${field} still contains newline/control injection characters: ${JSON.stringify(val)}`,
    );
  }
  // Stack trace keeps clean \n line breaks but strips \r
  assert.equal(stored.stack_trace?.includes('\r'), false);
  assert.equal(stored.stack_trace?.includes('\n'), true);

  // Admin monitoring API serves JSON (not text/html) with stored plain text
  const adminToken = await signAccessToken(
    { id: ctx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );
  const readRes = await app.inject({
    method: 'GET',
    url: '/v1/admin/monitoring/errors?source=flutter',
    headers: { authorization: `Bearer ${adminToken}` },
  });
  assert.equal(readRes.statusCode, 200);
  assert.match(String(readRes.headers['content-type'] ?? ''), /^application\/json/i);

  // Verify ZERO dangerous HTML sinks in all web admin UI components (when sibling app/web repo is present)
  if (HAS_WEB_REPO) {
    const adminCompDir = resolve(WEB_ROOT, 'src/components/admin');
    const adminCompFiles = readdirSync(adminCompDir).filter((f) => f.endsWith('.tsx'));
    assert.ok(adminCompFiles.length >= 8);
    for (const file of adminCompFiles) {
      const src = readFileSync(resolve(adminCompDir, file), 'utf8');
      assert.equal(
        /\b(dangerouslySetInnerHTML|innerHTML|outerHTML|document\.write|eval\s*\(|new Function\s*\()/.test(
          src,
        ),
        false,
        `Unsafe HTML/JS sink detected in admin component ${file}`,
      );
    }
  }

  await app.close();
});

// ---------------------------------------------------------------------------
// 6. Leakage Audit (HTTP Secrets/Stack Traces, Web Admin Bundle, Sentry & TLS 1.3 PQ)
// ---------------------------------------------------------------------------
test('AUDIT-6: Zero secret/credential leaks in HTTP responses, web admin client bundle, Sentry config, and TLS 1.3 PQ configs', async () => {
  const ctx = createAuditHarness({ requireBff: false, requireSession: false, requireMfa: false });
  const app = await buildApp({
    env: ctx.env,
    db: ctx.db,
    adminDb: ctx.db,
    redis: ctx.redis,
    r2: ctx.r2,
    oauth: ctx.oauth,
    logger: false,
  });

  const adminToken = await signAccessToken(
    { id: ctx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );

  // 6a. /v1/profiles/me & /v1/admin/db/tables/profiles/rows never leak password_hash or secrets
  const meRes = await app.inject({
    method: 'GET',
    url: '/v1/profiles/me',
    headers: { authorization: `Bearer ${adminToken}` },
  });
  assert.equal(meRes.statusCode, 200);
  assert.equal(meRes.body.includes('password_hash'), false);
  assert.equal(meRes.body.includes('scrypt$'), false);

  const dbListRes = await app.inject({
    method: 'GET',
    url: '/v1/admin/db/tables/profiles/rows',
    headers: { authorization: `Bearer ${adminToken}` },
  });
  assert.equal(dbListRes.statusCode, 200);
  assert.equal(dbListRes.body.includes('password_hash'), false);
  assert.equal(dbListRes.body.includes('scrypt$'), false);

  // 6b–6e. Web admin client bundle, Sentry scrubber & Next.js config audits (when sibling app/web repo is present)
  if (HAS_WEB_REPO) {
    const walkTsFiles = (dir: string): string[] => {
      const out: string[] = [];
      for (const entry of readdirSync(dir, { withFileTypes: true })) {
        const full = resolve(dir, entry.name);
        if (entry.isDirectory()) out.push(...walkTsFiles(full));
        else if (entry.name.endsWith('.ts') || entry.name.endsWith('.tsx')) out.push(full);
      }
      return out;
    };
    const webSrcFiles = walkTsFiles(resolve(WEB_ROOT, 'src'));
    const FORBIDDEN_CLIENT_ENV_RE =
      /process\.env\.(BFF_HMAC_SECRET|JWT_ACCESS_SECRET|JWT_REFRESH_SECRET|DATABASE_URL|ADMIN_DATABASE_URL|ADMIN_MFA_ENCRYPTION_KEY|R2_SECRET_ACCESS_KEY|SENTRY_AUTH_TOKEN|ADMIN_ALERT_WEBHOOK_URL|NEXT_PUBLIC_[A-Z0-9_]*(?:SECRET|PASSWORD|PRIVATE_KEY))/;

    for (const file of webSrcFiles) {
      const src = readFileSync(file, 'utf8');
      const isClientFile = /^\s*['"]use client['"];?/m.test(src);
      if (isClientFile) {
        assert.equal(
          FORBIDDEN_CLIENT_ENV_RE.test(src),
          false,
          `Server-only secret env referenced inside client component: ${file}`,
        );
      }
    }

    // 6c. Sentry client/server/edge configs must NOT hardcode DSN and MUST wire scrubSentryEvent
    for (const sentryFile of [
      resolve(WEB_ROOT, 'src/instrumentation-client.ts'),
      resolve(WEB_ROOT, 'sentry.server.config.ts'),
      resolve(WEB_ROOT, 'sentry.edge.config.ts'),
    ]) {
      const src = readFileSync(sentryFile, 'utf8');
      assert.equal(
        /https:\/\/[0-9a-f]{16,}@o\d+\.ingest/i.test(src),
        false,
        `Hardcoded Sentry DSN found in ${sentryFile}`,
      );
      assert.ok(
        src.includes('scrubSentryEvent'),
        `Missing scrubSentryEvent beforeSend scrubber in ${sentryFile}`,
      );
    }

    // 6d. /sentry-example-page must not stay active in production or leak org/project URLs
    const examplePageSrc = readFileSync(
      resolve(WEB_ROOT, 'src/app/sentry-example-page/page.tsx'),
      'utf8',
    );
    assert.equal(
      /hboyz\.sentry\.io|project=4512516030070784/i.test(examplePageSrc),
      false,
      'sentry-example-page must not leak internal Sentry org/project URL into client bundle',
    );

    // 6e. next.config.ts disables browser source maps and deletes uploaded Sentry sourcemaps
    const nextConfigSrc = readFileSync(resolve(WEB_ROOT, 'next.config.ts'), 'utf8');
    assert.ok(nextConfigSrc.includes('poweredByHeader: false'));
    assert.ok(nextConfigSrc.includes('productionBrowserSourceMaps: false'));
    assert.ok(nextConfigSrc.includes('deleteSourcemapsAfterUpload: true'));
  }

  // 6f. TLS 1.3 Post-Quantum (X25519MLKEM768) & proxy header stripping verification
  const nginxConf = readFileSync(resolve(INFRA_ROOT, 'nginx-pqc.conf'), 'utf8');
  assert.ok(nginxConf.includes('ssl_protocols TLSv1.3;'));
  assert.ok(nginxConf.includes('ssl_ecdh_curve X25519MLKEM768:X25519;'));
  assert.ok(nginxConf.includes('proxy_set_header X-Forwarded-Host "";'));

  const pgConf = readFileSync(resolve(INFRA_ROOT, 'postgresql-hardening.conf'), 'utf8');
  assert.ok(pgConf.includes("ssl_min_protocol_version = 'TLSv1.3'"));
  assert.ok(pgConf.includes("ssl_groups = 'X25519MLKEM768:X25519'"));
  assert.ok(pgConf.includes("password_encryption = 'scram-sha-256'"));

  await app.close();
});
