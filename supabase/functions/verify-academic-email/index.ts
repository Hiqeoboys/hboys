// Supabase Edge Function: verify-academic-email
// Verifies Indonesian university and high school academic emails via 6-digit OTP.
// Actions:
//   - "request-otp": JWT auth, strict domain allowlist/blocklist, 1-email uniqueness,
//     rate limits (max 3/hour & 60s cooldown), salted SHA-256 OTP, email dispatch.
//   - "confirm-otp": constant-time OTP verification, max 5 failed attempts, atomic
//     approval + profile entitlement update via SQL RPC.

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const LOCAL_PART_RE = /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}$/;
const DOMAIN_LABEL_RE = /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/;
const OTP_RE = /^\d{6}$/;

const OTP_TTL_SECONDS = 600;
const OTP_COOLDOWN_SECONDS = 60;
const OTP_MAX_REQUESTS_PER_HOUR = 3;
const OTP_MAX_ATTEMPTS = 5;

const BLOCKED_SUBDOMAIN_LABELS = new Set<string>([
  "guru",
  "admin",
  "dinas",
  "tendik",
  "pegawai",
  "staff",
  "dosen",
  "alumni",
  "sd",
  "smp",
]);

const FREE_AND_DISPOSABLE_DOMAINS = new Set<string>([
  "gmail.com",
  "googlemail.com",
  "yahoo.com",
  "yahoo.co.id",
  "ymail.com",
  "outlook.com",
  "hotmail.com",
  "live.com",
  "msn.com",
  "icloud.com",
  "me.com",
  "mac.com",
  "proton.me",
  "protonmail.com",
  "aol.com",
  "zoho.com",
  "gmx.com",
  "mail.com",
  "yandex.com",
  "mailinator.com",
  "guerrillamail.com",
  "10minutemail.com",
  "tempmail.com",
  "temp-mail.org",
  "yopmail.com",
  "sharklasers.com",
  "throwawaymail.com",
  "trashmail.com",
  "getnada.com",
  "dispostable.com",
  "maildrop.cc",
  "fakeinbox.com",
]);

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

type ValidationResult =
  | {
      ok: true;
      normalizedEmail: string;
      canonicalEmail: string;
      domain: string;
      category: "university" | "school";
    }
  | {
      ok: false;
      code:
        | "invalid_email"
        | "free_or_disposable_email"
        | "blocked_non_student_subdomain"
        | "domain_not_allowed";
      message: string;
      suggestManual: boolean;
    };

function matchesDomainOrSubdomain(domain: string, root: string): boolean {
  return domain === root || domain.endsWith(`.${root}`);
}

