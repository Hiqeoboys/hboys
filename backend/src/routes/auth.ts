import { randomBytes } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { enqueueJob, incrementRateCounter } from '../redis/client.js';
import { hashRefreshToken, issueTokenPair, rotateRefreshToken } from '../services/jwt.js';
import {
  signOAuthState,
  verifyOAuthState,
  verifyScryptPassword,
  type VerifiedOAuthIdentity,
} from '../services/oauth.js';
import type { AppDeps } from './deps.js';

interface ProfileDbRow {
  id: string;
  username: string | null;
  public_key: string | null;
  full_name: string | null;
  avatar_url: string | null;
  email: string | null;
  birth_date: string | null;
  role: 'user' | 'moderator' | 'admin';
  password_hash: string | null;
  is_plus: boolean;
  plus_plan_id: string;
  plus_started_at: string | null;
  plus_expires_at: string | null;
  is_official: boolean;
  last_seen_at: string | null;
  username_changed_at: string | null;
  stats_visibility: string;
  jejak_visibility: string;
  student_verified_at: string | null;
  student_verification_method: string | null;
  student_institution_domain: string | null;
  created_at: string;
  updated_at: string;
}

function isAllowedRedirectTarget(raw: string, deps: AppDeps): boolean {
  if (raw.startsWith('id.nama.namaapp://') || raw.startsWith('hiqeo://')) {
    return true;
  }
  try {
    const parsed = new URL(raw);
    const allowedOrigins = new Set<string>([
      deps.env.PUBLIC_WEB_URL,
      ...deps.env.corsAllowedOrigins,
    ]);
    return allowedOrigins.has(parsed.origin);
  } catch {
    return false;
  }
}

async function upsertOAuthUser(
  deps: AppDeps,
  identity: VerifiedOAuthIdentity,
): Promise<ProfileDbRow> {
  return withTransaction(deps.db, async (tx) => {
    const existingIdentity = await tx.query<{ user_id: string }>(
      `SELECT user_id FROM public.auth_identities
       WHERE provider = $1 AND provider_subject = $2
       LIMIT 1`,
      [identity.provider, identity.subject],
    );

    let userId = existingIdentity.rows[0]?.user_id;

    if (!userId && identity.email && identity.emailVerified) {
      const byEmail = await tx.query<{ id: string }>(
        `SELECT id FROM public.profiles WHERE lower(email) = lower($1) LIMIT 1`,
        [identity.email],
      );
      if (byEmail.rows[0]) {
        userId = byEmail.rows[0].id;
        const linked = await tx.query<{ user_id: string }>(
          `INSERT INTO public.auth_identities (user_id, provider, provider_subject, email)
           VALUES ($1, $2, $3, $4)
           ON CONFLICT (user_id, provider) DO NOTHING
           RETURNING user_id`,
          [userId, identity.provider, identity.subject, identity.email],
        );
        if (linked.rows.length === 0) {
          throw Object.assign(
            new Error('Akun email ini sudah tertaut ke identitas penyedia lain.'),
            { statusCode: 409, code: 'IDENTITY_PROVIDER_CONFLICT' },
          );
        }
      }
    }

    if (!userId) {
      const inserted = await tx.query<{ id: string }>(
        `INSERT INTO public.profiles (full_name, avatar_url, email, last_seen_at)
         VALUES ($1, $2, $3, now())
         RETURNING id`,
        [identity.fullName, identity.avatarUrl, identity.email],
      );
      userId = inserted.rows[0].id;
      await tx.query(
        `INSERT INTO public.auth_identities (user_id, provider, provider_subject, email)
         VALUES ($1, $2, $3, $4)`,
        [userId, identity.provider, identity.subject, identity.email],
      );
    }

    const updated = await tx.query<ProfileDbRow>(
      `UPDATE public.profiles
       SET
         email = coalesce(email, $2),
         full_name = coalesce(nullif(btrim(full_name), ''), $3),
         avatar_url = coalesce(nullif(btrim(avatar_url), ''), $4),
         last_seen_at = now()
       WHERE id = $1
       RETURNING id, username, public_key, full_name, avatar_url, email, birth_date::text,
                 role, password_hash, is_plus, plus_plan_id, plus_started_at,
                 plus_expires_at, is_official, last_seen_at, username_changed_at,
                 stats_visibility, jejak_visibility, student_verified_at, student_verification_method,
                 student_institution_domain, created_at, updated_at`,
      [userId, identity.email, identity.fullName, identity.avatarUrl],
    );
    return updated.rows[0];
  });
}

