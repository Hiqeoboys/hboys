import {
  createCipheriv,
  createDecipheriv,
  createHash,
  createHmac,
  randomBytes,
  timingSafeEqual,
} from 'node:crypto';
import type { FastifyRequest } from 'fastify';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import type { AppEnv } from '../config/env.js';
import type { DbQueryable } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import { normalizeIp } from './privacyScrubber.js';

export const BFF_MAX_SKEW_SEC = 30;
const BFF_NONCE_RE = /^[A-Za-z0-9_-]{16,128}$/;
const BFF_SIG_HEX_RE = /^[0-9a-f]{64}$/i;
const BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

const cfJwksCache = new Map<string, ReturnType<typeof createRemoteJWKSet>>();

function isTrustedProxyPeer(rawRemote: string | undefined): boolean {
  const ip = normalizeIp(rawRemote);
  if (!ip) return false;
  if (ip === '127.0.0.1' || ip === '::1' || ip.startsWith('127.')) return true;
  if (ip.startsWith('10.') || ip.startsWith('192.168.') || ip.startsWith('169.254.')) return true;
  if (/^172\.(1[6-9]|2\d|3[0-1])\./.test(ip)) return true;
  if (ip.startsWith('fc') || ip.startsWith('fd') || ip.startsWith('fe80:')) return true;
  return false;
}

/**
 * Only trusts CF-Connecting-IP when behind local Nginx / cloudflared tunnel.
 * Prevents attackers from spoofing IP rate limits via X-Forwarded-For / CF-Connecting-IP.
 */
export function resolveTrustedClientIp(
  request: FastifyRequest,
  env: Pick<AppEnv, 'TRUST_CLOUDFLARE_PROXY'>,
): string {
  const socketIp = normalizeIp(request.socket?.remoteAddress) ?? normalizeIp(request.ip) ?? '0.0.0.0';
  if (env.TRUST_CLOUDFLARE_PROXY && isTrustedProxyPeer(request.socket?.remoteAddress ?? request.ip)) {
    const cfIpRaw = request.headers['cf-connecting-ip'];
    if (typeof cfIpRaw === 'string') {
      const cfIp = normalizeIp(cfIpRaw);
      if (cfIp) return cfIp;
    }
  }
  return normalizeIp(request.ip) ?? socketIp;
}

export function sha256Hex(data: string | Buffer): string {
  return createHash('sha256').update(data).digest('hex');
}

export function computeBffHmacSignature(
  secret: string,
  input: {
    method: string;
    pathWithQuery: string;
    timestamp: string;
    nonce: string;
    rawBody: string | Buffer;
  },
): string {
  const bodyHash = sha256Hex(input.rawBody);
  const canonical = `${input.method.toUpperCase()}\n${input.pathWithQuery}\n${input.timestamp}\n${input.nonce}\n${bodyHash}`;
  return createHmac('sha256', secret).update(canonical).digest('hex');
}

export type BffVerifyResult =
  | { ok: true; skipped?: boolean }
  | { ok: false; code: string; message: string };

