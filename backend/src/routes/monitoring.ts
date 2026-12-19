import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { extractBearerToken } from '../middleware/auth.js';
import { incrementRateCounter } from '../redis/client.js';
import { extractRequestAuditContext, recordAdminAudit } from '../services/adminAudit.js';
import { verifyAccessToken } from '../services/jwt.js';
import { hashIpAddress, normalizeIp } from '../services/privacyScrubber.js';
import { matchSqlInjectionPattern } from '../services/securityMonitor.js';
import type { AppDeps } from './deps.js';

const RANGE_TO_HOURS: Record<string, number> = {
  '1h': 1,
  '6h': 6,
  '24h': 24,
  '7d': 168,
  '30d': 720,
};

const clientErrorIngestSchema = z
  .object({
    source: z.enum(['flutter', 'web']).default('flutter'),
    level: z.enum(['warn', 'error', 'fatal']).default('error'),
    error_code: z.string().trim().max(80).nullable().optional(),
    message: z.string().trim().min(1).max(1200),
    stack_trace: z.string().max(10_000).nullable().optional(),
    route: z.string().trim().max(200).nullable().optional(),
    app_version: z.string().trim().max(48).nullable().optional(),
    platform: z.enum(['android', 'ios', 'web']).nullable().optional(),
    metadata: z
      .record(z.unknown())
      .refine((obj) => Object.keys(obj).length <= 20, {
        message: 'Metadata maksimal 20 field.',
      })
      .refine((obj) => JSON.stringify(obj).length <= 4096, {
        message: 'Ukuran metadata melebihi 4 KB.',
      })
      .optional(),
  })
  .strict();

const ISO_CURSOR_RE = /^\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:?\d{2})?)?$/;

const ALLOWED_MONITOR_EVENT_TYPES = [
  'all',
  'auth_bruteforce',
  'rate_limit_spike',
  'injection_probe',
  'idor_enumeration',
  'honeypot_hit',
  'scraper_anomaly',
  'gps_speed_anomaly',
  'leaderboard_manipulation',
  'token_reuse_detected',
  'ir_state_change',
  'bff_signature_invalid',
  'mfa_bruteforce',
] as const;

const strictBeforeCursorSchema = z
  .string()
  .max(64)
  .refine((v) => ISO_CURSOR_RE.test(v.trim()) && Number.isFinite(Date.parse(v.trim())), {
    message: 'Format cursor waktu tidak valid.',
  });

const monitoringErrorsQuerySchema = z
  .object({
    source: z.enum(['all', 'backend', 'flutter', 'web']).optional(),
    level: z.enum(['all', 'warn', 'error', 'fatal']).optional(),
    range: z.enum(['1h', '6h', '24h', '7d', '30d']).optional(),
    resolved: z.enum(['all', 'open', 'resolved']).optional(),
    q: z.string().max(160).optional(),
    before: strictBeforeCursorSchema.optional(),
    limit: z.string().regex(/^\d+$/).max(8).optional(),
  })
  .strict();

const monitoringEventsQuerySchema = z
  .object({
    severity: z.enum(['all', 'low', 'medium', 'high', 'critical']).optional(),
    status: z.enum(['all', 'open', 'acknowledged', 'mitigated', 'false_positive']).optional(),
    eventType: z.enum(ALLOWED_MONITOR_EVENT_TYPES).optional(),
    range: z.enum(['1h', '6h', '24h', '7d', '30d']).optional(),
    q: z.string().max(160).optional(),
    before: strictBeforeCursorSchema.optional(),
    limit: z.string().regex(/^\d+$/).max(8).optional(),
  })
  .strict();

function clampLimit(raw: string | undefined, fallback = 50): number {
  const n = Number(raw);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(100, Math.max(1, Math.trunc(n)));
}

function parseIsoCursor(raw: string | undefined): string | null {
  if (!raw) return null;
  const ms = Date.parse(raw.trim());
  return Number.isFinite(ms) ? new Date(ms).toISOString() : null;
}

function resolveRangeSinceIso(rawRange: string | undefined, fallback = '24h'): string {
  const hours = RANGE_TO_HOURS[(rawRange ?? fallback).toLowerCase()] ?? RANGE_TO_HOURS[fallback];
  return new Date(Date.now() - hours * 3_600_000).toISOString();
}

