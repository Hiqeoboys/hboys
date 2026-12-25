import { randomUUID } from 'node:crypto';
import {
  DeleteObjectCommand,
  GetObjectCommand,
  HeadObjectCommand,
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
  | 'student-ktm'
  | 'private-export'
  | 'private-attachment';

export type BucketTier = 'public' | 'private';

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
  bucketTier: BucketTier;
  headers: Record<string, string>;
}

export interface MagicByteValidationResult {
  valid: boolean;
  detectedMime: string | null;
  reason?: string;
}

export interface R2Service {
  isConfigured(): boolean;
  presignPut(input: PresignPutInput): Promise<PresignPutOutput>;
  presignGet(objectKey: string, expiresInSec?: number): Promise<string>;
  deleteObjects(objectKeys: string[]): Promise<void>;
  isSafePublicUrl(rawUrl: string): boolean;
  verifyUploadedObject?(input: {
    objectKey: string;
    expectedContentType: string;
    maxBytes: number;
  }): Promise<MagicByteValidationResult & { sizeBytes?: number }>;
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

const PRIVATE_EXPORT_MIME_EXT: Record<string, string> = {
  'application/pdf': 'pdf',
};

const PRIVATE_PREFIXES = [
  'student-verifications/',
  'private-exports/',
  'private-attachments/',
] as const;

const MAX_UPLOADS_PER_HOUR = 30;
const MAX_BYTES_PER_DAY = 150 * 1024 * 1024;
const PRIVATE_PRESIGN_MIN_TTL_SEC = 60;
const PRIVATE_PRESIGN_MAX_TTL_SEC = 300;
const SAFE_OBJECT_KEY_RE = /^[A-Za-z0-9/_.-]+$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isPrivateUploadKind(kind: UploadKind): boolean {
  return (
    kind === 'student-ktm' ||
    kind === 'private-export' ||
    kind === 'private-attachment'
  );
}

export function isPrivateObjectKey(rawKey: string): boolean {
  const clean = normalizeObjectKey(rawKey);
  return PRIVATE_PREFIXES.some((prefix) => clean.startsWith(prefix));
}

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
  if (kind === 'student-ktm' || kind === 'private-attachment') return 5 * 1024 * 1024;
  if (kind === 'private-export') return 15 * 1024 * 1024;
  return mime.startsWith('video/') ? 50 * 1024 * 1024 : 10 * 1024 * 1024;
}

export function resolveExtensionForUpload(kind: UploadKind, contentType: string): string | null {
  const mime = contentType.toLowerCase().split(';')[0].trim();
  if (kind === 'avatar' || kind === 'community-avatar') {
    return IMAGE_MIME_EXT[mime] ?? null;
  }
  if (kind === 'student-ktm' || kind === 'private-attachment') {
    return KTM_MIME_EXT[mime] ?? null;
  }
  if (kind === 'private-export') {
    return PRIVATE_EXPORT_MIME_EXT[mime] ?? null;
  }
  return MEDIA_MIME_EXT[mime] ?? null;
}

/**
 * Always regenerates objectKey server-side with UUID segments so client filenames
 * or path traversal sequences (`../`) can never influence storage paths.
 */
export function buildObjectKey(
  kind: UploadKind,
  userId: string,
  ext: string,
  communityId?: string,
): string {
  if (!UUID_RE.test(userId)) {
    throw Object.assign(new Error('userId wajib berupa UUID valid.'), {
      statusCode: 400,
      code: 'INVALID_USER_ID',
    });
  }
  const safeUid = userId.toLowerCase();
  const fileUuid = randomUUID();
  switch (kind) {
    case 'avatar':
      return `avatars/${safeUid}/${fileUuid}.${ext}`;
    case 'community-avatar':
      return `community-avatars/${communityId!.toLowerCase()}/${fileUuid}.${ext}`;
    case 'community-media':
      return `community-media/${communityId!.toLowerCase()}/${safeUid}/${fileUuid}.${ext}`;
    case 'jejak-media':
      return `jejak-media/${safeUid}/${fileUuid}.${ext}`;
    case 'student-ktm':
      return `student-verifications/${safeUid}/${fileUuid}.${ext}`;
    case 'private-export':
      return `private-exports/${safeUid}/${fileUuid}.${ext}`;
    case 'private-attachment':
      return `private-attachments/${safeUid}/${fileUuid}.${ext}`;
  }
}

/**
 * Validates actual file signature from magic bytes (never trusts extension or Content-Type header alone).
 * Explicitly rejects HTML, SVG, XML, executables, archives, and scripts.
 */