function sanitizeProfile(row: ProfileDbRow) {
  const { password_hash: _pw, ...safe } = row;
  return {
    ...safe,
    is_official: Boolean(safe.is_official || safe.role === 'admin'),
  };
}

export async function registerAuthRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.post('/v1/auth/google', async (request, reply) => {
    const body = z.object({ idToken: z.string().min(10) }).strict().safeParse(request.body);
    if (!body.success) {
      return reply.code(400).send({ code: 'INVALID_BODY', message: 'idToken wajib diisi.' });
    }
    try {
      const identity = await deps.oauth.verifyGoogleIdToken(body.data.idToken);
      const profile = await upsertOAuthUser(deps, identity);
      const tokens = await issueTokenPair(deps.db, profile, deps.env, {
        ipAddress: request.ip,
        deviceInfo: request.headers['user-agent'] ?? null,
      });
      return { ...tokens, user: sanitizeProfile(profile) };
    } catch (err) {
      const typed = err as { statusCode?: number; code?: string };
      if (typed.statusCode === 409) {
        return reply.code(409).send({
          code: typed.code ?? 'IDENTITY_PROVIDER_CONFLICT',
          message: 'Akun dengan email ini sudah tertaut ke identitas penyedia lain.',
        });
      }
      return reply.code(401).send({
        code: 'GOOGLE_AUTH_FAILED',
        message: 'Autentikasi Google gagal atau tidak valid.',
      });
    }
  });

  app.post('/v1/auth/apple', async (request, reply) => {
    const body = z
      .object({
        idToken: z.string().min(10),
        fullName: z.string().max(120).optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!body.success) {
      return reply.code(400).send({ code: 'INVALID_BODY', message: 'idToken wajib diisi.' });
    }
    try {
      const identity = await deps.oauth.verifyAppleIdToken(body.data.idToken);
      if (body.data.fullName) {
        identity.fullName = body.data.fullName;
      }
      const profile = await upsertOAuthUser(deps, identity);
      const tokens = await issueTokenPair(deps.db, profile, deps.env, {
        ipAddress: request.ip,
        deviceInfo: request.headers['user-agent'] ?? null,
      });
      return { ...tokens, user: sanitizeProfile(profile) };
    } catch (err) {
      const typed = err as { statusCode?: number; code?: string };
      if (typed.statusCode === 409) {
        return reply.code(409).send({
          code: typed.code ?? 'IDENTITY_PROVIDER_CONFLICT',
          message: 'Akun dengan email ini sudah tertaut ke identitas penyedia lain.',
        });
      }
      return reply.code(401).send({
        code: 'APPLE_AUTH_FAILED',
        message: 'Autentikasi Apple gagal atau tidak valid.',
      });
    }
  });

  app.get('/v1/auth/oauth/start', async (request, reply) => {
    const q = z
      .object({
        provider: z.enum(['google', 'apple']),
        redirect_to: z.string().min(1),
      })
      .strict()
      .safeParse(request.query);
    if (!q.success || !isAllowedRedirectTarget(q.data.redirect_to, deps)) {
      return reply.code(400).send({
        code: 'INVALID_OAUTH_REDIRECT',
        message: 'redirect_to atau provider tidak valid.',
      });
    }

    const state = await signOAuthState(
      {
        provider: q.data.provider,
        redirectTo: q.data.redirect_to,
        mode: 'login',
      },
      deps.env,
    );

    const callbackUrl = `https://${deps.env.API_DOMAIN}/v1/auth/oauth/callback`;
    if (q.data.provider === 'google') {
      const clientId = deps.env.googleClientIds[0];
      if (!clientId) {
        return reply.code(503).send({ code: 'GOOGLE_OAUTH_NOT_CONFIGURED' });
      }
      const authUrl = new URL('https://accounts.google.com/o/oauth2/v2/auth');
      authUrl.searchParams.set('client_id', clientId);
      authUrl.searchParams.set('redirect_uri', callbackUrl);
      authUrl.searchParams.set('response_type', 'code');
      authUrl.searchParams.set('scope', 'openid email profile');
      authUrl.searchParams.set('prompt', 'select_account');
      authUrl.searchParams.set('state', state);
      return reply.redirect(authUrl.toString());
    }

    const appleClientId = deps.env.appleClientIds[0];
    if (!appleClientId) {
      return reply.code(503).send({ code: 'APPLE_OAUTH_NOT_CONFIGURED' });
    }
    const authUrl = new URL('https://appleid.apple.com/auth/authorize');
    authUrl.searchParams.set('client_id', appleClientId);
    authUrl.searchParams.set('redirect_uri', deps.env.APPLE_OAUTH_REDIRECT_URI || callbackUrl);
    authUrl.searchParams.set('response_type', 'code id_token');
    authUrl.searchParams.set('response_mode', 'form_post');
    authUrl.searchParams.set('scope', 'name email');
    authUrl.searchParams.set('state', state);
    return reply.redirect(authUrl.toString());
  });

  const handleOAuthCallback = async (
    params: { state?: string; code?: string; id_token?: string; error?: string },
    reply: import('fastify').FastifyReply,
  ) => {
    if (params.error) {
      return reply.code(400).send({ code: 'OAUTH_CANCELLED', message: params.error });
    }
    if (!params.state) {
      return reply.code(400).send({ code: 'MISSING_STATE' });
    }

    let stateClaims;
    try {
      stateClaims = await verifyOAuthState(params.state, deps.env);
    } catch {
      return reply.code(400).send({ code: 'INVALID_OAUTH_STATE' });
    }

    const callbackUrl = `https://${deps.env.API_DOMAIN}/v1/auth/oauth/callback`;
    let identity: VerifiedOAuthIdentity;
    if (stateClaims.provider === 'google' && params.code) {
      identity = await deps.oauth.exchangeGoogleCode(params.code, callbackUrl);
    } else if (stateClaims.provider === 'apple' && params.id_token) {
      identity = await deps.oauth.verifyAppleIdToken(params.id_token);
    } else {
      return reply.code(400).send({ code: 'MISSING_OAUTH_CREDENTIALS' });
    }

    const profile = await upsertOAuthUser(deps, identity);
    const oneTimeCode = randomBytes(24).toString('base64url');
    await deps.redis.set(
      `oauth:code:${oneTimeCode}`,
      JSON.stringify({ userId: profile.id }),
      'EX',
      90,
    );

    const target = new URL(stateClaims.redirectTo);
    target.searchParams.set('code', oneTimeCode);
    return reply.redirect(target.toString());
  };

  app.get('/v1/auth/oauth/callback', async (request, reply) => {
    const q = request.query as Record<string, string | undefined>;
    return handleOAuthCallback(q, reply);
  });

  app.post('/v1/auth/oauth/callback', async (request, reply) => {
    const b = (request.body ?? {}) as Record<string, string | undefined>;
    return handleOAuthCallback(b, reply);
  });

  app.post('/v1/auth/oauth/exchange', async (request, reply) => {
    const body = z.object({ code: z.string().min(10) }).strict().safeParse(request.body);
    if (!body.success) {
      return reply.code(400).send({ code: 'INVALID_CODE' });
    }
    const key = `oauth:code:${body.data.code}`;
    const raw = await deps.redis.get(key);
    if (!raw) {
      return reply.code(401).send({ code: 'CODE_EXPIRED_OR_INVALID' });
    }
    const deleted = await deps.redis.del(key);
    if (deleted !== 1) {
      return reply.code(401).send({ code: 'CODE_EXPIRED_OR_INVALID' });
    }
    const { userId } = JSON.parse(raw) as { userId: string };
    const res = await deps.db.query<ProfileDbRow>(
      `SELECT id, username, public_key, full_name, avatar_url, email, birth_date::text,
              role, password_hash, is_plus, plus_plan_id, plus_started_at,
              plus_expires_at, is_official, last_seen_at, username_changed_at,
              stats_visibility, jejak_visibility, student_verified_at, student_verification_method,
              student_institution_domain, created_at, updated_at
       FROM public.profiles WHERE id = $1 LIMIT 1`,
      [userId],
    );
    const profile = res.rows[0];
    if (!profile) {
      return reply.code(401).send({ code: 'ACCOUNT_NOT_FOUND' });
    }
    const tokens = await issueTokenPair(deps.db, profile, deps.env, {
      ipAddress: request.ip,
      deviceInfo: request.headers['user-agent'] ?? null,
    });
    return { ...tokens, user: sanitizeProfile(profile) };
  });

  app.post('/v1/auth/password', async (request, reply) => {
    const body = z
      .object({
        email: z.string().email(),
        password: z.string().min(6),
      })
      .strict()
      .safeParse(request.body);
    if (!body.success) {
      return reply.code(400).send({ code: 'INVALID_CREDENTIALS_FORMAT' });
    }

    const clientIp = request.trustedIp ?? request.ip;
    const emailLower = body.data.email.trim().toLowerCase();
    const failKey = `auth:pwfail:${emailLower}`;
    const ipHits = await incrementRateCounter(deps.redis, `auth:pwip:${clientIp}`, 900);
    const existingFails = Number.parseInt((await deps.redis.get(failKey)) ?? '0', 10);
    if (ipHits > 20 || (Number.isFinite(existingFails) && existingFails >= 5)) {
      return reply.code(429).send({
        code: 'TOO_MANY_LOGIN_ATTEMPTS',
        message: 'Terlalu banyak percobaan masuk. Coba lagi dalam 15 menit.',
      });
    }

    const res = await deps.db.query<ProfileDbRow>(
      `SELECT id, username, public_key, full_name, avatar_url, email, birth_date::text,
              role, password_hash, is_plus, plus_plan_id, plus_started_at,
              plus_expires_at, is_official, last_seen_at, username_changed_at,
              stats_visibility, jejak_visibility, student_verified_at, student_verification_method,
              student_institution_domain, created_at, updated_at
       FROM public.profiles
       WHERE lower(email) = lower($1)
       LIMIT 1`,
      [emailLower],
    );
    const profile = res.rows[0];
    if (!profile || !verifyScryptPassword(body.data.password, profile.password_hash)) {
      await incrementRateCounter(deps.redis, failKey, 900);
      await deps.securityMonitor.trackPasswordFailure({
        ip: clientIp,
        emailLower,
        userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
      });
      return reply.code(401).send({
        code: 'INVALID_CREDENTIALS',
        message: 'Email atau kata sandi salah.',
      });
    }

    await deps.redis.del(failKey);

    const tokens = await issueTokenPair(deps.db, profile, deps.env, {
      ipAddress: request.ip,
      deviceInfo: request.headers['user-agent'] ?? null,
    });
    return { ...tokens, user: sanitizeProfile(profile) };
  });

  app.post('/v1/auth/refresh', async (request, reply) => {
    const body = z.object({ refreshToken: z.string().min(16) }).strict().safeParse(request.body);
    if (!body.success) {
      return reply.code(400).send({ code: 'INVALID_REFRESH_TOKEN' });
    }

    const rotated = await rotateRefreshToken(deps.db, body.data.refreshToken, deps.env, {
      ipAddress: request.ip,
      deviceInfo: request.headers['user-agent'] ?? null,
    });
    if (!rotated) {
      await deps.securityMonitor.recordSecurityEvent({
        eventType: 'token_reuse_detected',
        severity: 'high',
        riskScore: 86,
        ip: request.trustedIp ?? request.ip,
        httpMethod: 'POST',
        targetEndpoint: '/v1/auth/refresh',
        userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
        evidenceSummary: 'Percobaan refresh menggunakan token yang tidak valid, kedaluwarsa, atau sudah pernah dicabut (indikasi replay/reuse).',
        dedupeWindowSec: 60,
      });
      return reply.code(401).send({
        code: 'REFRESH_TOKEN_REVOKED',
        message: 'Sesi refresh tidak valid atau telah kedaluwarsa.',
      });
    }

    const profileRes = await deps.db.query<ProfileDbRow>(
      `SELECT id, username, public_key, full_name, avatar_url, email, birth_date::text,
              role, password_hash, is_plus, plus_plan_id, plus_started_at,
              plus_expires_at, is_official, last_seen_at, username_changed_at,
              stats_visibility, jejak_visibility, student_verified_at, student_verification_method,
              student_institution_domain, created_at, updated_at
       FROM public.profiles WHERE id = $1 LIMIT 1`,
      [rotated.user.id],
    );
    return {
      ...rotated.tokens,
      user: profileRes.rows[0] ? sanitizeProfile(profileRes.rows[0]) : null,
    };
  });

  app.post('/v1/auth/logout', async (request, reply) => {
    const body = z.object({ refreshToken: z.string().optional() }).strict().safeParse(request.body ?? {});
    if (!body.success) {
      return reply.code(400).send({ code: 'INVALID_BODY' });
    }
    if (body.data.refreshToken) {
      await deps.db.query(
        `UPDATE public.auth_refresh_tokens SET revoked_at = now() WHERE token_hash = $1`,
        [hashRefreshToken(body.data.refreshToken)],
      );
    }
    return { ok: true };
  });

  app.get(
    '/v1/auth/identities',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const res = await deps.db.query<{
        id: string;
        provider: 'google' | 'apple';
        email: string | null;
        created_at: string;
      }>(
        `SELECT id, provider, email, created_at
         FROM public.auth_identities
         WHERE user_id = $1
         ORDER BY created_at ASC`,
        [uid],
      );
      return { identities: res.rows };
    },
  );

  app.post(
    '/v1/auth/link',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          provider: z.enum(['google', 'apple']),
          idToken: z.string().min(10),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'INVALID_BODY' });
      }
      const uid = request.authUser!.id;
      const identity =
        body.data.provider === 'google'
          ? await deps.oauth.verifyGoogleIdToken(body.data.idToken)
          : await deps.oauth.verifyAppleIdToken(body.data.idToken);

      const conflict = await deps.db.query<{ user_id: string }>(
        `SELECT user_id FROM public.auth_identities
         WHERE provider = $1 AND provider_subject = $2 LIMIT 1`,
        [identity.provider, identity.subject],
      );
      if (conflict.rows[0] && conflict.rows[0].user_id !== uid) {
        return reply.code(409).send({
          code: 'IDENTITY_ALREADY_LINKED',
          message: 'Akun penyedia identitas ini sudah terhubung dengan akun Hiqeo lain.',
        });
      }

      await deps.db.query(
        `INSERT INTO public.auth_identities (user_id, provider, provider_subject, email)
         VALUES ($1, $2, $3, $4)
         ON CONFLICT (provider, provider_subject) DO NOTHING`,
        [uid, identity.provider, identity.subject, identity.email],
      );
      return { ok: true };
    },
  );

  app.delete(
    '/v1/auth/account',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const [mediaRes, ktmRes] = await Promise.all([
        deps.db.query<{ object_key: string }>(
          `SELECT jpm.object_key
           FROM public.jejak_post_media jpm
           JOIN public.jejak_posts jp ON jp.id = jpm.post_id
           WHERE jp.author_id = $1`,
          [uid],
        ),
        deps.db.query<{ document_path: string | null }>(
          `SELECT document_path FROM public.student_verifications WHERE user_id = $1`,
          [uid],
        ),
      ]);
      const ktmKeys = ktmRes.rows
        .map((r) => (r.document_path ?? '').trim())
        .filter(
          (p) =>
            p.length > 0 &&
            p !== 'academic-otp-verified' &&
            p !== '__purged__' &&
            p !== 'purged-after-review',
        );
      const keys = [
        `avatars/${uid}.webp`,
        `avatars/${uid}.jpg`,
        `avatars/${uid}.png`,
        ...mediaRes.rows.map((r) => r.object_key),
        ...ktmKeys,
      ];
      await deps.db.query(`DELETE FROM public.profiles WHERE id = $1`, [uid]);
      await deps.guards.invalidateUserCache(uid);
      await enqueueJob(deps.redis, { type: 'r2_delete_objects', keys });
      return { ok: true };
    },
  );
}
