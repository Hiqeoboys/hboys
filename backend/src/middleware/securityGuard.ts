import { timingSafeEqual } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import type { AppEnv } from '../config/env.js';
import { incrementRateCounter, type RedisLike } from '../redis/client.js';
import { resolveTrustedClientIp } from '../services/adminSecurity.js';
import { hashIpAddress } from '../services/privacyScrubber.js';
import {
  detectInjectionProbe,
  isHoneypotPath,
  type SecurityMonitorService,
} from '../services/securityMonitor.js';

const ACCOUNT_RATE_LIMIT_PER_MIN = 180;
const AUTH_ROUTE_LIMIT_PER_MIN = 20;
const ADMIN_ROUTE_LIMIT_PER_MIN = 90;
const MUTATING_METHODS = new Set(['POST', 'PUT', 'PATCH', 'DELETE']);

function readCookieFromHeader(rawCookie: string | undefined, name: string): string | null {
  if (!rawCookie) return null;
  for (const part of rawCookie.split(';')) {
    const idx = part.indexOf('=');
    if (idx <= 0) continue;
    if (part.slice(0, idx).trim() === name) {
      try {
        return decodeURIComponent(part.slice(idx + 1).trim());
      } catch {
        return part.slice(idx + 1).trim();
      }
    }
  }
  return null;
}