export function detectFileTypeFromMagicBytes(buf: Uint8Array): string | null {
  if (buf.length < 4) return null;

  // Reject HTML / SVG / XML / script payloads immediately
  const asciiHead = Buffer.from(buf.subarray(0, Math.min(buf.length, 64)))
    .toString('utf8')
    .trimStart()
    .toLowerCase();
  if (
    asciiHead.startsWith('<svg') ||
    asciiHead.startsWith('<?xml') ||
    asciiHead.startsWith('<!doctype') ||
    asciiHead.startsWith('<html') ||
    asciiHead.startsWith('<script') ||
    asciiHead.startsWith('#!')
  ) {
    return null;
  }

  // JPEG: FF D8 FF
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) {
    return 'image/jpeg';
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (
    buf.length >= 8 &&
    buf[0] === 0x89 &&
    buf[1] === 0x50 &&
    buf[2] === 0x4e &&
    buf[3] === 0x47 &&
    buf[4] === 0x0d &&
    buf[5] === 0x0a &&
    buf[6] === 0x1a &&
    buf[7] === 0x0a
  ) {
    return 'image/png';
  }
  // WebP: RIFF....WEBP
  if (
    buf.length >= 12 &&
    buf[0] === 0x52 &&
    buf[1] === 0x49 &&
    buf[2] === 0x46 &&
    buf[3] === 0x46 &&
    buf[8] === 0x57 &&
    buf[9] === 0x45 &&
    buf[10] === 0x42 &&
    buf[11] === 0x50
  ) {
    return 'image/webp';
  }
  // PDF: %PDF-
  if (
    buf.length >= 5 &&
    buf[0] === 0x25 &&
    buf[1] === 0x50 &&
    buf[2] === 0x44 &&
    buf[3] === 0x46 &&
    buf[4] === 0x2d
  ) {
    return 'application/pdf';
  }
  // WebM / Matroska EBML: 1A 45 DF A3
  if (buf[0] === 0x1a && buf[1] === 0x45 && buf[2] === 0xdf && buf[3] === 0xa3) {
    return 'video/webm';
  }
  // MP4 / QuickTime MOV: ....ftyp
  if (
    buf.length >= 12 &&
    buf[4] === 0x66 &&
    buf[5] === 0x74 &&
    buf[6] === 0x79 &&
    buf[7] === 0x70
  ) {
    const brand = Buffer.from(buf.subarray(8, 12)).toString('ascii').toLowerCase();
    return brand === 'qt  ' ? 'video/quicktime' : 'video/mp4';
  }

  return null;
}

