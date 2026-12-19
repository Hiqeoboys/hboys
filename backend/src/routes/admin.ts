import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { cacheDelPrefix, enqueueJob } from '../redis/client.js';
import { extractRequestAuditContext, recordAdminAudit } from '../services/adminAudit.js';
import type { AppDeps } from './deps.js';

function parseIsoBefore(raw: string | undefined): string | null {
  if (!raw) return null;
  const ms = Date.parse(raw.trim());
  return Number.isFinite(ms) ? new Date(ms).toISOString() : null;
}

function clampLimit(raw: string | undefined, fallback = 51): number {
  const n = Number(raw);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(100, Math.max(1, Math.trunc(n)));
}

const ISO_BEFORE_RE = /^\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:?\d{2})?)?$/;

const strictBeforeSchema = z
  .string()
  .max(64)
  .refine((v) => ISO_BEFORE_RE.test(v.trim()) && Number.isFinite(Date.parse(v.trim())), {
    message: 'Format cursor waktu tidak valid.',
  });

const strictLimitSchema = z.string().regex(/^\d+$/).max(8);

const adminReportsQuerySchema = z
  .object({
    status: z.enum(['all', 'open', 'in_review', 'resolved', 'dismissed']).optional(),
    category: z.enum(['all', 'account', 'chat', 'bug', 'jejak']).optional(),
    before: strictBeforeSchema.optional(),
    limit: strictLimitSchema.optional(),
  })
  .strict();

const adminVerificationsQuerySchema = z
  .object({
    status: z.enum(['all', 'pending', 'approved', 'rejected']).optional(),
    method: z.enum(['all', 'manual_ktm', 'academic_email', 'academic_email_otp']).optional(),
    before: strictBeforeSchema.optional(),
    limit: strictLimitSchema.optional(),
  })
  .strict();

const adminSosQuerySchema = z
  .object({
    status: z.enum(['all', 'active', 'resolved', 'cancelled']).optional(),
    before: strictBeforeSchema.optional(),
    limit: strictLimitSchema.optional(),
  })
  .strict();

const adminAuditQuerySchema = z
  .object({
    scope: z.enum(['all', 'report', 'student_verification', 'db', 'security', 'other']).optional(),
    before: strictBeforeSchema.optional(),
    limit: strictLimitSchema.optional(),
  })
  .strict();

