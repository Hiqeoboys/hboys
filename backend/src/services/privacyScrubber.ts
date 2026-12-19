import { createHash, createHmac } from 'node:crypto';
import { isIP } from 'node:net';
import type { AppEnv } from '../config/env.js';

const SENSITIVE_KEY_PATTERN =
  /(pass(word)?|secret|token|cookie|auth(orization)?|otp|salt|signature|private[_-]?key|public[_-]?key|fcm[_-]?token|verified_academic_email_hash|document_path|bundle_gzip|api[_-]?key|credential)/i;

const JWT_PATTERN = /\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g;
const BEARER_PATTERN = /\bBearer\s+[A-Za-z0-9._~+/-]{12,}=*/gi;
const SIGNED_QUERY_PATTERN =
  /([?&](?:X-Amz-Signature|X-Amz-Credential|X-Amz-Security-Token|token|access_token|refresh_token|key|secret|sig)=)[^&\s]+/gi;
const EMAIL_PATTERN = /\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi;
const PHONE_ID_PATTERN = /(?:\+62|62|0)8[1-9][0-9\s-]{6,12}\b/g;
// Strip ANSI escapes, carriage returns, Unicode line/bidi overrides, and control chars (preserve \n only when allowed)
const UNSAFE_CONTROL_PATTERN =
  // eslint-disable-next-line no-control-regex
  /(?:\u001b\[[0-9;]*[a-zA-Z]|[\u0000-\u0008\u000B-\u000D\u000E-\u001F\u007F\u2028\u2029\u202A-\u202E\u2066-\u2069])/g;

export function stripUnsafeControlChars(raw: string): string {
  return raw.replace(UNSAFE_CONTROL_PATTERN, '');
}

export function normalizeIp(raw: string | null | undefined): string | null {
  if (!raw) return null;
  let cleaned = raw.trim();
  if (!cleaned) return null;
  // Strip brackets around IPv6 or port suffix if present
  if (cleaned.startsWith('[')) {
    const closeIdx = cleaned.indexOf(']');
    if (closeIdx > 1) cleaned = cleaned.slice(1, closeIdx);
  }
  if (cleaned.toLowerCase().startsWith('::ffff:')) {
    cleaned = cleaned.slice(7);
  }
  const zoneIdx = cleaned.indexOf('%');
  if (zoneIdx > 0) {
    cleaned = cleaned.slice(0, zoneIdx);
  }
  return isIP(cleaned) ? cleaned : null;
}

export function hashIpAddress(rawIp: string | null | undefined, env: Pick<AppEnv, 'ACADEMIC_EMAIL_PEPPER' | 'JWT_ACCESS_SECRET'>): string {
  const normalized = normalizeIp(rawIp) ?? 'unknown';
  const key = env.ACADEMIC_EMAIL_PEPPER || env.JWT_ACCESS_SECRET || 'hiqeo-ip-hash-fallback';
  return createHmac('sha256', key).update(normalized).digest('hex');
}

export function hashIdentifier(raw: string, env: Pick<AppEnv, 'ACADEMIC_EMAIL_PEPPER' | 'JWT_ACCESS_SECRET'>): string {
  const key = env.ACADEMIC_EMAIL_PEPPER || env.JWT_ACCESS_SECRET || 'hiqeo-id-hash-fallback';
  return createHmac('sha256', key).update(raw.trim().toLowerCase()).digest('hex');
}

export function maskEmailAddress(email: string | null | undefined): string | null {
  if (!email) return null;
  const trimmed = email.trim();
  const atIdx = trimmed.indexOf('@');
  if (atIdx <= 0) return '[REDACTED]';
  const local = trimmed.slice(0, atIdx);
  const domain = trimmed.slice(atIdx + 1);
  const prefix = local.length <= 2 ? local[0] : local.slice(0, 2);
  return `${prefix}***@${domain}`;
}

export function scrubTextForLog(
  raw: string | null | undefined,
  maxLength = 2000,
  opts: { scrubPii?: boolean; allowNewlines?: boolean } = {},
): string {
  if (!raw) return '';
  let out = raw;
  if (opts.allowNewlines) {
    out = out.replace(/\r\n/g, '\n');
  } else {
    out = out.replace(/[\r\n\t\u2028\u2029]+/g, ' ');
  }
  out = stripUnsafeControlChars(out)
    .replace(JWT_PATTERN, '[REDACTED_JWT]')
    .replace(BEARER_PATTERN, 'Bearer [REDACTED]')
    .replace(SIGNED_QUERY_PATTERN, '$1[REDACTED]');

  if (opts.scrubPii) {
    out = out
      .replace(EMAIL_PATTERN, '[REDACTED_EMAIL]')
      .replace(PHONE_ID_PATTERN, '[REDACTED_PHONE]');
  }

  if (!opts.allowNewlines) {
    out = out.replace(/\s{2,}/g, ' ').trim();
  }

  if (out.length > maxLength) {
    return `${out.slice(0, Math.max(0, maxLength - 3))}...`;
  }
  return out;
}

export function redactStructuredValue(
  value: unknown,
  opts: { scrubPii?: boolean; maxDepth?: number; maxStringLength?: number } = {},
  depth = 0,
): unknown {
  const maxDepth = opts.maxDepth ?? 5;
  const maxStrLen = opts.maxStringLength ?? 600;

  if (value === null || value === undefined) return null;
  if (value instanceof Date) return value.toISOString();
  if (typeof value === 'boolean' || typeof value === 'number') {
    return Number.isFinite(value as number) || typeof value === 'boolean' ? value : null;
  }
  if (typeof value === 'bigint') return value.toString();
  if (typeof value === 'string') {
    return scrubTextForLog(value, maxStrLen, { scrubPii: opts.scrubPii });
  }
  if (depth >= maxDepth) {
    return '[TRUNCATED]';
  }
  if (Array.isArray(value)) {
    return value
      .slice(0, 40)
      .map((item) => redactStructuredValue(item, opts, depth + 1));
  }
  if (typeof value === 'object') {
    const out: Record<string, unknown> = {};
    const entries = Object.entries(value as Record<string, unknown>).slice(0, 50);
    for (const [key, val] of entries) {
      if (SENSITIVE_KEY_PATTERN.test(key)) {
        out[key] = '[REDACTED]';
      } else {
        out[key] = redactStructuredValue(val, opts, depth + 1);
      }
    }
    return out;
  }
  return String(value).slice(0, maxStrLen);
}

export function redactSnapshot(
  record: Record<string, unknown> | null | undefined,
): Record<string, unknown> | null {
  if (!record) return null;
  const scrubbed = redactStructuredValue(record, {
    scrubPii: false,
    maxDepth: 4,
    maxStringLength: 500,
  });
  return scrubbed && typeof scrubbed === 'object' && !Array.isArray(scrubbed)
    ? (scrubbed as Record<string, unknown>)
    : null;
}

export function computeErrorFingerprint(input: {
  source: string;
  errorCode?: string | null;
  message: string;
  route?: string | null;
}): string {
  const normalizedMsg = input.message
    .replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, '<uuid>')
    .replace(/\b\d{4,}\b/g, '<num>')
    .slice(0, 240);
  const raw = `${input.source}|${input.errorCode ?? ''}|${input.route ?? ''}|${normalizedMsg}`;
  return createHash('sha256').update(raw).digest('hex');
}
