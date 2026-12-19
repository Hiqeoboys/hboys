import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import {
  assertAndRecordUploadQuota,
  detectFileTypeFromMagicBytes,
  isPrivateObjectKey,
  isSafeObjectKey,
  maxBytesForUpload,
  normalizeObjectKey,
  resolveExtensionForUpload,
  type UploadKind,
} from '../services/r2.js';
import { hasFullPlusSocial, isActivePlus } from '../utils/plus.js';
import type { AppDeps } from './deps.js';

const AVATAR_READ_RE =
  /^avatars\/[0-9a-f-]{36}(?:\/[0-9a-f-]{36})?\.(webp|jpg|jpeg|png)$/i;
const COMMUNITY_AVATAR_READ_RE =
  /^community-avatars\/[0-9a-f-]{36}(?:\/[0-9a-f-]{36})?\.(webp|jpg|jpeg|png)$/i;
const COMMUNITY_MEDIA_READ_RE =
  /^community-media\/([0-9a-f-]{36})\/[A-Za-z0-9/_.-]+\.(webp|jpg|jpeg|png|mp4|mov|webm)$/i;
const JEJAK_MEDIA_READ_RE =
  /^jejak-media\/([0-9a-f-]{36})\/[A-Za-z0-9/_.-]+\.(webp|jpg|jpeg|png|mp4|mov|webm)$/i;
const PRIVATE_USER_OBJECT_RE =
  /^(?:private-exports|private-attachments)\/([0-9a-f-]{36})\/[0-9a-f-]{36}\.(webp|jpg|jpeg|png|pdf)$/i;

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
  userRole: 'user' | 'moderator' | 'admin',
  rawKey: string,
): Promise<{ allowed: true; key: string; isPrivate: boolean } | { allowed: false; status: number; code: string }> {
  if (!isSafeObjectKey(rawKey)) {
    return { allowed: false, status: 400, code: 'INVALID_OBJECT_KEY' };
  }
  const key = normalizeObjectKey(rawKey);

  // Student KTM documents are strictly admin-only via /v1/admin/verifications/:id/document
  if (key.startsWith('student-verifications/')) {
    return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
  }

  // Private exports / attachments: strictly owner or admin via short-lived presigned URL
  const privateMatch = PRIVATE_USER_OBJECT_RE.exec(key);
  if (privateMatch) {
    const ownerId = privateMatch[1];
    if (ownerId.toLowerCase() === userId.toLowerCase() || userRole === 'admin') {
      return { allowed: true, key, isPrivate: true };
    }
    return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
  }

  if (AVATAR_READ_RE.test(key) || COMMUNITY_AVATAR_READ_RE.test(key)) {
    return { allowed: true, key, isPrivate: false };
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
      return { allowed: true, key, isPrivate: false };
    }
    return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
  }

  const jejakMatch = JEJAK_MEDIA_READ_RE.exec(key);
  if (jejakMatch) {
    const authorId = jejakMatch[1];
    if (authorId.toLowerCase() === userId.toLowerCase()) {
      return { allowed: true, key, isPrivate: false };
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
      return { allowed: true, key, isPrivate: false };
    }
    return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
  }

  return { allowed: false, status: 403, code: 'FORBIDDEN_OBJECT_KEY' };
}