export function validateMagicBytesAgainstMime(
  buf: Uint8Array,
  declaredMime: string,
): MagicByteValidationResult {
  const normalizedDeclared = declaredMime.toLowerCase().split(';')[0].trim();
  const canonicalDeclared = normalizedDeclared === 'image/jpg' ? 'image/jpeg' : normalizedDeclared;
  const detected = detectFileTypeFromMagicBytes(buf);

  if (!detected) {
    return {
      valid: false,
      detectedMime: null,
      reason: 'Magic bytes berkas tidak valid atau termasuk tipe berbahaya.',
    };
  }

  // MP4 and QuickTime share ISO BMFF ftyp container brands
  const isBmffVideoMatch =
    (canonicalDeclared === 'video/mp4' || canonicalDeclared === 'video/quicktime') &&
    (detected === 'video/mp4' || detected === 'video/quicktime');

  if (detected !== canonicalDeclared && !isBmffVideoMatch) {
    return {
      valid: false,
      detectedMime: detected,
      reason: `Tipe isi berkas (${detected}) tidak cocok dengan Content-Type (${canonicalDeclared}).`,
    };
  }

  return { valid: true, detectedMime: detected };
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

async function readStreamToBuffer(body: unknown, maxBytes = 64): Promise<Buffer> {
  if (!body) return Buffer.alloc(0);
  if (typeof (body as { transformToByteArray?: () => Promise<Uint8Array> }).transformToByteArray === 'function') {
    const bytes = await (body as { transformToByteArray: () => Promise<Uint8Array> }).transformToByteArray();
    return Buffer.from(bytes.subarray(0, maxBytes));
  }
  const chunks: Buffer[] = [];
  let total = 0;
  for await (const chunk of body as AsyncIterable<Uint8Array>) {
    const buf = Buffer.from(chunk);
    chunks.push(buf);
    total += buf.length;
    if (total >= maxBytes) break;
  }
  return Buffer.concat(chunks).subarray(0, maxBytes);
}

export function createR2Service(env: AppEnv): R2Service {
  const publicBucket = env.R2_PUBLIC_BUCKET || env.R2_BUCKET;
  const privateBucket = env.R2_PRIVATE_BUCKET || publicBucket;

  const configured =
    Boolean(env.R2_ACCOUNT_ID) &&
    Boolean(env.R2_ACCESS_KEY_ID) &&
    Boolean(env.R2_SECRET_ACCESS_KEY) &&
    Boolean(publicBucket);

  const client = configured
    ? new S3Client({
        region: 'auto',
        endpoint: `https://${env.R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
        credentials: {
          accessKeyId: env.R2_ACCESS_KEY_ID,
          secretAccessKey: env.R2_SECRET_ACCESS_KEY,
        },
        forcePathStyle: true,
        // The default signs the CRC32 of an empty body into presigned PUT URLs, which never matches the uploaded file.
        requestChecksumCalculation: 'WHEN_REQUIRED',
      })
    : null;

  const resolveBucketForKey = (cleanKey: string): { bucket: string; tier: BucketTier } => {
    if (isPrivateObjectKey(cleanKey)) {
      return { bucket: privateBucket, tier: 'private' };
    }
    return { bucket: publicBucket, tier: 'public' };
  };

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
        (!input.communityId || !UUID_RE.test(input.communityId))
      ) {
        throw Object.assign(new Error('communityId wajib valid.'), {
          statusCode: 400,
          code: 'INVALID_COMMUNITY_ID',
        });
      }

      const isPrivate = isPrivateUploadKind(input.kind);
      const bucketTier: BucketTier = isPrivate ? 'private' : 'public';
      const targetBucket = isPrivate ? privateBucket : publicBucket;

      const objectKey = buildObjectKey(input.kind, input.userId, ext, input.communityId);
      const cacheControl = isPrivate
        ? 'private, no-store'
        : input.kind === 'avatar' || input.kind === 'community-avatar'
          ? 'public, max-age=3600'
          : 'public, max-age=31536000, immutable';

      const command = new PutObjectCommand({
        Bucket: targetBucket,
        Key: objectKey,
        ContentType: input.contentType,
        ContentLength: input.bytes,
        CacheControl: cacheControl,
      });

      const uploadUrl = await getSignedUrl(client, command, { expiresIn: 180 });
      const publicUrl = isPrivate
        ? null
        : `${env.R2_PUBLIC_BASE_URL}/${objectKey}`;

      return {
        uploadUrl,
        publicUrl,
        objectKey,
        bucketTier,
        headers: {
          'Content-Type': input.contentType,
          'Cache-Control': cacheControl,
        },
      };
    },

    async presignGet(objectKey: string, expiresInSec = 180): Promise<string> {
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
      const { bucket, tier } = resolveBucketForKey(cleanKey);

      // Private bucket presigned GET URLs are strictly clamped to 60–300 seconds
      const clampedTtl =
        tier === 'private'
          ? Math.min(PRIVATE_PRESIGN_MAX_TTL_SEC, Math.max(PRIVATE_PRESIGN_MIN_TTL_SEC, expiresInSec))
          : Math.min(900, Math.max(60, expiresInSec));

      const command = new GetObjectCommand({ Bucket: bucket, Key: cleanKey });
      return getSignedUrl(client, command, { expiresIn: clampedTtl });
    },

    async deleteObjects(objectKeys: string[]): Promise<void> {
      if (!client || objectKeys.length === 0) return;
      for (const key of objectKeys) {
        if (!isSafeObjectKey(key)) continue;
        const cleanKey = normalizeObjectKey(key);
        const { bucket } = resolveBucketForKey(cleanKey);
        try {
          await client.send(
            new DeleteObjectCommand({ Bucket: bucket, Key: cleanKey }),
          );
        } catch (err) {
          console.error('[r2-delete] failed:', cleanKey, (err as Error).message);
        }
      }
    },

    async verifyUploadedObject(input: {
      objectKey: string;
      expectedContentType: string;
      maxBytes: number;
    }): Promise<MagicByteValidationResult & { sizeBytes?: number }> {
      if (!client) {
        return { valid: false, detectedMime: null, reason: 'R2 belum dikonfigurasi.' };
      }
      if (!isSafeObjectKey(input.objectKey)) {
        return { valid: false, detectedMime: null, reason: 'objectKey tidak valid.' };
      }
      const cleanKey = normalizeObjectKey(input.objectKey);
      const { bucket } = resolveBucketForKey(cleanKey);

      const head = await client.send(new HeadObjectCommand({ Bucket: bucket, Key: cleanKey }));
      const sizeBytes = Number(head.ContentLength ?? 0);
      if (!Number.isFinite(sizeBytes) || sizeBytes <= 0 || sizeBytes > input.maxBytes) {
        await client.send(new DeleteObjectCommand({ Bucket: bucket, Key: cleanKey })).catch(() => {});
        return {
          valid: false,
          detectedMime: null,
          sizeBytes,
          reason: `Ukuran berkas aktual melebihi batas (${input.maxBytes} bytes).`,
        };
      }

      const rangeObj = await client.send(
        new GetObjectCommand({ Bucket: bucket, Key: cleanKey, Range: 'bytes=0-63' }),
      );
      const headerBuf = await readStreamToBuffer(rangeObj.Body, 64);
      const check = validateMagicBytesAgainstMime(headerBuf, input.expectedContentType);
      if (!check.valid) {
        await client.send(new DeleteObjectCommand({ Bucket: bucket, Key: cleanKey })).catch(() => {});
      }
      return { ...check, sizeBytes };
    },

    isSafePublicUrl(rawUrl: string): boolean {
      try {
        const parsed = new URL(rawUrl);
        const base = new URL(env.R2_PUBLIC_BASE_URL);
        if (parsed.protocol !== 'https:') return false;
        if (parsed.hostname.toLowerCase() !== base.hostname.toLowerCase()) return false;
        const decodedPath = normalizeObjectKey(decodeURIComponent(parsed.pathname));
        // Public URLs may never reference private prefixes
        return !isPrivateObjectKey(decodedPath);
      } catch {
        return false;
      }
    },
  };
}
