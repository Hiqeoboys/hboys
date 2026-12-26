import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { cacheDelPrefix, enqueueJob, publishEvent } from '../redis/client.js';
import { hasFullPlusSocial } from '../utils/plus.js';
import { blockBetween, officialSql } from '../utils/visibility.js';
import type { AppDeps } from './deps.js';

export async function registerFriendAndReportRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get(
    '/v1/friends',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const res = await deps.db.query<{
        id: string;
        requester_id: string;
        addressee_id: string;
        status: string;
        created_at: string;
        updated_at: string;
        other_id: string;
        username: string | null;
        full_name: string | null;
        avatar_url: string | null;
        last_seen_at: string | null;
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string | null;
        plus_expires_at: string | null;
      }>(
        `SELECT
           f.id, f.requester_id, f.addressee_id, f.status, f.created_at, f.updated_at,
           p.id AS other_id, p.username, p.full_name, p.avatar_url, p.last_seen_at,
           ${officialSql('p')} AS is_official, p.is_plus, p.plus_plan_id, p.plus_expires_at::text
         FROM public.friendships f
         JOIN public.profiles p
           ON p.id = CASE WHEN f.requester_id = $1 THEN f.addressee_id ELSE f.requester_id END
         WHERE (f.requester_id = $1 OR f.addressee_id = $1)
           AND f.status IN ('accepted', 'pending')
         ORDER BY f.updated_at DESC`,
        [uid],
      );

      return {
        friendships: res.rows.map((r) => ({
          ...r,
          has_plus_rim: hasFullPlusSocial(r),
        })),
      };
    },
  );

  app.post(
    '/v1/friends/request',
    { preHandler: deps.guards.requireFullPlusSocial },
    async (request, reply) => {
      const body = z.object({ targetUserId: z.string().uuid() }).strict().safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_TARGET_USER' });

      const uid = request.authUser!.id;
      const targetId = body.data.targetUserId;
      if (targetId === uid) {
        return reply.code(400).send({ code: 'CANNOT_ADD_SELF' });
      }
      const block = await blockBetween(deps.db, uid, targetId);
      if (block.byViewer || block.byOther) {
        return reply.code(403).send({
          code: 'USER_UNAVAILABLE',
          message: 'Pengguna ini tidak bisa diajak berteman.',
        });
      }

      const existing = await deps.db.query<{ id: string; status: string }>(
        `SELECT id, status FROM public.friendships
         WHERE least(requester_id, addressee_id) = least($1::uuid, $2::uuid)
           AND greatest(requester_id, addressee_id) = greatest($1::uuid, $2::uuid)
         LIMIT 1`,
        [uid, targetId],
      );
      if (existing.rows[0] && existing.rows[0].status !== 'rejected') {
        return { friendship: existing.rows[0], duplicate: true };
      }

      const friendship = await deps.db.query<{ id: string }>(
        `INSERT INTO public.friendships (requester_id, addressee_id, status)
         VALUES ($1, $2, 'pending')
         ON CONFLICT (least(requester_id, addressee_id), greatest(requester_id, addressee_id))
         DO UPDATE SET requester_id = $1, addressee_id = $2, status = 'pending', updated_at = now()
         RETURNING *`,
        [uid, targetId],
      );

      const senderLabel = request.authUser!.fullName || request.authUser!.username || 'Pendaki Hiqeo';
      await deps.db.query(
        `INSERT INTO public.user_notifications (user_id, type, title, body, actor_id, target_id)
         VALUES ($1, 'friend_request', 'Permintaan Pertemanan Baru', $2, $3, $4)`,
        [targetId, `${senderLabel} ingin berteman dengan Anda.`, uid, friendship.rows[0].id],
      );

      await publishEvent(deps.redis, `user:${targetId}`, {
        event: 'friendship',
        friendship: friendship.rows[0],
      });
      await enqueueJob(deps.redis, {
        type: 'fcm_direct',
        userIds: [targetId],
        notificationType: 'friend_request',
        title: 'Permintaan Pertemanan Baru',
        body: `${senderLabel} mengajak Anda berteman di Hiqeo.`,
        data: { type: 'friend_request', friendshipId: friendship.rows[0].id },
      });

      return reply.code(201).send({ friendship: friendship.rows[0] });
    },
  );

  app.post(
    '/v1/friends/:id/respond',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const body = z.object({ accept: z.boolean() }).strict().safeParse(request.body);
      if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_INPUT' });

      const status = body.data.accept ? 'accepted' : 'rejected';
      const res = await deps.db.query<{ requester_id: string; addressee_id: string }>(
        `UPDATE public.friendships
         SET status = $3, updated_at = now()
         WHERE id = $1 AND addressee_id = $2
         RETURNING *`,
        [params.data.id, request.authUser!.id, status],
      );
      if (!res.rows[0]) return reply.code(403).send({ code: 'ADDRESSEE_REQUIRED' });

      await publishEvent(deps.redis, `user:${res.rows[0].requester_id}`, {
        event: 'friendship',
        friendship: res.rows[0],
      });
      return { friendship: res.rows[0] };
    },
  );

  app.delete(
    '/v1/friends/:id',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      await deps.db.query(
        `DELETE FROM public.friendships
         WHERE id = $1 AND (requester_id = $2 OR addressee_id = $2)`,
        [params.data.id, request.authUser!.id],
      );
      return { ok: true };
    },
  );

  app.get(
    '/v1/blocks',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const res = await deps.db.query<{
        id: string;
        username: string | null;
        full_name: string | null;
        avatar_url: string | null;
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string | null;
        plus_expires_at: string | null;
      }>(
        `SELECT p.id, p.username, p.full_name, p.avatar_url, ${officialSql('p')} AS is_official,
                p.is_plus, p.plus_plan_id, p.plus_expires_at::text
         FROM public.user_blocks ub
         JOIN public.profiles p ON p.id = ub.blocked_id
         WHERE ub.blocker_id = $1
         ORDER BY ub.created_at DESC`,
        [request.authUser!.id],
      );
      return { users: res.rows.map((u) => ({ ...u, has_plus_rim: hasFullPlusSocial(u) })) };
    },
  );

  // Kontak darurat dan SOS sengaja tidak disentuh: keselamatan tidak boleh bergantung pada blokir.
  app.put(
    '/v1/blocks/:userId',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ userId: z.string().uuid() }).strict().safeParse(request.params);
      const uid = request.authUser!.id;
      if (!params.success || params.data.userId === uid) {
        return reply.code(400).send({ code: 'INVALID_TARGET_USER' });
      }
      const targetId = params.data.userId;

      await withTransaction(deps.db, async (tx) => {
        await tx.query(
          `INSERT INTO public.user_blocks (blocker_id, blocked_id)
           SELECT $1::uuid, id FROM public.profiles WHERE id = $2
           ON CONFLICT DO NOTHING`,
          [uid, targetId],
        );
        await tx.query(
          `DELETE FROM public.friendships
           WHERE (requester_id = $1 AND addressee_id = $2)
              OR (requester_id = $2 AND addressee_id = $1)`,
          [uid, targetId],
        );
        await tx.query(
          `DELETE FROM public.user_notifications
           WHERE type = 'friend_request'
             AND ((user_id = $1 AND actor_id = $2) OR (user_id = $2 AND actor_id = $1))`,
          [uid, targetId],
        );
      });
      await cacheDelPrefix(deps.redis, `jejak:feed:${uid}:`);
      await cacheDelPrefix(deps.redis, `jejak:feed:${targetId}:`);
      return { ok: true };
    },
  );

  app.delete(
    '/v1/blocks/:userId',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ userId: z.string().uuid() }).strict().safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_TARGET_USER' });

      const uid = request.authUser!.id;
      await deps.db.query(
        `DELETE FROM public.user_blocks WHERE blocker_id = $1 AND blocked_id = $2`,
        [uid, params.data.userId],
      );
      await cacheDelPrefix(deps.redis, `jejak:feed:${uid}:`);
      await cacheDelPrefix(deps.redis, `jejak:feed:${params.data.userId}:`);
      return { ok: true };
    },
  );

  app.post(
    '/v1/reports',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          report_type: z.enum(['community_message', 'community', 'user_account', 'jejak_post']),
          target_id: z.string().min(1).max(160),
          reason: z.string().trim().min(1).max(500),
          content_snippet: z.string().max(1000).nullable().optional(),
          metadata: z.record(z.unknown()).optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_REPORT' });

      const uid = request.authUser!.id;
      const d = body.data;
      const category =
        d.report_type === 'user_account'
          ? 'account'
          : d.report_type === 'jejak_post'
            ? 'jejak'
            : 'chat';

      const reportId = await withTransaction(deps.db, async (tx) => {
        const mr = await tx.query<{ id: string }>(
          `INSERT INTO public.moderation_reports
             (report_type, target_id, reporter_id, reason, content_snippet, metadata)
           VALUES ($1, $2, $3, $4, $5, $6::jsonb)
           RETURNING id`,
          [
            d.report_type,
            d.target_id,
            uid,
            d.reason,
            d.content_snippet ?? null,
            JSON.stringify(d.metadata ?? {}),
          ],
        );
        const rid = mr.rows[0].id;
        await tx.query(
          `INSERT INTO public.user_reports
             (id, reporter_id, target_user_id, reason, details, category, content_snippet, target_ref, metadata)
           VALUES (
             $1, $2,
             CASE WHEN $3 = 'user_account' AND $4 ~* '^[0-9a-f-]{36}$' THEN $4::uuid ELSE NULL END,
             $5, $6, $7, $8, $4, $9::jsonb
           )
           ON CONFLICT (id) DO NOTHING`,
          [
            rid,
            uid,
            d.report_type,
            d.target_id,
            d.reason,
            typeof d.metadata?.details === 'string' ? d.metadata.details : null,
            category,
            d.content_snippet ?? null,
            JSON.stringify({ ...d.metadata, report_type: d.report_type }),
          ],
        );
        return rid;
      });

      await enqueueJob(deps.redis, {
        type: 'moderation_webhook',
        reportId,
        reportType: d.report_type,
        targetId: d.target_id,
        reporterId: uid,
        reason: d.reason,
        snippet: d.content_snippet ?? null,
      });

      return reply.code(201).send({ ok: true, id: reportId });
    },
  );
}
