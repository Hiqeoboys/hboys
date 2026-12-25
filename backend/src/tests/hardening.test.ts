import assert from 'node:assert/strict';
import { resolve } from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import { buildPgSslConfig, isLoopbackDbConnection } from '../db/pool.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import {
  computeBffHmacSignature,
  computeTotpCode,
  decryptMfaSecret,
  encryptMfaSecret,
  generateTotpSecret,
  hashAdminSessionToken,
  verifyTotpCode,
} from '../services/adminSecurity.js';
import { signAccessToken } from '../services/jwt.js';
import {
  buildObjectKey,
  createR2Service,
  detectFileTypeFromMagicBytes,
  isPrivateObjectKey,
  validateMagicBytesAgainstMime,
} from '../services/r2.js';

function createHardeningMock(opts: {
  adminRole?: 'admin' | 'moderator' | 'user';
  bffSecret?: string;
  requireSession?: boolean;
  requireMfa?: boolean;
  mfaEnrolledSecret?: string;
  trustCloudflareProxy?: boolean;
} = {}) {
  const adminId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const kv = new Map<string, string>();
  const adminSessions = new Map<
    string,
    {
      id: string;
      user_id: string;
      token_hash: string;
      mfa_verified_at: string | null;
      mfa_method: string | null;
      expires_at: string;
      revoked_at: string | null;
    }
  >();
  let roleState: 'admin' | 'moderator' | 'user' = opts.adminRole ?? 'admin';
  let lastUsedStep: number | null = null;
  const securityEvents: Array<{ eventType: string; severity: string; endpoint: string }> = [];

  const env = loadEnv({
    NODE_ENV: 'test',
    HOST: '127.0.0.1',
    BFF_HMAC_SECRET: opts.bffSecret ?? 's'.repeat(48),
    ADMIN_BFF_REQUIRED: 'true',
    ADMIN_SESSION_REQUIRED: opts.requireSession ? 'true' : 'false',
    ADMIN_MFA_REQUIRED: opts.requireMfa ? 'true' : 'false',
    TRUST_CLOUDFLARE_PROXY: opts.trustCloudflareProxy ? 'true' : 'false',
    R2_PUBLIC_BUCKET: 'hiqeo-public',
    R2_PRIVATE_BUCKET: 'hiqeo-private',
    R2_PUBLIC_BASE_URL: 'https://cdn.hiqeo.app',
  });

  const encryptedTotp = opts.mfaEnrolledSecret
    ? encryptMfaSecret(opts.mfaEnrolledSecret, env.ADMIN_MFA_ENCRYPTION_KEY)
    : null;

  const db: DbPoolLike = {
    async query<T extends Record<string, unknown>>(
      sql: string,
      params?: unknown[],
    ): Promise<QueryOutput<T>> {
      if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
        return {
          rows: [
            {
              id: adminId,
              email: 'secops@hiqeo.app',
              username: 'secops',
              full_name: 'SecOps Admin',
              role: roleState,
              is_plus: true,
              plus_plan_id: 'lifetime',
              plus_expires_at: null,
              is_official: true,
              sessions_revoked_after: null,
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('INSERT INTO public.admin_sessions')) {
        const tokenHash = String(params?.[1] ?? '');
        const mfaVerified = Boolean(params?.[2]);
        const id = `sess-${adminSessions.size + 1}`;
        adminSessions.set(tokenHash, {
          id,
          user_id: String(params?.[0] ?? ''),
          token_hash: tokenHash,
          mfa_verified_at: mfaVerified ? new Date().toISOString() : null,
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
        return { rows: [row as unknown as T], rowCount: 1 };
      }
      if (sql.includes('UPDATE public.admin_sessions SET revoked_at = now() WHERE id = $1')) {
        const id = String(params?.[0] ?? '');
        for (const s of adminSessions.values()) {
          if (s.id === id) s.revoked_at = new Date().toISOString();
        }
        return { rows: [], rowCount: 1 };
      }
      if (sql.includes('FROM public.admin_mfa_factors')) {
        if (!encryptedTotp) return { rows: [], rowCount: 0 };
        return {
          rows: [
            {
              user_id: adminId,
              totp_secret_enc: encryptedTotp,
              totp_enabled: true,
              passkey_credential_id: null,
              last_used_totp_step: lastUsedStep,
            } as unknown as T,
          ],
          rowCount: 1,
        };
      }
      if (sql.includes('UPDATE public.admin_mfa_factors')) {
        lastUsedStep = Number(params?.[1] ?? null);
        return { rows: [], rowCount: 1 };
      }
      if (sql.includes('INSERT INTO public.security_events')) {
        securityEvents.push({
          eventType: String(params?.[0] ?? ''),
          severity: String(params?.[1] ?? ''),
          endpoint: String(params?.[7] ?? ''),
        });
        return { rows: [{ id: 'sec-1' } as unknown as T], rowCount: 1 };
      }
      if (sql.includes('FROM public.user_reports')) {
        return { rows: [{ open_reports: 0, pending_verifications: 0, active_sos: 0, sos_last_24h: 0, total_users: 1, active_plus_users: 1 } as unknown as T], rowCount: 1 };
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

  return {
    env,
    db,
    redis,
    adminId,
    kv,
    adminSessions,
    securityEvents,
    setRole(nextRole: 'admin' | 'moderator' | 'user') {
      roleState = nextRole;
    },
  };
}

function buildSignedHeaders(
  secret: string,
  method: string,
  url: string,
  body = '',
  opts: { timestampSec?: number; nonce?: string; token?: string; adminSession?: string } = {},
) {
  const ts = String(opts.timestampSec ?? Math.floor(Date.now() / 1000));
  const nonce = opts.nonce ?? `nonce_${Math.random().toString(36).slice(2)}_${Date.now()}`;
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
  };
}

test('Zero-Trust /api/admin/* enforces BFF HMAC (>30s skew + replay), DB session SHA-256, TOTP MFA anti-replay, and direct DB role', async () => {
  const secret = 'k'.repeat(48);
  const totpSecret = generateTotpSecret();
  const ctx = createHardeningMock({
    bffSecret: secret,
    requireSession: true,
    requireMfa: true,
    mfaEnrolledSecret: totpSecret,
  });
  const app = await buildApp({ env: ctx.env, db: ctx.db, redis: ctx.redis, logger: false });
  const bearer = await signAccessToken(
    { id: ctx.adminId, role: 'admin', is_plus: true, plus_plan_id: 'lifetime' },
    ctx.env,
  );

  // 1. Missing BFF HMAC -> 401
  const noSig = await app.inject({
    method: 'GET',
    url: '/api/admin/overview',
    headers: { authorization: `Bearer ${bearer}` },
  });
  assert.equal(noSig.statusCode, 401);
  assert.equal(noSig.json().code, 'BFF_SIGNATURE_MISSING');

  // 2. Timestamp skew > 30s -> 401 BFF_TIMESTAMP_EXPIRED
  const staleHeaders = buildSignedHeaders(secret, 'GET', '/api/admin/overview', '', {
    timestampSec: Math.floor(Date.now() / 1000) - 45,
    token: bearer,
  });
  const staleRes = await app.inject({
    method: 'GET',
    url: '/api/admin/overview',
    headers: staleHeaders,
  });
  assert.equal(staleRes.statusCode, 401);
  assert.equal(staleRes.json().code, 'BFF_TIMESTAMP_EXPIRED');

  // 3. Mint DB admin session via /api/admin/auth/session (stored hashed SHA-256 in DB)
  const sessBody = JSON.stringify({});
  const sessNonce = 'unique_session_nonce_0001';
  const sessHeaders = buildSignedHeaders(secret, 'POST', '/api/admin/auth/session', sessBody, {
    nonce: sessNonce,
    token: bearer,
  });
  const sessRes = await app.inject({
    method: 'POST',
    url: '/api/admin/auth/session',
    headers: { ...sessHeaders, 'content-type': 'application/json' },
    payload: sessBody,
  });
  assert.equal(sessRes.statusCode, 200);
  const rawAdminSess = sessRes.json().adminSessionToken as string;
  assert.ok(rawAdminSess.length >= 32);
  assert.ok(ctx.adminSessions.has(hashAdminSessionToken(rawAdminSess)));

  // 4. Nonce replay on same endpoint -> 401 BFF_NONCE_REPLAYED
  const replayRes = await app.inject({
    method: 'POST',
    url: '/api/admin/auth/session',
    headers: { ...sessHeaders, 'content-type': 'application/json' },
    payload: sessBody,
  });
  assert.equal(replayRes.statusCode, 401);
  assert.equal(replayRes.json().code, 'BFF_NONCE_REPLAYED');

  // 5. Accessing /api/admin/overview before MFA -> 403 ADMIN_MFA_REQUIRED
  const preMfaHeaders = buildSignedHeaders(secret, 'GET', '/api/admin/overview', '', {
    token: bearer,
    adminSession: rawAdminSess,
  });
  const preMfaRes = await app.inject({
    method: 'GET',
    url: '/api/admin/overview',
    headers: preMfaHeaders,
  });
  assert.equal(preMfaRes.statusCode, 403);
  assert.equal(preMfaRes.json().code, 'ADMIN_MFA_REQUIRED');

  // 6. Verify TOTP MFA -> rotates admin session and unlocks /api/admin/overview
  const currentStep = Math.floor(Date.now() / 30_000);
  const totpCode = computeTotpCode(totpSecret, currentStep);
  const mfaBody = JSON.stringify({ method: 'totp', code: totpCode });
  const mfaRes = await app.inject({
    method: 'POST',
    url: '/api/admin/auth/mfa/verify',
    headers: {
      ...buildSignedHeaders(secret, 'POST', '/api/admin/auth/mfa/verify', mfaBody, {
        token: bearer,
        adminSession: rawAdminSess,
      }),
      'content-type': 'application/json',
    },
    payload: mfaBody,
  });
  assert.equal(mfaRes.statusCode, 200);
  const elevatedSess = mfaRes.json().adminSessionToken as string;
  assert.notEqual(elevatedSess, rawAdminSess);

  // TOTP code replay in same 30s step MUST fail
  const totpReplay = verifyTotpCode({
    base32Secret: totpSecret,
    code: totpCode,
    lastUsedStep: currentStep,
    nowMs: currentStep * 30_000,
  });
  assert.equal(totpReplay.valid, false);

  // 7. /api/admin/overview succeeds with elevated MFA session
  const okRes = await app.inject({
    method: 'GET',
    url: '/api/admin/overview',
    headers: buildSignedHeaders(secret, 'GET', '/api/admin/overview', '', {
      token: bearer,
      adminSession: elevatedSess,
    }),
  });
  assert.equal(okRes.statusCode, 200);

  // 8. Immediate DB role demotion takes effect without waiting for Redis cache expiry
  ctx.setRole('user');
  const demotedRes = await app.inject({
    method: 'GET',
    url: '/api/admin/overview',
    headers: buildSignedHeaders(secret, 'GET', '/api/admin/overview', '', {
      token: bearer,
      adminSession: elevatedSess,
    }),
  });
  assert.equal(demotedRes.statusCode, 403);
  assert.equal(demotedRes.json().code, 'ADMIN_REQUIRED');

  await app.close();
});

test('Anti-prototype-pollution, Zod .strict() anti-mass-assignment, honeypot /api/debug/sql auto-block, and error sanitization', async () => {
  const ctx = createHardeningMock({ trustCloudflareProxy: true });
  const app = await buildApp({ env: ctx.env, db: ctx.db, redis: ctx.redis, logger: false });
  const userToken = await signAccessToken(
    { id: ctx.adminId, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );

  // 1. Prototype pollution key rejected with 400 FORBIDDEN_PROTOTYPE_KEY
  const protoRes = await app.inject({
    method: 'PATCH',
    url: '/v1/profiles/me',
    headers: {
      authorization: `Bearer ${userToken}`,
      'content-type': 'application/json',
    },
    payload: '{"__proto__":{"role":"admin"},"full_name":"Attacker"}',
  });
  assert.equal(protoRes.statusCode, 400);
  assert.equal(protoRes.json().code, 'FORBIDDEN_PROTOTYPE_KEY');

  // 2. Mass assignment extra field rejected by Zod .strict()
  const massRes = await app.inject({
    method: 'PATCH',
    url: '/v1/profiles/me',
    headers: { authorization: `Bearer ${userToken}` },
    payload: { full_name: 'Legit', role: 'admin', is_plus: true },
  });
  assert.equal(massRes.statusCode, 400);
  assert.equal(massRes.json().code, 'INVALID_PROFILE_UPDATE');

  // 3. Honeypot /api/debug/sql logs high-severity security event AND immediately auto-blocks IP
  const hpRes = await app.inject({
    method: 'GET',
    url: '/api/debug/sql',
    remoteAddress: '127.0.0.1',
    headers: { 'cf-connecting-ip': '203.0.113.77' },
  });
  assert.equal(hpRes.statusCode, 404);
  assert.ok(
    ctx.securityEvents.some(
      (e) => e.eventType === 'honeypot_hit' && e.severity === 'high' && e.endpoint === '/api/debug/sql',
    ),
  );

  // Subsequent call from same CF-Connecting-IP is immediately blocked with 403 IP_TEMPORARILY_BLOCKED
  const followUp = await app.inject({
    method: 'GET',
    url: '/v1/catalog/mountains',
    remoteAddress: '127.0.0.1',
    headers: { 'cf-connecting-ip': '203.0.113.77' },
  });
  assert.equal(followUp.statusCode, 403);
  assert.equal(followUp.json().code, 'IP_TEMPORARILY_BLOCKED');

  await app.close();
});

test('R2 bucket separation, UUID key generation, magic-bytes verification, and PG SSL/timeout defaults', async () => {
  // 1. Default server host binds to 127.0.0.1 and strict 5000ms statement_timeout
  const defaultEnv = loadEnv({ NODE_ENV: 'test' });
  assert.equal(defaultEnv.HOST, '127.0.0.1');
  assert.equal(defaultEnv.PG_STATEMENT_TIMEOUT_MS, 5000);
  assert.equal(defaultEnv.PG_IDLE_IN_TX_TIMEOUT_MS, 10000);

  // 2. PG SSL config enables TLS 1.3 verify-full on remote hosts, allows disable on loopback/Docker bridge, and blocks disable on remote
  assert.equal(isLoopbackDbConnection('postgresql://u:p@127.0.0.1:5432/hiqeo'), true);
  assert.equal(isLoopbackDbConnection('postgresql://u:p@db.internal.hiqeo.app:5432/hiqeo'), false);
  assert.equal(
    buildPgSslConfig('postgresql://u:p@postgres:5432/hiqeo', { sslMode: 'disable' }),
    undefined,
  );
  const remoteSsl = buildPgSslConfig('postgresql://u:p@db.internal.hiqeo.app:5432/hiqeo', {
    sslMode: 'auto',
  });
  assert.ok(remoteSsl);
  assert.equal(remoteSsl.rejectUnauthorized, true);
  assert.equal(remoteSsl.minVersion, 'TLSv1.3');
  assert.throws(() =>
    buildPgSslConfig('postgresql://u:p@db.internal.hiqeo.app:5432/hiqeo', { sslMode: 'disable' }),
  );

  // 3. R2 UUID objectKey regeneration prevents path traversal and separates private prefixes
  const uid = '11111111-1111-4111-8111-111111111111';
  const ktmKey = buildObjectKey('student-ktm', uid, 'pdf');
  assert.match(ktmKey, /^student-verifications\/11111111-1111-4111-8111-111111111111\/[0-9a-f-]{36}\.pdf$/);
  assert.equal(isPrivateObjectKey(ktmKey), true);
  assert.equal(isPrivateObjectKey(`avatars/${uid}/abc.webp`), false);

  // Public URL validator rejects private bucket prefixes even on CDN host
  const r2 = createR2Service(defaultEnv);
  assert.equal(r2.isSafePublicUrl(`https://cdn.hiqeo.app/${ktmKey}`), false);
  assert.equal(r2.isSafePublicUrl(`https://cdn.hiqeo.app/avatars/${uid}/photo.webp`), true);

  // Presigned PUT URLs must not carry a checksum: the server never sees the bytes the client uploads
  const signer = createR2Service({
    ...defaultEnv,
    R2_ACCOUNT_ID: 'account',
    R2_ACCESS_KEY_ID: 'key',
    R2_SECRET_ACCESS_KEY: 'secret',
    R2_PUBLIC_BUCKET: 'media',
  });
  const grant = await signer.presignPut({ kind: 'jejak-media', userId: uid, contentType: 'image/webp', bytes: 9 });
  assert.equal(/checksum/i.test(new URL(grant.uploadUrl).search), false);
  assert.equal(new URL(grant.uploadUrl).searchParams.get('X-Amz-SignedHeaders'), 'content-length;host');

  // 4. Magic bytes validation catches spoofed SVG/HTML disguised as JPEG/PDF and accepts valid binary headers
  const fakeSvgAsJpg = Buffer.from('<svg onload="alert(1)"></svg>', 'utf8');
  assert.equal(detectFileTypeFromMagicBytes(fakeSvgAsJpg), null);
  assert.equal(validateMagicBytesAgainstMime(fakeSvgAsJpg, 'image/jpeg').valid, false);

  const realJpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);
  assert.equal(validateMagicBytesAgainstMime(realJpeg, 'image/jpeg').valid, true);
  assert.equal(validateMagicBytesAgainstMime(realJpeg, 'application/pdf').valid, false);

  const realPdf = Buffer.from('%PDF-1.7\n1 0 obj', 'utf8');
  assert.equal(validateMagicBytesAgainstMime(realPdf, 'application/pdf').valid, true);

  // 5. MFA AES-256-GCM roundtrip & CLI crypto interoperability
  const rawSecret = generateTotpSecret();
  const cipher = encryptMfaSecret(rawSecret, 'master-key-32-chars-minimum-length');
  assert.equal(decryptMfaSecret(cipher, 'master-key-32-chars-minimum-length'), rawSecret);

  const cliUrl = pathToFileURL(resolve(process.cwd(), 'scripts/admin_security_cli.mjs')).href;
  const cliMod = (await import(cliUrl)) as {
    encryptMfaSecret: (plain: string, key: string) => string;
    computeTotpCode: (secret: string, step: number) => string;
    verifyTotpCode: (secret: string, code: string, nowMs?: number) => boolean;
  };
  const cliCipher = cliMod.encryptMfaSecret(rawSecret, 'master-key-32-chars-minimum-length');
  assert.equal(decryptMfaSecret(cliCipher, 'master-key-32-chars-minimum-length'), rawSecret);
  const testStep = 59_000_000;
  const cliOtp = cliMod.computeTotpCode(rawSecret, testStep);
  assert.equal(cliOtp, computeTotpCode(rawSecret, testStep));
  assert.equal(cliMod.verifyTotpCode(rawSecret, cliOtp, testStep * 30_000), true);
});
