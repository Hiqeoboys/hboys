import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import {
  cacheDelPrefix,
  cacheGetJson,
  cacheSetJson,
  enqueueJob,
} from '../redis/client.js';
import { decodeJejakCursor, rankJejakCandidates } from '../services/jejakRanker.js';
import {
  assertAndRecordUploadQuota,
  isSafeObjectKey,
  normalizeObjectKey,
} from '../services/r2.js';
import {
  countWords,
  hasFullPlusSocial,
  isActivePlus,
  MAX_JEJAK_CAPTION_WORDS,
} from '../utils/plus.js';
import type { AppDeps } from './deps.js';

async function assertCanAccessJejakPost(
  db: AppDeps['db'],
  postId: string,
  viewerId: string,
): Promise<boolean> {
  const res = await db.query(
    `SELECT 1
     FROM public.jejak_posts jp
     WHERE jp.id = $1
       AND jp.deleted_at IS NULL
       AND jp.is_hidden = false
       AND (
         jp.visibility = 'public'
         OR jp.author_id = $2
         OR EXISTS (
           SELECT 1 FROM public.friendships f
           WHERE f.status = 'accepted'
             AND ((f.requester_id = $2 AND f.addressee_id = jp.author_id)
               OR (f.addressee_id = $2 AND f.requester_id = jp.author_id))
         )
       )
     LIMIT 1`,
    [postId, viewerId],
  );
  return res.rows.length > 0;
}

