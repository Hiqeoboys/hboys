import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { extractAdminSessionToken } from '../middleware/auth.js';
import { incrementRateCounter } from '../redis/client.js';
import { extractRequestAuditContext, recordAdminAudit } from '../services/adminAudit.js';
import {
  createAdminSession,
  decryptMfaSecret,
  encryptMfaSecret,
  generateTotpSecret,
  resolveTrustedClientIp,
  revokeAdminSession,
  verifyAdminSession,
  verifyTotpCode,
} from '../services/adminSecurity.js';
import { hashIpAddress } from '../services/privacyScrubber.js';
import type { AppDeps } from './deps.js';

interface MfaFactorRow {
  user_id: string;
  totp_secret_enc: string | null;
  totp_enabled: boolean;
  passkey_credential_id: string | null;
  last_used_totp_step: number | string | null;
}

const verifyMfaBodySchema = z
  .object({
    method: z.enum(['totp', 'passkey']).default('totp'),
    code: z.string().regex(/^\d{6}$/).optional(),
    passkeyCredentialId: z.string().min(16).max(256).optional(),
  })
  .strict();

const emptyStrictBodySchema = z.object({}).strict().optional();

export async function registerAdminAuthRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  const preMfa = { preHandler: deps.guards.requireAdminPreMfa };
  const prefixes = ['/v1', '/api'] as const;

  for (const prefix of prefixes) {
    // 1. Mint a DB-backed SHA-256-hashed admin session (after primary auth + BFF HMAC + direct DB role check)
    app.post(
      `${prefix}/admin/auth/session`,
      {
        ...preMfa,
        config: {
          rateLimit: {
            max: deps.env.NODE_ENV === 'test' ? 100 : 10,
            timeWindow: '1 minute',
          },
        },
      },
      async (request, reply) => {
        if (request.body !== undefined && request.body !== null) {
          const parsed = emptyStrictBodySchema.safeParse(request.body);
          if (!parsed.success) {
            return reply.code(400).send({ code: 'INVALID_PAYLOAD', message: 'Payload tidak valid.' });
          }
        }

        const uid = request.authUser!.id;
        const clientIp = request.trustedIp ?? resolveTrustedClientIp(request, deps.env);
        const ua = typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null;

        const mfaRes = await deps.db.query<MfaFactorRow>(
          `SELECT user_id, totp_secret_enc, totp_enabled, passkey_credential_id, last_used_totp_step
           FROM public.admin_mfa_factors
           WHERE user_id = $1
           LIMIT 1`,
          [uid],
        );
        const factor = mfaRes.rows[0];
        const mfaEnrolled = Boolean(factor && (factor.totp_enabled || factor.passkey_credential_id));
        const mfaAutoVerified = !deps.env.ADMIN_MFA_REQUIRED;

        const session = await createAdminSession(deps.db, {
          userId: uid,
          ipAddress: clientIp,
          userAgent: ua,
          ttlSec: deps.env.ADMIN_SESSION_TTL_SEC,
          mfaVerified: mfaAutoVerified,
          mfaMethod: null,
        });

        return {
          ok: true,
          adminSessionToken: session.sessionToken,
          expiresAt: session.expiresAt,
          expiresInSec: deps.env.ADMIN_SESSION_TTL_SEC,
          mfaRequired: deps.env.ADMIN_MFA_REQUIRED,
          mfaVerified: mfaAutoVerified,
          mfaEnrolled,
        };
      },
    );

    // 2. Inspect current admin session + MFA + direct DB role status
    app.get(`${prefix}/admin/auth/status`, preMfa, async (request) => {
      const uid = request.authUser!.id;
      const rawSessionToken = extractAdminSessionToken(request);
      const [session, factorRes] = await Promise.all([
        verifyAdminSession(deps.db, rawSessionToken, uid),
        deps.db.query<Pick<MfaFactorRow, 'totp_enabled' | 'passkey_credential_id'>>(
          `SELECT totp_enabled, passkey_credential_id
           FROM public.admin_mfa_factors
           WHERE user_id = $1
           LIMIT 1`,
          [uid],
        ),
      ]);
      const factor = factorRes.rows[0];
      const mfaEnrolled = Boolean(factor && (factor.totp_enabled || factor.passkey_credential_id));

      return {
        ok: true,
        role: request.authUser!.role,
        sessionRequired: deps.env.ADMIN_SESSION_REQUIRED,
        sessionValid: Boolean(session),
        mfaRequired: deps.env.ADMIN_MFA_REQUIRED,
        mfaVerified: Boolean(session?.mfa_verified_at) || !deps.env.ADMIN_MFA_REQUIRED,
        mfaEnrolled,
      };
    });

    // 3. Enroll TOTP secret (encrypted AES-256-GCM at rest in admin_mfa_factors)
    app.post(
      `${prefix}/admin/auth/mfa/enroll`,
      {
        ...preMfa,
        config: {
          rateLimit: {
            max: deps.env.NODE_ENV === 'test' ? 50 : 5,
            timeWindow: '10 minutes',
          },
        },
      },
      async (request, reply) => {
        if (request.body !== undefined && request.body !== null) {
          const parsed = emptyStrictBodySchema.safeParse(request.body);
          if (!parsed.success) {
            return reply.code(400).send({ code: 'INVALID_PAYLOAD' });
          }
        }

        const uid = request.authUser!.id;
        const rawSessionToken = extractAdminSessionToken(request);
        const existingSession = await verifyAdminSession(deps.db, rawSessionToken, uid);
        if (!existingSession) {
          return reply.code(401).send({
            code: 'ADMIN_SESSION_REQUIRED',
            message: 'Sesi admin aktif diperlukan untuk mendaftarkan MFA.',
          });
        }

        const secret = generateTotpSecret();
        const encrypted = encryptMfaSecret(secret, deps.env.ADMIN_MFA_ENCRYPTION_KEY);
        const label = encodeURIComponent(request.authUser!.email || request.authUser!.username || uid);
        const otpauthUri = `otpauth://totp/HiqeoAdmin:${label}?secret=${secret}&issuer=HiqeoAdmin&algorithm=SHA1&digits=6&period=30`;

        const auditCtx = extractRequestAuditContext(request);
        const enrollOutcome = await withTransaction(deps.db, async (tx) => {
          const curRes = await tx.query<MfaFactorRow>(
            `SELECT user_id, totp_secret_enc, totp_enabled, passkey_credential_id, last_used_totp_step
             FROM public.admin_mfa_factors
             WHERE user_id = $1
             FOR UPDATE`,
            [uid],
          );
          const curFactor = curRes.rows[0];
          const alreadyEnrolled = Boolean(
            curFactor && (curFactor.totp_enabled || curFactor.passkey_credential_id),
          );
          if (alreadyEnrolled && !existingSession.mfa_verified_at) {
            return {
              ok: false as const,
              code: 'MFA_ALREADY_ENROLLED',
              message: 'Faktor MFA sudah terdaftar. Selesaikan verifikasi MFA terlebih dahulu sebelum rotasi.',
            };
          }
          if (deps.env.ADMIN_MFA_REQUIRED && !existingSession.mfa_verified_at) {
            return {
              ok: false as const,
              code: 'MFA_CLI_ENROLLMENT_REQUIRED',
              message: 'Enrollment MFA awal wajib dilakukan melalui CLI infrastruktur sebelum sesi terverifikasi.',
            };
          }

          await tx.query(
            `INSERT INTO public.admin_mfa_factors (user_id, totp_secret_enc, totp_enabled, updated_at)
             VALUES ($1, $2, true, now())
             ON CONFLICT (user_id) DO UPDATE
               SET totp_secret_enc = excluded.totp_secret_enc,
                   totp_enabled = true,
                   last_used_totp_step = NULL,
                   updated_at = now()`,
            [uid, encrypted],
          );

          await recordAdminAudit(tx, {
            adminId: uid,
            action: 'security.mfa_enrolled',
            targetTable: 'admin_mfa_factors',
            targetId: uid,
            metadata: { method: 'totp' },
            ipAddress: auditCtx.ipAddress,
            userAgent: auditCtx.userAgent,
          });
          return { ok: true as const };
        });

        if (!enrollOutcome.ok) {
          return reply.code(403).send({
            code: enrollOutcome.code,
            message: enrollOutcome.message,
          });
        }

        return { ok: true, secret, otpauthUri };
      },
    );

    // 4. Verify MFA (TOTP RFC 6238 with anti-replay step lock / Passkey) and elevate DB admin session
    app.post(
      `${prefix}/admin/auth/mfa/verify`,
      {
        ...preMfa,
        config: {
          rateLimit: {
            max: deps.env.NODE_ENV === 'test' ? 50 : 5,
            timeWindow: '10 minutes',
          },
        },
      },
      async (request, reply) => {
        const parsed = verifyMfaBodySchema.safeParse(request.body);
        if (!parsed.success) {
          return reply.code(400).send({
            code: 'INVALID_MFA_INPUT',
            message: 'Format verifikasi MFA tidak valid.',
          });
        }

        const uid = request.authUser!.id;
        const clientIp = request.trustedIp ?? resolveTrustedClientIp(request, deps.env);
        const ipHash = hashIpAddress(clientIp, deps.env);

        const attempts = await incrementRateCounter(deps.redis, `admin:mfa:attempts:${uid}:${ipHash}`, 600);
        if (attempts > 5) {
          await deps.securityMonitor.recordSecurityEvent({
            eventType: 'mfa_bruteforce',
            severity: 'critical',
            riskScore: 94,
            ip: clientIp,
            userId: uid,
            httpMethod: 'POST',
            targetEndpoint: `${prefix}/admin/auth/mfa/verify`,
            userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
            evidenceSummary: `Percobaan brute-force MFA admin beruntun (${attempts}x dalam 10 menit).`,
            evidenceMetadata: { attempts_10m: attempts },
            dedupeWindowSec: 120,
          });
          return reply.code(429).send({
            code: 'MFA_TOO_MANY_ATTEMPTS',
            message: 'Terlalu banyak percobaan MFA. Coba lagi dalam 10 menit.',
          });
        }

        const rawSessionToken = extractAdminSessionToken(request);
        const existingSession = await verifyAdminSession(deps.db, rawSessionToken, uid);
        if (!existingSession) {
          return reply.code(401).send({
            code: 'ADMIN_SESSION_REQUIRED',
            message: 'Sesi admin aktif tidak ditemukan. Silakan masuk ulang.',
          });
        }

        const auditCtx = extractRequestAuditContext(request);
        const outcome = await withTransaction(deps.db, async (tx) => {
          const factorRes = await tx.query<MfaFactorRow>(
            `SELECT user_id, totp_secret_enc, totp_enabled, passkey_credential_id, last_used_totp_step
             FROM public.admin_mfa_factors
             WHERE user_id = $1
             FOR UPDATE`,
            [uid],
          );
          const factor = factorRes.rows[0];
          if (!factor) {
            return { ok: false as const, code: 'MFA_NOT_ENROLLED', message: 'Faktor MFA belum terdaftar untuk akun ini.' };
          }

          if (parsed.data.method === 'totp') {
            if (!factor.totp_enabled || !factor.totp_secret_enc || !parsed.data.code) {
              return { ok: false as const, code: 'MFA_INVALID_CODE', message: 'Kode TOTP tidak valid.' };
            }
            let plainSecret: string;
            try {
              plainSecret = decryptMfaSecret(factor.totp_secret_enc, deps.env.ADMIN_MFA_ENCRYPTION_KEY);
            } catch {
              return { ok: false as const, code: 'MFA_CONFIG_ERROR', message: 'Faktor MFA tidak dapat diverifikasi.' };
            }

            const lastStep =
              factor.last_used_totp_step !== null && factor.last_used_totp_step !== undefined
                ? Number(factor.last_used_totp_step)
                : null;
            const totpCheck = verifyTotpCode({
              base32Secret: plainSecret,
              code: parsed.data.code,
              lastUsedStep: Number.isFinite(lastStep) ? lastStep : null,
            });
            if (!totpCheck.valid) {
              return { ok: false as const, code: 'MFA_INVALID_CODE', message: 'Kode TOTP salah atau sudah pernah digunakan.' };
            }

            await tx.query(
              `UPDATE public.admin_mfa_factors
               SET last_used_totp_step = $2, updated_at = now()
               WHERE user_id = $1`,
              [uid, totpCheck.matchedStep],
            );
          } else {
            // Static passkeyCredentialId equality is NOT WebAuthn cryptographic proof; reject until full challenge-response is implemented.
            return {
              ok: false as const,
              status: 403 as const,
              code: 'MFA_PASSKEY_UNSUPPORTED',
              message: 'Verifikasi Passkey memerlukan tantangan kriptografis WebAuthn; gunakan TOTP 6 digit.',
            };
          }

          // Rotate admin session on MFA elevation (anti-session-fixation)
          await tx.query(
            `UPDATE public.admin_sessions SET revoked_at = now() WHERE id = $1`,
            [existingSession.id],
          );

          const elevated = await createAdminSession(tx, {
            userId: uid,
            ipAddress: clientIp,
            userAgent: auditCtx.userAgent,
            ttlSec: deps.env.ADMIN_SESSION_TTL_SEC,
            mfaVerified: true,
            mfaMethod: parsed.data.method,
          });

          await recordAdminAudit(tx, {
            adminId: uid,
            action: 'security.mfa_verified',
            targetTable: 'admin_sessions',
            targetId: elevated.sessionId || uid,
            metadata: { method: parsed.data.method },
            ipAddress: auditCtx.ipAddress,
            userAgent: auditCtx.userAgent,
          });

          return { ok: true as const, session: elevated };
        });

        if (!outcome.ok) {
          const status = 'status' in outcome && outcome.status ? outcome.status : 401;
          return reply.code(status).send({ code: outcome.code, message: outcome.message });
        }

        await deps.redis.del(`admin:mfa:attempts:${uid}:${ipHash}`);

        return {
          ok: true,
          mfaVerified: true,
          adminSessionToken: outcome.session.sessionToken,
          expiresAt: outcome.session.expiresAt,
          expiresInSec: deps.env.ADMIN_SESSION_TTL_SEC,
        };
      },
    );

    // 5. Revoke DB admin session cleanly on logout
    app.post(`${prefix}/admin/auth/logout`, preMfa, async (request) => {
      const rawSessionToken = extractAdminSessionToken(request);
      if (rawSessionToken) {
        await revokeAdminSession(deps.db, rawSessionToken, request.authUser!.id);
      }
      return { ok: true };
    });
  }
}
