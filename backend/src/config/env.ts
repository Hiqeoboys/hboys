import { z } from 'zod';

const csvList = (raw: string | undefined): string[] =>
  (raw ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

const optionalBool = z
  .enum(['true', 'false', '1', '0'])
  .optional()
  .transform((v) => (v === undefined ? undefined : v === 'true' || v === '1'));

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  HOST: z.string().trim().min(1).default('127.0.0.1'),
  PORT: z.coerce.number().int().min(1).max(65535).default(3000),
  API_DOMAIN: z.string().default('localhost:3000'),
  PUBLIC_WEB_URL: z.string().default('http://localhost:3000'),
  CORS_ALLOWED_ORIGINS: z.string().default('http://localhost:3000'),
  TRUST_CLOUDFLARE_PROXY: optionalBool,

  DATABASE_URL: z.string().optional(),
  ADMIN_DATABASE_URL: z.string().optional(),
  PG_POOL_MAX: z.coerce.number().int().min(1).max(60).default(25),
  ADMIN_PG_POOL_MAX: z.coerce.number().int().min(1).max(15).default(5),
  WORKER_PG_POOL_MAX: z.coerce.number().int().min(1).max(20).default(8),
  PG_STATEMENT_TIMEOUT_MS: z.coerce.number().int().min(500).max(30_000).default(5_000),
  PG_IDLE_IN_TX_TIMEOUT_MS: z.coerce.number().int().min(1_000).max(60_000).default(10_000),
  PG_SSL_MODE: z.enum(['auto', 'disable', 'require', 'verify-full']).default('auto'),
  PG_SSL_CA_PATH: z.string().default(''),
  REDIS_URL: z.string().optional(),

  JWT_ACCESS_SECRET: z.string().optional(),
  JWT_REFRESH_SECRET: z.string().optional(),
  JWT_ISSUER: z.string().default('https://api.hiqeo.app'),
  JWT_AUDIENCE: z.string().default('hiqeo-clients'),
  JWT_ACCESS_TTL_SEC: z.coerce.number().int().min(60).max(86400).default(900),
  JWT_REFRESH_TTL_DAYS: z.coerce.number().int().min(1).max(365).default(30),

  // Zero-trust Admin BFF + Session + MFA + Cloudflare Access
  BFF_HMAC_SECRET: z.string().optional(),
  ADMIN_BFF_REQUIRED: optionalBool,
  ADMIN_SESSION_REQUIRED: optionalBool,
  ADMIN_MFA_REQUIRED: optionalBool,
  ADMIN_SESSION_TTL_SEC: z.coerce.number().int().min(300).max(86_400).default(28_800),
  ADMIN_MFA_ENCRYPTION_KEY: z.string().optional(),
  CF_ACCESS_ENABLED: optionalBool,
  CF_ACCESS_TEAM_DOMAIN: z.string().default(''),
  CF_ACCESS_AUD: z.string().default(''),

  ACADEMIC_EMAIL_PEPPER: z.string().optional(),
  SOS_SIGNING_SECRET: z.string().optional(),

  GOOGLE_OAUTH_CLIENT_IDS: z.string().default(''),
  GOOGLE_OAUTH_CLIENT_SECRET: z.string().default(''),
  APPLE_CLIENT_IDS: z.string().default('com.hiqeo.app,com.hiqeo.web'),
  APPLE_OAUTH_REDIRECT_URI: z.string().default(''),
  STRAVA_CLIENT_ID: z.string().default(''),
  STRAVA_CLIENT_SECRET: z.string().default(''),
  STRAVA_REDIRECT_URI: z.string().default(''),

  R2_ACCOUNT_ID: z.string().default(''),
  R2_ACCESS_KEY_ID: z.string().default(''),
  R2_SECRET_ACCESS_KEY: z.string().default(''),
  R2_BUCKET: z.string().default('hiqeo-media'),
  R2_PUBLIC_BUCKET: z.string().default(''),
  R2_PRIVATE_BUCKET: z.string().default(''),
  R2_PUBLIC_BASE_URL: z.string().default('https://cdn.hiqeo.app'),

  FCM_PROJECT_ID: z.string().default(''),
  FCM_CLIENT_EMAIL: z.string().default(''),
  FCM_PRIVATE_KEY: z.string().default(''),

  WHATSAPP_PHONE_NUMBER_ID: z.string().default(''),
  WHATSAPP_ACCESS_TOKEN: z.string().default(''),
  WHATSAPP_SOS_TEMPLATE_NAME: z.string().default('hiqeo_sos_alert'),
  WHATSAPP_SOS_LANGUAGE_CODE: z.string().default('id'),

  RESEND_API_KEY: z.string().default(''),
  EMAIL_FROM: z.string().default('Hiqeo <noreply@hiqeo.app>'),
  MODERATION_WEBHOOK_URL: z.string().default(''),
});