export async function registerMonitoringRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  // 1. Validated, rate-limited, payload-bounded client crash/error ingest (Flutter & Web)
  app.post(
    '/v1/telemetry/errors',
    {
      bodyLimit: 32 * 1024,
      config: {
        rateLimit: {
          max: deps.env.NODE_ENV === 'test' ? 100 : 20,
          timeWindow: '5 minutes',
        },
      },
    },
    async (request, reply) => {
      const parsed = clientErrorIngestSchema.safeParse(request.body);
      if (!parsed.success) {
        return reply.code(400).send({
          code: 'INVALID_ERROR_PAYLOAD',
          message: 'Payload laporan error tidak valid atau melebihi batas ukuran.',
        });
      }

      const clientIp = request.trustedIp ?? request.ip;
      const ipHash = hashIpAddress(clientIp, deps.env);
      const ipHits = await incrementRateCounter(deps.redis, `telemetry:err:ip:${ipHash}`, 300);
      if (ipHits > 20) {
        return reply.code(429).send({
          code: 'TELEMETRY_RATE_LIMITED',
          message: 'Batas pengiriman laporan error sementara tercapai.',
        });
      }

      // Optional bearer auth: attach user_id if valid, otherwise allow pre-login crash reporting
      let userId: string | null = null;
      const token = extractBearerToken(request);
      if (token) {
        try {
          const claims = await verifyAccessToken(token, deps.env);
          userId = claims.sub;
        } catch {
          userId = null;
        }
      }

      const data = parsed.data;
      const insertedId = await deps.securityMonitor.recordAppError({
        source: data.source,
        level: data.level,
        errorCode: data.error_code ?? null,
        message: data.message,
        stackTrace: data.stack_trace ?? null,
        route: data.route ?? null,
        userId,
        ip: clientIp,
        appVersion: data.app_version ?? null,
        platform: data.platform ?? (data.source === 'web' ? 'web' : null),
        requestId: request.id,
        metadata: data.metadata,
      });

      return reply.code(202).send({ ok: true, id: insertedId });
    },
  );

  const adminPre = { preHandler: deps.guards.requireAdmin };
  const requireSuperAdmin = async (request: FastifyRequest, reply: FastifyReply) => {
    await deps.guards.requireAdmin(request, reply);
    if (reply.sent || !request.authUser) return;
    if (request.authUser.role !== 'admin') {
      await reply.code(403).send({
        code: 'ADMIN_ONLY',
        message: 'Tindakan isolasi keamanan ini hanya tersedia untuk role admin.',
      });
    }
  };
  const superAdminPre = { preHandler: requireSuperAdmin };
  const prefixes = ['/v1', '/api'] as const;

  for (const prefix of prefixes) {
  // 2. 24-hour Operational & IR Summary
  app.get(`${prefix}/admin/monitoring/summary`, adminPre, async () => {
    const [errStats, secStats, topIps, topAccounts, activeBlocks, hourlyTrend] = await Promise.all([
      deps.db.query<{
        total_24h: number;
        fatal_24h: number;
        error_24h: number;
        warn_24h: number;
        backend_24h: number;
        flutter_24h: number;
        web_24h: number;
        unresolved_24h: number;
      }>(
        `SELECT
           count(*)::int AS total_24h,
           count(*) FILTER (WHERE level = 'fatal')::int AS fatal_24h,
           count(*) FILTER (WHERE level = 'error')::int AS error_24h,
           count(*) FILTER (WHERE level = 'warn')::int AS warn_24h,
           count(*) FILTER (WHERE source = 'backend')::int AS backend_24h,
           count(*) FILTER (WHERE source = 'flutter')::int AS flutter_24h,
           count(*) FILTER (WHERE source = 'web')::int AS web_24h,
           count(*) FILTER (WHERE resolved_at IS NULL)::int AS unresolved_24h
         FROM public.app_error_logs
         WHERE created_at >= now() - interval '24 hours'`,
      ),
      deps.db.query<{
        total_24h: number;
        critical_open_24h: number;
        high_open_24h: number;
        open_total: number;
        mitigated_24h: number;
        avg_mitigation_sec: number | null;
      }>(
        `SELECT
           count(*) FILTER (WHERE created_at >= now() - interval '24 hours')::int AS total_24h,
           count(*) FILTER (WHERE created_at >= now() - interval '24 hours' AND status = 'open' AND severity = 'critical')::int AS critical_open_24h,
           count(*) FILTER (WHERE created_at >= now() - interval '24 hours' AND status = 'open' AND severity = 'high')::int AS high_open_24h,
           count(*) FILTER (WHERE status = 'open')::int AS open_total,
           count(*) FILTER (WHERE created_at >= now() - interval '24 hours' AND status = 'mitigated')::int AS mitigated_24h,
           round(avg(extract(epoch FROM (handled_at - created_at))) FILTER (
             WHERE handled_at IS NOT NULL AND created_at >= now() - interval '7 days'
           ))::int AS avg_mitigation_sec
         FROM public.security_events`,
      ),
      deps.db.query<{
        ip_address: string | null;
        ip_hash: string;
        event_count: number;
        max_risk_score: number;
        critical_count: number;
        last_seen: string;
        is_blocked: boolean;
      }>(
        `SELECT
           max(se.ip_address::text) AS ip_address,
           se.ip_hash,
           count(*)::int AS event_count,
           max(se.risk_score)::int AS max_risk_score,
           count(*) FILTER (WHERE se.severity IN ('high', 'critical'))::int AS critical_count,
           max(se.created_at)::text AS last_seen,
           exists(
             SELECT 1 FROM public.blocked_ips bi
             WHERE bi.ip_hash = se.ip_hash
               AND bi.revoked_at IS NULL
               AND bi.expires_at > now()
           ) AS is_blocked
         FROM public.security_events se
         WHERE se.created_at >= now() - interval '24 hours'
         GROUP BY se.ip_hash
         ORDER BY critical_count DESC, max_risk_score DESC, event_count DESC
         LIMIT 8`,
      ),
      deps.db.query<{
        user_id: string;
        username: string | null;
        full_name: string | null;
        role: string | null;
        event_count: number;
        max_risk_score: number;
        last_seen: string;
      }>(
        `SELECT
           se.user_id::text AS user_id,
           p.username,
           p.full_name,
           p.role,
           count(*)::int AS event_count,
           max(se.risk_score)::int AS max_risk_score,
           max(se.created_at)::text AS last_seen
         FROM public.security_events se
         LEFT JOIN public.profiles p ON p.id = se.user_id
         WHERE se.created_at >= now() - interval '24 hours'
           AND se.user_id IS NOT NULL
         GROUP BY se.user_id, p.username, p.full_name, p.role
         ORDER BY max_risk_score DESC, event_count DESC
         LIMIT 8`,
      ),
      deps.db.query<{ active_count: number }>(
        `SELECT count(*)::int AS active_count
         FROM public.blocked_ips
         WHERE revoked_at IS NULL AND expires_at > now()`,
      ),
      deps.db.query<{
        bucket: string;
        error_count: number;
        security_count: number;
      }>(
        `WITH buckets AS (
           SELECT generate_series(
             date_trunc('hour', now() - interval '23 hours'),
             date_trunc('hour', now()),
             interval '1 hour'
           ) AS bucket
         ),
         errs AS (
           SELECT date_trunc('hour', created_at) AS bucket, count(*)::int AS cnt
           FROM public.app_error_logs
           WHERE created_at >= now() - interval '24 hours'
           GROUP BY 1
         ),
         secs AS (
           SELECT date_trunc('hour', created_at) AS bucket, count(*)::int AS cnt
           FROM public.security_events
           WHERE created_at >= now() - interval '24 hours'
           GROUP BY 1
         )
         SELECT
           b.bucket::text AS bucket,
           coalesce(e.cnt, 0)::int AS error_count,
           coalesce(s.cnt, 0)::int AS security_count
         FROM buckets b
         LEFT JOIN errs e ON e.bucket = b.bucket
         LEFT JOIN secs s ON s.bucket = b.bucket
         ORDER BY b.bucket ASC`,
      ),
    ]);

    return {
      errors24h: errStats.rows[0] ?? {
        total_24h: 0,
        fatal_24h: 0,
        error_24h: 0,
        warn_24h: 0,
        backend_24h: 0,
        flutter_24h: 0,
        web_24h: 0,
        unresolved_24h: 0,
      },
      security24h: secStats.rows[0] ?? {
        total_24h: 0,
        critical_open_24h: 0,
        high_open_24h: 0,
        open_total: 0,
        mitigated_24h: 0,
        avg_mitigation_sec: null,
      },
      activeIpBlocks: activeBlocks.rows[0]?.active_count ?? 0,
      topOffendingIps: topIps.rows,
      topOffendingAccounts: topAccounts.rows,
      hourlyTrend: hourlyTrend.rows,
    };
  });

  // 3. Filterable, cursor-paginated App Error Logs Stream
  app.get(`${prefix}/admin/monitoring/errors`, adminPre, async (request, reply) => {
    const parsedQ = monitoringErrorsQuerySchema.safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;

    const source = q.source && q.source !== 'all' ? q.source : null;
    const level = q.level && q.level !== 'all' ? q.level : null;
    const sinceIso = resolveRangeSinceIso(q.range, '24h');
    const resolvedFilter =
      q.resolved === 'open' || q.resolved === 'resolved' ? q.resolved : 'all';
    const search = (q.q ?? '').trim().slice(0, 120);
    if (search) {
      const sqliHit = matchSqlInjectionPattern(search);
      if (sqliHit) {
        return reply.code(400).send({
          code: 'SQLI_PAYLOAD_REJECTED',
          message: 'Parameter pencarian log mengandung pola tidak diizinkan.',
        });
      }
    }
    const searchPattern = search ? `%${search.replace(/[\\%_]/g, (c) => `\\${c}`)}%` : null;
    const before = parseIsoCursor(q.before);
    const limit = clampLimit(q.limit, 50);

    const [rowsRes, countRes] = await Promise.all([
      deps.db.query(
        `SELECT e.*, p.username AS user_username, p.full_name AS user_full_name
         FROM public.app_error_logs e
         LEFT JOIN public.profiles p ON p.id = e.user_id
         WHERE e.created_at >= $1::timestamptz
           AND ($2::text IS NULL OR e.source = $2)
           AND ($3::text IS NULL OR e.level = $3)
           AND (
             $4::text = 'all'
             OR ($4::text = 'open' AND e.resolved_at IS NULL)
             OR ($4::text = 'resolved' AND e.resolved_at IS NOT NULL)
           )
           AND (
             $5::text IS NULL
             OR e.message ILIKE $5 ESCAPE '\\'
             OR coalesce(e.error_code, '') ILIKE $5 ESCAPE '\\'
             OR coalesce(e.route, '') ILIKE $5 ESCAPE '\\'
           )
           AND ($6::timestamptz IS NULL OR e.created_at < $6::timestamptz)
         ORDER BY e.created_at DESC, e.id DESC
         LIMIT $7`,
        [sinceIso, source, level, resolvedFilter, searchPattern, before, limit + 1],
      ),
      deps.db.query<{ count: number }>(
        `SELECT count(*)::int AS count
         FROM public.app_error_logs e
         WHERE e.created_at >= $1::timestamptz
           AND ($2::text IS NULL OR e.source = $2)
           AND ($3::text IS NULL OR e.level = $3)
           AND (
             $4::text = 'all'
             OR ($4::text = 'open' AND e.resolved_at IS NULL)
             OR ($4::text = 'resolved' AND e.resolved_at IS NOT NULL)
           )
           AND (
             $5::text IS NULL
             OR e.message ILIKE $5 ESCAPE '\\'
             OR coalesce(e.error_code, '') ILIKE $5 ESCAPE '\\'
             OR coalesce(e.route, '') ILIKE $5 ESCAPE '\\'
           )`,
        [sinceIso, source, level, resolvedFilter, searchPattern],
      ),
    ]);

    const hasMore = rowsRes.rows.length > limit;
    const items = hasMore ? rowsRes.rows.slice(0, limit) : rowsRes.rows;
    const nextCursor = hasMore ? String((items[items.length - 1] as { created_at?: string })?.created_at ?? '') || null : null;

    return {
      errors: items,
      totalCount: countRes.rows[0]?.count ?? items.length,
      hasMore,
      nextCursor,
    };
  });

  app.patch(`${prefix}/admin/monitoring/errors/:id/resolve`, adminPre, async (request, reply) => {
    const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
    const body = z.object({ resolved: z.boolean().default(true) }).strict().safeParse(request.body ?? {});
    if (!params.success || !body.success) {
      return reply.code(400).send({ code: 'INVALID_INPUT' });
    }

    const auditCtx = extractRequestAuditContext(request);
    const updated = await withTransaction(deps.db, async (tx) => {
      const res = await tx.query<{ id: string; resolved_at: string | null }>(
        `UPDATE public.app_error_logs
         SET resolved_at = CASE WHEN $2::boolean THEN now() ELSE NULL END,
             resolved_by = CASE WHEN $2::boolean THEN $3 ELSE NULL END
         WHERE id = $1
         RETURNING id, resolved_at::text`,
        [params.data.id, body.data.resolved, request.authUser!.id],
      );
      const row = res.rows[0];
      if (!row) return null;

      await recordAdminAudit(tx, {
        adminId: request.authUser!.id,
        action: body.data.resolved ? 'monitoring.error_resolved' : 'monitoring.error_reopened',
        targetTable: 'app_error_logs',
        targetId: row.id,
        afterSnapshot: row,
        ipAddress: auditCtx.ipAddress,
        userAgent: auditCtx.userAgent,
      });
      return row;
    });

    if (!updated) {
      return reply.code(404).send({ code: 'ERROR_LOG_NOT_FOUND' });
    }
    return { ok: true, errorLog: updated };
  });

  // 4. Filterable, cursor-paginated Security Events Stream
  app.get(`${prefix}/admin/monitoring/events`, adminPre, async (request, reply) => {
    const parsedQ = monitoringEventsQuerySchema.safeParse(request.query ?? {});
    if (!parsedQ.success) return reply.code(400).send({ code: 'INVALID_QUERY' });
    const q = parsedQ.data;

    const severity = q.severity && q.severity !== 'all' ? q.severity : null;
    const status = q.status && q.status !== 'all' ? q.status : null;
    const eventType = q.eventType && q.eventType !== 'all' ? q.eventType : null;
    const sinceIso = resolveRangeSinceIso(q.range, '24h');
    const search = (q.q ?? '').trim().slice(0, 120);
    if (search) {
      const sqliHit = matchSqlInjectionPattern(search);
      if (sqliHit) {
        return reply.code(400).send({
          code: 'SQLI_PAYLOAD_REJECTED',
          message: 'Parameter pencarian insiden mengandung pola tidak diizinkan.',
        });
      }
    }
    const searchPattern = search ? `%${search.replace(/[\\%_]/g, (c) => `\\${c}`)}%` : null;
    const before = parseIsoCursor(q.before);
    const limit = clampLimit(q.limit, 50);

    const [rowsRes, countRes] = await Promise.all([
      deps.db.query(
        `SELECT se.*,
                se.ip_address::text AS ip_address,
                p.username AS user_username,
                p.full_name AS user_full_name,
                hp.username AS handler_username
         FROM public.security_events se
         LEFT JOIN public.profiles p ON p.id = se.user_id
         LEFT JOIN public.profiles hp ON hp.id = se.handled_by
         WHERE se.created_at >= $1::timestamptz
           AND ($2::text IS NULL OR se.severity = $2)
           AND ($3::text IS NULL OR se.status = $3)
           AND ($4::text IS NULL OR se.event_type = $4)
           AND (
             $5::text IS NULL
             OR se.evidence_summary ILIKE $5 ESCAPE '\\'
             OR se.target_endpoint ILIKE $5 ESCAPE '\\'
             OR coalesce(se.ip_address::text, '') ILIKE $5 ESCAPE '\\'
             OR coalesce(p.username, '') ILIKE $5 ESCAPE '\\'
           )
           AND ($6::timestamptz IS NULL OR se.created_at < $6::timestamptz)
         ORDER BY se.created_at DESC, se.id DESC
         LIMIT $7`,
        [sinceIso, severity, status, eventType, searchPattern, before, limit + 1],
      ),
      deps.db.query<{ count: number }>(
        `SELECT count(*)::int AS count
         FROM public.security_events se
         LEFT JOIN public.profiles p ON p.id = se.user_id
         WHERE se.created_at >= $1::timestamptz
           AND ($2::text IS NULL OR se.severity = $2)
           AND ($3::text IS NULL OR se.status = $3)
           AND ($4::text IS NULL OR se.event_type = $4)
           AND (
             $5::text IS NULL
             OR se.evidence_summary ILIKE $5 ESCAPE '\\'
             OR se.target_endpoint ILIKE $5 ESCAPE '\\'
             OR coalesce(se.ip_address::text, '') ILIKE $5 ESCAPE '\\'
             OR coalesce(p.username, '') ILIKE $5 ESCAPE '\\'
           )`,
        [sinceIso, severity, status, eventType, searchPattern],
      ),
    ]);

    const hasMore = rowsRes.rows.length > limit;
    const items = hasMore ? rowsRes.rows.slice(0, limit) : rowsRes.rows;
    const nextCursor = hasMore ? String((items[items.length - 1] as { created_at?: string })?.created_at ?? '') || null : null;

    return {
      events: items,
      totalCount: countRes.rows[0]?.count ?? items.length,
      hasMore,
      nextCursor,
    };
  });

  // 5. Quick Action: Mark Security Event Handled / Mitigated / False Positive
  app.patch(`${prefix}/admin/monitoring/events/:id/handle`, adminPre, async (request, reply) => {
    const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
    const body = z
      .object({
        status: z.enum(['acknowledged', 'mitigated', 'false_positive', 'open']),
        notes: z.string().trim().max(2000).nullable().optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!params.success || !body.success) {
      return reply.code(400).send({ code: 'INVALID_INPUT', message: 'Status penanganan tidak valid.' });
    }

    const auditCtx = extractRequestAuditContext(request);
    const isResolved = body.data.status !== 'open';

    const updated = await withTransaction(deps.db, async (tx) => {
      const beforeRes = await tx.query<Record<string, unknown>>(
        `SELECT id, event_type, severity, status, mitigated_action, handler_notes
         FROM public.security_events
         WHERE id = $1
         FOR UPDATE`,
        [params.data.id],
      );
      const beforeRow = beforeRes.rows[0];
      if (!beforeRow) return null;

      const afterRes = await tx.query<Record<string, unknown>>(
        `UPDATE public.security_events
         SET status = $2,
             handler_notes = coalesce($3, handler_notes),
             mitigated_action = CASE
               WHEN $2 = 'mitigated' AND mitigated_action IS NULL THEN 'marked_handled'
               ELSE mitigated_action
             END,
             handled_by = CASE WHEN $4::boolean THEN $5 ELSE NULL END,
             handled_at = CASE WHEN $4::boolean THEN now() ELSE NULL END
         WHERE id = $1
         RETURNING id, event_type, severity, status, mitigated_action, handler_notes, handled_by, handled_at::text`,
        [
          params.data.id,
          body.data.status,
          body.data.notes ?? null,
          isResolved,
          request.authUser!.id,
        ],
      );
      const afterRow = afterRes.rows[0];

      await recordAdminAudit(tx, {
        adminId: request.authUser!.id,
        action: 'security.event_handled',
        targetTable: 'security_events',
        targetId: params.data.id,
        beforeSnapshot: beforeRow,
        afterSnapshot: afterRow,
        metadata: { status: body.data.status },
        ipAddress: auditCtx.ipAddress,
        userAgent: auditCtx.userAgent,
      });

      return afterRow;
    });

    if (!updated) {
      return reply.code(404).send({ code: 'EVENT_NOT_FOUND', message: 'Insiden keamanan tidak ditemukan.' });
    }
    return { ok: true, event: updated };
  });

  // 6. Active & Recent Temporary IP Blocks
  app.get(`${prefix}/admin/monitoring/blocked-ips`, adminPre, async () => {
    const res = await deps.db.query(
      `SELECT bi.id, bi.ip_address::text AS ip_address, bi.ip_hash, bi.reason,
              bi.blocked_by, bp.username AS blocked_by_username,
              bi.expires_at, bi.revoked_at, bi.revoked_by, bi.created_at,
              (bi.revoked_at IS NULL AND bi.expires_at > now()) AS is_active
       FROM public.blocked_ips bi
       LEFT JOIN public.profiles bp ON bp.id = bi.blocked_by
       ORDER BY bi.created_at DESC
       LIMIT 100`,
    );
    return { blocks: res.rows };
  });

  // 7. Quick Action: Temporary IP Block (Admin only)
  app.post(`${prefix}/admin/monitoring/actions/block-ip`, superAdminPre, async (request, reply) => {
    const body = z
      .object({
        ip_address: z.string().trim().min(3).max(64),
        duration_minutes: z.coerce.number().int().min(5).max(10_080).default(60),
        reason: z.string().trim().min(3).max(500),
        event_id: z.string().uuid().nullable().optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!body.success) {
      return reply.code(400).send({
        code: 'INVALID_BLOCK_INPUT',
        message: 'IP, durasi (5-10080 menit), dan alasan minimal 3 karakter wajib diisi.',
      });
    }

    const targetIp = normalizeIp(body.data.ip_address);
    const callerIp = normalizeIp(request.trustedIp ?? request.ip);
    if (!targetIp) {
      return reply.code(400).send({ code: 'INVALID_IP', message: 'Format alamat IP tidak valid.' });
    }
    if (callerIp && targetIp === callerIp) {
      return reply.code(400).send({
        code: 'CANNOT_BLOCK_OWN_IP',
        message: 'Anda tidak dapat memblokir alamat IP sesi admin yang sedang digunakan.',
      });
    }

    const auditCtx = extractRequestAuditContext(request);
    const result = await deps.securityMonitor.blockIpTemporarily({
      ipAddress: targetIp,
      durationMinutes: body.data.duration_minutes,
      reason: body.data.reason,
      adminId: request.authUser!.id,
      eventId: body.data.event_id ?? null,
      auditCtx,
    });

    return reply.code(201).send({ ok: true, block: result });
  });

  app.delete(`${prefix}/admin/monitoring/actions/block-ip/:id`, superAdminPre, async (request, reply) => {
    const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
    if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

    const auditCtx = extractRequestAuditContext(request);
    const ok = await deps.securityMonitor.unblockIp({
      blockId: params.data.id,
      adminId: request.authUser!.id,
      auditCtx,
    });
    if (!ok) {
      return reply.code(404).send({
        code: 'BLOCK_NOT_FOUND',
        message: 'Blokir IP tidak ditemukan atau sudah dicabut.',
      });
    }
    return { ok: true };
  });

  // 8. Quick Action: Revoke All Sessions for a User (Admin only)
  app.post(`${prefix}/admin/monitoring/actions/revoke-sessions`, superAdminPre, async (request, reply) => {
    const body = z
      .object({
        user_id: z.string().uuid(),
        reason: z.string().trim().min(3).max(500),
        event_id: z.string().uuid().nullable().optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!body.success) {
      return reply.code(400).send({
        code: 'INVALID_REVOKE_INPUT',
        message: 'User ID valid dan alasan minimal 3 karakter wajib diisi.',
      });
    }

    if (body.data.user_id === request.authUser!.id) {
      return reply.code(400).send({
        code: 'CANNOT_REVOKE_SELF',
        message: 'Gunakan tombol Keluar untuk mengakhiri sesi admin Anda sendiri.',
      });
    }

    const auditCtx = extractRequestAuditContext(request);
    const outcome = await deps.securityMonitor.revokeAllUserSessions({
      userId: body.data.user_id,
      reason: body.data.reason,
      adminId: request.authUser!.id,
      eventId: body.data.event_id ?? null,
      auditCtx,
      invalidateUserCache: deps.guards.invalidateUserCache,
    });

    if (!outcome) {
      return reply.code(404).send({
        code: 'USER_NOT_FOUND',
        message: 'Akun pengguna tidak ditemukan.',
      });
    }
    return outcome;
  });
  }
}