export async function verifyBffHmacRequest(input: {
  request: FastifyRequest;
  rawBody: string | Buffer;
  env: Pick<AppEnv, 'BFF_HMAC_SECRET' | 'ADMIN_BFF_REQUIRED'>;
  redis: RedisLike;
  nowSec?: number;
}): Promise<BffVerifyResult> {
  const { request, rawBody, env, redis } = input;
  if (!env.ADMIN_BFF_REQUIRED) {
    return { ok: true, skipped: true };
  }
  if (!env.BFF_HMAC_SECRET) {
    return {
      ok: false,
      code: 'BFF_SECRET_NOT_CONFIGURED',
      message: 'Konfigurasi tanda tangan BFF belum lengkap di server.',
    };
  }

  const tsRaw = request.headers['x-hiqeo-timestamp'];
  const nonceRaw = request.headers['x-hiqeo-nonce'];
  const sigRaw = request.headers['x-hiqeo-signature'];

  if (typeof tsRaw !== 'string' || typeof nonceRaw !== 'string' || typeof sigRaw !== 'string') {
    return {
      ok: false,
      code: 'BFF_SIGNATURE_MISSING',
      message: 'Header tanda tangan BFF wajib disertakan.',
    };
  }

  const timestamp = tsRaw.trim();
  const nonce = nonceRaw.trim();
  const signature = sigRaw.trim().toLowerCase();

  if (!/^\d{10,13}$/.test(timestamp)) {
    return { ok: false, code: 'BFF_TIMESTAMP_INVALID', message: 'Timestamp BFF tidak valid.' };
  }
  const tsSec = timestamp.length > 10 ? Math.floor(Number(timestamp) / 1000) : Number(timestamp);
  const nowSec = input.nowSec ?? Math.floor(Date.now() / 1000);
  if (!Number.isFinite(tsSec) || Math.abs(nowSec - tsSec) > BFF_MAX_SKEW_SEC) {
    return {
      ok: false,
      code: 'BFF_TIMESTAMP_EXPIRED',
      message: 'Permintaan BFF kedaluwarsa (selisih waktu > 30 detik).',
    };
  }

  if (!BFF_NONCE_RE.test(nonce) || !BFF_SIG_HEX_RE.test(signature)) {
    return {
      ok: false,
      code: 'BFF_SIGNATURE_INVALID',
      message: 'Format nonce atau tanda tangan BFF tidak valid.',
    };
  }

  const pathWithQuery = request.raw.url ?? request.url ?? '/';
  const expected = computeBffHmacSignature(env.BFF_HMAC_SECRET, {
    method: request.method,
    pathWithQuery,
    timestamp,
    nonce,
    rawBody,
  });

  const a = Buffer.from(signature, 'hex');
  const b = Buffer.from(expected, 'hex');
  if (a.length !== b.length || !timingSafeEqual(a, b)) {
    return {
      ok: false,
      code: 'BFF_SIGNATURE_INVALID',
      message: 'Verifikasi tanda tangan HMAC BFF gagal.',
    };
  }

  // Anti-replay nonce reservation (90s TTL covers 2x the +-30s clock window)
  const nonceKey = `bff:nonce:${nonce}`;
  const existing = await redis.get(nonceKey);
  if (existing) {
    return {
      ok: false,
      code: 'BFF_NONCE_REPLAYED',
      message: 'Nonce BFF sudah pernah digunakan (replay ditolak).',
    };
  }
  if (typeof redis.incr === 'function') {
    const count = await redis.incr(nonceKey);
    if (count === 1) {
      await redis.expire?.(nonceKey, 90);
    } else {
      return {
        ok: false,
        code: 'BFF_NONCE_REPLAYED',
        message: 'Nonce BFF sudah pernah digunakan (replay ditolak).',
      };
    }
  } else {
    await redis.set(nonceKey, '1', 'EX', 90);
  }

  return { ok: true };
}

export function hashAdminSessionToken(token: string): string {
  return sha256Hex(token.trim());
}

export interface AdminSessionRecord {
  id: string;
  user_id: string;
  mfa_verified_at: string | Date | null;
  mfa_method: string | null;
  expires_at: string | Date;
}

export async function createAdminSession(
  db: DbQueryable,
  input: {
    userId: string;
    ipAddress: string | null;
    userAgent: string | null;
    ttlSec: number;
    mfaVerified?: boolean;
    mfaMethod?: 'totp' | 'passkey' | null;
  },
): Promise<{ sessionId: string; sessionToken: string; expiresAt: string }> {
  const sessionToken = randomBytes(48).toString('base64url');
  const tokenHash = hashAdminSessionToken(sessionToken);
  const expiresAt = new Date(Date.now() + input.ttlSec * 1000).toISOString();

  const res = await db.query<{ id: string }>(
    `INSERT INTO public.admin_sessions (
       user_id, token_hash, mfa_verified_at, mfa_method, ip_address, user_agent, expires_at
     )
     VALUES (
       $1, $2,
       CASE WHEN $3::boolean THEN now() ELSE NULL END,
       $4, $5::inet, $6, $7::timestamptz
     )
     RETURNING id`,
    [
      input.userId,
      tokenHash,
      Boolean(input.mfaVerified),
      input.mfaMethod ?? null,
      normalizeIp(input.ipAddress),
      input.userAgent ? input.userAgent.slice(0, 512) : null,
      expiresAt,
    ],
  );

  return {
    sessionId: res.rows[0]?.id ?? '',
    sessionToken,
    expiresAt,
  };
}

