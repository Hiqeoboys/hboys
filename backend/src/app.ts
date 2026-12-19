import cookie from '@fastify/cookie';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import websocket from '@fastify/websocket';
import Fastify, { type FastifyInstance } from 'fastify';
import type { AppEnv } from './config/env.js';
import type { DbPoolLike } from './db/pool.js';
import { createAuthGuards } from './middleware/auth.js';
import { registerPrototypePollutionGuard } from './middleware/inputSanitizer.js';
import { registerSecurityGuard } from './middleware/securityGuard.js';
import type { RedisLike } from './redis/client.js';
import { registerAchievementRoutes } from './routes/achievements.js';
import { registerAdminRoutes } from './routes/admin.js';
import { registerAdminAuthRoutes } from './routes/adminAuth.js';
import { registerAdminDatabaseRoutes } from './routes/adminDatabase.js';
import { registerAuthRoutes } from './routes/auth.js';
import { registerCatalogRoutes } from './routes/catalog.js';
import { registerCommunityRoutes } from './routes/communities.js';
import type { AppDeps } from './routes/deps.js';
import { registerFriendAndReportRoutes } from './routes/friends.js';
import { registerHealthRoutes } from './routes/health.js';
import { registerHikeRoutes } from './routes/hikes.js';
import { registerJejakRoutes } from './routes/jejak.js';
import { registerMediaRoutes } from './routes/media.js';
import { registerMonitoringRoutes } from './routes/monitoring.js';
import { registerNotificationRoutes } from './routes/notifications.js';
import { registerPlusRoutes } from './routes/plus.js';
import { registerPresenceRoutes } from './routes/presence.js';
import { registerProfileRoutes } from './routes/profiles.js';
import { registerSafetyRoutes } from './routes/safety.js';
import { registerStravaRoutes } from './routes/strava.js';
import { registerWsRoutes } from './routes/ws.js';
import { resolveTrustedClientIp } from './services/adminSecurity.js';
import { createOAuthVerifier, type OAuthVerifier } from './services/oauth.js';
import { createR2Service, type R2Service } from './services/r2.js';
import { createSecurityMonitor } from './services/securityMonitor.js';

export interface BuildAppOptions {
  env: AppEnv;
  db: DbPoolLike;
  adminDb?: DbPoolLike;
  adminDbIsolated?: boolean;
  redis: RedisLike;
  r2?: R2Service;
  oauth?: OAuthVerifier;
  logger?: boolean;
}

const PG_ERROR_CODE_RE = /^[0-9A-Z]{5}$/;
const SQL_LEAK_RE =
  /(syntax error at or near|violates .* constraint|duplicate key value|relation ".*"|column ".*"|pg_catalog|ERROR:\s|SELECT .* FROM|INSERT INTO|UPDATE .* SET)/i;

