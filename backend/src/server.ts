import { loadEnv } from './config/env.js';
import { createPool } from './db/pool.js';
import { createRedis } from './redis/client.js';
import { buildApp } from './app.js';

async function main(): Promise<void> {
  const env = loadEnv();
  const db = createPool(env.DATABASE_URL, env.PG_POOL_MAX);
  const redis = createRedis(env.REDIS_URL);

  const app = await buildApp({ env, db, redis, logger: true });

  const shutdown = async (signal: string) => {
    app.log.info(`Shutting down API (${signal})...`);
    await app.close();
    await Promise.allSettled([db.end(), redis.quit()]);
    process.exit(0);
  };

  process.on('SIGTERM', () => void shutdown('SIGTERM'));
  process.on('SIGINT', () => void shutdown('SIGINT'));

  await app.listen({ host: '0.0.0.0', port: env.PORT });
}

main().catch((err) => {
  console.error('[server] fatal startup error:', err);
  process.exit(1);
});