export async function verifyAdminSession(
  db: DbQueryable,
  rawToken: string | null | undefined,
  expectedUserId: string,
): Promise<AdminSessionRecord | null> {
  if (!rawToken || rawToken.trim().length < 24) return null;
  const tokenHash = hashAdminSessionToken(rawToken);
  const res = await db.query<AdminSessionRecord>(
    `SELECT id, user_id, mfa_verified_at, mfa_method, expires_at
     FROM public.admin_sessions
     WHERE token_hash = $1
       AND user_id = $2
       AND revoked_at IS NULL
       AND expires_at > now()
     LIMIT 1`,
    [tokenHash, expectedUserId],
  );
  return res.rows[0] ?? null;
}

export async function revokeAdminSession(
  db: DbQueryable,
  rawToken: string | null | undefined,
  expectedUserId?: string,
): Promise<void> {
  if (!rawToken || rawToken.trim().length < 24) return;
  const tokenHash = hashAdminSessionToken(rawToken);
  if (expectedUserId) {
    await db.query(
      `UPDATE public.admin_sessions
       SET revoked_at = now()
       WHERE token_hash = $1 AND user_id = $2 AND revoked_at IS NULL`,
      [tokenHash, expectedUserId],
    );
    return;
  }
  await db.query(
    `UPDATE public.admin_sessions
     SET revoked_at = now()
     WHERE token_hash = $1 AND revoked_at IS NULL`,
    [tokenHash],
  );
}

