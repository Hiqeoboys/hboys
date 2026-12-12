import type { FastifyReply, FastifyRequest } from 'fastify';
import type { AppEnv } from '../config/env.js';
import type { DbQueryable } from '../db/pool.js';
import { cacheGetJson, cacheSetJson, type RedisLike } from '../redis/client.js';
import { verifyAccessToken } from '../services/jwt.js';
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
}

declare module 'fastify' {
  interface FastifyRequest {
    authUser?: AuthContext;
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
}

export interface AuthGuards {
  requireAuth(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  requireHiqeoPlus(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  requireFullPlusSocial(request: FastifyRequest, reply: FastifyReply): Promise<void>;
  requireAdmin(request: FastifyRequest, reply: FastifyReply): Promise<void>;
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

export function createAuthGuards(
  db: DbQueryable,
  redis: RedisLike,
  env: AppEnv,
): AuthGuards {
  const cacheKey = (uid: string) => `auth:user:${uid}`;

  async function loadAuthContext(userId: string): Promise<AuthContext | null> {
    const cached = await cacheGetJson<AuthContext>(redis, cacheKey(userId));
    if (cached) return cached;

    const res = await db.query<AuthProfileRow>(
      `SELECT id, email, username, full_name, role, is_plus, plus_plan_id, plus_expires_at, is_official
       FROM public.profiles
       WHERE id = $1
       LIMIT 1`,
      [userId],
    );
    const row = res.rows[0];
    if (!row) return null;

    const ctx: AuthContext = {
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
    };
    await cacheSetJson(redis, cacheKey(userId), ctx, 30);
    return ctx;
  }

  async function requireAuth(request: FastifyRequest, reply: FastifyReply): Promise<void> {
    if (request.authUser) return;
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
      const user = await loadAuthContext(claims.sub);
      if (!user) {
        await reply.code(401).send({
          code: 'ACCOUNT_NOT_FOUND',
          message: 'Akun tidak ditemukan.',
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

  async function requireAdmin(
    request: FastifyRequest,
    reply: FastifyReply,
  ): Promise<void> {
    await requireAuth(request, reply);
    if (reply.sent || !request.authUser) return;
    if (request.authUser.role !== 'admin' && request.authUser.role !== 'moderator') {
      await reply.code(403).send({
        code: 'ADMIN_REQUIRED',
        message: 'Akses ditolak. Khusus administrator atau moderator.',
      });
    }
  }

  return {
    requireAuth,
    requireHiqeoPlus,
    requireFullPlusSocial,
    requireAdmin,
    async invalidateUserCache(userId: string): Promise<void> {
      try {
        await redis.del(cacheKey(userId));
      } catch {
        // ignore cache error
      }
    },
  };
}