export async function registerAdminRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  const adminPre = { preHandler: deps.guards.requireAdmin };
  const prefixes = ['/v1', '/api'] as const;

  for (const prefix of prefixes) {
  app.get(`${prefix}/admin/overview`, adminPre, async () => {
    const [kpi, recentReports, recentVerifications, recentSos] = await Promise.all([
      deps.db.query<{
        open_reports: number;
        pending_verifications: number;
        active_sos: number;
        sos_last_24h: number;
        total_users: number;
        active_plus_users: number;
      }>(
        `SELECT
           (SELECT count(*)::int FROM public.user_reports WHERE status IN ('open', 'in_review')) AS open_reports,
           (SELECT count(*)::int FROM public.student_verifications
            WHERE status = 'pending' AND verification_method = 'manual_ktm') AS pending_verifications,
           (SELECT count(*)::int FROM public.sos_events WHERE status = 'active') AS active_sos,
           (SELECT count(*)::int FROM public.sos_events WHERE received_at >= now() - interval '24 hours') AS sos_last_24h,
           (SELECT count(*)::int FROM public.profiles) AS total_users,
           (SELECT count(*)::int FROM public.profiles
            WHERE is_plus = true AND (
              lower(btrim(coalesce(plus_plan_id, ''))) IN ('lifetime', 'founding', 'founder', 'ultima', 'plus_ultima', 'plus_founding', 'lifetime_ultima')
              OR plus_expires_at IS NULL
              OR plus_expires_at > now()
            )) AS active_plus_users`,
      ),
      deps.db.query(
        `SELECT id, reporter_id, category, reason, status, created_at
         FROM public.user_reports
         ORDER BY created_at DESC
         LIMIT 5`,
      ),
      deps.db.query(
        `SELECT id, full_name, institution_name, status, created_at
         FROM public.student_verifications
         ORDER BY created_at DESC
         LIMIT 5`,
      ),
      deps.db.query(
        `SELECT id, user_id, sos_mode, mountain_name, area_label, lat, lng, status, delivery_status, received_at
         FROM public.sos_alerts
         ORDER BY received_at DESC
         LIMIT 5`,
      ),
    ]);

    return {
      kpi: kpi.rows[0],
      recentReports: recentReports.rows,
      recentVerifications: recentVerifications.rows,
      recentSos: recentSos.rows,
    };
  });

  app.get(`${prefix}/admin/reports`, adminPre, async (request, reply) => {
    const parsedQ = adminReportsQuerySchema.safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;
    const status = q.status && q.status !== 'all' ? q.status : null;
    const category = q.category && q.category !== 'all' ? q.category : null;
    const before = parseIsoBefore(q.before);
    const limit = clampLimit(q.limit);

    const [rowsRes, countRes] = await Promise.all([
      deps.db.query(
        `SELECT ur.*,
                rp.username AS reporter_username, rp.email AS reporter_email,
                tp.username AS target_username, tp.email AS target_email
         FROM public.user_reports ur
         LEFT JOIN public.profiles rp ON rp.id = ur.reporter_id
         LEFT JOIN public.profiles tp ON tp.id = ur.target_user_id
         WHERE ($1::text IS NULL OR ur.status = $1)
           AND ($2::text IS NULL OR ur.category = $2)
           AND ($3::timestamptz IS NULL OR ur.created_at < $3::timestamptz)
         ORDER BY ur.created_at DESC
         LIMIT $4`,
        [status, category, before, limit],
      ),
      deps.db.query<{ count: number }>(
        `SELECT count(*)::int AS count
         FROM public.user_reports ur
         WHERE ($1::text IS NULL OR ur.status = $1)
           AND ($2::text IS NULL OR ur.category = $2)`,
        [status, category],
      ),
    ]);

    return {
      reports: rowsRes.rows,
      totalCount: countRes.rows[0]?.count ?? rowsRes.rows.length,
    };
  });

  app.patch(`${prefix}/admin/reports/:id`, adminPre, async (request, reply) => {
    const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
    const body = z
      .object({
        status: z.enum(['open', 'in_review', 'resolved', 'dismissed']),
        admin_notes: z.string().max(2000).nullable().optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_INPUT' });

    const adminId = request.authUser!.id;
    const auditCtx = extractRequestAuditContext(request);
    const resolvedBy =
      body.data.status === 'resolved' || body.data.status === 'dismissed' ? adminId : null;
    const hasNotes = Object.prototype.hasOwnProperty.call(body.data, 'admin_notes');

    const updated = await withTransaction(deps.db, async (tx) => {
      const r = await tx.query<{ updated_at: string }>(
        `UPDATE public.user_reports
         SET status = $2,
             admin_notes = CASE WHEN $5::boolean THEN $3 ELSE admin_notes END,
             resolved_by = $4,
             updated_at = now()
         WHERE id = $1
         RETURNING *`,
        [
          params.data.id,
          body.data.status,
          body.data.admin_notes ?? null,
          resolvedBy,
          hasNotes,
        ],
      );
      if (!r.rows[0]) return null;
      await recordAdminAudit(tx, {
        adminId,
        action: 'report.status_updated',
        targetType: 'user_report',
        targetTable: 'user_reports',
        targetId: params.data.id,
        afterSnapshot: r.rows[0] as unknown as Record<string, unknown>,
        metadata: {
          status: body.data.status,
          has_notes: Boolean(body.data.admin_notes && body.data.admin_notes.trim().length > 0),
        },
        ipAddress: auditCtx.ipAddress,
        userAgent: auditCtx.userAgent,
      });
      return r.rows[0];
    });
    if (!updated) return reply.code(404).send({ code: 'REPORT_NOT_FOUND' });

    const legacyStatus = body.data.status === 'in_review' ? 'reviewing' : body.data.status;
    try {
      await deps.db.query(`UPDATE public.moderation_reports SET status = $2 WHERE id = $1`, [
        params.data.id,
        legacyStatus,
      ]);
    } catch {
      // Legacy table may be absent on clean self-hosted PostgreSQL installs.
    }

    return {
      report: updated,
      updatedAt: updated.updated_at,
      resolvedBy,
    };
  });

  app.get(`${prefix}/admin/verifications`, adminPre, async (request, reply) => {
    const parsedQ = adminVerificationsQuerySchema.safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;
    const status = q.status && q.status !== 'all' ? q.status : null;
    const method = q.method && q.method !== 'all' ? q.method : null;
    const before = parseIsoBefore(q.before);
    const limit = clampLimit(q.limit);

    const [rowsRes, countRes] = await Promise.all([
      deps.db.query(
        `SELECT sv.*, p.username, p.email, p.full_name AS profile_full_name
         FROM public.student_verifications sv
         JOIN public.profiles p ON p.id = sv.user_id
         WHERE ($1::text IS NULL OR sv.status = $1)
           AND ($2::text IS NULL OR sv.verification_method = $2)
           AND ($3::timestamptz IS NULL OR sv.created_at < $3::timestamptz)
         ORDER BY sv.created_at DESC
         LIMIT $4`,
        [status, method, before, limit],
      ),
      deps.db.query<{ count: number }>(
        `SELECT count(*)::int AS count
         FROM public.student_verifications sv
         WHERE ($1::text IS NULL OR sv.status = $1)
           AND ($2::text IS NULL OR sv.verification_method = $2)`,
        [status, method],
      ),
    ]);

    return {
      verifications: rowsRes.rows.map((row) => {
        const typed = row as Record<string, unknown>;
        if (request.authUser!.role === 'admin') {
          return typed;
        }
        const rawPath = typeof typed.document_path === 'string' ? typed.document_path.trim() : '';
        return {
          ...typed,
          document_path: null,
          has_document:
            rawPath.length > 0 &&
            rawPath !== '__purged__' &&
            rawPath !== 'purged-after-review' &&
            rawPath !== 'academic-otp-verified',
        };
      }),
      totalCount: countRes.rows[0]?.count ?? rowsRes.rows.length,
    };
  });

  app.get(`${prefix}/admin/verifications/:id/document`, adminPre, async (request, reply) => {
    if (request.authUser!.role !== 'admin') {
      return reply.code(403).send({
        code: 'ADMIN_ONLY',
        message: 'Hanya akun admin yang dapat mengakses dokumen verifikasi.',
      });
    }

    const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
    if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

    const res = await deps.db.query<{ document_path: string | null; status: string }>(
      `SELECT document_path, status FROM public.student_verifications WHERE id = $1`,
      [params.data.id],
    );
    const row = res.rows[0];
    if (!row) {
      return reply.code(404).send({ code: 'VERIFICATION_NOT_FOUND' });
    }
    const rawPath = (row.document_path ?? '').trim();
    if (
      !rawPath ||
      rawPath === 'academic-otp-verified' ||
      rawPath === '__purged__' ||
      rawPath === 'purged-after-review'
    ) {
      return reply.code(404).send({
        code: 'DOCUMENT_PURGED',
        purged: true,
        message: 'Dokumen telah dihapus otomatis demi privasi setelah verifikasi.',
      });
    }

    const url = await deps.r2.presignGet(rawPath, 180);
    return { url, signedUrl: url, expiresIn: 180 };
  });

  app.post(`${prefix}/admin/verifications/:id/review`, adminPre, async (request, reply) => {
    if (request.authUser!.role !== 'admin') {
      return reply.code(403).send({
        code: 'ADMIN_ONLY',
        message: 'Hanya akun admin yang dapat meninjau verifikasi mahasiswa.',
      });
    }

    const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
    const body = z
      .object({
        decision: z.enum(['approved', 'rejected']),
        rejection_reason: z.string().max(500).nullable().optional(),
        admin_notes: z.string().max(2000).nullable().optional(),
        purge_document: z.boolean().default(true),
      })
      .strict()
      .safeParse(request.body);
    if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_REVIEW' });

    const cleanReason = (body.data.rejection_reason ?? '').trim();
    if (body.data.decision === 'rejected' && cleanReason.length < 3) {
      return reply.code(400).send({
        code: 'REJECTION_REASON_TOO_SHORT',
        message: 'Isi alasan penolakan minimal 3 karakter sebelum menolak verifikasi.',
      });
    }

    const adminId = request.authUser!.id;
    const auditCtx = extractRequestAuditContext(request);
    const auditAction =
      body.data.decision === 'approved'
        ? 'student_verification.approved'
        : 'student_verification.rejected';

    const result = await withTransaction(deps.db, async (tx) => {
      const cur = await tx.query<{
        id: string;
        user_id: string;
        institution_name: string;
        document_path: string | null;
      }>(
        `SELECT id, user_id, institution_name, document_path
         FROM public.student_verifications
         WHERE id = $1
         FOR UPDATE`,
        [params.data.id],
      );
      const row = cur.rows[0];
      if (!row) return null;

      const updatedRow = await tx.query<{ reviewed_at: string }>(
        `UPDATE public.student_verifications
         SET status = $2,
             rejection_reason = $3,
             admin_notes = $4,
             reviewed_by = $5,
             reviewed_at = now(),
             document_path = CASE WHEN $6::boolean THEN '__purged__' ELSE document_path END,
             updated_at = now()
         WHERE id = $1
         RETURNING reviewed_at`,
        [
          row.id,
          body.data.decision,
          body.data.decision === 'rejected' ? cleanReason : null,
          body.data.admin_notes ?? null,
          adminId,
          body.data.purge_document,
        ],
      );

      if (body.data.decision === 'approved') {
        await tx.query(
          `UPDATE public.profiles
           SET student_verified_at = now(),
               student_verification_method = 'manual_ktm',
               student_institution_domain = $2
           WHERE id = $1`,
          [row.user_id, row.institution_name],
        );
      }

      await recordAdminAudit(tx, {
        adminId,
        action: auditAction,
        targetType: 'student_verification',
        targetTable: 'student_verifications',
        targetId: row.id,
        beforeSnapshot: row as unknown as Record<string, unknown>,
        afterSnapshot: {
          status: body.data.decision,
          rejection_reason: body.data.decision === 'rejected' ? cleanReason : null,
          document_purged: Boolean(body.data.purge_document),
        },
        metadata: {
          decision: body.data.decision,
          rejection_reason: body.data.decision === 'rejected' ? cleanReason : null,
          document_purged: Boolean(body.data.purge_document),
        },
        ipAddress: auditCtx.ipAddress,
        userAgent: auditCtx.userAgent,
      });

      return {
        row,
        reviewedAt: updatedRow.rows[0]?.reviewed_at ?? new Date().toISOString(),
      };
    });

    if (!result) return reply.code(404).send({ code: 'VERIFICATION_NOT_FOUND' });
    await deps.guards.invalidateUserCache(result.row.user_id);

    const docPath = result.row.document_path?.trim();
    if (
      body.data.purge_document &&
      docPath &&
      docPath !== 'academic-otp-verified' &&
      docPath !== '__purged__' &&
      docPath !== 'purged-after-review'
    ) {
      await enqueueJob(deps.redis, {
        type: 'r2_delete_objects',
        keys: [docPath],
      });
    }

    return {
      ok: true,
      reviewedAt: result.reviewedAt,
      reviewedBy: adminId,
      documentPurged: Boolean(body.data.purge_document),
    };
  });

  app.get(`${prefix}/admin/mountains`, adminPre, async () => {
    const res = await deps.db.query(
      `SELECT * FROM public.mountain_trail_guides ORDER BY mountain_name ASC, route_name ASC`,
    );
    return { trails: res.rows };
  });

  app.patch(`${prefix}/admin/mountains/:trailId`, adminPre, async (request, reply) => {
    if (request.authUser!.role !== 'admin') {
      return reply.code(403).send({
        code: 'ADMIN_ONLY',
        message: 'Hanya akun admin yang dapat mengubah panduan gunung.',
      });
    }

    const params = z
      .object({ trailId: z.string().regex(/^[a-z0-9_]+$/) })
      .strict()
      .safeParse(request.params);
    const body = z
      .object({
        trail_status: z.enum(['open', 'closed', 'restricted']).optional(),
        trail_status_note: z.string().max(1000).nullable().optional(),
        difficulty_level: z.enum(['pemula', 'menengah', 'mahir']).nullable().optional(),
        beginner_friendly: z.boolean().nullable().optional(),
        htm_estimate: z.string().max(200).nullable().optional(),
        htm_note: z.string().max(500).nullable().optional(),
        booking_type: z.enum(['online', 'onsite', 'both']).nullable().optional(),
        booking_url: z.string().url().refine((u) => u.startsWith('https://')).nullable().optional(),
        booking_label: z.string().max(120).nullable().optional(),
        guide_policy: z.enum(['optional', 'recommended', 'mandatory']).nullable().optional(),
        requirements: z.array(z.string()).optional(),
        water_source_info: z.string().max(1500).nullable().optional(),
        facilities_info: z.string().max(1500).nullable().optional(),
        safety_notes: z.string().max(2000).nullable().optional(),
        verify_action: z.enum(['draft', 'verify', 'unverify']).optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_TRAIL_UPDATE' });

    const d = body.data;
    const setClauses: string[] = [];
    const values: unknown[] = [params.data.trailId];
    const pushField = (column: string, value: unknown, cast = '') => {
      values.push(value);
      setClauses.push(`${column} = $${values.length}${cast}`);
    };

    if (d.trail_status !== undefined) pushField('trail_status', d.trail_status);
    if (Object.prototype.hasOwnProperty.call(d, 'trail_status_note')) {
      pushField('trail_status_note', d.trail_status_note ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'difficulty_level')) {
      pushField('difficulty_level', d.difficulty_level ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'beginner_friendly')) {
      pushField('beginner_friendly', d.beginner_friendly ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'htm_estimate')) {
      pushField('htm_estimate', d.htm_estimate ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'htm_note')) {
      pushField('htm_note', d.htm_note ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'booking_type')) {
      pushField('booking_type', d.booking_type ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'booking_url')) {
      pushField('booking_url', d.booking_url ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'booking_label')) {
      pushField('booking_label', d.booking_label ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'guide_policy')) {
      pushField('guide_policy', d.guide_policy ?? null);
    }
    if (d.requirements !== undefined) {
      pushField('requirements', JSON.stringify(d.requirements), '::jsonb');
    }
    if (Object.prototype.hasOwnProperty.call(d, 'water_source_info')) {
      pushField('water_source_info', d.water_source_info ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'facilities_info')) {
      pushField('facilities_info', d.facilities_info ?? null);
    }
    if (Object.prototype.hasOwnProperty.call(d, 'safety_notes')) {
      pushField('safety_notes', d.safety_notes ?? null);
    }

    if (d.verify_action === 'verify' || d.verify_action === undefined) {
      setClauses.push('verified_at = now()');
    } else if (d.verify_action === 'unverify') {
      setClauses.push('verified_at = NULL');
    }
    setClauses.push('updated_at = now()');

    const auditCtx = extractRequestAuditContext(request);
    const updated = await withTransaction(deps.db, async (tx) => {
      const r = await tx.query<{ trail_status: string; verified_at: string | null }>(
        `UPDATE public.mountain_trail_guides
         SET ${setClauses.join(', ')}
         WHERE trail_id = $1
         RETURNING *`,
        values,
      );
      if (!r.rows[0]) return null;
      await recordAdminAudit(tx, {
        adminId: request.authUser!.id,
        action: 'mountain_guide.updated',
        targetType: 'mountain_trail_guide',
        targetTable: 'mountain_trail_guides',
        targetId: params.data.trailId,
        afterSnapshot: r.rows[0] as unknown as Record<string, unknown>,
        metadata: {
          trail_status: r.rows[0].trail_status,
          verify_action: d.verify_action ?? 'verify',
          verified: r.rows[0].verified_at !== null,
        },
        ipAddress: auditCtx.ipAddress,
        userAgent: auditCtx.userAgent,
      });
      return r.rows[0];
    });

    if (!updated) return reply.code(404).send({ code: 'TRAIL_NOT_FOUND' });
    await cacheDelPrefix(deps.redis, 'catalog:mountains:');
    return { trail: updated };
  });

  app.get(`${prefix}/admin/sos`, adminPre, async (request, reply) => {
    const parsedQ = adminSosQuerySchema.safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;
    const status = q.status && q.status !== 'all' ? q.status : null;
    const before = parseIsoBefore(q.before);
    const limit = clampLimit(q.limit);

    const [rowsRes, countRes] = await Promise.all([
      deps.db.query(
        `SELECT sa.*, p.username, p.full_name, p.email
         FROM public.sos_alerts sa
         JOIN public.profiles p ON p.id = sa.user_id
         WHERE ($1::text IS NULL OR sa.status = $1)
           AND ($2::timestamptz IS NULL OR sa.received_at < $2::timestamptz)
         ORDER BY sa.received_at DESC
         LIMIT $3`,
        [status, before, limit],
      ),
      deps.db.query<{ count: number }>(
        `SELECT count(*)::int AS count
         FROM public.sos_alerts sa
         WHERE ($1::text IS NULL OR sa.status = $1)`,
        [status],
      ),
    ]);

    return {
      alerts: rowsRes.rows,
      totalCount: countRes.rows[0]?.count ?? rowsRes.rows.length,
    };
  });

  app.get(`${prefix}/admin/audit`, adminPre, async (request, reply) => {
    const parsedQ = adminAuditQuerySchema.safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;
    const scope = q.scope && q.scope !== 'all' ? q.scope : 'all';
    const before = parseIsoBefore(q.before);
    const limit = clampLimit(q.limit);

    let scopeWhere = 'TRUE';
    if (scope === 'report') {
      scopeWhere = `l.action LIKE 'report.%'`;
    } else if (scope === 'student_verification') {
      scopeWhere = `l.action LIKE 'student_verification.%'`;
    } else if (scope === 'db') {
      scopeWhere = `l.action LIKE 'db.%'`;
    } else if (scope === 'security') {
      scopeWhere = `(l.action LIKE 'security.%' OR l.action LIKE 'monitoring.%')`;
    } else if (scope === 'other') {
      scopeWhere = `l.action NOT LIKE 'report.%' AND l.action NOT LIKE 'student_verification.%' AND l.action NOT LIKE 'db.%' AND l.action NOT LIKE 'security.%' AND l.action NOT LIKE 'monitoring.%'`;
    }

    const [rowsRes, countRes] = await Promise.all([
      deps.db.query(
        `SELECT l.id, l.admin_id, l.action, l.target_type,
                coalesce(l.target_table, l.target_type) AS target_table,
                l.target_id, l.before_snapshot, l.after_snapshot,
                l.ip_address::text AS ip_address, l.user_agent,
                l.metadata, l.created_at,
                p.username AS admin_username, p.email AS admin_email
         FROM public.admin_audit_logs l
         LEFT JOIN public.profiles p ON p.id = l.admin_id
         WHERE ${scopeWhere}
           AND ($1::timestamptz IS NULL OR l.created_at < $1::timestamptz)
         ORDER BY l.created_at DESC
         LIMIT $2`,
        [before, limit],
      ),
      deps.db.query<{ count: number }>(
        `SELECT count(*)::int AS count
         FROM public.admin_audit_logs l
         WHERE ${scopeWhere}`,
      ),
    ]);

    return {
      logs: rowsRes.rows,
      totalCount: countRes.rows[0]?.count ?? rowsRes.rows.length,
    };
  });
  }
}
