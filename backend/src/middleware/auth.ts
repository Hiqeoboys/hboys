import type { FastifyReply, FastifyRequest } from 'fastify';
import type { AppEnv } from '../config/env.js';
import type { DbQueryable } from '../db/pool.js';
import { cacheGetJson, cacheSetJson, type RedisLike } from '../redis/client.js';
import {
  resolveTrustedClientIp,
  verifyAdminSession,
  verifyBffHmacRequest,
  verifyCloudflareAccessJwt,
  type AdminSessionRecord,
} from '../services/adminSecurity.js';
import { verifyAccessToken } from '../services/jwt.js';
import type { SecurityMonitorService } from '../services/securityMonitor.js';
import { hasFullPlusSocial, isActivePlus } from '../utils/plus.js';

export interface AuthContext {
  id: string;
  email: string | null;
  username: string | null;
  fullName: string | null;
  role: 'user' | 'moderator' | 'admin';
  isPlus: boolean;
  plusPlanId: string;
  plusExpiresAt: string | null;
  isOfficial: boolean;
  sessionsRevokedAfterSec?: number | null;
}

declare module 'fastify' {
  interface FastifyRequest {
    authUser?: AuthContext;
    rawBodyText?: string;
    adminSession?: AdminSessionRecord;
    trustedIp?: string;
  }
}

interface AuthProfileRow {
  id: string;
  email: string | null;
  username: string | null;
  full_name: string | null;
  role: 'user' | 'moderator' | 'admin';
  is_plus: boolean;
  plus_plan_id: string | null;
  plus_expires_at: string | Date | null;
  is_official: boolean;
  sessions_revoked_after?: string | Date | null;
}