export interface AppEnv {
  NODE_ENV: 'development' | 'test' | 'production';
  HOST: string;
  PORT: number;
  API_DOMAIN: string;
  PUBLIC_WEB_URL: string;
  corsAllowedOrigins: string[];
  TRUST_CLOUDFLARE_PROXY: boolean;
  DATABASE_URL: string;
  ADMIN_DATABASE_URL: string | null;
  PG_POOL_MAX: number;
  ADMIN_PG_POOL_MAX: number;
  WORKER_PG_POOL_MAX: number;
  PG_STATEMENT_TIMEOUT_MS: number;
  PG_IDLE_IN_TX_TIMEOUT_MS: number;
  PG_SSL_MODE: 'auto' | 'disable' | 'require' | 'verify-full';
  PG_SSL_CA_PATH: string;
  REDIS_URL: string;
  JWT_ACCESS_SECRET: string;
  JWT_REFRESH_SECRET: string;
  JWT_ISSUER: string;
  JWT_AUDIENCE: string;
  JWT_ACCESS_TTL_SEC: number;
  JWT_REFRESH_TTL_DAYS: number;
  BFF_HMAC_SECRET: string;
  ADMIN_BFF_REQUIRED: boolean;
  ADMIN_SESSION_REQUIRED: boolean;
  ADMIN_MFA_REQUIRED: boolean;
  ADMIN_SESSION_TTL_SEC: number;
  ADMIN_MFA_ENCRYPTION_KEY: string;
  CF_ACCESS_ENABLED: boolean;
  CF_ACCESS_TEAM_DOMAIN: string;
  CF_ACCESS_AUD: string;
  ACADEMIC_EMAIL_PEPPER: string;
  SOS_SIGNING_SECRET: string;
  googleClientIds: string[];
  GOOGLE_OAUTH_CLIENT_SECRET: string;
  appleClientIds: string[];
  APPLE_OAUTH_REDIRECT_URI: string;
  STRAVA_CLIENT_ID: string;
  STRAVA_CLIENT_SECRET: string;
  STRAVA_REDIRECT_URI: string;
  R2_ACCOUNT_ID: string;
  R2_ACCESS_KEY_ID: string;
  R2_SECRET_ACCESS_KEY: string;
  R2_BUCKET: string;
  R2_PUBLIC_BUCKET: string;
  R2_PRIVATE_BUCKET: string;
  R2_PUBLIC_BASE_URL: string;
  FCM_PROJECT_ID: string;
  FCM_CLIENT_EMAIL: string;
  FCM_PRIVATE_KEY: string;
  WHATSAPP_PHONE_NUMBER_ID: string;
  WHATSAPP_ACCESS_TOKEN: string;
  WHATSAPP_SOS_TEMPLATE_NAME: string;
  WHATSAPP_SOS_LANGUAGE_CODE: string;
  RESEND_API_KEY: string;
  EMAIL_FROM: string;
  MODERATION_WEBHOOK_URL: string;
}

