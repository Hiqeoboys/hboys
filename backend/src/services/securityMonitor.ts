import type { AppEnv } from '../config/env.js';
import { withTransaction, type DbPoolLike } from '../db/pool.js';
import { incrementRateCounter, type RedisLike } from '../redis/client.js';
import { recordAdminAudit, type RequestAuditContext } from './adminAudit.js';
import {
  computeErrorFingerprint,
  hashIdentifier,
  hashIpAddress,
  normalizeIp,
  redactStructuredValue,
  scrubTextForLog,
} from './privacyScrubber.js';

export type ErrorLogSource = 'backend' | 'flutter' | 'web';
export type ErrorLogLevel = 'warn' | 'error' | 'fatal';

export type SecurityEventType =
  | 'auth_bruteforce'
  | 'rate_limit_spike'
  | 'injection_probe'
  | 'idor_enumeration'
  | 'honeypot_hit'
  | 'scraper_anomaly'
  | 'gps_speed_anomaly'
  | 'leaderboard_manipulation'
  | 'token_reuse_detected'
  | 'ir_state_change'
  | 'bff_signature_invalid'
  | 'mfa_bruteforce';

export type SecuritySeverity = 'low' | 'medium' | 'high' | 'critical';

export interface RecordAppErrorInput {
  source: ErrorLogSource;
  level: ErrorLogLevel;
  errorCode?: string | null;
  message: string;
  stackTrace?: string | null;
  route?: string | null;
  httpMethod?: string | null;
  httpStatus?: number | null;
  userId?: string | null;
  ip?: string | null;
  appVersion?: string | null;
  platform?: 'android' | 'ios' | 'web' | 'node' | null;
  requestId?: string | null;
  metadata?: Record<string, unknown>;
}

export interface RecordSecurityEventInput {
  eventType: SecurityEventType;
  severity: SecuritySeverity;
  riskScore: number;
  ip?: string | null;
  userId?: string | null;
  httpMethod?: string | null;
  targetEndpoint: string;
  userAgent?: string | null;
  evidenceSummary: string;
  evidenceMetadata?: Record<string, unknown>;
  dedupeWindowSec?: number;
}

export interface InjectionProbeMatch {
  category: 'sqli' | 'xss' | 'path_traversal' | 'ssrf';
  indicator: string;
  snippet: string;
}

export interface IpBlockInfo {
  blocked: boolean;
  reason?: string;
  expiresAt?: string;
  retryAfterSec?: number;
}

const HONEYPOT_PATTERNS: readonly RegExp[] = [
  /^\/\.env(?:\.|$)/i,
  /^\/\.git(?:\/|$)/i,
  /^\/\.aws(?:\/|$)/i,
  /^\/\.htaccess$/i,
  /^\/wp-admin(?:\/|$)/i,
  /^\/wp-login\.php/i,
  /^\/xmlrpc\.php/i,
  /^\/phpmyadmin(?:\/|$)/i,
  /^\/pma(?:\/|$)/i,
  /^\/admin\.php$/i,
  /^\/config\.php$/i,
  /^\/shell\.php$/i,
  /^\/actuator(?:\/|$)/i,
  /^\/server-status(?:\/|$)/i,
  /^\/cgi-bin(?:\/|$)/i,
  /^\/vendor\/phpunit/i,
  /^\/boaform(?:\/|$)/i,
  /^\/api\/debug\/sql(?:\/|$)/i,
  /^\/v1\/debug\/sql(?:\/|$)/i,
  /^\/debug\/sql(?:\/|$)/i,
];

const SCANNER_UA_PATTERN =
  /\b(sqlmap|nikto|nuclei|nmap|masscan|gobuster|dirbuster|ffuf|wpscan|hydra|acunetix|nessus|zgrab|openvas|arachni|metasploit)\b/i;