function validateAcademicEmail(rawInput: unknown): ValidationResult {
  const normalized = String(rawInput ?? "").trim().toLowerCase();
  if (!normalized || normalized.length > 254 || /\s/.test(normalized)) {
    return {
      ok: false,
      code: "invalid_email",
      message: "Masukkan alamat email akademik yang valid.",
      suggestManual: false,
    };
  }

  const atParts = normalized.split("@");
  if (atParts.length !== 2) {
    return {
      ok: false,
      code: "invalid_email",
      message: "Format alamat email tidak valid.",
      suggestManual: false,
    };
  }

  const [local, domain] = atParts;
  if (
    !local ||
    !domain ||
    local.startsWith(".") ||
    local.endsWith(".") ||
    local.includes("..") ||
    !LOCAL_PART_RE.test(local) ||
    domain.length > 253 ||
    domain.includes("..")
  ) {
    return {
      ok: false,
      code: "invalid_email",
      message: "Format alamat email tidak valid.",
      suggestManual: false,
    };
  }

  const labels = domain.split(".");
  if (labels.length < 2 || labels.some((label) => !DOMAIN_LABEL_RE.test(label))) {
    return {
      ok: false,
      code: "invalid_email",
      message: "Domain email tidak valid.",
      suggestManual: false,
    };
  }

  for (const blocked of FREE_AND_DISPOSABLE_DOMAINS) {
    if (matchesDomainOrSubdomain(domain, blocked)) {
      return {
        ok: false,
        code: "free_or_disposable_email",
        message:
          "Gunakan email resmi kampus atau sekolah, bukan email pribadi atau sekali pakai. Jika belum punya, unggah foto KTM atau Kartu Pelajar.",
        suggestManual: true,
      };
    }
  }

  const isIdAcademicSuffix =
    domain.endsWith(".ac.id") ||
    domain.endsWith(".edu.id") ||
    domain.endsWith(".sch.id") ||
    domain.endsWith(".belajar.id") ||
    domain.endsWith(".go.id");
  const suffixLabelsCount = isIdAcademicSuffix ? 2 : 1;
  const hostLabels = labels.slice(0, Math.max(0, labels.length - suffixLabelsCount));

  if (hostLabels.some((label) => BLOCKED_SUBDOMAIN_LABELS.has(label))) {
    return {
      ok: false,
      code: "blocked_non_student_subdomain",
      message:
        "Domain staf, guru, dinas, alumni, atau jenjang non-SMA/SMK tidak didukung untuk verifikasi otomatis. Silakan gunakan jalur upload KTM atau Kartu Pelajar manual jika memenuhi syarat.",
      suggestManual: true,
    };
  }

  let category: "university" | "school" | null = null;
  if (
    (domain.endsWith(".ac.id") && labels.length >= 3) ||
    (domain.endsWith(".edu.id") && labels.length >= 3) ||
    (domain.endsWith(".edu") && labels.length >= 2)
  ) {
    category = "university";
  } else if (
    (domain.endsWith(".sch.id") && labels.length >= 3) ||
    matchesDomainOrSubdomain(domain, "sma.belajar.id") ||
    matchesDomainOrSubdomain(domain, "smk.belajar.id") ||
    matchesDomainOrSubdomain(domain, "siswa.belajar.id") ||
    domain === "madrasah.kemenag.go.id"
  ) {
    category = "school";
  }

  if (!category) {
    return {
      ok: false,
      code: "domain_not_allowed",
      message:
        "Domain email belum terdaftar sebagai domain kampus atau sekolah yang didukung (.ac.id, .sch.id, @sma.belajar.id, .edu.id, .edu). Kamu tetap bisa verifikasi lewat upload KTM.",
      suggestManual: true,
    };
  }

  // Strip +subaddress tags so one mailbox cannot verify multiple Hiqeo accounts.
  const plusIdx = local.indexOf("+");
  const canonicalLocal = plusIdx >= 0 ? local.slice(0, plusIdx) : local;
  if (!canonicalLocal) {
    return {
      ok: false,
      code: "invalid_email",
      message: "Format alamat email tidak valid.",
      suggestManual: false,
    };
  }

  return {
    ok: true,
    normalizedEmail: normalized,
    canonicalEmail: `${canonicalLocal}@${domain}`,
    domain,
    category,
  };
}

function bytesToHex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function sha256Hex(input: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(input),
  );
  return bytesToHex(new Uint8Array(digest));
}

async function hashAcademicEmail(
  canonicalEmail: string,
  pepper: string,
): Promise<string> {
  return sha256Hex(pepper ? `${pepper}:${canonicalEmail}` : canonicalEmail);
}

function generateSaltHex(): string {
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  return bytesToHex(bytes);
}

function generateOtp6(): string {
  // Rejection sampling avoids modulo bias across the 1,000,000 OTP space.
  const limit = Math.floor(0x100000000 / 1_000_000) * 1_000_000;
  const buf = new Uint32Array(1);
  while (true) {
    crypto.getRandomValues(buf);
    if (buf[0] < limit) {
      return String(buf[0] % 1_000_000).padStart(6, "0");
    }
  }
}

async function hashOtp(otp: string, salt: string, pepper: string): Promise<string> {
  return sha256Hex(`${salt}:${otp}:${pepper}`);
}

function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  const maxLen = Math.max(ab.length, bb.length);
  let diff = ab.length ^ bb.length;
  for (let i = 0; i < maxLen; i++) {
    diff |= (ab[i] ?? 0) ^ (bb[i] ?? 0);
  }
  return diff === 0;
}

function hasEmailProviderConfigured(): boolean {
  const resendKey = Deno.env.get("RESEND_API_KEY")?.trim() ?? "";
  const smtpRelayUrl = Deno.env.get("SMTP_RELAY_URL")?.trim() ?? "";
  return Boolean(resendKey || smtpRelayUrl);
}

