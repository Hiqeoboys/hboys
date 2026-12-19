import { createHash, randomBytes, randomInt, timingSafeEqual } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { cacheGetJson, cacheSetJson } from '../redis/client.js';
import { sendAcademicOtpEmail, validateAcademicEmail } from '../services/email.js';
import { assertAndRecordUploadQuota, isSafeObjectKey, maxBytesForUpload, normalizeObjectKey } from '../services/r2.js';
import type { AppDeps } from './deps.js';

const DEFAULT_PLUS_CONFIG = {
  version: 2,
  graceDays: 3,
  plans: [
    { id: 'starter', title: 'Tiket Sekali Naik', priceIdr: 15000, durationDays: 3 },
    { id: 'alam_monthly', title: 'Hiqeo Alam Bulanan', priceIdr: 29000, durationDays: 30 },
    { id: 'student_alam', title: 'Pelajar & Mahasiswa', priceIdr: 49000, durationDays: 365 },
    { id: 'annual', title: 'Hiqeo Plus Tahunan', priceIdr: 149000, durationDays: 365 },
  ],
};

function hashOtp(salt: string, otp: string): string {
  return createHash('sha256').update(`${salt}:${otp}`).digest('hex');
}

export async function registerPlusRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get('/v1/plus/config', async () => {
    const cached = await cacheGetJson<typeof DEFAULT_PLUS_CONFIG>(deps.redis, 'plus:config');
    if (cached) return cached;
    await cacheSetJson(deps.redis, 'plus:config', DEFAULT_PLUS_CONFIG, 300);
    return DEFAULT_PLUS_CONFIG;
  });

  app.get(
    '/v1/plus/subscription-history',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const res = await deps.db.query(
        `SELECT id, user_id, plan_id, plan_title, status, started_at, expires_at, created_at
         FROM public.subscription_history
         WHERE user_id = $1
         ORDER BY started_at DESC
         LIMIT 50`,
        [request.authUser!.id],
      );
      return { items: res.rows };
    },
  );

  app.get(
    '/v1/plus/student-verification',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const res = await deps.db.query(
        `SELECT id, full_name, institution_name, student_id_number,
                verification_method, academic_email_domain, status,
                rejection_reason, reviewed_at, created_at, updated_at
         FROM public.student_verifications
         WHERE user_id = $1
         ORDER BY created_at DESC
         LIMIT 5`,
        [request.authUser!.id],
      );
      return { latest: res.rows[0] ?? null, items: res.rows };
    },
  );

  app.post(
    '/v1/plus/student-verification/otp/request',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z.object({ email: z.string().email() }).strict().safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_EMAIL' });

      const uid = request.authUser!.id;
      let validated;
      try {
        validated = validateAcademicEmail(body.data.email, deps.env.ACADEMIC_EMAIL_PEPPER);
      } catch (err) {
        const e = err as Error & { statusCode?: number; code?: string };
        return reply.code(e.statusCode ?? 400).send({ code: e.code ?? 'INVALID_EMAIL', message: e.message });
      }

      const otpCode = String(randomInt(100000, 1000000));
      const salt = randomBytes(16).toString('hex');
      const otpHash = hashOtp(salt, otpCode);

      const reqOutcome = await withTransaction(deps.db, async (tx) => {
        await tx.query(`SELECT id FROM public.profiles WHERE id = $1 FOR UPDATE`, [uid]);

        const usedByOther = await tx.query<{ id: string }>(
          `SELECT id FROM public.profiles
           WHERE verified_academic_email_hash = $1 AND id <> $2 LIMIT 1`,
          [validated.emailHash, uid],
        );
        if (usedByOther.rows.length > 0) {
          return {
            ok: false as const,
            status: 409,
            code: 'ACADEMIC_EMAIL_ALREADY_USED',
            message: 'Email akademik ini sudah digunakan oleh akun lain.',
          };
        }

        const rateRes = await tx.query<{ last_sent: string | null; hourly_count: number }>(
          `SELECT
             max(created_at)::text AS last_sent,
             count(*) FILTER (WHERE created_at >= now() - interval '1 hour')::int AS hourly_count
           FROM public.academic_email_otps
           WHERE user_id = $1`,
          [uid],
        );
        const rate = rateRes.rows[0];
        if (rate?.last_sent && Date.now() - Date.parse(rate.last_sent) < 60_000) {
          return {
            ok: false as const,
            status: 429,
            code: 'OTP_COOLDOWN',
            message: 'Tunggu 60 detik sebelum meminta kode OTP baru.',
          };
        }
        if ((rate?.hourly_count ?? 0) >= 3) {
          return {
            ok: false as const,
            status: 429,
            code: 'OTP_HOURLY_LIMIT',
            message: 'Batas maksimal 3 permintaan OTP per jam tercapai.',
          };
        }

        await tx.query(
          `INSERT INTO public.academic_email_otps
             (user_id, academic_email_hash, academic_email_domain, otp_salt, otp_hash, expires_at)
           VALUES ($1, $2, $3, $4, $5, now() + interval '10 minutes')`,
          [uid, validated.emailHash, validated.domain, salt, otpHash],
        );
        return { ok: true as const };
      });

      if (!reqOutcome.ok) {
        return reply.code(reqOutcome.status).send({
          code: reqOutcome.code,
          message: reqOutcome.message,
        });
      }

      await sendAcademicOtpEmail(deps.env, validated.normalizedEmail, otpCode);
      return { ok: true, domain: validated.domain, expiresInSec: 600 };
    },
  );

  app.post(
    '/v1/plus/student-verification/otp/confirm',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          email: z.string().email(),
          otp: z.string().regex(/^\d{6}$/),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_OTP_INPUT' });

      const uid = request.authUser!.id;
      let validated;
      try {
        validated = validateAcademicEmail(body.data.email, deps.env.ACADEMIC_EMAIL_PEPPER);
      } catch (err) {
        const e = err as Error & { statusCode?: number; code?: string };
        return reply.code(e.statusCode ?? 400).send({
          code: e.code ?? 'INVALID_EMAIL',
          message: e.message,
        });
      }

      const confirmOutcome = await withTransaction(deps.db, async (tx) => {
        const otpRes = await tx.query<{
          id: string;
          otp_salt: string;
          otp_hash: string;
          attempts: number;
        }>(
          `SELECT id, otp_salt, otp_hash, attempts
           FROM public.academic_email_otps
           WHERE user_id = $1
             AND academic_email_hash = $2
             AND consumed_at IS NULL
             AND expires_at > now()
           ORDER BY created_at DESC
           LIMIT 1
           FOR UPDATE`,
          [uid, validated.emailHash],
        );

        const otpRow = otpRes.rows[0];
        if (!otpRow || otpRow.attempts >= 5) {
          return {
            ok: false as const,
            status: 400,
            code: 'OTP_EXPIRED_OR_LOCKED',
            message: 'Kode OTP kadaluwarsa atau melebihi batas percobaan.',
          };
        }

        const candidate = Buffer.from(hashOtp(otpRow.otp_salt, body.data.otp), 'hex');
        const expected = Buffer.from(otpRow.otp_hash, 'hex');
        if (candidate.length !== expected.length || !timingSafeEqual(candidate, expected)) {
          await tx.query(
            `UPDATE public.academic_email_otps SET attempts = attempts + 1 WHERE id = $1`,
            [otpRow.id],
          );
          return {
            ok: false as const,
            status: 400,
            code: 'OTP_MISMATCH',
            message: 'Kode OTP salah.',
          };
        }

        const conflict = await tx.query<{ id: string }>(
          `SELECT id FROM public.profiles
           WHERE verified_academic_email_hash = $1 AND id <> $2 LIMIT 1`,
          [validated.emailHash, uid],
        );
        if (conflict.rows.length > 0) {
          return {
            ok: false as const,
            status: 409,
            code: 'ACADEMIC_EMAIL_ALREADY_USED',
            message: 'Email akademik ini sudah digunakan oleh akun lain.',
          };
        }

        await tx.query(
          `UPDATE public.academic_email_otps SET consumed_at = now() WHERE id = $1`,
          [otpRow.id],
        );
        await tx.query(
          `UPDATE public.profiles
           SET verified_academic_email_hash = $2,
               student_verified_at = now(),
               student_verification_method = 'academic_email_otp',
               student_institution_domain = $3
           WHERE id = $1`,
          [uid, validated.emailHash, validated.domain],
        );
        await tx.query(
          `INSERT INTO public.student_verifications
             (user_id, institution_name, verification_method, academic_email_domain,
              verified_academic_email_hash, document_bucket, document_path, status, reviewed_at)
           VALUES ($1, $2, 'academic_email_otp', $2, $3, 'r2-private', 'academic-otp-verified', 'approved', now())`,
          [uid, validated.domain, validated.emailHash],
        );
        return { ok: true as const };
      });

      if (!confirmOutcome.ok) {
        return reply.code(confirmOutcome.status).send({
          code: confirmOutcome.code,
          message: confirmOutcome.message,
        });
      }

      await deps.guards.invalidateUserCache(uid);
      return { ok: true, verified: true, domain: validated.domain };
    },
  );

  app.post(
    '/v1/plus/student-verification/ktm-upload-url',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          contentType: z.string().min(3).max(120),
          bytes: z.number().int().positive(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_UPLOAD_PARAMS' });

      const uid = request.authUser!.id;
      await assertAndRecordUploadQuota(deps.db, uid, 'student-ktm', body.data.bytes);
      return deps.r2.presignPut({
        kind: 'student-ktm',
        userId: uid,
        contentType: body.data.contentType,
        bytes: body.data.bytes,
      });
    },
  );

  app.post(
    '/v1/plus/student-verification/manual',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          fullName: z.string().trim().min(2).max(120),
          institutionName: z.string().trim().min(2).max(160),
          studentIdNumber: z.string().trim().max(80).optional(),
          documentPath: z.string().trim().min(5).max(300),
          contentType: z.string().trim().min(3).max(120).optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_VERIFICATION_INPUT' });

      const uid = request.authUser!.id;
      if (!isSafeObjectKey(body.data.documentPath)) {
        return reply.code(400).send({ code: 'INVALID_OBJECT_KEY' });
      }
      const cleanDocPath = normalizeObjectKey(body.data.documentPath);
      if (!cleanDocPath.startsWith(`student-verifications/${uid}/`)) {
        return reply.code(403).send({ code: 'INVALID_DOCUMENT_OWNERSHIP' });
      }

      // Validate uploaded KTM file's real magic bytes & size in private R2 bucket when configured
      if (deps.r2.isConfigured() && deps.r2.verifyUploadedObject) {
        const inferredMime =
          body.data.contentType ??
          (cleanDocPath.endsWith('.pdf')
            ? 'application/pdf'
            : cleanDocPath.endsWith('.png')
              ? 'image/png'
              : cleanDocPath.endsWith('.webp')
                ? 'image/webp'
                : 'image/jpeg');
        const check = await deps.r2.verifyUploadedObject({
          objectKey: cleanDocPath,
          expectedContentType: inferredMime,
          maxBytes: maxBytesForUpload('student-ktm', inferredMime),
        });
        if (!check.valid) {
          return reply.code(400).send({
            code: 'INVALID_FILE_MAGIC_BYTES',
            message: check.reason ?? 'Dokumen KTM tidak valid.',
          });
        }
      }

      const res = await deps.db.query(
        `INSERT INTO public.student_verifications
           (user_id, full_name, institution_name, student_id_number,
            verification_method, document_bucket, document_path, status)
         VALUES ($1, $2, $3, $4, 'manual_ktm', $6, $5, 'pending')
         RETURNING id, status, created_at`,
        [
          uid,
          body.data.fullName,
          body.data.institutionName,
          body.data.studentIdNumber ?? null,
          cleanDocPath,
          deps.env.R2_PRIVATE_BUCKET || 'r2-private',
        ],
      );
      return reply.code(201).send({ verification: res.rows[0] });
    },
  );

  app.get(
    '/v1/backups/sessions',
    { preHandler: deps.guards.requireHiqeoPlus },
    async (request) => {
      const res = await deps.db.query(
        `SELECT session_id, activity_type, started_at, ended_at,
                bundle_gzip_b64, bundle_bytes, device_name, updated_at
         FROM public.cloud_session_backups
         WHERE user_id = $1
         ORDER BY started_at DESC
         LIMIT 200`,
        [request.authUser!.id],
      );
      return { backups: res.rows };
    },
  );

  app.put(
    '/v1/backups/sessions/:sessionId',
    { preHandler: deps.guards.requireHiqeoPlus },
    async (request, reply) => {
      const params = z.object({ sessionId: z.string().min(1).max(128) }).strict().safeParse(request.params);
      const body = z
        .object({
          activity_type: z.enum(['hiking', 'jogging']).default('hiking'),
          started_at: z.string(),
          ended_at: z.string().nullable().optional(),
          bundle_gzip_b64: z.string().min(4).max(90_000),
          bundle_bytes: z.number().int().min(1).max(65536),
          device_name: z.string().max(120).nullable().optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!params.success || !body.success) {
        return reply.code(400).send({ code: 'INVALID_BACKUP_PAYLOAD' });
      }

      const b = body.data;
      const decodedBytes = Buffer.from(b.bundle_gzip_b64, 'base64').length;
      if (decodedBytes < 1 || decodedBytes > 65536) {
        return reply.code(400).send({ code: 'INVALID_BACKUP_PAYLOAD' });
      }
      const res = await deps.db.query(
        `INSERT INTO public.cloud_session_backups
           (user_id, session_id, activity_type, started_at, ended_at, bundle_gzip_b64, bundle_bytes, device_name, updated_at)
         VALUES ($1, $2, $3, $4::timestamptz, $5::timestamptz, $6, $7, $8, now())
         ON CONFLICT (user_id, session_id) DO UPDATE
           SET ended_at = excluded.ended_at,
               bundle_gzip_b64 = excluded.bundle_gzip_b64,
               bundle_bytes = excluded.bundle_bytes,
               device_name = excluded.device_name,
               updated_at = now()
         RETURNING session_id, updated_at`,
        [
          request.authUser!.id,
          params.data.sessionId,
          b.activity_type,
          b.started_at,
          b.ended_at ?? null,
          b.bundle_gzip_b64,
          decodedBytes,
          b.device_name ?? null,
        ],
      );
      return { backup: res.rows[0] };
    },
  );
}
