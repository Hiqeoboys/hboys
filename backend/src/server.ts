import { loadEnv } from './config/env.js';
import { createAdminPool, createPool } from './db/pool.js';
import { createRedis } from './redis/client.js';
import { createSecurityMonitor } from './services/securityMonitor.js';
import { buildApp } from './app.js';

async function main(): Promise<void> {
  const env = loadEnv();
  const poolOpts = {
    statementTimeoutMs: env.PG_STATEMENT_TIMEOUT_MS,
    idleInTransactionTimeoutMs: env.PG_IDLE_IN_TX_TIMEOUT_MS,
    sslMode: env.PG_SSL_MODE,
    sslCaPath: env.PG_SSL_CA_PATH || undefined,
  };
  const db = createPool(env.DATABASE_URL, env.PG_POOL_MAX, poolOpts);
  const adminDb = env.ADMIN_DATABASE_URL
    ? createAdminPool(env.ADMIN_DATABASE_URL, env.ADMIN_PG_POOL_MAX, poolOpts)
    : db;
  const adminDbIsolated = Boolean(env.ADMIN_DATABASE_URL);
  const redis = createRedis(env.REDIS_URL);
  const processErrorMonitor = createSecurityMonitor(db, redis, env);

  const app = await buildApp({
    env,
    db,
    adminDb,
    adminDbIsolated,
    redis,
    logger: true,
  });

  if (!adminDbIsolated) {
    app.log.warn(
      'ADMIN_DATABASE_URL belum disetel; Database Explorer menggunakan pool fallback utama. Setel role hiqeo_admin_panel untuk isolasi penuh.',
    );
  }

  process.on('unhandledRejection', (reason) => {
    const err = reason instanceof Error ? reason : new Error(String(reason));
    app.log.error({ err }, 'Unhandled promise rejection');
    void processErrorMonitor.recordAppError({
      source: 'backend',
      level: 'fatal',
      errorCode: 'UNHANDLED_REJECTION',
      message: err.message || 'Unhandled promise rejection',
      stackTrace: err.stack ?? null,
      route: 'process:unhandledRejection',
      platform: 'node',
    });
  });

  process.on('uncaughtExceptionMonitor', (err) => {
    app.log.fatal({ err }, 'Uncaught exception observed');
    void processErrorMonitor.recordAppError({
      source: 'backend',
      level: 'fatal',
      errorCode: 'UNCAUGHT_EXCEPTION',
      message: err.message || 'Uncaught exception',
      stackTrace: err.stack ?? null,
      route: 'process:uncaughtException',
      platform: 'node',
    });
  });

  const shutdown = async (signal: string) => {
    app.log.info(`Shutting down API (${signal})...`);
    await app.close();
    const closeTargets: Promise<unknown>[] = [db.end(), redis.quit()];
    if (adminDb !== db) {
      closeTargets.push(adminDb.end());
    }
    await Promise.allSettled(closeTargets);
    process.exit(0);
  };

  process.on('SIGTERM', () => void shutdown('SIGTERM'));
  process.on('SIGINT', () => void shutdown('SIGINT'));

  // Default binds strictly to 127.0.0.1 so Node.js is never exposed directly to public interfaces.
  await app.listen({ host: env.HOST, port: env.PORT });
}

main().catch((err) => {
  console.error('[server] fatal startup error:', err);
  process.exit(1);
});