// ---------------------------------------------------------------------------
// RFC 6238 TOTP + AES-256-GCM Encryption at Rest (zero external deps)
// ---------------------------------------------------------------------------
export function encodeBase32(bytes: Buffer): string {
  let bits = 0;
  let value = 0;
  let output = '';
  for (const byte of bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      output += BASE32_ALPHABET[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) {
    output += BASE32_ALPHABET[(value << (5 - bits)) & 31];
  }
  return output;
}

export function decodeBase32(input: string): Buffer {
  const clean = input.toUpperCase().replace(/=+$/g, '').replace(/[^A-Z2-7]/g, '');
  let bits = 0;
  let value = 0;
  const out: number[] = [];
  for (const ch of clean) {
    const idx = BASE32_ALPHABET.indexOf(ch);
    if (idx < 0) continue;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      out.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Buffer.from(out);
}

export function generateTotpSecret(): string {
  return encodeBase32(randomBytes(20));
}

export function computeTotpCode(base32Secret: string, stepCounter: number): string {
  const key = decodeBase32(base32Secret);
  const counterBuf = Buffer.alloc(8);
  counterBuf.writeBigUInt64BE(BigInt(Math.max(0, Math.floor(stepCounter))));
  const digest = createHmac('sha1', key).update(counterBuf).digest();
  const offset = digest[digest.length - 1] & 0x0f;
  const binary =
    ((digest[offset] & 0x7f) << 24) |
    ((digest[offset + 1] & 0xff) << 16) |
    ((digest[offset + 2] & 0xff) << 8) |
    (digest[offset + 3] & 0xff);
  return String(binary % 1_000_000).padStart(6, '0');
}

export function verifyTotpCode(input: {
  base32Secret: string;
  code: string;
  lastUsedStep?: number | null;
  nowMs?: number;
  windowSteps?: number;
}): { valid: true; matchedStep: number } | { valid: false } {
  const cleanCode = input.code.trim();
  if (!/^\d{6}$/.test(cleanCode)) return { valid: false };

  const currentStep = Math.floor((input.nowMs ?? Date.now()) / 30_000);
  const windowSteps = input.windowSteps ?? 1;
  const candidateBuf = Buffer.from(cleanCode, 'utf8');

  for (let delta = -windowSteps; delta <= windowSteps; delta += 1) {
    const step = currentStep + delta;
    if (typeof input.lastUsedStep === 'number' && step <= input.lastUsedStep) {
      continue;
    }
    const expectedBuf = Buffer.from(computeTotpCode(input.base32Secret, step), 'utf8');
    if (expectedBuf.length === candidateBuf.length && timingSafeEqual(expectedBuf, candidateBuf)) {
      return { valid: true, matchedStep: step };
    }
  }
  return { valid: false };
}

function deriveAesKey(material: string): Buffer {
  return createHash('sha256').update(`hiqeo-mfa-aes256:${material}`).digest();
}

export function encryptMfaSecret(plainSecret: string, keyMaterial: string): string {
  const key = deriveAesKey(keyMaterial);
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  const enc = Buffer.concat([cipher.update(plainSecret, 'utf8'), cipher.final()]);
  const tag = cipher.getAuthTag();
  return `v1.${iv.toString('base64url')}.${tag.toString('base64url')}.${enc.toString('base64url')}`;
}

export function decryptMfaSecret(encoded: string, keyMaterial: string): string {
  const parts = encoded.split('.');
  if (parts.length !== 4 || parts[0] !== 'v1') {
    throw new Error('INVALID_MFA_SECRET_ENVELOPE');
  }
  const key = deriveAesKey(keyMaterial);
  const iv = Buffer.from(parts[1], 'base64url');
  const tag = Buffer.from(parts[2], 'base64url');
  const data = Buffer.from(parts[3], 'base64url');
  const decipher = createDecipheriv('aes-256-gcm', key, iv);
  decipher.setAuthTag(tag);
  return Buffer.concat([decipher.update(data), decipher.final()]).toString('utf8');
}

// ---------------------------------------------------------------------------
// Optional Cloudflare Access Zero-Trust JWT Assertion Verification
// ---------------------------------------------------------------------------
export async function verifyCloudflareAccessJwt(
  assertionToken: string | undefined,
  env: Pick<AppEnv, 'CF_ACCESS_ENABLED' | 'CF_ACCESS_TEAM_DOMAIN' | 'CF_ACCESS_AUD'>,
): Promise<{ ok: true; skipped?: boolean; email?: string } | { ok: false; code: string; message: string }> {
  if (!env.CF_ACCESS_ENABLED) {
    return { ok: true, skipped: true };
  }
  if (!assertionToken || assertionToken.trim().length < 20) {
    return {
      ok: false,
      code: 'CF_ACCESS_JWT_MISSING',
      message: 'Header Cf-Access-Jwt-Assertion wajib disertakan.',
    };
  }
  const domain = env.CF_ACCESS_TEAM_DOMAIN.replace(/^https?:\/\//i, '').replace(/\/+$/, '');
  const issuer = `https://${domain}`;
  const certsUrl = `${issuer}/cdn-cgi/access/certs`;

  let jwks = cfJwksCache.get(certsUrl);
  if (!jwks) {
    jwks = createRemoteJWKSet(new URL(certsUrl));
    cfJwksCache.set(certsUrl, jwks);
  }

  try {
    const { payload } = await jwtVerify(assertionToken.trim(), jwks, {
      issuer,
      audience: env.CF_ACCESS_AUD,
    });
    return {
      ok: true,
      email: typeof payload.email === 'string' ? payload.email : undefined,
    };
  } catch {
    return {
      ok: false,
      code: 'CF_ACCESS_JWT_INVALID',
      message: 'Verifikasi JWT Cloudflare Access gagal.',
    };
  }
}