export async function buildApp(opts: BuildAppOptions): Promise<FastifyInstance> {
  const enableLogger = opts.logger ?? opts.env.NODE_ENV !== 'test';
  const app = Fastify({
    logger: enableLogger
      ? {
          redact: {
            paths: [
              'req.headers.authorization',
              'req.headers.cookie',
              'req.headers["x-hiqeo-admin-session"]',
              'req.headers["x-hiqeo-signature"]',
              'req.headers["cf-access-jwt-assertion"]',
              'res.headers["set-cookie"]',
            ],
            censor: '[REDACTED]',
          },
        }
      : false,
    bodyLimit: 2 * 1024 * 1024,
    trustProxy: 'loopback, linklocal, uniquelocal',
    onProtoPoisoning: 'error',
    onConstructorPoisoning: 'error',
  });

  // Preserve exact raw JSON body string for BFF HMAC-SHA256 verification and still enforce prototype poisoning errors
  app.removeContentTypeParser('application/json');
  app.addContentTypeParser(
    'application/json',
    { parseAs: 'string' },
    (request, raw, done) => {
      const text = typeof raw === 'string' ? raw : '';
      request.rawBodyText = text;
      if (!text.trim()) {
        done(null, {});
        return;
      }
      if (/"(?:__proto__|constructor|prototype)"\s*:/.test(text)) {
        done(
          Object.assign(new Error('Payload mengandung properti terlarang.'), {
            statusCode: 400,
            code: 'FORBIDDEN_PROTOTYPE_KEY',
          }),
        );
        return;
      }
      try {
        done(null, JSON.parse(text));
      } catch {
        done(
          Object.assign(new Error('Format JSON tidak valid.'), {
            statusCode: 400,
            code: 'INVALID_JSON',
          }),
        );
      }
    },
  );

  await app.register(cors, {
    origin: opts.env.corsAllowedOrigins.length > 0 ? opts.env.corsAllowedOrigins : false,
    credentials: true,
  });
  await app.register(cookie);
  await app.register(websocket);

  const isRealRedis =
    typeof (opts.redis as unknown as { defineCommand?: unknown }).defineCommand === 'function';
  await app.register(rateLimit, {
    max: opts.env.NODE_ENV === 'test' ? 1000 : 180,
    timeWindow: '1 minute',
    keyGenerator: (request) => resolveTrustedClientIp(request, opts.env),
    ...(isRealRedis ? { redis: opts.redis as never } : {}),
  });

  const securityMonitor = createSecurityMonitor(opts.db, opts.redis, opts.env);
  const deps: AppDeps = {
    env: opts.env,
    db: opts.db,
    adminDb: opts.adminDb ?? opts.db,
    adminDbIsolated: opts.adminDbIsolated ?? Boolean(opts.adminDb && opts.adminDb !== opts.db),
    redis: opts.redis,
    r2: opts.r2 ?? createR2Service(opts.env),
    oauth: opts.oauth ?? createOAuthVerifier(opts.env),
    guards: createAuthGuards(opts.db, opts.redis, opts.env, securityMonitor),
    securityMonitor,
  };

  registerSecurityGuard(app, securityMonitor, opts.redis, opts.env);
  registerPrototypePollutionGuard(app, securityMonitor, opts.env);

  app.setErrorHandler((err, request, reply) => {
    const typed = err as Error & {
      statusCode?: number;
      code?: string;
      constraint?: string;
      table?: string;
      schema?: string;
      detail?: string;
      routine?: string;
    };
    const isPgError =
      (typeof typed.code === 'string' && PG_ERROR_CODE_RE.test(typed.code)) ||
      Boolean(typed.constraint || typed.table || typed.schema || typed.routine);
    const status =
      isPgError
        ? 500
        : typed.statusCode && typed.statusCode >= 400 && typed.statusCode < 600
          ? typed.statusCode
          : 500;
    const clientIp = request.trustedIp ?? resolveTrustedClientIp(request, opts.env);

    if (status >= 500 || isPgError) {
      app.log.error(err);
      void securityMonitor.recordAppError({
        source: 'backend',
        level: status >= 500 ? 'error' : 'warn',
        errorCode: typed.code ?? 'INTERNAL_SERVER_ERROR',
        message: typed.message || 'Unhandled server error',
        stackTrace: typed.stack ?? null,
        route: (request.raw.url ?? request.url ?? '/').split('?')[0],
        httpMethod: request.method,
        httpStatus: status,
        userId: request.authUser?.id ?? null,
        ip: clientIp,
        platform: 'node',
        requestId: request.id,
        metadata: {
          pg_error: isPgError,
          err_name: typed.name,
        },
      });
      return reply.code(500).send({
        code: 'INTERNAL_SERVER_ERROR',
        message: 'Terjadi kesalahan internal server.',
      });
    }

    if (typed.code === 'FORBIDDEN_PROTOTYPE_KEY') {
      void securityMonitor.recordSecurityEvent({
        eventType: 'injection_probe',
        severity: 'critical',
        riskScore: 95,
        ip: clientIp,
        userId: request.authUser?.id ?? null,
        httpMethod: request.method,
        targetEndpoint: (request.raw.url ?? request.url ?? '/').split('?')[0] ?? '/',
        userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
        evidenceSummary: 'Percobaan prototype pollution ditolak pada parser JSON.',
        evidenceMetadata: { probe_category: 'prototype_pollution', stage: 'json_parser' },
        dedupeWindowSec: 30,
      });
    }

    // Never leak SQL statements, PostgreSQL constraint names, or stack traces in 4xx responses either
    const rawMsg = typeof typed.message === 'string' ? typed.message : 'Permintaan tidak valid.';
    const safeMsg =
      SQL_LEAK_RE.test(rawMsg) || rawMsg.includes('\n    at ')
        ? 'Permintaan tidak dapat diproses.'
        : rawMsg;

    return reply.code(status).send({
      code:
        typed.code && !PG_ERROR_CODE_RE.test(typed.code)
          ? typed.code
          : 'REQUEST_ERROR',
      message: safeMsg,
    });
  });

  await registerHealthRoutes(app, deps);
  await registerAuthRoutes(app, deps);
  await registerProfileRoutes(app, deps);
  await registerPresenceRoutes(app, deps);
  await registerCatalogRoutes(app, deps);
  await registerPlusRoutes(app, deps);
  await registerHikeRoutes(app, deps);
  await registerAchievementRoutes(app, deps);
  await registerCommunityRoutes(app, deps);
  await registerFriendAndReportRoutes(app, deps);
  await registerNotificationRoutes(app, deps);
  await registerSafetyRoutes(app, deps);
  await registerStravaRoutes(app, deps);
  await registerMediaRoutes(app, deps);
  await registerJejakRoutes(app, deps);
  await registerAdminAuthRoutes(app, deps);
  await registerAdminRoutes(app, deps);
  await registerAdminDatabaseRoutes(app, deps);
  await registerMonitoringRoutes(app, deps);
  await registerWsRoutes(app, deps);

  return app;
}
