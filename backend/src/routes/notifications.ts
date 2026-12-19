import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { AppDeps } from './deps.js';

export async function registerNotificationRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get(
    '/v1/notifications',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const q = z
        .object({ limit: z.coerce.number().int().min(1).max(100).default(50) })
        .strict()
        .safeParse(request.query);
      const limit = q.success ? q.data.limit : 50;

      const res = await deps.db.query(
        `SELECT id, user_id, type, title, body, actor_id, target_id,
                room_type, room_id, message_id, data, is_read, read_at, created_at
         FROM public.user_notifications
         WHERE user_id = $1
         ORDER BY created_at DESC
         LIMIT $2`,
        [request.authUser!.id, limit],
      );
      return { notifications: res.rows };
    },
  );

  app.post(
    '/v1/notifications/:id/read',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      await deps.db.query(
        `UPDATE public.user_notifications
         SET is_read = true, read_at = coalesce(read_at, now())
         WHERE id = $1 AND user_id = $2`,
        [params.data.id, request.authUser!.id],
      );
      return { ok: true };
    },
  );

  app.post(
    '/v1/notifications/read-all',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      await deps.db.query(
        `UPDATE public.user_notifications
         SET is_read = true, read_at = coalesce(read_at, now())
         WHERE user_id = $1 AND is_read = false`,
        [request.authUser!.id],
      );
      return { ok: true };
    },
  );
}
