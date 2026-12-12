import { createHash } from 'node:crypto';
import type { AppEnv } from '../config/env.js';

const BLOCKED_FREE_DOMAINS = new Set([
  'gmail.com',
  'yahoo.com',
  'yahoo.co.id',
  'outlook.com',
  'hotmail.com',
  'live.com',
  'icloud.com',
  'proton.me',
  'protonmail.com',
  'mailinator.com',
  'tempmail.com',
  'guerrillamail.com',
]);

const BLOCKED_NON_STUDENT_LABELS = new Set([
  'guru',
  'admin',
  'dinas',
  'tendik',
  'pegawai',
  'staff',
  'dosen',
  'alumni',
  'sd',
  'smp',
]);

const ALLOWED_ACADEMIC_SUFFIXES = [
  '.ac.id',
  '.edu.id',
  '.edu',
  '.sch.id',
  'siswa.belajar.id',
  'sma.belajar.id',
  'smk.belajar.id',
  'madrasah.kemenag.go.id',
];

export interface ValidatedAcademicEmail {
  normalizedEmail: string;
  domain: string;
  emailHash: string;
}

export function validateAcademicEmail(
  rawEmail: string,
  pepper: string,
): ValidatedAcademicEmail {
  const trimmed = rawEmail.trim().toLowerCase();
  const atIdx = trimmed.lastIndexOf('@');
  if (atIdx <= 0 || atIdx === trimmed.length - 1) {
    throw Object.assign(new Error('Format email akademik tidak valid.'), {
      statusCode: 400,
      code: 'INVALID_EMAIL_FORMAT',
    });
  }

  let local = trimmed.slice(0, atIdx);
  const domain = trimmed.slice(atIdx + 1);

  if (BLOCKED_FREE_DOMAINS.has(domain)) {
    throw Object.assign(new Error('Gunakan email institusi pendidikan resmi, bukan email umum.'), {
      statusCode: 400,
      code: 'NON_ACADEMIC_EMAIL_DOMAIN',
    });
  }

  const domainLabels = domain.split('.');
  if (domainLabels.some((lbl) => BLOCKED_NON_STUDENT_LABELS.has(lbl))) {
    throw Object.assign(new Error('Domain non-mahasiswa/pelajar tidak memenuhi syarat.'), {
      statusCode: 400,
      code: 'NON_STUDENT_DOMAIN',
    });
  }

  const isAllowed = ALLOWED_ACADEMIC_SUFFIXES.some(
    (suffix) => domain === suffix.replace(/^\./, '') || domain.endsWith(suffix),
  );
  if (!isAllowed) {
    throw Object.assign(
      new Error('Gunakan email akademik (.ac.id, .edu.id, .edu, .sch.id, atau belajar.id pelajar).'),
      { statusCode: 400, code: 'UNSUPPORTED_ACADEMIC_DOMAIN' },
    );
  }

  const plusIdx = local.indexOf('+');
  if (plusIdx > 0) {
    local = local.slice(0, plusIdx);
  }
  const normalizedEmail = `${local}@${domain}`;
  const emailHash = createHash('sha256')
    .update(`${pepper}:${normalizedEmail}`)
    .digest('hex');

  return { normalizedEmail, domain, emailHash };
}

export async function sendAcademicOtpEmail(
  env: AppEnv,
  toEmail: string,
  otpCode: string,
): Promise<boolean> {
  if (!env.RESEND_API_KEY) {
    console.warn('[email] RESEND_API_KEY tidak diset; pengiriman OTP dilewati.');
    return false;
  }

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${env.RESEND_API_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: env.EMAIL_FROM,
      to: [toEmail],
      subject: `Kode Verifikasi Hiqeo Pelajar/Mahasiswa: ${otpCode}`,
      text:
        `Kode OTP verifikasi akun Hiqeo Anda adalah ${otpCode}.\n\n` +
        'Kode ini berlaku selama 10 menit dan hanya boleh digunakan oleh pemilik akun.',
    }),
  });
  return res.ok;
}

export async function sendModerationWebhook(
  env: AppEnv,
  payload: Record<string, unknown>,
): Promise<void> {
  if (!env.MODERATION_WEBHOOK_URL) return;
  try {
    await fetch(env.MODERATION_WEBHOOK_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    });
  } catch (err) {
    console.error('[webhook] delivery error:', (err as Error).message);
  }
}
