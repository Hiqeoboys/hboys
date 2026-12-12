import type { FastifyInstance } from 'fastify';
import type { AppDeps } from './deps.js';

export async function registerHealthRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get('/health', async (_request, reply) => {
    let dbOk = false;
    let redisOk = false;

    try {
      await deps.db.query('SELECT 1 AS ok');
      dbOk = true;
    } catch {
      dbOk = false;
    }

    try {
      const pong = await deps.redis.ping();
      redisOk = pong.toUpperCase().includes('PONG');
    } catch {
      redisOk = false;
    }

    const ok = dbOk && redisOk;
    return reply.code(ok ? 200 : 503).send({
      ok,
      status: ok ? 'healthy' : 'degraded',
      db: dbOk ? 'up' : 'down',
      redis: redisOk ? 'up' : 'down',
      uptimeSec: Math.floor(process.uptime()),
      timestamp: new Date().toISOString(),
    });
  });
}