function inferKindFromOwnedKey(cleanKey: string, userId: string): UploadKind | null {
  const uidLower = userId.toLowerCase();
  if (cleanKey.startsWith(`avatars/${uidLower}`)) return 'avatar';
  if (cleanKey.startsWith(`jejak-media/${uidLower}/`)) return 'jejak-media';
  if (cleanKey.startsWith(`student-verifications/${uidLower}/`)) return 'student-ktm';
  if (cleanKey.startsWith(`private-exports/${uidLower}/`)) return 'private-export';
  if (cleanKey.startsWith(`private-attachments/${uidLower}/`)) return 'private-attachment';
  if (/^community-media\/[0-9a-f-]{36}\//i.test(cleanKey) && cleanKey.toLowerCase().includes(`/${uidLower}/`)) {
    return 'community-media';
  }
  return null;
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
            .enum([
              'avatar',
              'community-avatar',
              'community-media',
              'jejak-media',
              'student-ktm',
              'private-export',
              'private-attachment',
            ])
            .optional(),
          objectKey: z.string().min(3).max(400).optional(),
          contentType: z.string().min(3).max(120),
          bytes: z.number().int().positive().optional(),
          size: z.number().int().positive().optional(),
          communityId: z.string().uuid().optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!parsed.success) return reply.code(400).send({ code: 'INVALID_PRESIGN_REQUEST' });

      const raw = parsed.data;
      const totalBytes = raw.bytes ?? raw.size;
      if (!totalBytes) return reply.code(400).send({ code: 'INVALID_PRESIGN_REQUEST' });

      let kind: UploadKind | undefined = raw.kind;
      let communityId = raw.communityId;
      if (!kind && raw.objectKey) {
        if (!isSafeObjectKey(raw.objectKey)) {
          return reply.code(400).send({ code: 'INVALID_OBJECT_KEY' });
        }
        const cleanKey = normalizeObjectKey(raw.objectKey);
        const commAvatarMatch = /^community-avatars\/([0-9a-f-]{36})(?:\.|\/)/i.exec(cleanKey);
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
        } else if (cleanKey.startsWith('private-exports/')) {
          kind = 'private-export';
        } else if (cleanKey.startsWith('private-attachments/')) {
          kind = 'private-attachment';
        }
      }
      if (!kind) return reply.code(400).send({ code: 'INVALID_PRESIGN_REQUEST' });

      const uid = request.authUser!.id;
      if (kind === 'private-export' && request.authUser!.role !== 'admin') {
        return reply.code(403).send({ code: 'ADMIN_ONLY' });
      }

      const d = { kind, contentType: raw.contentType, bytes: totalBytes, communityId };

      if (d.kind === 'jejak-media') {
        if (
          !isActivePlus({
            is_plus: request.authUser!.isPlus,
            plus_plan_id: request.authUser!.plusPlanId,
            plus_expires_at: request.authUser!.plusExpiresAt,
          })
        ) {
          return reply.code(403).send({
            code: 'HIQEO_PLUS_REQUIRED',
            message: 'Unggah media di Jejak memerlukan langganan Hiqeo Plus aktif.',
          });
        }
      }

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

  // Verify real uploaded file magic bytes + Content-Length after direct R2 PUT; auto-deletes spoofed objects
  app.post(
    '/v1/media/verify-upload',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          objectKey: z.string().min(5).max(400),
          contentType: z.string().min(3).max(120),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_VERIFY_REQUEST' });

      if (!isSafeObjectKey(body.data.objectKey)) {
        return reply.code(400).send({ code: 'INVALID_OBJECT_KEY' });
      }
      const cleanKey = normalizeObjectKey(body.data.objectKey);
      const uid = request.authUser!.id;
      const inferredKind = inferKindFromOwnedKey(cleanKey, uid);
      if (!inferredKind) {
        return reply.code(403).send({ code: 'FORBIDDEN_OBJECT_KEY' });
      }

      if (!resolveExtensionForUpload(inferredKind, body.data.contentType)) {
        return reply.code(400).send({ code: 'INVALID_CONTENT_TYPE' });
      }

      if (!deps.r2.verifyUploadedObject) {
        return { ok: true, verified: true, objectKey: cleanKey };
      }

      const maxBytes = maxBytesForUpload(inferredKind, body.data.contentType);
      const check = await deps.r2.verifyUploadedObject({
        objectKey: cleanKey,
        expectedContentType: body.data.contentType,
        maxBytes,
      });
      if (!check.valid) {
        await deps.securityMonitor.recordSecurityEvent({
          eventType: 'injection_probe',
          severity: 'high',
          riskScore: 84,
          ip: request.trustedIp ?? request.ip,
          userId: uid,
          httpMethod: 'POST',
          targetEndpoint: '/v1/media/verify-upload',
          userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
          evidenceSummary: `Unggahan R2 ditolak karena magic bytes tidak cocok (${check.reason ?? 'spoofed_file'}).`,
          evidenceMetadata: {
            declared_mime: body.data.contentType,
            detected_mime: check.detectedMime,
            is_private: isPrivateObjectKey(cleanKey),
          },
          dedupeWindowSec: 30,
        });
        return reply.code(400).send({
          code: 'INVALID_FILE_MAGIC_BYTES',
          message: check.reason ?? 'Tipe isi berkas tidak valid dan objek telah dihapus.',
        });
      }

      return {
        ok: true,
        verified: true,
        objectKey: cleanKey,
        detectedMime: check.detectedMime,
        sizeBytes: check.sizeBytes ?? null,
      };
    },
  );

  app.post(
    '/v1/media/get-url',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({ objectKey: z.string().min(3).max(400) })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_OBJECT_KEY' });

      const authz = await authorizeMediaReadKey(
        deps,
        request.authUser!.id,
        request.authUser!.role,
        body.data.objectKey,
      );
      if (!authz.allowed) {
        return reply.code(authz.status).send({ code: authz.code });
      }
      // Private bucket objects strictly enforce 60-300s short-lived presigned URLs
      const ttlSec = authz.isPrivate ? 180 : 300;
      const url = await deps.r2.presignGet(authz.key, ttlSec);
      return { url, downloadUrl: url, expiresIn: ttlSec };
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
        .strict()
        .safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'UNSAFE_MEDIA_URL' });
      }

      const uid = request.authUser!.id;
      const role = request.authUser!.role;
      let targetUrl: string;
      if (body.data.objectKey) {
        const authz = await authorizeMediaReadKey(deps, uid, role, body.data.objectKey);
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
        const authz = await authorizeMediaReadKey(deps, uid, role, decodedPath);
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
      const detectedMime = detectFileTypeFromMagicBytes(buf);
      if (!detectedMime || !SAFE_PROXY_CONTENT_TYPES.has(detectedMime)) {
        return reply.code(415).send({ code: 'UNSAFE_MEDIA_CONTENT' });
      }
      return reply
        .header('Content-Type', detectedMime)
        .header('X-Content-Type-Options', 'nosniff')
        .header('Cache-Control', 'private, max-age=3600')
        .send(buf);
    },
  );
}