export async function registerJejakRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.post(
    '/v1/jejak/upload-url',
    { preHandler: deps.guards.requireHiqeoPlus },
    async (request, reply) => {
      const body = z
        .object({
          contentType: z.string().min(3),
          bytes: z.number().int().positive(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_UPLOAD_INPUT' });

      const uid = request.authUser!.id;
      await assertAndRecordUploadQuota(deps.db, uid, 'jejak-media', body.data.bytes);
      return deps.r2.presignPut({
        kind: 'jejak-media',
        userId: uid,
        contentType: body.data.contentType,
        bytes: body.data.bytes,
      });
    },
  );

  app.post(
    '/v1/jejak/posts',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const mediaSchema = z
        .object({
          objectKey: z.string().min(5).max(400),
          publicUrl: z.string().url().max(600),
          mediaType: z.enum(['image', 'video']),
          contentType: z.string().min(3).max(120),
          byteSize: z.number().int().positive().optional(),
          width: z.number().int().positive().optional(),
          height: z.number().int().positive().optional(),
          durationSec: z.number().int().min(1).max(60).optional(),
          thumbnailUrl: z.string().url().optional(),
        })
        .strict();
      const body = z
        .object({
          caption: z.string().trim().min(1).max(4000),
          mountainId: z.string().max(120).nullable().optional(),
          mountainName: z.string().max(160).nullable().optional(),
          trailName: z.string().max(160).nullable().optional(),
          hikeSessionId: z.string().max(128).nullable().optional(),
          visibility: z.enum(['public', 'friends']).default('public'),
          media: z.array(mediaSchema).max(5).default([]),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_JEJAK_POST' });

      const d = body.data;
      if (countWords(d.caption) > MAX_JEJAK_CAPTION_WORDS) {
        return reply.code(400).send({
          code: 'CAPTION_WORD_LIMIT_EXCEEDED',
          message: `Caption maksimal ${MAX_JEJAK_CAPTION_WORDS} kata.`,
        });
      }

      const uid = request.authUser!.id;
      if (
        d.media.length > 0 &&
        !isActivePlus({
          is_plus: request.authUser!.isPlus,
          plus_plan_id: request.authUser!.plusPlanId,
          plus_expires_at: request.authUser!.plusExpiresAt,
        })
      ) {
        return reply.code(403).send({
          code: 'HIQEO_PLUS_REQUIRED',
          message: 'Unggah media di Jejak memerlukan Hiqeo Plus aktif.',
        });
      }

      for (const m of d.media) {
        if (!isSafeObjectKey(m.objectKey)) {
          return reply.code(400).send({ code: 'INVALID_OBJECT_KEY' });
        }
        const cleanKey = normalizeObjectKey(m.objectKey);
        if (!cleanKey.startsWith(`jejak-media/${uid}/`) || !deps.r2.isSafePublicUrl(m.publicUrl)) {
          return reply.code(403).send({ code: 'INVALID_MEDIA_OWNERSHIP' });
        }
        let urlPath = '';
        try {
          urlPath = decodeURIComponent(new URL(m.publicUrl).pathname).replace(/^\/+/, '');
        } catch {
          return reply.code(403).send({ code: 'INVALID_MEDIA_OWNERSHIP' });
        }
        if (urlPath !== cleanKey && !urlPath.endsWith(`/${cleanKey}`)) {
          return reply.code(403).send({ code: 'INVALID_MEDIA_OWNERSHIP' });
        }
        if (m.thumbnailUrl && !deps.r2.isSafePublicUrl(m.thumbnailUrl)) {
          return reply.code(403).send({ code: 'INVALID_MEDIA_OWNERSHIP' });
        }
        m.objectKey = cleanKey;
      }

      if (d.hikeSessionId) {
        const hikeCheck = await deps.db.query(
          `SELECT 1 FROM public.hike_sessions WHERE id = $1 AND user_id = $2 LIMIT 1`,
          [d.hikeSessionId, uid],
        );
        if (hikeCheck.rows.length === 0) {
          return reply.code(403).send({ code: 'INVALID_HIKE_SESSION_OWNERSHIP' });
        }
      }

      const post = await withTransaction(deps.db, async (tx) => {
        const pRes = await tx.query<{ id: string }>(
          `INSERT INTO public.jejak_posts
             (author_id, caption, mountain_id, mountain_name, trail_name, hike_session_id, visibility)
           VALUES ($1, $2, $3, $4, $5, $6, $7)
           RETURNING *`,
          [
            uid,
            d.caption,
            d.mountainId ?? null,
            d.mountainName ?? null,
            d.trailName ?? null,
            d.hikeSessionId ?? null,
            d.visibility,
          ],
        );
        const created = pRes.rows[0];
        for (let i = 0; i < d.media.length; i++) {
          const m = d.media[i];
          await tx.query(
            `INSERT INTO public.jejak_post_media
               (post_id, object_key, public_url, media_type, content_type,
                byte_size, width, height, duration_sec, thumbnail_url, sort_order)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
            [
              created.id,
              m.objectKey,
              m.publicUrl,
              m.mediaType,
              m.contentType,
              m.byteSize ?? null,
              m.width ?? null,
              m.height ?? null,
              m.durationSec ?? null,
              m.thumbnailUrl ?? null,
              i,
            ],
          );
        }
        return created;
      });

      await cacheDelPrefix(deps.redis, 'jejak:feed:');
      return reply.code(201).send({ post });
    },
  );

  app.get(
    '/v1/jejak/feed',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const q = z
        .object({
          limit: z.coerce.number().int().min(1).max(40).default(20),
          cursor: z.string().optional(),
          mountainId: z.string().max(120).optional(),
          scope: z.enum(['all', 'friends']).default('all'),
        })
        .strict()
        .safeParse(request.query);
      const opts = q.success ? q.data : { limit: 20, scope: 'all' as const };
      const uid = request.authUser!.id;
      const cacheKey = `jejak:feed:${uid}:${opts.scope}:${opts.mountainId ?? 'all'}:${opts.cursor ?? 'head'}:${opts.limit}`;
      const cached = await cacheGetJson<{ items: unknown[]; nextCursor: string | null }>(
        deps.redis,
        cacheKey,
      );
      if (cached) return { ...cached, cached: true };

      const [friendsRes, sharedCommRes, postsRes] = await Promise.all([
        deps.db.query<{ friend_id: string }>(
          `SELECT CASE WHEN requester_id = $1 THEN addressee_id ELSE requester_id END AS friend_id
           FROM public.friendships
           WHERE (requester_id = $1 OR addressee_id = $1) AND status = 'accepted'`,
          [uid],
        ),
        deps.db.query<{ peer_id: string }>(
          `SELECT DISTINCT cm2.user_id AS peer_id
           FROM public.community_members cm1
           JOIN public.community_members cm2
             ON cm2.community_id = cm1.community_id AND cm2.user_id <> $1
           WHERE cm1.user_id = $1`,
          [uid],
        ),
        deps.db.query<{
          id: string;
          author_id: string;
          caption: string;
          mountain_id: string | null;
          mountain_name: string | null;
          trail_name: string | null;
          hike_session_id: string | null;
          visibility: string;
          likes_count: number;
          comments_count: number;
          created_at: string;
          username: string | null;
          full_name: string | null;
          avatar_url: string | null;
          is_official: boolean;
          is_plus: boolean;
          plus_plan_id: string | null;
          plus_expires_at: string | null;
          viewer_liked: boolean;
        }>(
          `SELECT
             jp.id, jp.author_id, jp.caption, jp.mountain_id, jp.mountain_name,
             jp.trail_name, jp.hike_session_id, jp.visibility,
             jp.likes_count, jp.comments_count, jp.created_at::text,
             p.username, p.full_name, p.avatar_url, p.is_official,
             p.is_plus, p.plus_plan_id, p.plus_expires_at::text,
             EXISTS (
               SELECT 1 FROM public.jejak_post_likes jpl
               WHERE jpl.post_id = jp.id AND jpl.user_id = $1
             ) AS viewer_liked
           FROM public.jejak_posts jp
           JOIN public.profiles p ON p.id = jp.author_id
           WHERE jp.deleted_at IS NULL
             AND jp.is_hidden = false
             AND NOT EXISTS (
               SELECT 1 FROM public.jejak_post_reports jpr
               WHERE jpr.post_id = jp.id AND jpr.reporter_id = $1
             )
             AND ($2::text IS NULL OR jp.mountain_id = $2)
             AND (
               jp.author_id = $1
               OR (
                 $3::text = 'all' AND (
                   jp.visibility = 'public'
                   OR EXISTS (
                     SELECT 1 FROM public.friendships f
                     WHERE f.status = 'accepted'
                       AND ((f.requester_id = $1 AND f.addressee_id = jp.author_id)
                         OR (f.addressee_id = $1 AND f.requester_id = jp.author_id))
                   )
                 )
               )
               OR (
                 $3::text = 'friends' AND EXISTS (
                   SELECT 1 FROM public.friendships f
                   WHERE f.status = 'accepted'
                     AND ((f.requester_id = $1 AND f.addressee_id = jp.author_id)
                       OR (f.addressee_id = $1 AND f.requester_id = jp.author_id))
                 )
               )
             )
           ORDER BY jp.created_at DESC
           LIMIT 120`,
          [uid, opts.mountainId ?? null, opts.scope],
        ),
      ]);

      const friendSet = new Set(friendsRes.rows.map((r) => r.friend_id));
      const commPeerSet = new Set(sharedCommRes.rows.map((r) => r.peer_id));

      const postIds = postsRes.rows.map((p) => p.id);
      const mediaByPost = new Map<string, unknown[]>();
      if (postIds.length > 0) {
        const mediaRes = await deps.db.query<{ post_id: string }>(
          `SELECT id, post_id, public_url, media_type, content_type, width, height, duration_sec, thumbnail_url, sort_order
           FROM public.jejak_post_media
           WHERE post_id = ANY($1::uuid[])
           ORDER BY sort_order ASC`,
          [postIds],
        );
        for (const m of mediaRes.rows) {
          const list = mediaByPost.get(m.post_id) ?? [];
          list.push(m);
          mediaByPost.set(m.post_id, list);
        }
      }

      const candidates = postsRes.rows.map((row) => {
        const plusRim = hasFullPlusSocial(row);
        return {
          ...row,
          createdAtMs: Date.parse(row.created_at),
          authorId: row.author_id,
          likesCount: row.likes_count,
          commentsCount: row.comments_count,
          isFriend: friendSet.has(row.author_id),
          sharesCommunity: commPeerSet.has(row.author_id),
          authorHasPlus: isActivePlus(row),
          has_plus_rim: plusRim,
          matchesMountain: Boolean(opts.mountainId && row.mountain_id === opts.mountainId),
          media: mediaByPost.get(row.id) ?? [],
        };
      });

      const { ranked, nextCursor } = rankJejakCandidates(candidates, {
        limit: opts.limit,
        cursor: decodeJejakCursor(opts.cursor),
      });

      const items = ranked.map((entry) => {
        const {
          createdAtMs: _c,
          authorId: _a,
          likesCount: _l,
          commentsCount: _cm,
          isFriend: _f,
          sharesCommunity: _sc,
          authorHasPlus: _ap,
          matchesMountain: _mm,
          ...rest
        } = entry.item;
        return { ...rest, rank_score: entry.score };
      });

      await cacheSetJson(deps.redis, cacheKey, { items, nextCursor }, 25);
      return { items, nextCursor, cached: false };
    },
  );

  app.post(
    '/v1/jejak/posts/:id/like',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_POST_ID' });

      const uid = request.authUser!.id;
      const canAccess = await assertCanAccessJejakPost(deps.db, params.data.id, uid);
      if (!canAccess) {
        return reply.code(404).send({ code: 'POST_NOT_FOUND' });
      }

      await deps.db.query(
        `INSERT INTO public.jejak_post_likes (post_id, user_id)
         VALUES ($1, $2)
         ON CONFLICT DO NOTHING`,
        [params.data.id, uid],
      );
      await cacheDelPrefix(deps.redis, 'jejak:feed:');
      return { ok: true, liked: true };
    },
  );

  app.delete(
    '/v1/jejak/posts/:id/like',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_POST_ID' });

      const uid = request.authUser!.id;
      const canAccess = await assertCanAccessJejakPost(deps.db, params.data.id, uid);
      if (!canAccess) {
        return reply.code(404).send({ code: 'POST_NOT_FOUND' });
      }

      await deps.db.query(
        `DELETE FROM public.jejak_post_likes WHERE post_id = $1 AND user_id = $2`,
        [params.data.id, uid],
      );
      await cacheDelPrefix(deps.redis, 'jejak:feed:');
      return { ok: true, liked: false };
    },
  );

  app.get(
    '/v1/jejak/posts/:id/comments',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const q = z
        .object({
          before: z.string().optional(),
          limit: z.coerce.number().int().min(1).max(50).default(25),
        })
        .strict()
        .safeParse(request.query);
      if (!params.success || !q.success) return reply.code(400).send({ code: 'INVALID_QUERY' });

      const canAccess = await assertCanAccessJejakPost(deps.db, params.data.id, request.authUser!.id);
      if (!canAccess) {
        return reply.code(404).send({ code: 'POST_NOT_FOUND' });
      }

      const res = await deps.db.query<{
        id: string;
        post_id: string;
        author_id: string;
        content: string;
        created_at: string;
        username: string | null;
        full_name: string | null;
        avatar_url: string | null;
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string | null;
        plus_expires_at: string | null;
      }>(
        `SELECT c.id, c.post_id, c.author_id, c.content, c.created_at::text,
                p.username, p.full_name, p.avatar_url, p.is_official,
                p.is_plus, p.plus_plan_id, p.plus_expires_at::text
         FROM public.jejak_post_comments c
         JOIN public.profiles p ON p.id = c.author_id
         WHERE c.post_id = $1
           AND c.deleted_at IS NULL
           AND ($2::timestamptz IS NULL OR c.created_at < $2::timestamptz)
         ORDER BY c.created_at ASC, c.id ASC
         LIMIT $3`,
        [params.data.id, q.data.before ?? null, q.data.limit],
      );
      return {
        comments: res.rows.map((c) => ({
          ...c,
          has_plus_rim: hasFullPlusSocial(c),
        })),
      };
    },
  );

  app.post(
    '/v1/jejak/posts/:id/comments',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const body = z.object({ content: z.string().trim().min(1).max(500) }).strict().safeParse(request.body);
      if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_COMMENT' });

      const uid = request.authUser!.id;
      const canAccess = await assertCanAccessJejakPost(deps.db, params.data.id, uid);
      if (!canAccess) {
        return reply.code(404).send({ code: 'POST_NOT_FOUND' });
      }

      const res = await deps.db.query(
        `INSERT INTO public.jejak_post_comments (post_id, author_id, content)
         VALUES ($1, $2, $3)
         RETURNING id, post_id, author_id, content, created_at`,
        [params.data.id, uid, body.data.content],
      );
      await cacheDelPrefix(deps.redis, 'jejak:feed:');
      return reply.code(201).send({ comment: res.rows[0] });
    },
  );

  app.post(
    '/v1/jejak/posts/:id/report',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const body = z
        .object({
          reason: z.string().trim().min(1).max(200),
          details: z.string().max(1000).nullable().optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_REPORT' });

      const uid = request.authUser!.id;
      const pid = params.data.id;

      const canAccess = await assertCanAccessJejakPost(deps.db, pid, uid);
      if (!canAccess) {
        return reply.code(404).send({ code: 'POST_NOT_FOUND' });
      }

      await withTransaction(deps.db, async (tx) => {
        await tx.query(
          `INSERT INTO public.jejak_post_reports (post_id, reporter_id, reason, details)
           VALUES ($1, $2, $3, $4)
           ON CONFLICT (post_id, reporter_id) DO NOTHING`,
          [pid, uid, body.data.reason, body.data.details ?? null],
        );
        await tx.query(
          `INSERT INTO public.user_reports (reporter_id, reason, details, category, target_ref)
           VALUES ($1, $2, $3, 'jejak', $4)`,
          [uid, body.data.reason, body.data.details ?? null, pid],
        );
      });

      await cacheDelPrefix(deps.redis, `jejak:feed:${uid}:`);
      return reply.code(201).send({ ok: true });
    },
  );

  app.delete(
    '/v1/jejak/posts/:id',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_POST_ID' });

      const uid = request.authUser!.id;
      const isAdmin =
        request.authUser!.role === 'admin' || request.authUser!.role === 'moderator';

      const deleted = await deps.db.query<{ id: string }>(
        `UPDATE public.jejak_posts
         SET deleted_at = now()
         WHERE id = $1 AND deleted_at IS NULL AND (author_id = $2 OR $3::boolean)
         RETURNING id`,
        [params.data.id, uid, isAdmin],
      );
      if (!deleted.rows[0]) {
        return reply.code(403).send({ code: 'FORBIDDEN_POST_DELETE' });
      }

      const media = await deps.db.query<{ object_key: string }>(
        `SELECT object_key FROM public.jejak_post_media WHERE post_id = $1`,
        [params.data.id],
      );
      if (media.rows.length > 0) {
        await enqueueJob(deps.redis, {
          type: 'r2_delete_objects',
          keys: media.rows.map((m) => m.object_key),
        });
      }
      await cacheDelPrefix(deps.redis, 'jejak:feed:');
      return { ok: true };
    },
  );
}
