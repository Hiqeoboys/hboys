import { createHash, randomBytes } from 'node:crypto';
import { SignJWT, jwtVerify } from 'jose';
import type { AppEnv } from '../config/env.js';
import type { DbPoolLike, DbQueryable } from '../db/pool.js';
import { withTransaction } from '../db/pool.js';

export interface AccessTokenClaims {
  sub: string;
  role: 'user' | 'moderator' | 'admin';
  isPlus: boolean;
  plusPlan: string;
  iat?: number;
}

export interface TokenPairResult {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
  tokenType: 'Bearer';
}

export interface TokenUserInput {
  id: string;
  role: 'user' | 'moderator' | 'admin';
  is_plus: boolean;
  plus_plan_id: string | null;
}

const enc = new TextEncoder();

export function hashRefreshToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

export async function signAccessToken(user: TokenUserInput, env: AppEnv): Promise<string> {
  return new SignJWT({
    role: user.role,
    isPlus: user.is_plus,
    plusPlan: user.plus_plan_id ?? 'free',
  })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(user.id)
    .setIssuer(env.JWT_ISSUER)
    .setAudience(env.JWT_AUDIENCE)
    .setIssuedAt()
    .setExpirationTime(`${env.JWT_ACCESS_TTL_SEC}s`)
    .sign(enc.encode(env.JWT_ACCESS_SECRET));
}

export async function verifyAccessToken(token: string, env: AppEnv): Promise<AccessTokenClaims> {
  const { payload } = await jwtVerify(token, enc.encode(env.JWT_ACCESS_SECRET), {
    algorithms: ['HS256'],
    issuer: env.JWT_ISSUER,
    audience: env.JWT_AUDIENCE,
  });

  if (!payload.sub || typeof payload.sub !== 'string') {
    throw new Error('INVALID_TOKEN_SUB');
  }

  const rawRole = payload.role;
  const role: 'user' | 'moderator' | 'admin' =
    rawRole === 'admin' || rawRole === 'moderator' ? rawRole : 'user';

  return {
    sub: payload.sub,
    role,
    isPlus: Boolean(payload.isPlus),
    plusPlan: typeof payload.plusPlan === 'string' ? payload.plusPlan : 'free',
    iat: typeof payload.iat === 'number' ? payload.iat : undefined,
  };
}

async function storeRefreshToken(
  tx: DbQueryable,
  userId: string,
  refreshToken: string,
  env: AppEnv,
  meta?: { deviceInfo?: string | null; ipAddress?: string | null },
): Promise<void> {
  const tokenHash = hashRefreshToken(refreshToken);
  await tx.query(
    `INSERT INTO public.auth_refresh_tokens (user_id, token_hash, device_info, ip_address, expires_at)
     VALUES ($1, $2, $3, $4::inet, now() + make_interval(days => $5))`,
    [
      userId,
      tokenHash,
      meta?.deviceInfo ?? null,
      meta?.ipAddress ?? null,
      env.JWT_REFRESH_TTL_DAYS,
    ],
  );
}

export async function issueTokenPair(
  db: DbPoolLike,
  user: TokenUserInput,
  env: AppEnv,
  meta?: { deviceInfo?: string | null; ipAddress?: string | null },
): Promise<TokenPairResult> {
  const refreshToken = randomBytes(48).toString('base64url');
  const accessToken = await signAccessToken(user, env);
  await storeRefreshToken(db, user.id, refreshToken, env, meta);

  return {
    accessToken,
    refreshToken,
    expiresIn: env.JWT_ACCESS_TTL_SEC,
    tokenType: 'Bearer',
  };
}

export interface RotatedSession {
  user: TokenUserInput;
  tokens: TokenPairResult;
}

export async function rotateRefreshToken(
  db: DbPoolLike,
  refreshToken: string,
  env: AppEnv,
  meta?: { deviceInfo?: string | null; ipAddress?: string | null },
): Promise<RotatedSession | null> {
  const tokenHash = hashRefreshToken(refreshToken);

  return withTransaction(db, async (tx) => {
    const found = await tx.query<{
      token_id: string;
      user_id: string;
      revoked_at?: string | Date | null;
      expires_at?: string | Date | null;
      role: 'user' | 'moderator' | 'admin';
      is_plus: boolean;
      plus_plan_id: string | null;
    }>(
      `SELECT rt.id AS token_id, rt.user_id, rt.revoked_at, rt.expires_at,
              p.role, p.is_plus, p.plus_plan_id
       FROM public.auth_refresh_tokens rt
       JOIN public.profiles p ON p.id = rt.user_id
       WHERE rt.token_hash = $1
       FOR UPDATE OF rt`,
      [tokenHash],
    );

    const row = found.rows[0];
    if (!row) return null;

    if (row.revoked_at != null) {
      await tx.query(
        `UPDATE public.auth_refresh_tokens
         SET revoked_at = now()
         WHERE user_id = $1 AND revoked_at IS NULL`,
        [row.user_id],
      );
      return null;
    }

    if (row.expires_at != null) {
      const expMs =
        row.expires_at instanceof Date
          ? row.expires_at.getTime()
          : Date.parse(String(row.expires_at));
      if (!Number.isFinite(expMs) || expMs <= Date.now()) {
        return null;
      }
    }

    await tx.query(
      `UPDATE public.auth_refresh_tokens SET revoked_at = now() WHERE id = $1`,
      [row.token_id],
    );

    const newRefresh = randomBytes(48).toString('base64url');
    const user: TokenUserInput = {
      id: row.user_id,
      role: row.role,
      is_plus: row.is_plus,
      plus_plan_id: row.plus_plan_id,
    };
    const accessToken = await signAccessToken(user, env);
    await storeRefreshToken(tx, user.id, newRefresh, env, meta);

    return {
      user,
      tokens: {
        accessToken,
        refreshToken: newRefresh,
        expiresIn: env.JWT_ACCESS_TTL_SEC,
        tokenType: 'Bearer',
      },
    };
  });
}
