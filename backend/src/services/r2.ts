import { randomBytes } from 'node:crypto';
import {
  DeleteObjectCommand,
  GetObjectCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import type { AppEnv } from '../config/env.js';
import { withTransaction, type DbPoolLike } from '../db/pool.js';

export type UploadKind =
  | 'avatar'
  | 'community-avatar'
  | 'community-media'
  | 'jejak-media'
  | 'student-ktm';

export interface PresignPutInput {
  kind: UploadKind;
  userId: string;
  communityId?: string;
  contentType: string;
  bytes: number;
}

export interface PresignPutOutput {
  uploadUrl: string;
  publicUrl: string | null;
  objectKey: string;
  headers: Record<string, string>;
}

export interface R2Service {
  isConfigured(): boolean;
  presignPut(input: PresignPutInput): Promise<PresignPutOutput>;
  presignGet(objectKey: string, expiresInSec?: number): Promise<string>;
  deleteObjects(objectKeys: string[]): Promise<void>;
  isSafePublicUrl(rawUrl: string): boolean;
}

const IMAGE_MIME_EXT: Record<string, string> = {
  'image/webp': 'webp',
  'image/jpeg': 'jpg',
  'image/jpg': 'jpg',
  'image/png': 'png',
};

const MEDIA_MIME_EXT: Record<string, string> = {
  ...IMAGE_MIME_EXT,
  'video/mp4': 'mp4',
  'video/webm': 'webm',
  'video/quicktime': 'mov',
};

const KTM_MIME_EXT: Record<string, string> = {
  ...IMAGE_MIME_EXT,
  'application/pdf': 'pdf',
};

const MAX_UPLOADS_PER_HOUR = 30;
const MAX_BYTES_PER_DAY = 150 * 1024 * 1024;
const SAFE_OBJECT_KEY_RE = /^[A-Za-z0-9/_.-]+$/;

export function normalizeObjectKey(rawKey: string): string {
  return rawKey.trim().replace(/^\/+/, '').replace(/\/+/g, '/');
}

export function isSafeObjectKey(rawKey: string): boolean {
  const trimmed = rawKey.trim();
  if (!trimmed || trimmed.endsWith('/')) return false;
  if (
    trimmed.includes('..') ||
    trimmed.includes('\\') ||
    trimmed.includes('\0') ||
    trimmed.includes('?') ||
    trimmed.includes('#') ||
    /\s/.test(trimmed)
  ) {
    return false;
  }
  const clean = normalizeObjectKey(trimmed);
  if (!clean || clean.endsWith('/')) return false;
  return SAFE_OBJECT_KEY_RE.test(clean);
}

export function maxBytesForUpload(kind: UploadKind, contentType: string): number {
  const mime = contentType.toLowerCase();
  if (kind === 'avatar' || kind === 'community-avatar') return 2 * 1024 * 1024;
  if (kind === 'student-ktm') return 5 * 1024 * 1024;
  return mime.startsWith('video/') ? 50 * 1024 * 1024 : 10 * 1024 * 1024;
}

export function resolveExtensionForUpload(kind: UploadKind, contentType: string): string | null {
  const mime = contentType.toLowerCase().split(';')[0].trim();
  if (kind === 'avatar' || kind === 'community-avatar') {
    return IMAGE_MIME_EXT[mime] ?? null;
  }
  if (kind === 'student-ktm') {
    return KTM_MIME_EXT[mime] ?? null;
  }
  return MEDIA_MIME_EXT[mime] ?? null;
}

export function buildObjectKey(
  kind: UploadKind,
  userId: string,
  ext: string,
  communityId?: string,
): string {
  const nonce = randomBytes(8).toString('hex');
  const ts = Date.now();
  switch (kind) {
    case 'avatar':
      return `avatars/${userId}.${ext}`;
    case 'community-avatar':
      return `community-avatars/${communityId}.${ext}`;
    case 'community-media':
      return `community-media/${communityId}/${userId}/${ts}_${nonce}.${ext}`;
    case 'jejak-media':
      return `jejak-media/${userId}/${ts}_${nonce}.${ext}`;
    case 'student-ktm':
      return `student-verifications/${userId}/${ts}_${nonce}.${ext}`;
  }
}

export async function assertAndRecordUploadQuota(
  db: DbPoolLike,
  userId: string,
  kind: UploadKind,
  bytes: number,
): Promise<void> {
  await withTransaction(db, async (tx) => {
    await tx.query(`SELECT id FROM public.profiles WHERE id = $1 FOR UPDATE`, [userId]);

    const quotaRes = await tx.query<{ hourly_count: number; daily_bytes: string }>(
      `SELECT
         (SELECT count(*)::int FROM public.r2_upload_events
          WHERE user_id = $1 AND created_at >= now() - interval '1 hour') AS hourly_count,
         (SELECT coalesce(sum(bytes), 0)::bigint::text FROM public.r2_upload_events
          WHERE user_id = $1 AND created_at >= now() - interval '24 hours') AS daily_bytes`,
      [userId],
    );
    const row = quotaRes.rows[0];
    const hourlyCount = row?.hourly_count ?? 0;
    const dailyBytes = Number(row?.daily_bytes ?? '0');

    if (hourlyCount >= MAX_UPLOADS_PER_HOUR) {
      throw Object.assign(new Error('Batas unggahan per jam tercapai (maks 30/jam).'), {
        statusCode: 429,
        code: 'R2_HOURLY_QUOTA_EXCEEDED',
      });
    }
    if (dailyBytes + bytes > MAX_BYTES_PER_DAY) {
      throw Object.assign(new Error('Batas kuota unggahan harian (150 MB) tercapai.'), {
        statusCode: 429,
        code: 'R2_DAILY_QUOTA_EXCEEDED',
      });
    }

    await tx.query(
      `INSERT INTO public.r2_upload_events (user_id, kind, bytes) VALUES ($1, $2, $3)`,
      [userId, kind, bytes],
    );
  });
}

export function createR2Service(env: AppEnv): R2Service {
  const configured =
    Boolean(env.R2_ACCOUNT_ID) &&
    Boolean(env.R2_ACCESS_KEY_ID) &&
    Boolean(env.R2_SECRET_ACCESS_KEY) &&
    Boolean(env.R2_BUCKET);

  const client = configured
    ? new S3Client({
        region: 'auto',
        endpoint: `https://${env.R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
        credentials: {
          accessKeyId: env.R2_ACCESS_KEY_ID,
          secretAccessKey: env.R2_SECRET_ACCESS_KEY,
        },
        forcePathStyle: true,
      })
    : null;

  return {
    isConfigured: () => configured,

    async presignPut(input: PresignPutInput): Promise<PresignPutOutput> {
      if (!client) {
        throw Object.assign(new Error('Cloudflare R2 belum dikonfigurasi di server.'), {
          statusCode: 503,
          code: 'R2_NOT_CONFIGURED',
        });
      }
      const ext = resolveExtensionForUpload(input.kind, input.contentType);
      if (!ext) {
        throw Object.assign(new Error('Tipe konten media tidak diizinkan.'), {
          statusCode: 400,
          code: 'INVALID_CONTENT_TYPE',
        });
      }
      const maxBytes = maxBytesForUpload(input.kind, input.contentType);
      if (!Number.isFinite(input.bytes) || input.bytes <= 0 || input.bytes > maxBytes) {
        throw Object.assign(new Error(`Ukuran berkas melebihi batas maksimal (${maxBytes} bytes).`), {
          statusCode: 400,
          code: 'FILE_TOO_LARGE',
        });
      }
      if (
        (input.kind === 'community-avatar' || input.kind === 'community-media') &&
        (!input.communityId || !/^[0-9a-f-]{36}$/i.test(input.communityId))
      ) {
        throw Object.assign(new Error('communityId wajib valid.'), {
          statusCode: 400,
          code: 'INVALID_COMMUNITY_ID',
        });
      }

      const objectKey = buildObjectKey(input.kind, input.userId, ext, input.communityId);
      const cacheControl =
        input.kind === 'student-ktm'
          ? 'private, no-store'
          : input.kind === 'avatar' || input.kind === 'community-avatar'
            ? 'public, max-age=3600'
            : 'public, max-age=31536000, immutable';

      const command = new PutObjectCommand({
        Bucket: env.R2_BUCKET,
        Key: objectKey,
        ContentType: input.contentType,
        ContentLength: input.bytes,
        CacheControl: cacheControl,
      });

      const uploadUrl = await getSignedUrl(client, command, { expiresIn: 300 });
      const publicUrl =
        input.kind === 'student-ktm'
          ? null
          : `${env.R2_PUBLIC_BASE_URL}/${objectKey}`;

      return {
        uploadUrl,
        publicUrl,
        objectKey,
        headers: {
          'Content-Type': input.contentType,
          'Cache-Control': cacheControl,
        },
      };
    },

    async presignGet(objectKey: string, expiresInSec = 3600): Promise<string> {
      if (!client) {
        throw Object.assign(new Error('Cloudflare R2 belum dikonfigurasi di server.'), {
          statusCode: 503,
          code: 'R2_NOT_CONFIGURED',
        });
      }
      if (!isSafeObjectKey(objectKey)) {
        throw Object.assign(new Error('objectKey tidak valid.'), {
          statusCode: 400,
          code: 'INVALID_OBJECT_KEY',
        });
      }
      const cleanKey = normalizeObjectKey(objectKey);
      const command = new GetObjectCommand({ Bucket: env.R2_BUCKET, Key: cleanKey });
      return getSignedUrl(client, command, {
        expiresIn: Math.min(3600, Math.max(60, expiresInSec)),
      });
    },

    async deleteObjects(objectKeys: string[]): Promise<void> {
      if (!client || objectKeys.length === 0) return;
      for (const key of objectKeys) {
        if (!isSafeObjectKey(key)) continue;
        const cleanKey = normalizeObjectKey(key);
        try {
          await client.send(
            new DeleteObjectCommand({ Bucket: env.R2_BUCKET, Key: cleanKey }),
          );
        } catch (err) {
          console.error('[r2-delete] failed:', cleanKey, (err as Error).message);
        }
      }
    },

    isSafePublicUrl(rawUrl: string): boolean {
      try {
        const parsed = new URL(rawUrl);
        const base = new URL(env.R2_PUBLIC_BASE_URL);
        return (
          parsed.protocol === 'https:' &&
          parsed.hostname.toLowerCase() === base.hostname.toLowerCase()
        );
      } catch {
        return false;
      }
    },
  };
}
