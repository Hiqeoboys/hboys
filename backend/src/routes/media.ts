import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import {
  assertAndRecordUploadQuota,
  isSafeObjectKey,
  maxBytesForUpload,
  normalizeObjectKey,
  resolveExtensionForUpload,
} from '../services/r2.js';
import { hasFullPlusSocial } from '../utils/plus.js';
import type { AppDeps } from './deps.js';

const AVATAR_READ_RE = /^avatars\/[0-9a-f-]{36}\.(webp|jpg|jpeg|png)$/i;
const COMMUNITY_AVATAR_READ_RE = /^community-avatars\/[0-9a-f-]{36}\.(webp|jpg|jpeg|png)$/i;
const COMMUNITY_MEDIA_READ_RE =
  /^community-media\/([0-9a-f-]{36})\/[A-Za-z0-9/_.-]+\.(webp|jpg|jpeg|png|mp4|mov|webm)$/i;
const JEJAK_MEDIA_READ_RE =
  /^jejak-media\/([0-9a-f-]{36})\/[A-Za-z0-9/_.-]+\.(webp|jpg|jpeg|png|mp4|mov|webm)$/i;

const SAFE_PROXY_CONTENT_TYPES = new Set([
  'image/webp',
  'image/jpeg',
  'image/jpg',
  'image/png',
  'video/mp4',
  'video/webm',
  'video/quicktime',
]);