function constantTimeStrEqual(a: string, b: string): boolean {
  const aBuf = Buffer.from(a, 'utf8');
  const bBuf = Buffer.from(b, 'utf8');
  if (aBuf.length !== bBuf.length) return false;
  return timingSafeEqual(aBuf, bBuf);
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function registerSecurityGuard(
  app: FastifyInstance,
  monitor: SecurityMonitorService,
  redis: RedisLike,
  env: AppEnv,
): void {
  const isTest = env.NODE_ENV === 'test';

  // 1. Resolve trusted client IP (CF-Connecting-IP only behind local proxy), enforce IP blocklist,
  //    honeypot auto-block, tiered route rate limits, and progressive delay.
  app.addHook('onRequest', async (request, reply) => {
    const clientIp = resolveTrustedClientIp(request, env);
    request.trustedIp = clientIp;

    const rawUrl = request.raw.url ?? request.url ?? '/';
    const pathOnly = rawUrl.split('?')[0] ?? '/';

    if (pathOnly === '/health') {
      return;
    }

    // Enforce strict Origin allowlist & double-submit CSRF on mutating requests
    if (MUTATING_METHODS.has(request.method.toUpperCase())) {
      const originRaw = request.headers.origin;
      if (typeof originRaw === 'string' && originRaw.trim().length > 0) {
        const origin = originRaw.trim();
        if (
          origin === 'null' ||
          env.corsAllowedOrigins.length === 0 ||
          !env.corsAllowedOrigins.includes(origin)
        ) {
          return reply.code(403).send({
            code: 'FORBIDDEN_ORIGIN',
            message: 'Header Origin tidak diizinkan untuk operasi mutasi.',
          });
        }
      }

      const cookieHeader = typeof request.headers.cookie === 'string' ? request.headers.cookie : undefined;
      const hasBearer =
        typeof request.headers.authorization === 'string' &&
        request.headers.authorization.toLowerCase().startsWith('bearer ');
      const hasBffSig = typeof request.headers['x-hiqeo-signature'] === 'string';
      const hasAuthCookie = Boolean(
        readCookieFromHeader(cookieHeader, 'hiqeo_access_token') ||
          readCookieFromHeader(cookieHeader, '__Host-hiqeo_admin_session') ||
          readCookieFromHeader(cookieHeader, 'hiqeo_admin_session'),
      );
      if (hasAuthCookie && !hasBearer && !hasBffSig) {
        const csrfHeader =
          typeof request.headers['x-hiqeo-csrf'] === 'string'
            ? request.headers['x-hiqeo-csrf'].trim()
            : '';
        const csrfCookie = (
          readCookieFromHeader(cookieHeader, '__Host-hiqeo_admin_csrf') ||
          readCookieFromHeader(cookieHeader, 'hiqeo_admin_csrf') ||
          readCookieFromHeader(cookieHeader, 'hiqeo_csrf') ||
          ''
        ).trim();
        if (csrfHeader.length < 32 || csrfCookie.length < 32 || !constantTimeStrEqual(csrfHeader, csrfCookie)) {
          return reply.code(403).send({
            code: 'CSRF_TOKEN_INVALID',
            message: 'Verifikasi token CSRF gagal untuk sesi berbasis cookie.',
          });
        }
      }
    }

    const block = await monitor.isIpTemporarilyBlocked(clientIp);
    if (block.blocked) {
      if (block.retryAfterSec) {
        reply.header('Retry-After', String(block.retryAfterSec));
      }
      return reply.code(403).send({
        code: 'IP_TEMPORARILY_BLOCKED',
        message: 'Akses dari alamat IP ini diblokir sementara oleh sistem keamanan.',
        expiresAt: block.expiresAt ?? null,
      });
    }

    if (isHoneypotPath(rawUrl)) {
      await monitor.recordSecurityEvent({
        eventType: 'honeypot_hit',
        severity: 'high',
        riskScore: 90,
        ip: clientIp,
        httpMethod: request.method,
        targetEndpoint: pathOnly,
        userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
        evidenceSummary: `Akses terdeteksi ke rute decoy/honeypot (${pathOnly}) yang lazim dipindai bot/AI scanner.`,
        evidenceMetadata: { honeypot_path: pathOnly, auto_blocked: true },
        dedupeWindowSec: 30,
      });
      await monitor.autoBlockIpTemporarily({
        ipAddress: clientIp,
        durationMinutes: 30,
        reason: `Auto-block: akses honeypot ${pathOnly}`,
      });
      return reply.code(404).send({
        code: 'NOT_FOUND',
        message: 'Resource tidak ditemukan.',
      });
    }

    // Tiered strict rate limit for auth & admin namespaces + progressive tarpit delay
    if (!isTest) {
      const ipHash = hashIpAddress(clientIp, env);

      if (pathOnly.startsWith('/v1/auth/')) {
        const authHits = await incrementRateCounter(redis, `rl:auth:ip:${ipHash}`, 60);
        if (authHits > AUTH_ROUTE_LIMIT_PER_MIN) {
          return reply.code(429).send({
            code: 'AUTH_RATE_LIMITED',
            message: 'Terlalu banyak permintaan autentikasi. Coba lagi nanti.',
          });
        }
        if (authHits >= 6) {
          await sleep(Math.min(2500, (authHits - 5) * 200));
        }
      } else if (pathOnly.startsWith('/v1/admin/') || pathOnly.startsWith('/api/admin/')) {
        const adminHits = await incrementRateCounter(redis, `rl:admin:ip:${ipHash}`, 60);
        if (adminHits > ADMIN_ROUTE_LIMIT_PER_MIN) {
          return reply.code(429).send({
            code: 'ADMIN_RATE_LIMITED',
            message: 'Batas permintaan admin sementara tercapai.',
          });
        }
      }

      // Apply bounded progressive delay if IP recently accumulated auth/403/429 strikes
      try {
        const strikesRaw = await redis.get(`sec:autherr:${ipHash}`);
        const strikes = strikesRaw ? Number.parseInt(strikesRaw, 10) : 0;
        if (Number.isFinite(strikes) && strikes >= 4) {
          const delayMs = Math.min(2500, 150 * Math.pow(2, Math.min(4, strikes - 4)));
          await sleep(delayMs);
        }
      } catch {
        // non-fatal redis read
      }
    }
  });

  // 2. Per-account rate limit + URL/query/body injection probe detection
  app.addHook('preHandler', async (request, reply) => {
    const rawUrl = request.raw.url ?? request.url ?? '/';
    const pathOnly = rawUrl.split('?')[0] ?? '/';
    const clientIp = request.trustedIp ?? resolveTrustedClientIp(request, env);

    if (!isTest && request.authUser?.id && pathOnly !== '/health') {
      const accountHits = await incrementRateCounter(
        redis,
        `rl:acct:${request.authUser.id}`,
        60,
      );
      if (accountHits > ACCOUNT_RATE_LIMIT_PER_MIN) {
        return reply.code(429).send({
          code: 'ACCOUNT_RATE_LIMITED',
          message: 'Batas permintaan akun per menit tercapai. Tunggu sebentar.',
        });
      }
    }

    // Skip client error ingestion & admin monitoring reads to avoid self-triggering on stack traces
    if (
      pathOnly === '/health' ||
      pathOnly === '/v1/telemetry/errors' ||
      pathOnly.startsWith('/v1/admin/monitoring') ||
      pathOnly.startsWith('/api/admin/monitoring')
    ) {
      return;
    }

    const match = detectInjectionProbe({
      rawUrl,
      body: request.body,
    });
    if (!match) return;

    const severity = match.category === 'sqli' || match.category === 'ssrf' ? 'critical' : 'high';
    const riskScore =
      match.category === 'sqli'
        ? 92
        : match.category === 'ssrf'
          ? 90
          : match.category === 'path_traversal'
            ? 84
            : 78;

    await monitor.recordSecurityEvent({
      eventType: 'injection_probe',
      severity,
      riskScore,
      ip: clientIp,
      userId: request.authUser?.id ?? null,
      httpMethod: request.method,
      targetEndpoint: pathOnly,
      userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
      evidenceSummary: `Pola probe ${match.category.toUpperCase()} (${match.indicator}) terdeteksi pada permintaan ke ${pathOnly}.`,
      evidenceMetadata: {
        probe_category: match.category,
        indicator: match.indicator,
        redacted_snippet: match.snippet,
      },
      dedupeWindowSec: 30,
    });
  });

  // 3. Observe response status codes & velocity patterns asynchronously without delaying replies
  app.addHook('onResponse', (request, reply, done) => {
    const rawUrl = request.raw.url ?? request.url ?? '/';
    const clientIp = request.trustedIp ?? resolveTrustedClientIp(request, env);
    void monitor
      .inspectResponseBehavior({
        ip: clientIp,
        method: request.method,
        rawUrl,
        statusCode: reply.statusCode,
        userId: request.authUser?.id ?? null,
        userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
      })
      .catch(() => {});
    done();
  });
}
