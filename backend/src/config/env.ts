import { z } from 'zod';

const csvList = (raw: string | undefined): string[] =>
  (raw ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().min(1).max(65535).default(3000),
  API_DOMAIN: z.string().default('localhost:3000'),
  PUBLIC_WEB_URL: z.string().default('http://localhost:3000'),
  CORS_ALLOWED_ORIGINS: z.string().default('http://localhost:3000'),

  DATABASE_URL: z.string().optional(),
  PG_POOL_MAX: z.coerce.number().int().min(1).max(60).default(25),
  WORKER_PG_POOL_MAX: z.coerce.number().int().min(1).max(20).default(8),
  REDIS_URL: z.string().optional(),

  JWT_ACCESS_SECRET: z.string().optional(),
  JWT_REFRESH_SECRET: z.string().optional(),
  JWT_ISSUER: z.string().default('https://api.hiqeo.app'),
  JWT_AUDIENCE: z.string().default('hiqeo-clients'),
  JWT_ACCESS_TTL_SEC: z.coerce.number().int().min(60).max(86400).default(900),
  JWT_REFRESH_TTL_DAYS: z.coerce.number().int().min(1).max(365).default(30),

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
  PORT: number;
  API_DOMAIN: string;
  PUBLIC_WEB_URL: string;
  corsAllowedOrigins: string[];
  DATABASE_URL: string;
  PG_POOL_MAX: number;
  WORKER_PG_POOL_MAX: number;
  REDIS_URL: string;
  JWT_ACCESS_SECRET: string;
  JWT_REFRESH_SECRET: string;
  JWT_ISSUER: string;
  JWT_AUDIENCE: string;
  JWT_ACCESS_TTL_SEC: number;
  JWT_REFRESH_TTL_DAYS: number;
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
  const redisUrl = parsed.REDIS_URL ?? (isProd ? '' : 'redis://127.0.0.1:6379');
  const accessSecret =
    parsed.JWT_ACCESS_SECRET ?? (isProd ? '' : 'hiqeo-dev-only-access-secret-min-32-chars');
  const refreshSecret =
    parsed.JWT_REFRESH_SECRET ?? (isProd ? '' : 'hiqeo-dev-only-refresh-secret-min-32-chars');
  const pepper = parsed.ACADEMIC_EMAIL_PEPPER ?? (isProd ? '' : 'hiqeo-dev-only-pepper');
  const sosSecret = parsed.SOS_SIGNING_SECRET ?? (isProd ? '' : 'hiqeo-dev-only-sos-secret');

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
    if (corsAllowedOrigins.length === 0 || corsAllowedOrigins.includes('*')) {
      throw new Error('CORS_ALLOWED_ORIGINS must specify explicit origin(s) and cannot be empty or * in production');
    }
  }

  return {
    NODE_ENV: parsed.NODE_ENV,
    PORT: parsed.PORT,
    API_DOMAIN: parsed.API_DOMAIN,
    PUBLIC_WEB_URL: parsed.PUBLIC_WEB_URL,
    corsAllowedOrigins,
    DATABASE_URL: dbUrl,
    PG_POOL_MAX: parsed.PG_POOL_MAX,
    WORKER_PG_POOL_MAX: parsed.WORKER_PG_POOL_MAX,
    REDIS_URL: redisUrl,
    JWT_ACCESS_SECRET: accessSecret,
    JWT_REFRESH_SECRET: refreshSecret,
    JWT_ISSUER: parsed.JWT_ISSUER,
    JWT_AUDIENCE: parsed.JWT_AUDIENCE,
    JWT_ACCESS_TTL_SEC: parsed.JWT_ACCESS_TTL_SEC,
    JWT_REFRESH_TTL_DAYS: parsed.JWT_REFRESH_TTL_DAYS,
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
    R2_BUCKET: parsed.R2_BUCKET,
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
