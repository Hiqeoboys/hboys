import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { cacheDelPrefix, enqueueJob, publishEvent } from '../redis/client.js';
import { hasFullPlusSocial } from '../utils/plus.js';
import { blockedBy, officialSql } from '../utils/visibility.js';
import type { AppDeps } from './deps.js';

export async function registerCommunityRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get(
    '/v1/communities',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const res = await deps.db.query<{
        id: string;
        name: string;
        description: string | null;
        avatar_url: string | null;
        owner_id: string;
        member_count: number;
        last_message_at: string | null;
        last_message_id: string | null;
        last_message_sender_id: string | null;
        last_message_sender_name: string | null;
        last_message_type: string | null;
        last_message_preview: string | null;
        last_message_is_deleted: boolean;
        created_at: string;
        is_member: boolean;
        my_role: string | null;
        last_read_at: string | null;
      }>(
        `SELECT
           c.id, c.name, c.description, c.avatar_url, c.owner_id, c.member_count,
           c.last_message_at, c.last_message_id, c.last_message_sender_id,
           c.last_message_sender_name, c.last_message_type, c.last_message_preview,
           c.last_message_is_deleted, c.created_at,
           (cm.user_id IS NOT NULL) AS is_member,
           cm.role AS my_role,
           coalesce(cm.last_read_at, crv.last_read_at)::text AS last_read_at
         FROM public.communities c
         LEFT JOIN public.community_members cm
           ON cm.community_id = c.id AND cm.user_id = $1
         LEFT JOIN public.community_room_visits crv
           ON crv.community_id = c.id AND crv.user_id = $1
         ORDER BY c.last_message_at DESC NULLS LAST, c.created_at DESC
         LIMIT 200`,
        [uid],
      );
      return { communities: res.rows };
    },
  );

  app.post(
    '/v1/communities',
    { preHandler: deps.guards.requireFullPlusSocial },
    async (request, reply) => {
      const body = z
        .object({
          name: z.string().trim().min(1).max(80),
          description: z.string().trim().max(400).nullable().optional(),
          avatar_url: z
            .string()
            .url()
            .max(512)
            .refine((u) => u.startsWith('https://'))
            .nullable()
            .optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_COMMUNITY_INPUT' });

      const uid = request.authUser!.id;
      const created = await withTransaction(deps.db, async (tx) => {
        const cRes = await tx.query<{ id: string }>(
          `INSERT INTO public.communities (name, description, avatar_url, owner_id)
           VALUES ($1, $2, $3, $4)
           RETURNING *`,
          [body.data.name, body.data.description ?? null, body.data.avatar_url ?? null, uid],
        );
        const comm = cRes.rows[0];
        await tx.query(
          `INSERT INTO public.community_members (community_id, user_id, role)
           VALUES ($1, $2, 'owner')`,
          [comm.id, uid],
        );
        await tx.query(
          `INSERT INTO public.community_room_visits (user_id, community_id)
           VALUES ($1, $2) ON CONFLICT DO NOTHING`,
          [uid, comm.id],
        );
        return comm;
      });
      return reply.code(201).send({ community: created });
    },
  );

  app.patch(
    '/v1/communities/:id',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const body = z
        .object({
          name: z.string().trim().min(1).max(80).optional(),
          description: z.string().trim().max(400).nullable().optional(),
          avatar_url: z
            .string()
            .url()
            .max(512)
            .refine((u) => u.startsWith('https://'))
            .nullable()
            .optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_INPUT' });

      const res = await deps.db.query(
        `UPDATE public.communities
         SET name = coalesce($3, name),
             description = coalesce($4, description),
             avatar_url = coalesce($5, avatar_url),
             updated_at = now()
         WHERE id = $1 AND owner_id = $2
         RETURNING *`,
        [
          params.data.id,
          request.authUser!.id,
          body.data.name ?? null,
          body.data.description ?? null,
          body.data.avatar_url ?? null,
        ],
      );
      if (!res.rows[0]) return reply.code(403).send({ code: 'OWNER_REQUIRED' });
      return { community: res.rows[0] };
    },
  );

  app.delete(
    '/v1/communities/:id',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      const ownerCheck = await deps.db.query<{ owner_id: string }>(
        `SELECT owner_id FROM public.communities WHERE id = $1`,
        [params.data.id],
      );
      if (!ownerCheck.rows[0]) return { ok: true };
      if (ownerCheck.rows[0].owner_id !== request.authUser!.id) {
        return reply.code(403).send({ code: 'OWNER_REQUIRED' });
      }
      await deps.db.query(`DELETE FROM public.communities WHERE id = $1`, [params.data.id]);
      return { ok: true };
    },
  );

  app.post(
    '/v1/communities/:id/join',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      const uid = request.authUser!.id;
      await deps.db.query(
        `INSERT INTO public.community_members (community_id, user_id, role, last_read_at)
         VALUES ($1, $2, 'member', now())
         ON CONFLICT (community_id, user_id) DO NOTHING`,
        [params.data.id, uid],
      );
      await deps.db.query(
        `INSERT INTO public.community_room_visits (user_id, community_id, last_read_at)
         VALUES ($1, $2, now())
         ON CONFLICT (user_id, community_id) DO NOTHING`,
        [uid, params.data.id],
      );
      return { ok: true };
    },
  );

  app.post(
    '/v1/communities/:id/leave',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      await deps.db.query(
        `DELETE FROM public.community_members WHERE community_id = $1 AND user_id = $2`,
        [params.data.id, request.authUser!.id],
      );
      return { ok: true };
    },
  );

  app.get(
    '/v1/communities/:id/members',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      const res = await deps.db.query<{
        user_id: string;
        role: string;
        joined_at: string;
        username: string | null;
        full_name: string | null;
        avatar_url: string | null;
        last_seen_at: string | null;
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string | null;
        plus_expires_at: string | null;
      }>(
        `SELECT cm.user_id, cm.role, cm.joined_at, p.username, p.full_name,
                p.avatar_url, p.last_seen_at, ${officialSql('p')} AS is_official,
                p.is_plus, p.plus_plan_id, p.plus_expires_at::text
         FROM public.community_members cm
         JOIN public.profiles p ON p.id = cm.user_id
         WHERE cm.community_id = $1
         ORDER BY CASE WHEN cm.role = 'owner' THEN 0 ELSE 1 END, cm.joined_at ASC
         LIMIT 500`,
        [params.data.id],
      );
      return {
        members: res.rows.map((m) => ({
          ...m,
          has_plus_rim: hasFullPlusSocial(m),
        })),
      };
    },
  );

  app.post(
    '/v1/communities/:id/first-entry',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      const uid = request.authUser!.id;
      const res = await deps.db.query<{ first_entered_at: string }>(
        `INSERT INTO public.community_room_visits (user_id, community_id)
         VALUES ($1, $2)
         ON CONFLICT (user_id, community_id) DO UPDATE
           SET user_id = excluded.user_id
         RETURNING first_entered_at`,
        [uid, params.data.id],
      );
      return { firstEnteredAt: res.rows[0]?.first_entered_at };
    },
  );

  app.get(
    '/v1/communities/:id/messages',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const q = z
        .object({
          before: z.string().optional(),
          limit: z.coerce.number().int().min(1).max(100).default(40),
        })
        .strict()
        .safeParse(request.query);
      if (!params.success || !q.success) return reply.code(400).send({ code: 'INVALID_QUERY' });

      const uid = request.authUser!.id;
      const cid = params.data.id;

      const cutoffRes = await deps.db.query<{ cutoff: string | null }>(
        `SELECT coalesce(cm.first_entered_at, crv.first_entered_at)::text AS cutoff
         FROM (SELECT 1) s
         LEFT JOIN public.community_members cm
           ON cm.community_id = $1 AND cm.user_id = $2
         LEFT JOIN public.community_room_visits crv
           ON crv.community_id = $1 AND crv.user_id = $2`,
        [cid, uid],
      );
      const cutoff = cutoffRes.rows[0]?.cutoff ?? new Date().toISOString();

      const res = await deps.db.query<{
        id: string;
        community_id: string;
        sender_id: string;
        sender_name: string;
        sender_avatar: string | null;
        message_type: 'text' | 'image' | 'video';
        content: string | null;
        media_url: string | null;
        media_thumbnail_url: string | null;
        media_mime: string | null;
        media_duration_sec: number | null;
        is_deleted: boolean;
        deleted_at: string | null;
        reply_to_message_id: string | null;
        mentioned_user_ids: string[];
        created_at: string;
        sender_is_official: boolean;
        sender_is_plus: boolean;
        sender_plus_plan_id: string | null;
        sender_plus_expires_at: string | null;
        reply_sender_name: string | null;
        reply_content: string | null;
        reply_is_deleted: boolean | null;
      }>(
        `SELECT
           m.*,
           ${officialSql('p')} AS sender_is_official,
           p.is_plus AS sender_is_plus,
           p.plus_plan_id AS sender_plus_plan_id,
           p.plus_expires_at::text AS sender_plus_expires_at,
           rm.sender_name AS reply_sender_name,
           rm.content AS reply_content,
           rm.is_deleted AS reply_is_deleted
         FROM public.community_messages m
         JOIN public.profiles p ON p.id = m.sender_id
         LEFT JOIN public.community_messages rm
           ON rm.id = m.reply_to_message_id
          AND rm.community_id = m.community_id
          AND rm.created_at >= $2::timestamptz
          AND NOT ${blockedBy('$5', 'rm.sender_id')}
         WHERE m.community_id = $1
           AND m.created_at >= $2::timestamptz
           AND ($3::timestamptz IS NULL OR m.created_at < $3::timestamptz)
           AND NOT ${blockedBy('$5', 'm.sender_id')}
         ORDER BY m.created_at DESC, m.id DESC
         LIMIT $4`,
        [cid, cutoff, q.data.before ?? null, q.data.limit, uid],
      );

      const messages = res.rows.reverse().map((m) => ({
        ...m,
        sender_has_plus_rim: hasFullPlusSocial({
          is_plus: m.sender_is_plus,
          plus_plan_id: m.sender_plus_plan_id,
          plus_expires_at: m.sender_plus_expires_at,
        }),
      }));
      return { messages };
    },
  );

  app.post(
    '/v1/communities/:id/messages',
    { preHandler: deps.guards.requireFullPlusSocial },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const body = z
        .object({
          message_type: z.enum(['text', 'image', 'video']).default('text'),
          content: z.string().max(4000).nullable().optional(),
          media_url: z.string().url().max(600).refine((u) => u.startsWith('https://')).nullable().optional(),
          media_thumbnail_url: z.string().url().max(600).refine((u) => u.startsWith('https://')).nullable().optional(),
          media_mime: z.string().max(120).nullable().optional(),
          media_duration_sec: z.number().int().min(1).max(60).nullable().optional(),
          reply_to_message_id: z.string().uuid().nullable().optional(),
          mentioned_user_ids: z.array(z.string().uuid()).max(20).optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_MESSAGE' });

      const cid = params.data.id;
      const uid = request.authUser!.id;
      const d = body.data;

      if (d.message_type === 'text' && (!d.content || !d.content.trim())) {
        return reply.code(400).send({ code: 'EMPTY_MESSAGE' });
      }
      if (d.media_url && !deps.r2.isSafePublicUrl(d.media_url)) {
        return reply.code(403).send({ code: 'INVALID_MEDIA_URL' });
      }
      if (d.media_thumbnail_url && !deps.r2.isSafePublicUrl(d.media_thumbnail_url)) {
        return reply.code(403).send({ code: 'INVALID_MEDIA_URL' });
      }

      const memberCheck = await deps.db.query<{
        community_name: string;
        sender_name: string;
        avatar_url: string | null;
      }>(
        `SELECT c.name AS community_name,
                coalesce(nullif(btrim(p.full_name), ''), p.username, 'Pendaki') AS sender_name,
                p.avatar_url
         FROM public.community_members cm
         JOIN public.communities c ON c.id = cm.community_id
         JOIN public.profiles p ON p.id = cm.user_id
         WHERE cm.community_id = $1 AND cm.user_id = $2
         LIMIT 1`,
        [cid, uid],
      );
      const ctx = memberCheck.rows[0];
      if (!ctx) {
        return reply.code(403).send({ code: 'COMMUNITY_MEMBERSHIP_REQUIRED' });
      }

      if (d.reply_to_message_id) {
        const replyCheck = await deps.db.query(
          `SELECT 1
           FROM public.community_messages m
           WHERE m.id = $1
             AND m.community_id = $2
             AND m.is_deleted = false
             AND m.created_at >= coalesce(
               (SELECT first_entered_at FROM public.community_members WHERE community_id = $2 AND user_id = $3),
               (SELECT first_entered_at FROM public.community_room_visits WHERE community_id = $2 AND user_id = $3),
               '-infinity'::timestamptz
             )
           LIMIT 1`,
          [d.reply_to_message_id, cid, uid],
        );
        if (replyCheck.rows.length === 0) {
          return reply.code(400).send({ code: 'INVALID_REPLY_TARGET' });
        }
      }

      let validMentions: string[] = [];
      if (d.mentioned_user_ids && d.mentioned_user_ids.length > 0) {
        const mRes = await deps.db.query<{ user_id: string }>(
          `SELECT user_id FROM public.community_members
           WHERE community_id = $1 AND user_id = ANY($2::uuid[]) AND user_id <> $3`,
          [cid, d.mentioned_user_ids, uid],
        );
        validMentions = mRes.rows.map((r) => r.user_id);
      }

      const inserted = await deps.db.query<{
        id: string;
        created_at: string;
      }>(
        `INSERT INTO public.community_messages (
           community_id, sender_id, sender_name, sender_avatar, message_type,
           content, media_url, media_thumbnail_url, media_mime, media_duration_sec,
           reply_to_message_id, mentioned_user_ids
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12::uuid[])
         RETURNING *`,
        [
          cid,
          uid,
          ctx.sender_name,
          ctx.avatar_url,
          d.message_type,
          d.content?.trim() ?? null,
          d.media_url ?? null,
          d.media_thumbnail_url ?? null,
          d.media_mime ?? null,
          d.media_duration_sec ?? null,
          d.reply_to_message_id ?? null,
          validMentions,
        ],
      );
      const message = inserted.rows[0];

      await publishEvent(deps.redis, `community:${cid}`, {
        event: 'community_message',
        communityId: cid,
        message,
      });

      // @mention triggers ONLY FCM device push via worker queue; NEVER writes to user_notifications.
      await enqueueJob(deps.redis, {
        type: 'fcm_community_message',
        communityId: cid,
        communityName: ctx.community_name,
        messageId: message.id,
        senderId: uid,
        senderName: ctx.sender_name,
        messageType: d.message_type,
        content: d.content?.trim() ?? null,
        mentionedUserIds: validMentions,
      });

      return reply.code(201).send({ message });
    },
  );

  app.delete(
    '/v1/communities/messages/:messageId',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ messageId: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_MESSAGE_ID' });

      const uid = request.authUser!.id;
      const res = await deps.db.query<{ id: string; community_id: string }>(
        `UPDATE public.community_messages m
         SET is_deleted = true,
             deleted_at = now(),
             content = NULL,
             media_url = NULL,
             media_thumbnail_url = NULL
         FROM public.communities c
         WHERE m.id = $1
           AND c.id = m.community_id
           AND (m.sender_id = $2 OR c.owner_id = $2)
         RETURNING m.id, m.community_id`,
        [params.data.messageId, uid],
      );
      const deleted = res.rows[0];
      if (!deleted) return reply.code(403).send({ code: 'FORBIDDEN_DELETE' });

      await publishEvent(deps.redis, `community:${deleted.community_id}`, {
        event: 'community_message_deleted',
        communityId: deleted.community_id,
        messageId: deleted.id,
      });
      return { ok: true };
    },
  );

  app.get(
    '/v1/communities/latest-unread',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const res = await deps.db.query(
        `SELECT
           'community'::text AS room_kind,
           c.id AS room_id,
           c.last_message_id::text AS message_id,
           c.last_message_sender_id AS sender_id,
           c.last_message_sender_name AS sender_name,
           c.last_message_type AS message_type,
           c.last_message_preview AS content,
           c.last_message_at AS created_at,
           cm.last_read_at,
           cm.last_read_message_id,
           cm.joined_at,
           cm.first_entered_at,
           p.created_at AS account_created_at
         FROM public.community_members cm
         JOIN public.communities c ON c.id = cm.community_id
         JOIN public.profiles p ON p.id = cm.user_id
         WHERE cm.user_id = $1
           AND c.last_message_id IS NOT NULL
           AND c.last_message_at >= greatest(
             coalesce(cm.first_entered_at, cm.joined_at, p.created_at),
             p.created_at
           )`,
        [uid],
      );
      return { items: res.rows };
    },
  );

  app.post(
    '/v1/communities/:id/read',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const body = z
        .object({ messageId: z.string().max(128).nullable().optional() })
        .strict()
        .safeParse(request.body ?? {});
      if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_INPUT' });

      const uid = request.authUser!.id;
      const cid = params.data.id;
      await deps.db.query(
        `UPDATE public.community_members
         SET last_read_at = now(), last_read_message_id = coalesce($3, last_read_message_id)
         WHERE community_id = $1 AND user_id = $2`,
        [cid, uid, body.data.messageId ?? null],
      );
      await deps.db.query(
        `INSERT INTO public.community_room_visits (user_id, community_id, last_read_at, last_read_message_id)
         VALUES ($1, $2, now(), $3)
         ON CONFLICT (user_id, community_id) DO UPDATE
           SET last_read_at = now(),
               last_read_message_id = coalesce(excluded.last_read_message_id, public.community_room_visits.last_read_message_id)`,
        [uid, cid, body.data.messageId ?? null],
      );
      return { ok: true };
    },
  );

  app.get(
    '/v1/mutes',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const res = await deps.db.query(
        `SELECT room_type, room_id, is_muted, muted_until, updated_at
         FROM public.chat_notification_mutes
         WHERE user_id = $1
           AND is_muted = true
           AND (muted_until IS NULL OR muted_until > now())`,
        [request.authUser!.id],
      );
      return { mutes: res.rows };
    },
  );

  app.put(
    '/v1/mutes',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          room_type: z.enum(['group', 'community']).default('community'),
          room_id: z.string().uuid(),
          is_muted: z.boolean(),
          muted_until: z.string().nullable().optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_MUTE_INPUT' });

      const uid = request.authUser!.id;
      const d = body.data;
      if (!d.is_muted) {
        await deps.db.query(
          `DELETE FROM public.chat_notification_mutes
           WHERE user_id = $1 AND room_type = $2 AND room_id = $3`,
          [uid, d.room_type, d.room_id],
        );
        if (d.room_type === 'community') {
          await deps.db.query(
            `UPDATE public.community_members
             SET is_muted = false, muted_until = NULL
             WHERE community_id = $1 AND user_id = $2`,
            [d.room_id, uid],
          );
        }
      } else {
        await deps.db.query(
          `INSERT INTO public.chat_notification_mutes (user_id, room_type, room_id, is_muted, muted_until, updated_at)
           VALUES ($1, $2, $3, true, $4::timestamptz, now())
           ON CONFLICT (user_id, room_type, room_id) DO UPDATE
             SET is_muted = true,
                 muted_until = excluded.muted_until,
                 updated_at = now()`,
          [uid, d.room_type, d.room_id, d.muted_until ?? null],
        );
        if (d.room_type === 'community') {
          await deps.db.query(
            `UPDATE public.community_members
             SET is_muted = true, muted_until = $3::timestamptz
             WHERE community_id = $1 AND user_id = $2`,
            [d.room_id, uid, d.muted_until ?? null],
          );
        }
      }
      await cacheDelPrefix(deps.redis, `mutes:${uid}:`);
      await cacheDelPrefix(deps.redis, `mutes:${d.room_type}:${d.room_id}:`);
      return { ok: true };
    },
  );
}