async function sendOtpEmail(toEmail: string, otp: string): Promise<boolean> {
  const resendKey = Deno.env.get("RESEND_API_KEY")?.trim() ?? "";
  const smtpRelayUrl = Deno.env.get("SMTP_RELAY_URL")?.trim() ?? "";
  const smtpRelayApiKey = Deno.env.get("SMTP_RELAY_API_KEY")?.trim() ?? "";
  const fromEmail =
    Deno.env.get("ACADEMIC_OTP_FROM_EMAIL")?.trim() ||
    "Hiqeo Verifikasi <verifikasi@hiqeo.app>";

  const subject = "Kode Verifikasi Email Akademik Hiqeo";
  const textBody = [
    `Kode OTP verifikasi pelajar/mahasiswa Hiqeo kamu adalah: ${otp}`,
    "",
    "Kode ini berlaku selama 10 menit dan hanya untuk satu kali verifikasi.",
    "Jangan bagikan kode ini kepada siapa pun, termasuk pihak yang mengaku dari Hiqeo.",
    "",
    "Jika kamu tidak meminta verifikasi ini, abaikan email ini.",
  ].join("\n");

  const htmlBody = `
    <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 480px; margin: 0 auto; padding: 24px; color: #111827; background: #f8fafc;">
      <div style="background: #ffffff; border: 1px solid #e2e8f0; border-radius: 16px; padding: 24px;">
        <p style="font-size: 12px; font-weight: 700; letter-spacing: 0.08em; text-transform: uppercase; color: #0f766e; margin: 0 0 8px;">Hiqeo Plus Pelajar</p>
        <h1 style="font-size: 20px; margin: 0 0 12px; color: #0f172a;">Verifikasi Email Akademik</h1>
        <p style="font-size: 14px; line-height: 1.5; color: #475569; margin: 0 0 20px;">
          Masukkan kode 6 digit berikut di aplikasi Hiqeo untuk mengaktifkan status pelajar atau mahasiswa secara otomatis.
        </p>
        <div style="background: #0f172a; color: #f8fafc; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 32px; font-weight: 800; letter-spacing: 0.24em; text-align: center; padding: 16px; border-radius: 12px; margin: 0 0 20px;">
          ${otp}
        </div>
        <p style="font-size: 13px; line-height: 1.5; color: #475569; margin: 0;">
          Kode berlaku selama <strong>10 menit</strong>. Jangan bagikan kode ini kepada siapa pun.
        </p>
      </div>
    </div>
  `.trim();

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 10_000);
  try {
    if (resendKey) {
      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${resendKey}`,
        },
        body: JSON.stringify({
          from: fromEmail,
          to: [toEmail],
          subject,
          text: textBody,
          html: htmlBody,
        }),
        signal: controller.signal,
      });
      return res.ok;
    }

    if (smtpRelayUrl) {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
      };
      if (smtpRelayApiKey) {
        headers.Authorization = `Bearer ${smtpRelayApiKey}`;
      }
      const res = await fetch(smtpRelayUrl, {
        method: "POST",
        headers,
        body: JSON.stringify({
          from: fromEmail,
          to: toEmail,
          subject,
          text: textBody,
          html: htmlBody,
        }),
        signal: controller.signal,
      });
      return res.ok;
    }

    return false;
  } catch {
    return false;
  } finally {
    clearTimeout(timeout);
  }
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { status: 200, headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const hashPepper = Deno.env.get("ACADEMIC_EMAIL_HASH_PEPPER")?.trim() ?? "";

  if (!supabaseUrl || !serviceRoleKey) {
    return json({ error: "supabase_not_configured" }, 500);
  }

  const authHeader = req.headers.get("authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!jwt) {
    return json({ error: "unauthorized", message: "Masuk ke akun terlebih dahulu." }, 401);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);
  const { data: authData, error: authError } = await admin.auth.getUser(jwt);
  const user = authData?.user;
  if (authError || !user?.id || !UUID_RE.test(user.id)) {
    return json({ error: "unauthorized", message: "Sesi akun tidak valid. Masuk ulang." }, 401);
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid_json", message: "Format permintaan tidak valid." }, 400);
  }

  const action = String(body.action ?? "").trim().toLowerCase();
  if (action !== "request-otp" && action !== "confirm-otp") {
    return json({ error: "unsupported_action", message: "Aksi tidak dikenali." }, 400);
  }

  const validation = validateAcademicEmail(body.email);
  if (!validation.ok) {
    return json(
      {
        error: validation.code,
        message: validation.message,
        suggest_manual: validation.suggestManual,
      },
      400,
    );
  }

  const emailHash = await hashAcademicEmail(validation.canonicalEmail, hashPepper);

  if (action === "request-otp") {
    const { data: usedProfile, error: profileLookupErr } = await admin
      .from("profiles")
      .select("id")
      .eq("verified_academic_email_hash", emailHash)
      .neq("id", user.id)
      .maybeSingle();

    if (profileLookupErr) {
      return json({ error: "lookup_failed", message: "Gagal memeriksa ketersediaan email." }, 500);
    }

    if (usedProfile) {
      return json(
        {
          error: "academic_email_already_used",
          message:
            "Email akademik ini sudah dipakai oleh akun Hiqeo lain. Satu email hanya berlaku untuk satu akun.",
          suggest_manual: false,
        },
        409,
      );
    }

    const nowMs = Date.now();
    const oneHourAgoIso = new Date(nowMs - 60 * 60 * 1000).toISOString();
    const { data: recentOtps, error: rateErr } = await admin
      .from("academic_email_otps")
      .select("id, created_at")
      .eq("user_id", user.id)
      .gte("created_at", oneHourAgoIso)
      .order("created_at", { ascending: false });

    if (rateErr) {
      return json({ error: "rate_check_failed", message: "Gagal memeriksa batas permintaan OTP." }, 500);
    }

    const recentList = recentOtps ?? [];
    if (recentList.length >= OTP_MAX_REQUESTS_PER_HOUR) {
      const oldestMs = Date.parse(String(recentList[recentList.length - 1]?.created_at ?? ""));
      const retryAfter = Number.isFinite(oldestMs)
        ? Math.max(60, Math.ceil((oldestMs + 60 * 60 * 1000 - nowMs) / 1000))
        : 3600;
      return json(
        {
          error: "rate_limit_exceeded",
          retry_after_seconds: retryAfter,
          message:
            "Batas permintaan kode OTP (maks. 3 kali per jam) sudah tercapai. Coba lagi nanti atau unggah foto KTM.",
          suggest_manual: true,
        },
        429,
      );
    }

    const latestMs = recentList.length > 0 ? Date.parse(String(recentList[0]?.created_at ?? "")) : NaN;
    if (Number.isFinite(latestMs)) {
      const elapsedSec = Math.floor((nowMs - latestMs) / 1000);
      if (elapsedSec < OTP_COOLDOWN_SECONDS) {
        const retryAfter = OTP_COOLDOWN_SECONDS - Math.max(0, elapsedSec);
        return json(
          {
            error: "cooldown_active",
            retry_after_seconds: retryAfter,
            message: `Tunggu ${retryAfter} detik sebelum meminta kode OTP baru.`,
          },
          429,
        );
      }
    }

    if (!hasEmailProviderConfigured()) {
      return json(
        {
          error: "email_provider_not_configured",
          message:
            "Layanan pengiriman email OTP belum aktif di server. Gunakan upload KTM atau Kartu Pelajar terlebih dahulu.",
          suggest_manual: true,
        },
        503,
      );
    }

    const nowIso = new Date(nowMs).toISOString();
    const expiresAtIso = new Date(nowMs + OTP_TTL_SECONDS * 1000).toISOString();

    await admin
      .from("academic_email_otps")
      .update({ consumed_at: nowIso })
      .eq("user_id", user.id)
      .is("consumed_at", null);

    const otp = generateOtp6();
    const salt = generateSaltHex();
    const otpHash = await hashOtp(otp, salt, hashPepper);

    const { data: insertedOtp, error: insertErr } = await admin
      .from("academic_email_otps")
      .insert({
        user_id: user.id,
        academic_email_hash: emailHash,
        academic_email_domain: validation.domain,
        otp_salt: salt,
        otp_hash: otpHash,
        attempts: 0,
        expires_at: expiresAtIso,
      })
      .select("id")
      .single();

    if (insertErr || !insertedOtp?.id) {
      return json({ error: "otp_store_failed", message: "Gagal membuat kode OTP. Coba lagi." }, 500);
    }

    const delivered = await sendOtpEmail(validation.normalizedEmail, otp);
    if (!delivered) {
      await admin.from("academic_email_otps").delete().eq("id", insertedOtp.id);
      return json(
        {
          error: "email_delivery_failed",
          message:
            "Email OTP gagal dikirim ke alamat tersebut. Periksa alamat email atau gunakan jalur upload KTM.",
          suggest_manual: true,
        },
        502,
      );
    }

    return json({
      ok: true,
      domain: validation.domain,
      category: validation.category,
      expires_in_seconds: OTP_TTL_SECONDS,
      cooldown_seconds: OTP_COOLDOWN_SECONDS,
    });
  }

  const rawOtp = String(body.otp ?? "").trim();
  if (!OTP_RE.test(rawOtp)) {
    return json(
      {
        error: "invalid_otp_format",
        message: "Masukkan 6 digit kode OTP angka yang dikirim ke emailmu.",
      },
      400,
    );
  }

  const { data: activeOtp, error: otpFetchErr } = await admin
    .from("academic_email_otps")
    .select("id, otp_salt, otp_hash, attempts, expires_at")
    .eq("user_id", user.id)
    .eq("academic_email_hash", emailHash)
    .is("consumed_at", null)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (otpFetchErr) {
    return json({ error: "otp_lookup_failed", message: "Gagal memeriksa kode OTP." }, 500);
  }

  if (!activeOtp) {
    return json(
      {
        error: "otp_not_found",
        message: "Kode OTP tidak ditemukan atau sudah dipakai. Minta kode OTP baru.",
      },
      400,
    );
  }

  const expiresMs = Date.parse(String(activeOtp.expires_at ?? ""));
  if (!Number.isFinite(expiresMs) || expiresMs <= Date.now()) {
    await admin
      .from("academic_email_otps")
      .update({ consumed_at: new Date().toISOString() })
      .eq("id", activeOtp.id);
    return json(
      {
        error: "otp_expired",
        message: "Kode OTP sudah kedaluwarsa (melebihi 10 menit). Minta kode baru.",
      },
      400,
    );
  }

  if (Number(activeOtp.attempts ?? 0) >= OTP_MAX_ATTEMPTS) {
    await admin
      .from("academic_email_otps")
      .update({ consumed_at: new Date().toISOString() })
      .eq("id", activeOtp.id);
    return json(
      {
        error: "otp_max_attempts",
        remaining_attempts: 0,
        message: "Batas 5 kali salah OTP tercapai. Minta kode OTP baru.",
      },
      429,
    );
  }

  const candidateHash = await hashOtp(rawOtp, String(activeOtp.otp_salt), hashPepper);
  if (!timingSafeEqual(candidateHash, String(activeOtp.otp_hash))) {
    const { data: nextAttemptsRaw } = await admin.rpc("increment_academic_otp_attempt", {
      p_otp_id: activeOtp.id,
    });
    const nextAttempts = Number(nextAttemptsRaw ?? Number(activeOtp.attempts ?? 0) + 1);
    const remaining = Math.max(0, OTP_MAX_ATTEMPTS - nextAttempts);

    if (remaining <= 0) {
      return json(
        {
          error: "otp_max_attempts",
          remaining_attempts: 0,
          message: "Kode OTP hangus setelah 5 kali percobaan salah. Minta kode OTP baru.",
        },
        429,
      );
    }

    return json(
      {
        error: "otp_mismatch",
        remaining_attempts: remaining,
        message: `Kode OTP tidak sesuai. Sisa ${remaining} percobaan lagi.`,
      },
      400,
    );
  }

  const { data: completedRows, error: completeErr } = await admin.rpc(
    "complete_academic_email_verification",
    {
      p_otp_id: activeOtp.id,
      p_user_id: user.id,
      p_email_hash: emailHash,
      p_email_domain: validation.domain,
      p_institution_name: validation.domain.slice(0, 160),
    },
  );

  if (completeErr) {
    const errMsg = `${completeErr.message ?? ""} ${completeErr.details ?? ""}`.toUpperCase();
    if (completeErr.code === "23505" || errMsg.includes("ACADEMIC_EMAIL_ALREADY_USED")) {
      return json(
        {
          error: "academic_email_already_used",
          message:
            "Email akademik ini sudah dipakai oleh akun Hiqeo lain. Satu email hanya berlaku untuk satu akun.",
        },
        409,
      );
    }
    if (errMsg.includes("OTP_INVALID_OR_EXPIRED")) {
      return json(
        {
          error: "otp_expired",
          message: "Kode OTP sudah tidak berlaku. Minta kode baru.",
        },
        400,
      );
    }
    return json(
      {
        error: "verification_failed",
        message: "Gagal menyelesaikan verifikasi email akademik. Coba lagi.",
      },
      500,
    );
  }

  const resultRow = Array.isArray(completedRows) ? completedRows[0] : completedRows;
  return json({
    ok: true,
    verification_id: resultRow?.verification_id ?? null,
    status: "approved",
    verification_method: "academic_email",
    academic_email_domain: resultRow?.academic_email_domain ?? validation.domain,
    verified_at: resultRow?.verified_at ?? new Date().toISOString(),
  });
});