const SQLI_PATTERNS: ReadonlyArray<{ name: string; re: RegExp }> = [
  { name: 'union_select', re: /\bunion(?:\s+all)?\s+select\b/i },
  { name: 'tautology_or', re: /(?:'|%27)\s*(?:or|and)\s+(?:\d+\s*=\s*\d+|'[^']+'\s*=\s*'[^']+'|true|false)\b/i },
  { name: 'boolean_subquery', re: /\b(?:and|or)\s+\(\s*select\b/i },
  { name: 'time_sleep', re: /\b(?:pg_sleep|sleep|benchmark)\s*\(\s*\d+/i },
  { name: 'waitfor_delay', re: /\bwaitfor\s+delay\b/i },
  { name: 'info_schema', re: /\binformation_schema\.(?:tables|columns)\b/i },
  { name: 'stacked_query', re: /;\s*(?:drop|truncate|alter|select|delete|update|insert)\b/i },
];

export function matchSqlInjectionPattern(raw: string): { name: string; snippet: string } | null {
  const candidates = [raw.slice(0, 1500)];
  try {
    const decoded = decodeURIComponent(raw);
    if (decoded !== raw) candidates.push(decoded.slice(0, 1500));
  } catch {
    // ignore malformed URI encoding
  }
  for (const sample of candidates) {
    for (const rule of SQLI_PATTERNS) {
      if (rule.re.test(sample)) {
        return {
          name: rule.name,
          snippet: scrubTextForLog(sample, 180, { scrubPii: true }),
        };
      }
    }
  }
  return null;
}

const XSS_PATTERNS: ReadonlyArray<{ name: string; re: RegExp }> = [
  { name: 'script_tag', re: /<\s*script\b/i },
  { name: 'js_scheme', re: /\bjavascript\s*:/i },
  { name: 'event_handler', re: /\bon(?:error|load|mouseover|focus|click)\s*=/i },
  { name: 'svg_onload', re: /<\s*svg\b[^>]*\bonload\s*=/i },
  { name: 'doc_cookie', re: /\bdocument\.cookie\b/i },
];

const PATH_TRAVERSAL_PATTERNS: ReadonlyArray<{ name: string; re: RegExp }> = [
  { name: 'dotdot_slash', re: /(?:\.\.[\\/]|%2e%2e(?:%2f|%5c|\/|\\)){2,}/i },
  { name: 'etc_passwd', re: /(?:\/etc\/passwd|\/etc\/shadow|\/proc\/self\/environ)/i },
  { name: 'win_ini', re: /(?:\\windows\\win\.ini|\/win\.ini|boot\.ini)/i },
];

const SSRF_PATTERNS: ReadonlyArray<{ name: string; re: RegExp }> = [
  { name: 'cloud_metadata', re: /\b(?:169\.254\.169\.254|metadata\.google\.internal|100\.100\.100\.200)\b/i },
  { name: 'unsafe_scheme', re: /\b(?:gopher|file|dict|ldap):\/\//i },
  { name: 'loopback_url_param', re: /https?:\/\/(?:127\.0\.0\.1|localhost|0\.0\.0\.0|\[::1\])(?::\d+)?\//i },
];

const SKIP_INSPECT_BODY_KEYS = new Set([
  'route_points',
  'route_polyline_b64',
  'bundle_gzip_b64',
  'gpx_content',
  'idToken',
  'refreshToken',
  'stack_trace',
]);

const OBJECT_ID_PATH_RE =
  /^\/v1\/(?:profiles|hikes|communities|jejak|groups|users|admin\/reports|admin\/verifications)\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[a-z0-9_-]{6,64})(?:\/|$)/i;

export function isHoneypotPath(rawUrl: string): boolean {
  const pathOnly = rawUrl.split('?')[0] ?? rawUrl;
  let decoded = pathOnly;
  try {
    decoded = decodeURIComponent(pathOnly);
  } catch {
    decoded = pathOnly;
  }
  return HONEYPOT_PATTERNS.some((re) => re.test(pathOnly) || re.test(decoded));
}

function collectInspectableStrings(
  value: unknown,
  out: string[],
  depth = 0,
  budget = { chars: 0 },
): void {
  if (depth > 4 || budget.chars > 8000 || value === null || value === undefined) return;
  if (typeof value === 'string') {
    const slice = value.slice(0, 1000);
    budget.chars += slice.length;
    out.push(slice);
    return;
  }
  if (Array.isArray(value)) {
    for (const item of value.slice(0, 30)) {
      collectInspectableStrings(item, out, depth + 1, budget);
      if (budget.chars > 8000) break;
    }
    return;
  }
  if (typeof value === 'object') {
    for (const [k, v] of Object.entries(value as Record<string, unknown>).slice(0, 40)) {
      if (SKIP_INSPECT_BODY_KEYS.has(k)) continue;
      collectInspectableStrings(v, out, depth + 1, budget);
      if (budget.chars > 8000) break;
    }
  }
}

export function detectInjectionProbe(input: {
  rawUrl: string;
  body?: unknown;
}): InjectionProbeMatch | null {
  const candidates: string[] = [input.rawUrl.slice(0, 1500)];
  try {
    const decoded = decodeURIComponent(input.rawUrl);
    if (decoded !== input.rawUrl) candidates.push(decoded.slice(0, 1500));
  } catch {
    // malformed URI encoding itself is kept in rawUrl
  }
  if (input.body !== undefined) {
    collectInspectableStrings(input.body, candidates);
  }

  for (const sample of candidates) {
    for (const rule of SQLI_PATTERNS) {
      if (rule.re.test(sample)) {
        return {
          category: 'sqli',
          indicator: rule.name,
          snippet: scrubTextForLog(sample, 180, { scrubPii: true }),
        };
      }
    }
    for (const rule of XSS_PATTERNS) {
      if (rule.re.test(sample)) {
        return {
          category: 'xss',
          indicator: rule.name,
          snippet: scrubTextForLog(sample, 180, { scrubPii: true }),
        };
      }
    }
    for (const rule of PATH_TRAVERSAL_PATTERNS) {
      if (rule.re.test(sample)) {
        return {
          category: 'path_traversal',
          indicator: rule.name,
          snippet: scrubTextForLog(sample, 180, { scrubPii: true }),
        };
      }
    }
    for (const rule of SSRF_PATTERNS) {
      if (rule.re.test(sample)) {
        return {
          category: 'ssrf',
          indicator: rule.name,
          snippet: scrubTextForLog(sample, 180, { scrubPii: true }),
        };
      }
    }
  }
  return null;
}

async function trackDistinctSetInRedis(
  redis: RedisLike,
  key: string,
  member: string,
  windowSec: number,
  maxItems = 80,
): Promise<number> {
  try {
    const raw = await redis.get(key);
    const arr: string[] = raw ? (JSON.parse(raw) as string[]) : [];
    if (!arr.includes(member)) {
      if (arr.length < maxItems) {
        arr.push(member);
      }
      await redis.set(key, JSON.stringify(arr), 'EX', windowSec);
    }
    return arr.length;
  } catch {
    return 0;
  }
}

export interface SecurityMonitorService {
  recordAppError(input: RecordAppErrorInput): Promise<string | null>;
  recordSecurityEvent(input: RecordSecurityEventInput): Promise<string | null>;
  isIpTemporarilyBlocked(rawIp: string | null | undefined): Promise<IpBlockInfo>;
  autoBlockIpTemporarily(input: {
    ipAddress: string;
    durationMinutes: number;
    reason: string;
  }): Promise<void>;
  blockIpTemporarily(input: {
    ipAddress: string;
    durationMinutes: number;
    reason: string;
    adminId: string;
    eventId?: string | null;
    auditCtx: RequestAuditContext;
  }): Promise<{ id: string; ipAddress: string; expiresAt: string }>;
  unblockIp(input: {
    blockId: string;
    adminId: string;
    auditCtx: RequestAuditContext;
  }): Promise<boolean>;
  revokeAllUserSessions(input: {
    userId: string;
    reason: string;
    adminId: string;
    eventId?: string | null;
    auditCtx: RequestAuditContext;
    invalidateUserCache: (userId: string) => Promise<void>;
  }): Promise<{ ok: boolean; revokedTokens: number; revokedAfter: string } | null>;
  trackPasswordFailure(input: {
    ip: string;
    emailLower: string;
    userAgent?: string | null;
  }): Promise<void>;
  inspectResponseBehavior(input: {
    ip: string;
    method: string;
    rawUrl: string;
    statusCode: number;
    userId?: string | null;
    userAgent?: string | null;
  }): Promise<void>;
  recordDomainAnomaly(input: {
    eventType: 'gps_speed_anomaly' | 'leaderboard_manipulation';
    severity: SecuritySeverity;
    riskScore: number;
    ip?: string | null;
    userId: string;
    endpoint: string;
    userAgent?: string | null;
    summary: string;
    metadata?: Record<string, unknown>;
  }): Promise<void>;
}

export function createSecurityMonitor(
  db: DbPoolLike,
  redis: RedisLike,
  env: AppEnv,
): SecurityMonitorService {
  const isTest = env.NODE_ENV === 'test';
  const burstLimit10s = isTest ? 200 : 45;

  async function recordAppError(input: RecordAppErrorInput): Promise<string | null> {
    try {
      const cleanMessage = scrubTextForLog(input.message, 2000, { scrubPii: true }) || 'Unknown error';
      const cleanStack = input.stackTrace
        ? scrubTextForLog(input.stackTrace, 14_000, { scrubPii: true, allowNewlines: true })
        : null;
      const cleanRoute = input.route ? scrubTextForLog(input.route, 255, { scrubPii: true }) : null;
      const cleanCode = input.errorCode ? scrubTextForLog(input.errorCode, 120) : null;
      const fingerprint = computeErrorFingerprint({
        source: input.source,
        errorCode: cleanCode,
        message: cleanMessage,
        route: cleanRoute,
      });
      const ipHash = input.ip ? hashIpAddress(input.ip, env) : null;
      const safeMeta = redactStructuredValue(input.metadata ?? {}, {
        scrubPii: true,
        maxDepth: 4,
        maxStringLength: 400,
      });

      const res = await db.query<{ id: string }>(
        `INSERT INTO public.app_error_logs (
           source, level, error_code, message, stack_trace, fingerprint,
           route, http_method, http_status, user_id, ip_hash,
           app_version, platform, request_id, metadata
         )
         VALUES (
           $1, $2, $3, $4, $5, $6,
           $7, $8, $9, $10, $11,
           $12, $13, $14, $15::jsonb
         )
         RETURNING id`,
        [
          input.source,
          input.level,
          cleanCode,
          cleanMessage,
          cleanStack,
          fingerprint,
          cleanRoute,
          input.httpMethod ? input.httpMethod.slice(0, 16).toUpperCase() : null,
          input.httpStatus ?? null,
          input.userId ?? null,
          ipHash,
          input.appVersion ? scrubTextForLog(input.appVersion, 64) : null,
          input.platform ?? (input.source === 'backend' ? 'node' : input.source === 'web' ? 'web' : null),
          input.requestId ? scrubTextForLog(input.requestId, 128) : null,
          JSON.stringify(safeMeta ?? {}),
        ],
      );
      return res.rows[0]?.id ?? null;
    } catch {
      return null;
    }
  }

  async function recordSecurityEvent(input: RecordSecurityEventInput): Promise<string | null> {
    try {
      const normalizedIp = normalizeIp(input.ip);
      const ipHash = hashIpAddress(normalizedIp, env);
      const cleanEndpoint = scrubTextForLog(input.targetEndpoint, 255, { scrubPii: true }) || '/';
      const cleanUa = input.userAgent ? scrubTextForLog(input.userAgent, 512) : null;
      const cleanSummary =
        scrubTextForLog(input.evidenceSummary, 1000, { scrubPii: true }) || 'Anomali terdeteksi.';
      const score = Math.min(100, Math.max(0, Math.round(input.riskScore)));

      const dedupeSec = input.dedupeWindowSec ?? 0;
      if (dedupeSec > 0) {
        const dedupeKey = `sec:dedupe:${input.eventType}:${ipHash}:${cleanEndpoint.slice(0, 64)}`;
        if (typeof redis.incr === 'function') {
          const count = await redis.incr(dedupeKey);
          if (count === 1) {
            await redis.expire?.(dedupeKey, dedupeSec);
          } else {
            return null;
          }
        } else {
          const seen = await redis.get(dedupeKey);
          if (seen) return null;
          await redis.set(dedupeKey, '1', 'EX', dedupeSec);
        }
      }

      const safeMeta = redactStructuredValue(input.evidenceMetadata ?? {}, {
        scrubPii: true,
        maxDepth: 4,
        maxStringLength: 350,
      });

      const res = await db.query<{ id: string }>(
        `INSERT INTO public.security_events (
           event_type, severity, risk_score, ip_address, ip_hash, user_id,
           http_method, target_endpoint, user_agent, evidence_summary, evidence_metadata
         )
         VALUES (
           $1, $2, $3, $4::inet, $5, $6,
           $7, $8, $9, $10, $11::jsonb
         )
         RETURNING id`,
        [
          input.eventType,
          input.severity,
          score,
          normalizedIp,
          ipHash,
          input.userId ?? null,
          input.httpMethod ? input.httpMethod.slice(0, 16).toUpperCase() : null,
          cleanEndpoint,
          cleanUa,
          cleanSummary,
          JSON.stringify(safeMeta ?? {}),
        ],
      );
      return res.rows[0]?.id ?? null;
    } catch {
      return null;
    }
  }

  async function isIpTemporarilyBlocked(rawIp: string | null | undefined): Promise<IpBlockInfo> {
    const cleanIp = normalizeIp(rawIp);
    if (!cleanIp) return { blocked: false };
    const ipHash = hashIpAddress(cleanIp, env);
    const cacheKey = `sec:ipblock:${ipHash}`;

    try {
      const cached = await redis.get(cacheKey);
      if (cached === '0') {
        return { blocked: false };
      }
      if (cached) {
        const parsed = JSON.parse(cached) as { reason?: string; expiresAt?: string };
        const expMs = parsed.expiresAt ? Date.parse(parsed.expiresAt) : 0;
        if (expMs > Date.now()) {
          return {
            blocked: true,
            reason: parsed.reason,
            expiresAt: parsed.expiresAt,
            retryAfterSec: Math.max(1, Math.ceil((expMs - Date.now()) / 1000)),
          };
        }
      }
    } catch {
      // fall through to DB check
    }

    try {
      const res = await db.query<{ reason: string; expires_at: string | Date }>(
        `SELECT reason, expires_at
         FROM public.blocked_ips
         WHERE ip_address = $1::inet
           AND revoked_at IS NULL
           AND expires_at > now()
         ORDER BY expires_at DESC
         LIMIT 1`,
        [cleanIp],
      );
      const row = res.rows[0];
      if (!row || !row.expires_at) {
        await redis.set(cacheKey, '0', 'EX', 15);
        return { blocked: false };
      }
      const expiresIso =
        row.expires_at instanceof Date ? row.expires_at.toISOString() : String(row.expires_at);
      const expMs = Date.parse(expiresIso);
      if (!Number.isFinite(expMs) || expMs <= Date.now()) {
        await redis.set(cacheKey, '0', 'EX', 15);
        return { blocked: false };
      }
      const retryAfterSec = Math.max(1, Math.ceil((expMs - Date.now()) / 1000));
      await redis.set(
        cacheKey,
        JSON.stringify({ reason: row.reason, expiresAt: expiresIso }),
        'EX',
        Math.min(retryAfterSec, 3600),
      );
      return {
        blocked: true,
        reason: row.reason,
        expiresAt: expiresIso,
        retryAfterSec,
      };
    } catch {
      return { blocked: false };
    }
  }

  async function autoBlockIpTemporarily(input: {
    ipAddress: string;
    durationMinutes: number;
    reason: string;
  }): Promise<void> {
    const cleanIp = normalizeIp(input.ipAddress);
    if (!cleanIp) return;
    const ipHash = hashIpAddress(cleanIp, env);
    const durationMin = Math.min(1440, Math.max(5, Math.trunc(input.durationMinutes)));
    const expiresAt = new Date(Date.now() + durationMin * 60_000).toISOString();
    const cleanReason = scrubTextForLog(input.reason, 500);

    try {
      await redis.set(
        `sec:ipblock:${ipHash}`,
        JSON.stringify({ reason: cleanReason, expiresAt }),
        'EX',
        durationMin * 60,
      );
    } catch {
      // ignore redis write error
    }

    try {
      await db.query(
        `INSERT INTO public.blocked_ips (ip_address, ip_hash, reason, blocked_by, auto_blocked, expires_at)
         VALUES ($1::inet, $2, $3, NULL, true, $4::timestamptz)`,
        [cleanIp, ipHash, cleanReason, expiresAt],
      );
    } catch {
      // Non-fatal if DB migration hasn't dropped NOT NULL yet or in minimal mock DBs
    }
  }

  async function blockIpTemporarily(input: {
    ipAddress: string;
    durationMinutes: number;
    reason: string;
    adminId: string;
    eventId?: string | null;
    auditCtx: RequestAuditContext;
  }): Promise<{ id: string; ipAddress: string; expiresAt: string }> {
    const cleanIp = normalizeIp(input.ipAddress);
    if (!cleanIp) {
      throw Object.assign(new Error('Alamat IP tidak valid.'), { statusCode: 400, code: 'INVALID_IP' });
    }
    const ipHash = hashIpAddress(cleanIp, env);
    const durationMin = Math.min(10_080, Math.max(5, Math.trunc(input.durationMinutes)));
    const expiresAt = new Date(Date.now() + durationMin * 60_000).toISOString();
    const cleanReason = scrubTextForLog(input.reason, 500);

    const inserted = await withTransaction(db, async (tx) => {
      const res = await tx.query<{ id: string; expires_at: string | Date }>(
        `INSERT INTO public.blocked_ips (ip_address, ip_hash, reason, blocked_by, expires_at)
         VALUES ($1::inet, $2, $3, $4, $5::timestamptz)
         RETURNING id, expires_at`,
        [cleanIp, ipHash, cleanReason, input.adminId, expiresAt],
      );
      const blockRow = res.rows[0];

      if (input.eventId) {
        await tx.query(
          `UPDATE public.security_events
           SET status = 'mitigated',
               mitigated_action = 'ip_blocked',
               handled_by = $2,
               handled_at = now(),
               handler_notes = coalesce(handler_notes, $3)
           WHERE id = $1`,
          [input.eventId, input.adminId, `IP diblokir sementara (${durationMin} menit): ${cleanReason}`],
        );
      }

      await recordAdminAudit(tx, {
        adminId: input.adminId,
        action: 'security.ip_blocked',
        targetTable: 'blocked_ips',
        targetId: blockRow?.id ?? ipHash.slice(0, 24),
        beforeSnapshot: null,
        afterSnapshot: {
          ip_address: cleanIp,
          ip_hash: ipHash,
          reason: cleanReason,
          duration_minutes: durationMin,
          expires_at: expiresAt,
        },
        metadata: { event_id: input.eventId ?? null },
        ipAddress: input.auditCtx.ipAddress,
        userAgent: input.auditCtx.userAgent,
      });

      return {
        id: blockRow?.id ?? '',
        ipAddress: cleanIp,
        expiresAt,
      };
    });

    await redis.set(
      `sec:ipblock:${ipHash}`,
      JSON.stringify({ reason: cleanReason, expiresAt }),
      'EX',
      durationMin * 60,
    );

    return inserted;
  }

  async function unblockIp(input: {
    blockId: string;
    adminId: string;
    auditCtx: RequestAuditContext;
  }): Promise<boolean> {
    const result = await withTransaction(db, async (tx) => {
      const res = await tx.query<{
        id: string;
        ip_address: string;
        ip_hash: string;
        reason: string;
        expires_at: string;
      }>(
        `UPDATE public.blocked_ips
         SET revoked_at = now(), revoked_by = $2
         WHERE id = $1 AND revoked_at IS NULL
         RETURNING id, ip_address::text, ip_hash, reason, expires_at::text`,
        [input.blockId, input.adminId],
      );
      const row = res.rows[0];
      if (!row) return null;

      await recordAdminAudit(tx, {
        adminId: input.adminId,
        action: 'security.ip_unblocked',
        targetTable: 'blocked_ips',
        targetId: row.id,
        beforeSnapshot: row,
        afterSnapshot: { ...row, revoked_by: input.adminId },
        ipAddress: input.auditCtx.ipAddress,
        userAgent: input.auditCtx.userAgent,
      });
      return row;
    });

    if (!result) return false;
    await redis.del(`sec:ipblock:${result.ip_hash}`);
    return true;
  }

  async function revokeAllUserSessions(input: {
    userId: string;
    reason: string;
    adminId: string;
    eventId?: string | null;
    auditCtx: RequestAuditContext;
    invalidateUserCache: (userId: string) => Promise<void>;
  }): Promise<{ ok: boolean; revokedTokens: number; revokedAfter: string } | null> {
    const nowEpochSec = Math.floor(Date.now() / 1000);
    const nowIso = new Date(nowEpochSec * 1000).toISOString();
    const cleanReason = scrubTextForLog(input.reason, 500);

    const outcome = await withTransaction(db, async (tx) => {
      const profileRes = await tx.query<{
        id: string;
        username: string | null;
        role: string;
        sessions_revoked_after: string | null;
      }>(
        `SELECT id, username, role, sessions_revoked_after::text
         FROM public.profiles
         WHERE id = $1
         FOR UPDATE`,
        [input.userId],
      );
      const beforeProfile = profileRes.rows[0];
      if (!beforeProfile) return null;

      await tx.query(
        `UPDATE public.profiles
         SET sessions_revoked_after = $2::timestamptz,
             updated_at = now()
         WHERE id = $1`,
        [input.userId, nowIso],
      );

      const rtRes = await tx.query(
        `UPDATE public.auth_refresh_tokens
         SET revoked_at = now()
         WHERE user_id = $1 AND revoked_at IS NULL`,
        [input.userId],
      );
      const revokedTokens = rtRes.rowCount ?? 0;

      // Also revoke any dedicated DB admin sessions owned by this user
      try {
        await tx.query(
          `UPDATE public.admin_sessions
           SET revoked_at = now()
           WHERE user_id = $1 AND revoked_at IS NULL`,
          [input.userId],
        );
      } catch {
        // Non-fatal in minimal test schemas without admin_sessions
      }

      if (input.eventId) {
        await tx.query(
          `UPDATE public.security_events
           SET status = 'mitigated',
               mitigated_action = 'sessions_revoked',
               handled_by = $2,
               handled_at = now(),
               handler_notes = coalesce(handler_notes, $3)
           WHERE id = $1`,
          [input.eventId, input.adminId, `Semua sesi user dicabut: ${cleanReason}`],
        );
      }

      await recordAdminAudit(tx, {
        adminId: input.adminId,
        action: 'security.sessions_revoked',
        targetTable: 'profiles',
        targetId: input.userId,
        beforeSnapshot: beforeProfile,
        afterSnapshot: {
          ...beforeProfile,
          sessions_revoked_after: nowIso,
          revoked_refresh_tokens: revokedTokens,
        },
        metadata: {
          reason: cleanReason,
          event_id: input.eventId ?? null,
          revoked_refresh_tokens: revokedTokens,
        },
        ipAddress: input.auditCtx.ipAddress,
        userAgent: input.auditCtx.userAgent,
      });

      return { ok: true, revokedTokens, revokedAfter: nowIso };
    });

    if (!outcome) return null;
    await redis.set(
      `auth:revoked_after:${input.userId}`,
      String(nowEpochSec),
      'EX',
      env.JWT_ACCESS_TTL_SEC + 300,
    );
    await input.invalidateUserCache(input.userId);
    return outcome;
  }

  async function trackPasswordFailure(input: {
    ip: string;
    emailLower: string;
    userAgent?: string | null;
  }): Promise<void> {
    const ipHash = hashIpAddress(input.ip, env);
    const totalFails = await incrementRateCounter(redis, `sec:pwfail_ip:${ipHash}`, 300);
    const distinctEmails = await trackDistinctSetInRedis(
      redis,
      `sec:pwspray:${ipHash}`,
      hashIdentifier(input.emailLower, env).slice(0, 16),
      300,
    );

    if (distinctEmails >= 5) {
      await recordSecurityEvent({
        eventType: 'auth_bruteforce',
        severity: 'critical',
        riskScore: 92,
        ip: input.ip,
        httpMethod: 'POST',
        targetEndpoint: '/v1/auth/password',
        userAgent: input.userAgent,
        evidenceSummary: `Indikasi credential stuffing / password spray: ${distinctEmails} akun berbeda gagal login dari satu IP dalam 5 menit (${totalFails} percobaan).`,
        evidenceMetadata: {
          distinct_target_accounts: distinctEmails,
          total_failures_5m: totalFails,
          pattern: 'credential_stuffing',
        },
        dedupeWindowSec: 120,
      });
    } else if (totalFails >= 8) {
      await recordSecurityEvent({
        eventType: 'auth_bruteforce',
        severity: 'high',
        riskScore: 80,
        ip: input.ip,
        httpMethod: 'POST',
        targetEndpoint: '/v1/auth/password',
        userAgent: input.userAgent,
        evidenceSummary: `Percobaan brute-force login: ${totalFails} kegagalan autentikasi dalam 5 menit dari satu IP.`,
        evidenceMetadata: {
          total_failures_5m: totalFails,
          pattern: 'password_bruteforce',
        },
        dedupeWindowSec: 120,
      });
    }
  }

  async function inspectResponseBehavior(input: {
    ip: string;
    method: string;
    rawUrl: string;
    statusCode: number;
    userId?: string | null;
    userAgent?: string | null;
  }): Promise<void> {
    const pathOnly = (input.rawUrl.split('?')[0] ?? '/').slice(0, 200);
    if (pathOnly === '/health') return;
    const ipHash = hashIpAddress(input.ip, env);

    // 1. Scanner / automated tool User-Agent detection
    if (input.userAgent && SCANNER_UA_PATTERN.test(input.userAgent)) {
      const matched = input.userAgent.match(SCANNER_UA_PATTERN)?.[0] ?? 'scanner';
      await recordSecurityEvent({
        eventType: 'scraper_anomaly',
        severity: 'high',
        riskScore: 84,
        ip: input.ip,
        userId: input.userId,
        httpMethod: input.method,
        targetEndpoint: pathOnly,
        userAgent: input.userAgent,
        evidenceSummary: `Terdeteksi User-Agent pemindai otomatis (${matched}) mengakses endpoint API.`,
        evidenceMetadata: { scanner_signature: matched, status_code: input.statusCode },
        dedupeWindowSec: 180,
      });
    }

    // 2. Lonjakan 401/403/429
    if (input.statusCode === 401 || input.statusCode === 403) {
      const hits = await incrementRateCounter(redis, `sec:autherr:${ipHash}`, 300);
      if (hits >= 10) {
        await recordSecurityEvent({
          eventType: 'auth_bruteforce',
          severity: hits >= 25 ? 'critical' : 'high',
          riskScore: hits >= 25 ? 90 : 76,
          ip: input.ip,
          userId: input.userId,
          httpMethod: input.method,
          targetEndpoint: pathOnly,
          userAgent: input.userAgent,
          evidenceSummary: `Lonjakan respons ${input.statusCode}: ${hits} kegagalan otorisasi dalam 5 menit dari satu IP.`,
          evidenceMetadata: { status_code: input.statusCode, count_5m: hits },
          dedupeWindowSec: 120,
        });
      }
    } else if (input.statusCode === 429) {
      const hits429 = await incrementRateCounter(redis, `sec:429:${ipHash}`, 300);
      if (hits429 >= 5) {
        await recordSecurityEvent({
          eventType: 'rate_limit_spike',
          severity: hits429 >= 15 ? 'high' : 'medium',
          riskScore: hits429 >= 15 ? 78 : 62,
          ip: input.ip,
          userId: input.userId,
          httpMethod: input.method,
          targetEndpoint: pathOnly,
          userAgent: input.userAgent,
          evidenceSummary: `Lonjakan 429 Too Many Requests (${hits429}x dalam 5 menit) mengindikasikan skrip otomatis atau penyalahgunaan rate-limit.`,
          evidenceMetadata: { count_5m: hits429 },
          dedupeWindowSec: 120,
        });
      }
    }

    // 3. Unhuman velocity & unusual endpoint rotation (AI scraper / scanner)
    const burst10s = await incrementRateCounter(redis, `sec:burst10:${ipHash}`, 10);
    if (burst10s >= burstLimit10s) {
      await recordSecurityEvent({
        eventType: 'scraper_anomaly',
        severity: 'high',
        riskScore: 78,
        ip: input.ip,
        userId: input.userId,
        httpMethod: input.method,
        targetEndpoint: pathOnly,
        userAgent: input.userAgent,
        evidenceSummary: `Kecepatan permintaan tidak manusiawi: ${burst10s} request dalam 10 detik dari satu IP.`,
        evidenceMetadata: { requests_per_10s: burst10s },
        dedupeWindowSec: 90,
      });
    }

    const normalizedPathBucket = pathOnly.replace(
      /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi,
      ':uuid',
    );
    const distinctPaths = await trackDistinctSetInRedis(
      redis,
      `sec:ep_rot:${ipHash}`,
      `${input.method}:${normalizedPathBucket}`,
      60,
      40,
    );
    if (distinctPaths >= 20) {
      await recordSecurityEvent({
        eventType: 'scraper_anomaly',
        severity: 'medium',
        riskScore: 68,
        ip: input.ip,
        userId: input.userId,
        httpMethod: input.method,
        targetEndpoint: pathOnly,
        userAgent: input.userAgent,
        evidenceSummary: `Pola rotasi endpoint tak lazim: ${distinctPaths} rute unik dipindai dalam 60 detik oleh satu IP.`,
        evidenceMetadata: { distinct_endpoints_60s: distinctPaths },
        dedupeWindowSec: 180,
      });
    }

    if (input.statusCode === 404) {
      const notFound60s = await incrementRateCounter(redis, `sec:404:${ipHash}`, 60);
      if (notFound60s >= 12) {
        await recordSecurityEvent({
          eventType: 'scraper_anomaly',
          severity: 'medium',
          riskScore: 65,
          ip: input.ip,
          userId: input.userId,
          httpMethod: input.method,
          targetEndpoint: pathOnly,
          userAgent: input.userAgent,
          evidenceSummary: `Pemindaian rute 404 beruntun: ${notFound60s} permintaan gagal 404 dalam 60 detik.`,
          evidenceMetadata: { not_found_60s: notFound60s },
          dedupeWindowSec: 120,
        });
      }
    }

    // 4. IDOR / Sequential ID enumeration
    const objMatch = pathOnly.match(OBJECT_ID_PATH_RE);
    if (objMatch && objMatch[1]) {
      const actorKey = input.userId ? `u:${input.userId}` : `ip:${ipHash}`;
      const distinctIds = await trackDistinctSetInRedis(
        redis,
        `sec:enum:${actorKey}`,
        objMatch[1],
        60,
        50,
      );
      let deniedIds = 0;
      if (input.statusCode === 403 || input.statusCode === 404) {
        deniedIds = await incrementRateCounter(redis, `sec:enum_deny:${actorKey}`, 60);
      }
      if ((distinctIds >= 15 && deniedIds >= 4) || distinctIds >= 25) {
        await recordSecurityEvent({
          eventType: 'idor_enumeration',
          severity: 'high',
          riskScore: deniedIds >= 4 ? 85 : 74,
          ip: input.ip,
          userId: input.userId,
          httpMethod: input.method,
          targetEndpoint: pathOnly,
          userAgent: input.userAgent,
          evidenceSummary: `Indikasi enumerasi ID/IDOR beruntun: ${distinctIds} ID objek berbeda diakses dalam 60 detik (${deniedIds} ditolak 403/404).`,
          evidenceMetadata: {
            distinct_object_ids_60s: distinctIds,
            denied_requests_60s: deniedIds,
          },
          dedupeWindowSec: 120,
        });
      }
    }
  }

  async function recordDomainAnomaly(input: {
    eventType: 'gps_speed_anomaly' | 'leaderboard_manipulation';
    severity: SecuritySeverity;
    riskScore: number;
    ip?: string | null;
    userId: string;
    endpoint: string;
    userAgent?: string | null;
    summary: string;
    metadata?: Record<string, unknown>;
  }): Promise<void> {
    await recordSecurityEvent({
      eventType: input.eventType,
      severity: input.severity,
      riskScore: input.riskScore,
      ip: input.ip,
      userId: input.userId,
      httpMethod: 'POST',
      targetEndpoint: input.endpoint,
      userAgent: input.userAgent,
      evidenceSummary: input.summary,
      evidenceMetadata: input.metadata,
      dedupeWindowSec: 0,
    });
  }

  return {
    recordAppError,
    recordSecurityEvent,
    isIpTemporarilyBlocked,
    autoBlockIpTemporarily,
    blockIpTemporarily,
    unblockIp,
    revokeAllUserSessions,
    trackPasswordFailure,
    inspectResponseBehavior,
    recordDomainAnomaly,
  };
}