export interface AuthGuards {
  requireAuth(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  requireHiqeoPlus(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  requireFullPlusSocial(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  requireAdmin(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  requireAdminPreMfa(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  invalidateUserCache(userId: string): Promise<void>;
}

export function extractBearerToken(request: FastifyRequest): string | null {
  const header = request.headers.authorization;
  if (header && header.toLowerCase().startsWith('bearer ')) {
    const token = header.slice(7).trim();
    if (token) return token;
  }
  const cookies = (request as FastifyRequest & { cookies?: Record<string, string> }).cookies;
  if (cookies?.hiqeo_access_token) {
    return cookies.hiqeo_access_token;
  }
  return null;
}

export function extractAdminSessionToken(request: FastifyRequest): string | null {
  const header = request.headers['x-hiqeo-admin-session'];
  if (typeof header === 'string' && header.trim().length > 0) {
    return header.trim();
  }
  const cookies = (request as FastifyRequest & { cookies?: Record<string, string> }).cookies;
  const fromCookie = cookies?.['__Host-hiqeo_admin_session'] || cookies?.hiqeo_admin_session;
  return fromCookie?.trim() || null;
}

function mapProfileRowToAuthContext(row: AuthProfileRow): AuthContext {
  const revokedMs =
    row.sessions_revoked_after instanceof Date
      ? row.sessions_revoked_after.getTime()
      : row.sessions_revoked_after
        ? Date.parse(String(row.sessions_revoked_after))
        : NaN;

  return {
    id: row.id,
    email: row.email,
    username: row.username,
    fullName: row.full_name,
    role: row.role,
    isPlus: row.is_plus,
    plusPlanId: row.plus_plan_id ?? 'free',
    plusExpiresAt:
      row.plus_expires_at instanceof Date
        ? row.plus_expires_at.toISOString()
        : (row.plus_expires_at ?? null),
    isOfficial: row.is_official,
    sessionsRevokedAfterSec: Number.isFinite(revokedMs) ? Math.floor(revokedMs / 1000) : null,
  };
}

export function createAuthGuards(
  db: DbQueryable,
  redis: RedisLike,
  env: AppEnv,
  securityMonitor?: SecurityMonitorService,
): AuthGuards {
  const cacheKey = (uid: string) => `auth:user:${uid}`;

  async function queryProfileFromDb(userId: string): Promise<AuthContext | null> {
    const res = await db.query<AuthProfileRow>(
      `SELECT id, email, username, full_name, role, is_plus, plus_plan_id, plus_expires_at, is_official, sessions_revoked_after
       FROM public.profiles
       WHERE id = $1
       LIMIT 1`,
      [userId],
    );
    const row = res.rows[0];
    return row ? mapProfileRowToAuthContext(row) : null;
  }

  async function loadAuthContext(userId: string, bypassCache = false): Promise<AuthContext | null> {
    if (!bypassCache) {
      const cached = await cacheGetJson<AuthContext>(redis, cacheKey(userId));
      if (cached) return cached;
    }

    const ctx = await queryProfileFromDb(userId);
    if (!ctx) return null;
    if (!bypassCache) {
      await cacheSetJson(redis, cacheKey(userId), ctx, 30);
    }
    return ctx;
  }

  async function authenticateRequest(
    request: FastifyRequest,
    reply: FastifyReply,
    opts: { bypassCache?: boolean } = {},
  ): Promise<void> {
    if (request.authUser && !opts.bypassCache) return;
    const token = extractBearerToken(request);
    if (!token) {
      await reply.code(401).send({
        code: 'AUTH_REQUIRED',
        message: 'Token otorisasi diperlukan.',
      });
      return;
    }

    try {
      const claims = await verifyAccessToken(token, env);
      const user = await loadAuthContext(claims.sub, Boolean(opts.bypassCache));
      if (!user) {
        await reply.code(401).send({
          code: 'ACCOUNT_NOT_FOUND',
          message: 'Akun tidak ditemukan.',
        });
        return;
      }

      // Immediate revocation check (Redis fast-path + DB sessions_revoked_after)
      let revokedAfterSec = user.sessionsRevokedAfterSec ?? null;
      try {
        const redisRevoked = await redis.get(`auth:revoked_after:${claims.sub}`);
        if (redisRevoked) {
          const parsed = Number.parseInt(redisRevoked, 10);
          if (Number.isFinite(parsed)) {
            revokedAfterSec = revokedAfterSec !== null ? Math.max(revokedAfterSec, parsed) : parsed;
          }
        }
      } catch {
        // non-fatal redis read fallback to DB timestamp
      }

      if (
        revokedAfterSec !== null &&
        (typeof claims.iat !== 'number' || claims.iat <= revokedAfterSec)
      ) {
        await reply.code(401).send({
          code: 'SESSION_REVOKED',
          message: 'Sesi Anda telah dicabut oleh administrator. Silakan masuk kembali.',
        });
        return;
      }

      request.authUser = user;
    } catch {
      await reply.code(401).send({
        code: 'INVALID_OR_EXPIRED_TOKEN',
        message: 'Sesi habis atau token tidak valid.',
      });
    }
  }

  async function requireAuth(request: FastifyRequest, reply: FastifyReply): Promise<void> {
    await authenticateRequest(request, reply, { bypassCache: false });
  }

  async function requireHiqeoPlus(
    request: FastifyRequest,
    reply: FastifyReply,
  ): Promise<void> {
    await requireAuth(request, reply);
    if (reply.sent || !request.authUser) return;
    const ok = isActivePlus({
      is_plus: request.authUser.isPlus,
      plus_plan_id: request.authUser.plusPlanId,
      plus_expires_at: request.authUser.plusExpiresAt,
    });
    if (!ok) {
      await reply.code(403).send({
        code: 'HIQEO_PLUS_REQUIRED',
        message: 'Fitur ini memerlukan langganan Hiqeo Plus aktif.',
      });
    }
  }

  async function requireFullPlusSocial(
    request: FastifyRequest,
    reply: FastifyReply,
  ): Promise<void> {
    await requireAuth(request, reply);
    if (reply.sent || !request.authUser) return;
    const ok = hasFullPlusSocial({
      is_plus: request.authUser.isPlus,
      plus_plan_id: request.authUser.plusPlanId,
      plus_expires_at: request.authUser.plusExpiresAt,
    });
    if (!ok) {
      await reply.code(403).send({
        code: 'HIQEO_PLUS_SOCIAL_REQUIRED',
        message: 'Fitur sosial penuh khusus pengguna Hiqeo Plus Pelajar/Mahasiswa atau Tahunan.',
      });
    }
  }

  /**
   * Shared Zero-Trust Admin Verification Chain:
   * (a) Server-to-server BFF HMAC-SHA256 signature + <=30s timestamp + anti-replay nonce
   * (b) Optional Cloudflare Access JWT (Cf-Access-Jwt-Assertion)
   * (c) Bearer token + DIRECT PostgreSQL role lookup (bypasses Redis cache)
   * (d) Optional/enforced DB-hashed SHA-256 admin session token
   * (e) Optional/enforced verified MFA (TOTP/Passkey) on active admin session
   */
  async function verifyAdminPipeline(
    request: FastifyRequest,
    reply: FastifyReply,
    opts: { requireSessionAndMfa: boolean },
  ): Promise<void> {
    const clientIp = request.trustedIp ?? resolveTrustedClientIp(request, env);
    const rawUrl = (request.raw.url ?? request.url ?? '/').split('?')[0] ?? '/';

    // (a) Verify BFF HMAC-SHA256 signature before trusting any admin call
    const rawBody =
      request.rawBodyText !== undefined
        ? request.rawBodyText
        : request.body && typeof request.body === 'object'
          ? JSON.stringify(request.body)
          : '';
    const bffCheck = await verifyBffHmacRequest({
      request,
      rawBody,
      env,
      redis,
    });
    if (!bffCheck.ok) {
      if (securityMonitor) {
        await securityMonitor.recordSecurityEvent({
          eventType: 'bff_signature_invalid',
          severity: 'high',
          riskScore: 86,
          ip: clientIp,
          httpMethod: request.method,
          targetEndpoint: rawUrl,
          userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
          evidenceSummary: `Permintaan admin gagal verifikasi HMAC BFF (${bffCheck.code}).`,
          evidenceMetadata: { reason_code: bffCheck.code },
          dedupeWindowSec: 30,
        });
      }
      await reply.code(401).send({
        code: bffCheck.code,
        message: bffCheck.message,
      });
      return;
    }

    // (b) Optional Cloudflare Access Zero-Trust JWT check
    if (env.CF_ACCESS_ENABLED) {
      const cfHeader = request.headers['cf-access-jwt-assertion'];
      const cfToken = typeof cfHeader === 'string' ? cfHeader : undefined;
      const cfCheck = await verifyCloudflareAccessJwt(cfToken, env);
      if (!cfCheck.ok) {
        await reply.code(403).send({
          code: cfCheck.code,
          message: cfCheck.message,
        });
        return;
      }
    }

    // (c) Authenticate and read role DIRECTLY from PostgreSQL (never stale Redis cache)
    await authenticateRequest(request, reply, { bypassCache: true });
    if (reply.sent || !request.authUser) return;

    if (request.authUser.role !== 'admin' && request.authUser.role !== 'moderator') {
      await reply.code(403).send({
        code: 'ADMIN_REQUIRED',
        message: 'Akses ditolak. Khusus administrator atau moderator.',
      });
      return;
    }

    if (!opts.requireSessionAndMfa) {
      return;
    }

    // (d) Verify SHA-256-hashed admin session stored in PostgreSQL
    // Always fail closed if a session token is explicitly presented and invalid/revoked.
    const adminSessionToken = extractAdminSessionToken(request);
    if (env.ADMIN_SESSION_REQUIRED || adminSessionToken) {
      const session = await verifyAdminSession(db, adminSessionToken, request.authUser.id);
      if (!session) {
        await reply.code(401).send({
          code: 'ADMIN_SESSION_REQUIRED',
          message: 'Sesi admin aman tidak valid atau telah kedaluwarsa. Silakan masuk ulang.',
        });
        return;
      }
      request.adminSession = session;
    }

    // (e) Enforce MFA verification (TOTP / Passkey) on the DB admin session
    if (env.ADMIN_MFA_REQUIRED) {
      if (!request.adminSession || !request.adminSession.mfa_verified_at) {
        await reply.code(403).send({
          code: 'ADMIN_MFA_REQUIRED',
          message: 'Verifikasi MFA (TOTP/Passkey) wajib diselesaikan untuk akses panel admin.',
        });
        return;
      }
    }
  }

  async function requireAdmin(
    request: FastifyRequest,
    reply: FastifyReply,
  ): Promise<void> {
    await verifyAdminPipeline(request, reply, { requireSessionAndMfa: true });
  }

  async function requireAdminPreMfa(
    request: FastifyRequest,
    reply: FastifyReply,
  ): Promise<void> {
    await verifyAdminPipeline(request, reply, { requireSessionAndMfa: false });
  }

  return {
    requireAuth,
    requireHiqeoPlus,
    requireFullPlusSocial,
    requireAdmin,
    requireAdminPreMfa,
    async invalidateUserCache(userId: string): Promise<void> {
      try {
        await redis.del(cacheKey(userId));
      } catch {
        // ignore cache error
      }
    },
  };
}