async function authorizeMediaReadKey(
  deps: AppDeps,
  userId: string,
  rawKey: string,
): Promise<{ allowed: true; key: string } | { allowed: false; status: number; code: string }> {
  if (!isSafeObjectKey(rawKey)) {
    return { allowed: false, status: 400, code: 'INVALID_OBJECT_KEY' };
  }
  const key = normalizeObjectKey(rawKey);

  if (key.startsWith('student-verifications/')) {
    return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
  }
  if (AVATAR_READ_RE.test(key) || COMMUNITY_AVATAR_READ_RE.test(key)) {
    return { allowed: true, key };
  }

  const commMatch = COMMUNITY_MEDIA_READ_RE.exec(key);
  if (commMatch) {
    const communityId = commMatch[1];
    const access = await deps.db.query(
      `SELECT 1
       FROM public.communities c
       WHERE c.id = $1
         AND (
           c.owner_id = $2
           OR EXISTS (
             SELECT 1 FROM public.community_members cm
             WHERE cm.community_id = c.id AND cm.user_id = $2
           )
           OR EXISTS (
             SELECT 1 FROM public.community_room_visits crv
             WHERE crv.community_id = c.id AND crv.user_id = $2
           )
         )
       LIMIT 1`,
      [communityId, userId],
    );
    if (access.rows.length > 0) {
      return { allowed: true, key };
    }
    return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
  }

  const jejakMatch = JEJAK_MEDIA_READ_RE.exec(key);
  if (jejakMatch) {
    const authorId = jejakMatch[1];
    if (authorId.toLowerCase() === userId.toLowerCase()) {
      return { allowed: true, key };
    }
    const jejakAccess = await deps.db.query(
      `SELECT 1
       FROM public.jejak_post_media jpm
       JOIN public.jejak_posts jp ON jp.id = jpm.post_id
       WHERE jpm.object_key = $1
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
      [key, userId],
    );
    if (jejakAccess.rows.length > 0) {
      return { allowed: true, key };
    }
    return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
  }

  return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
}

export async function registerMediaRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.post(
    '/v1/media/presign',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const parsed = z
        .object({
          kind: z
            .enum(['avatar', 'community-avatar', 'community-media', 'jejak-media', 'student-ktm'])
            .optional(),
          objectKey: z.string().min(3).max(400).optional(),
          contentType: z.string().min(3),
          bytes: z.number().int().positive().optional(),
          size: z.number().int().positive().optional(),
          communityId: z.string().uuid().optional(),
        })
        .safeParse(request.body);
      if (!parsed.success) return reply.code(400).send({ code: 'INVALID_PRESIGN_REQUEST' });

      const raw = parsed.data;
      const totalBytes = raw.bytes ?? raw.size;
      if (!totalBytes) return reply.code(400).send({ code: 'INVALID_PRESIGN_REQUEST' });

      let kind = raw.kind;
      let communityId = raw.communityId;
      if (!kind && raw.objectKey) {
        const cleanKey = raw.objectKey.replace(/^\/+/, '');
        const commAvatarMatch = /^community-avatars\/([0-9a-f-]{36})\./i.exec(cleanKey);
        const commMediaMatch = /^community-media\/([0-9a-f-]{36})\//i.exec(cleanKey);
        if (cleanKey.startsWith('avatars/')) {
          kind = 'avatar';
        } else if (commAvatarMatch) {
          kind = 'community-avatar';
          communityId ??= commAvatarMatch[1];
        } else if (commMediaMatch) {
          kind = 'community-media';
          communityId ??= commMediaMatch[1];
        } else if (cleanKey.startsWith('jejak-media/')) {
          kind = 'jejak-media';
        } else if (cleanKey.startsWith('student-verifications/')) {
          kind = 'student-ktm';
        }
      }
      if (!kind) return reply.code(400).send({ code: 'INVALID_PRESIGN_REQUEST' });

      const uid = request.authUser!.id;
      const d = { kind, contentType: raw.contentType, bytes: totalBytes, communityId };

      if (d.kind === 'community-media') {
        if (
          !hasFullPlusSocial({
            is_plus: request.authUser!.isPlus,
            plus_plan_id: request.authUser!.plusPlanId,
            plus_expires_at: request.authUser!.plusExpiresAt,
          })
        ) {
          return reply.code(403).send({ code: 'HIQEO_PLUS_SOCIAL_REQUIRED' });
        }
        if (!d.communityId) return reply.code(400).send({ code: 'COMMUNITY_ID_REQUIRED' });
        const m = await deps.db.query(
          `SELECT 1 FROM public.community_members WHERE community_id = $1 AND user_id = $2`,
          [d.communityId, uid],
        );
        if (m.rows.length === 0) return reply.code(403).send({ code: 'NOT_COMMUNITY_MEMBER' });
      }

      if (d.kind === 'community-avatar') {
        if (!d.communityId) return reply.code(400).send({ code: 'COMMUNITY_ID_REQUIRED' });
        const own = await deps.db.query(
          `SELECT 1 FROM public.communities WHERE id = $1 AND owner_id = $2`,
          [d.communityId, uid],
        );
        if (own.rows.length === 0) return reply.code(403).send({ code: 'OWNER_REQUIRED' });
      }

      if (!resolveExtensionForUpload(d.kind, d.contentType)) {
        return reply.code(400).send({
          code: 'INVALID_CONTENT_TYPE',
          message: 'Tipe konten media tidak diizinkan.',
        });
      }
      const maxBytes = maxBytesForUpload(d.kind, d.contentType);
      if (d.bytes > maxBytes) {
        return reply.code(400).send({
          code: 'FILE_TOO_LARGE',
          message: `Ukuran berkas melebihi batas maksimal (${maxBytes} bytes).`,
        });
      }

      await assertAndRecordUploadQuota(deps.db, uid, d.kind, d.bytes);
      return deps.r2.presignPut({
        kind: d.kind,
        userId: uid,
        communityId: d.communityId,
        contentType: d.contentType,
        bytes: d.bytes,
      });
    },
  );

  app.post(
    '/v1/media/get-url',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z.object({ objectKey: z.string().min(3).max(400) }).safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_OBJECT_KEY' });

      const authz = await authorizeMediaReadKey(deps, request.authUser!.id, body.data.objectKey);
      if (!authz.allowed) {
        return reply.code(authz.status).send({ code: authz.code });
      }
      const url = await deps.r2.presignGet(authz.key, 3600);
      return { url, downloadUrl: url };
    },
  );

  app.post(
    '/v1/media/proxy',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          url: z.string().url().optional(),
          objectKey: z.string().min(3).max(400).optional(),
        })
        .safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'UNSAFE_MEDIA_URL' });
      }

      const uid = request.authUser!.id;
      let targetUrl: string;
      if (body.data.objectKey) {
        const authz = await authorizeMediaReadKey(deps, uid, body.data.objectKey);
        if (!authz.allowed) {
          return reply.code(authz.status).send({ code: authz.code });
        }
        targetUrl = await deps.r2.presignGet(authz.key, 120);
      } else if (body.data.url && deps.r2.isSafePublicUrl(body.data.url)) {
        const parsed = new URL(body.data.url);
        let decodedPath = parsed.pathname;
        try {
          decodedPath = decodeURIComponent(parsed.pathname);
        } catch {
          return reply.code(400).send({ code: 'INVALID_OBJECT_KEY' });
        }
        const authz = await authorizeMediaReadKey(deps, uid, decodedPath);
        if (!authz.allowed) {
          return reply.code(authz.status).send({ code: authz.code });
        }
        targetUrl = `${deps.env.R2_PUBLIC_BASE_URL}/${authz.key}`;
      } else {
        return reply.code(400).send({ code: 'UNSAFE_MEDIA_URL' });
      }

      const upstream = await fetch(targetUrl, {
        redirect: 'error',
        signal: AbortSignal.timeout(15000),
      });
      if (!upstream.ok) {
        return reply.code(upstream.status).send({ code: 'MEDIA_FETCH_FAILED' });
      }
      const len = Number(upstream.headers.get('content-length') ?? '0');
      if (len > 25 * 1024 * 1024) {
        return reply.code(413).send({ code: 'MEDIA_PROXY_TOO_LARGE' });
      }

      const buf = Buffer.from(await upstream.arrayBuffer());
      if (buf.length > 25 * 1024 * 1024) {
        return reply.code(413).send({ code: 'MEDIA_PROXY_TOO_LARGE' });
      }
      const rawCt = (upstream.headers.get('content-type') ?? '').toLowerCase().split(';')[0].trim();
      const ct = SAFE_PROXY_CONTENT_TYPES.has(rawCt) ? rawCt : 'application/octet-stream';
      return reply
        .header('Content-Type', ct)
        .header('X-Content-Type-Options', 'nosniff')
        .header('Cache-Control', 'private, max-age=3600')
        .send(buf);
    },
  );
}
