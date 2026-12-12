import cookie from '@fastify/cookie';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import websocket from '@fastify/websocket';
import Fastify, { type FastifyInstance } from 'fastify';
import type { AppEnv } from './config/env.js';
import type { DbPoolLike } from './db/pool.js';
import { createAuthGuards } from './middleware/auth.js';
import type { RedisLike } from './redis/client.js';
import { registerAdminRoutes } from './routes/admin.js';
import { registerAuthRoutes } from './routes/auth.js';
import { registerCatalogRoutes } from './routes/catalog.js';
import { registerCommunityRoutes } from './routes/communities.js';
import type { AppDeps } from './routes/deps.js';
import { registerFriendAndReportRoutes } from './routes/friends.js';
import { registerHealthRoutes } from './routes/health.js';
import { registerHikeRoutes } from './routes/hikes.js';
import { registerJejakRoutes } from './routes/jejak.js';
import { registerMediaRoutes } from './routes/media.js';
import { registerNotificationRoutes } from './routes/notifications.js';
import { registerPlusRoutes } from './routes/plus.js';
import { registerPresenceRoutes } from './routes/presence.js';
import { registerProfileRoutes } from './routes/profiles.js';
import { registerSafetyRoutes } from './routes/safety.js';
import { registerStravaRoutes } from './routes/strava.js';
import { registerWsRoutes } from './routes/ws.js';
import { createOAuthVerifier, type OAuthVerifier } from './services/oauth.js';
import { createR2Service, type R2Service } from './services/r2.js';

export interface BuildAppOptions {
  env: AppEnv;
  db: DbPoolLike;
  redis: RedisLike;
  r2?: R2Service;
  oauth?: OAuthVerifier;
  logger?: boolean;
}

export async function buildApp(opts: BuildAppOptions): Promise<FastifyInstance> {
  const enableLogger = opts.logger ?? opts.env.NODE_ENV !== 'test';
  const app = Fastify({
    logger: enableLogger
      ? {
          redact: {
            paths: [
              'req.headers.authorization',
              'req.headers.cookie',
              'res.headers["set-cookie"]',
            ],
            censor: '[REDACTED]',
          },
        }
      : false,
    bodyLimit: 2 * 1024 * 1024,
    trustProxy: 'loopback, linklocal, uniquelocal',
  });

  await app.register(cors, {
    origin: opts.env.corsAllowedOrigins.length > 0 ? opts.env.corsAllowedOrigins : false,
    credentials: true,
  });
  await app.register(cookie);
  await app.register(websocket);

  const isRealRedis =
    typeof (opts.redis as unknown as { defineCommand?: unknown }).defineCommand === 'function';
  await app.register(rateLimit, {
    max: opts.env.NODE_ENV === 'test' ? 1000 : 200,
    timeWindow: '1 minute',
    ...(isRealRedis ? { redis: opts.redis as never } : {}),
  });

  const deps: AppDeps = {
    env: opts.env,
    db: opts.db,
    redis: opts.redis,
    r2: opts.r2 ?? createR2Service(opts.env),
    oauth: opts.oauth ?? createOAuthVerifier(opts.env),
    guards: createAuthGuards(opts.db, opts.redis, opts.env),
  };

  app.setErrorHandler((err, _request, reply) => {
    const typed = err as Error & { statusCode?: number; code?: string };
    const status = typed.statusCode && typed.statusCode >= 400 ? typed.statusCode : 500;
    if (status >= 500) {
      app.log.error(err);
      return reply.code(status).send({
        code: 'INTERNAL_SERVER_ERROR',
        message: 'Terjadi kesalahan internal server.',
      });
    }
    return reply.code(status).send({
      code: typed.code ?? 'REQUEST_ERROR',
      message: typed.message,
    });
  });

  await registerHealthRoutes(app, deps);
  await registerAuthRoutes(app, deps);
  await registerProfileRoutes(app, deps);
  await registerPresenceRoutes(app, deps);
  await registerCatalogRoutes(app, deps);
  await registerPlusRoutes(app, deps);
  await registerHikeRoutes(app, deps);
  await registerCommunityRoutes(app, deps);
  await registerFriendAndReportRoutes(app, deps);
  await registerNotificationRoutes(app, deps);
  await registerSafetyRoutes(app, deps);
  await registerStravaRoutes(app, deps);
  await registerMediaRoutes(app, deps);
  await registerJejakRoutes(app, deps);
  await registerAdminRoutes(app, deps);
  await registerWsRoutes(app, deps);

  return app;
}