export function loadEnv(source: Record<string, string | undefined> = process.env): AppEnv {
  const parsed = envSchema.parse(source);
  const isProd = parsed.NODE_ENV === 'production';

  const dbUrl = parsed.DATABASE_URL ?? (isProd ? '' : 'postgresql://hiqeo:dev@127.0.0.1:5432/hiqeo');
  const rawAdminDbUrl = parsed.ADMIN_DATABASE_URL?.trim() || null;
  const adminDbUrl = rawAdminDbUrl && !rawAdminDbUrl.includes('change_me') ? rawAdminDbUrl : null;
  if (adminDbUrl) {
    try {
      const parsedUrl = new URL(adminDbUrl);
      const roleName = decodeURIComponent(parsedUrl.username || '').toLowerCase();
      if (roleName === 'postgres' || roleName === 'supabase_admin') {
        throw new Error('ADMIN_DATABASE_URL cannot connect as a superuser role (postgres/supabase_admin)');
      }
    } catch (err) {
      if (err instanceof Error && err.message.includes('superuser')) {
        throw err;
      }
      if (isProd) {
        throw new Error('ADMIN_DATABASE_URL must be a valid PostgreSQL connection URI');
      }
    }
  }

  const redisUrl = parsed.REDIS_URL ?? (isProd ? '' : 'redis://127.0.0.1:6379');
  const accessSecret =
    parsed.JWT_ACCESS_SECRET ?? (isProd ? '' : 'hiqeo-dev-only-access-secret-min-32-chars');
  const refreshSecret =
    parsed.JWT_REFRESH_SECRET ?? (isProd ? '' : 'hiqeo-dev-only-refresh-secret-min-32-chars');
  const pepper = parsed.ACADEMIC_EMAIL_PEPPER ?? (isProd ? '' : 'hiqeo-dev-only-pepper');
  const sosSecret = parsed.SOS_SIGNING_SECRET ?? (isProd ? '' : 'hiqeo-dev-only-sos-secret');
  const bffHmacSecret =
    parsed.BFF_HMAC_SECRET?.trim() ?? (isProd ? '' : '');
  const mfaEncKey =
    parsed.ADMIN_MFA_ENCRYPTION_KEY?.trim() || accessSecret;

  const adminBffRequired = parsed.ADMIN_BFF_REQUIRED ?? (isProd || bffHmacSecret.length > 0);
  const adminSessionRequired = parsed.ADMIN_SESSION_REQUIRED ?? isProd;
  const adminMfaRequired = parsed.ADMIN_MFA_REQUIRED ?? isProd;
  const cfAccessEnabled = parsed.CF_ACCESS_ENABLED ?? false;
  const trustCloudflareProxy = parsed.TRUST_CLOUDFLARE_PROXY ?? isProd;

  const r2PublicBucket = (parsed.R2_PUBLIC_BUCKET || parsed.R2_BUCKET || 'hiqeo-media').trim();
  const r2PrivateBucket = (parsed.R2_PRIVATE_BUCKET || (isProd ? '' : `${r2PublicBucket}-private`)).trim();

  const corsAllowedOrigins = csvList(parsed.CORS_ALLOWED_ORIGINS);

  if (isProd) {
    const required: Array<[string, string]> = [
      ['DATABASE_URL', dbUrl],
      ['REDIS_URL', redisUrl],
      ['JWT_ACCESS_SECRET', accessSecret],
      ['JWT_REFRESH_SECRET', refreshSecret],
      ['ACADEMIC_EMAIL_PEPPER', pepper],
      ['SOS_SIGNING_SECRET', sosSecret],
    ];
    for (const [key, val] of required) {
      if (!val || val.startsWith('change_me')) {
        throw new Error(`Missing or placeholder production env: ${key}`);
      }
    }
    if (accessSecret.length < 32 || refreshSecret.length < 32) {
      throw new Error('JWT_ACCESS_SECRET and JWT_REFRESH_SECRET must be >= 32 characters in production');
    }
    if (pepper.length < 16 || sosSecret.length < 16) {
      throw new Error('ACADEMIC_EMAIL_PEPPER and SOS_SIGNING_SECRET must be >= 16 characters in production');
    }
    if (adminBffRequired && (bffHmacSecret.length < 32 || bffHmacSecret.startsWith('change_me'))) {
      throw new Error('BFF_HMAC_SECRET must be >= 32 random characters in production');
    }
    if (cfAccessEnabled && (!parsed.CF_ACCESS_TEAM_DOMAIN.trim() || !parsed.CF_ACCESS_AUD.trim())) {
      throw new Error('CF_ACCESS_TEAM_DOMAIN and CF_ACCESS_AUD are required when CF_ACCESS_ENABLED=true');
    }
    if (corsAllowedOrigins.length === 0 || corsAllowedOrigins.includes('*')) {
      throw new Error('CORS_ALLOWED_ORIGINS must specify explicit origin(s) and cannot be empty or * in production');
    }
    const r2Configured = Boolean(
      parsed.R2_ACCOUNT_ID && parsed.R2_ACCESS_KEY_ID && parsed.R2_SECRET_ACCESS_KEY,
    );
    if (r2Configured && (!r2PrivateBucket || r2PrivateBucket === r2PublicBucket)) {
      throw new Error('R2_PRIVATE_BUCKET must be configured and distinct from R2_PUBLIC_BUCKET in production');
    }
  }

  return {
    NODE_ENV: parsed.NODE_ENV,
    HOST: parsed.HOST,
    PORT: parsed.PORT,
    API_DOMAIN: parsed.API_DOMAIN,
    PUBLIC_WEB_URL: parsed.PUBLIC_WEB_URL,
    corsAllowedOrigins,
    TRUST_CLOUDFLARE_PROXY: trustCloudflareProxy,
    DATABASE_URL: dbUrl,
    ADMIN_DATABASE_URL: adminDbUrl,
    PG_POOL_MAX: parsed.PG_POOL_MAX,
    ADMIN_PG_POOL_MAX: parsed.ADMIN_PG_POOL_MAX,
    WORKER_PG_POOL_MAX: parsed.WORKER_PG_POOL_MAX,
    PG_STATEMENT_TIMEOUT_MS: parsed.PG_STATEMENT_TIMEOUT_MS,
    PG_IDLE_IN_TX_TIMEOUT_MS: parsed.PG_IDLE_IN_TX_TIMEOUT_MS,
    PG_SSL_MODE: parsed.PG_SSL_MODE,
    PG_SSL_CA_PATH: parsed.PG_SSL_CA_PATH.trim(),
    REDIS_URL: redisUrl,
    JWT_ACCESS_SECRET: accessSecret,
    JWT_REFRESH_SECRET: refreshSecret,
    JWT_ISSUER: parsed.JWT_ISSUER,
    JWT_AUDIENCE: parsed.JWT_AUDIENCE,
    JWT_ACCESS_TTL_SEC: parsed.JWT_ACCESS_TTL_SEC,
    JWT_REFRESH_TTL_DAYS: parsed.JWT_REFRESH_TTL_DAYS,
    BFF_HMAC_SECRET: bffHmacSecret,
    ADMIN_BFF_REQUIRED: adminBffRequired,
    ADMIN_SESSION_REQUIRED: adminSessionRequired,
    ADMIN_MFA_REQUIRED: adminMfaRequired,
    ADMIN_SESSION_TTL_SEC: parsed.ADMIN_SESSION_TTL_SEC,
    ADMIN_MFA_ENCRYPTION_KEY: mfaEncKey,
    CF_ACCESS_ENABLED: cfAccessEnabled,
    CF_ACCESS_TEAM_DOMAIN: parsed.CF_ACCESS_TEAM_DOMAIN.trim(),
    CF_ACCESS_AUD: parsed.CF_ACCESS_AUD.trim(),
    ACADEMIC_EMAIL_PEPPER: pepper,
    SOS_SIGNING_SECRET: sosSecret,
    googleClientIds: csvList(parsed.GOOGLE_OAUTH_CLIENT_IDS),
    GOOGLE_OAUTH_CLIENT_SECRET: parsed.GOOGLE_OAUTH_CLIENT_SECRET,
    appleClientIds: csvList(parsed.APPLE_CLIENT_IDS),
    APPLE_OAUTH_REDIRECT_URI: parsed.APPLE_OAUTH_REDIRECT_URI,
    STRAVA_CLIENT_ID: parsed.STRAVA_CLIENT_ID,
    STRAVA_CLIENT_SECRET: parsed.STRAVA_CLIENT_SECRET,
    STRAVA_REDIRECT_URI: parsed.STRAVA_REDIRECT_URI,
    R2_ACCOUNT_ID: parsed.R2_ACCOUNT_ID,
    R2_ACCESS_KEY_ID: parsed.R2_ACCESS_KEY_ID,
    R2_SECRET_ACCESS_KEY: parsed.R2_SECRET_ACCESS_KEY,
    R2_BUCKET: r2PublicBucket,
    R2_PUBLIC_BUCKET: r2PublicBucket,
    R2_PRIVATE_BUCKET: r2PrivateBucket,
    R2_PUBLIC_BASE_URL: parsed.R2_PUBLIC_BASE_URL.replace(/\/+$/, ''),
    FCM_PROJECT_ID: parsed.FCM_PROJECT_ID,
    FCM_CLIENT_EMAIL: parsed.FCM_CLIENT_EMAIL,
    FCM_PRIVATE_KEY: parsed.FCM_PRIVATE_KEY.replace(/\\n/g, '\n'),
    WHATSAPP_PHONE_NUMBER_ID: parsed.WHATSAPP_PHONE_NUMBER_ID,
    WHATSAPP_ACCESS_TOKEN: parsed.WHATSAPP_ACCESS_TOKEN,
    WHATSAPP_SOS_TEMPLATE_NAME: parsed.WHATSAPP_SOS_TEMPLATE_NAME,
    WHATSAPP_SOS_LANGUAGE_CODE: parsed.WHATSAPP_SOS_LANGUAGE_CODE,
    RESEND_API_KEY: parsed.RESEND_API_KEY,
    EMAIL_FROM: parsed.EMAIL_FROM,
    MODERATION_WEBHOOK_URL: parsed.MODERATION_WEBHOOK_URL,
  };
}
