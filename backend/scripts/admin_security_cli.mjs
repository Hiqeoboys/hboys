#!/usr/bin/env node
/**
 * Hiqeo Admin Security & Migration CLI (Zero-psql, Zero-devDeps)
 *
 * Commands:
 *   node scripts/admin_security_cli.mjs migrate [--file migrations/0026_security_hardening.sql] [--env .env]
 *   node scripts/admin_security_cli.mjs set-admin-role-password [--env .env]
 *   node scripts/admin_security_cli.mjs enroll-mfa --email <admin@domain> [--verify] [--env .env]
 *   node scripts/admin_security_cli.mjs status [--env .env]
 *
 * Environment overrides (preferred over CLI flags for secrets):
 *   MIGRATION_DATABASE_URL  (optional DB owner/superuser URI for DDL/role grants; falls back to DATABASE_URL)
 *   ADMIN_PANEL_DB_PASSWORD (optional password for set-admin-role-password; otherwise prompted interactively)
 */

import {
  createCipheriv,
  createHash,
  createHmac,
  randomBytes,
  timingSafeEqual,
} from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { stdin as input, stdout as output } from 'node:process';
import { createInterface } from 'node:readline/promises';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const { Client } = pg;
const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const BACKEND_ROOT = resolve(SCRIPT_DIR, '..');
const BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '::1', '[::1]']);
const LOCAL_DOCKER_DB_HOSTS = new Set(['postgres', 'hiqeo_postgres']);

function parseArgs(argv) {
  const [command = 'help', ...rest] = argv;
  const flags = {};
  for (let i = 0; i < rest.length; i += 1) {
    const arg = rest[i];
    if (!arg.startsWith('--')) continue;
    const key = arg.slice(2);
    const next = rest[i + 1];
    if (!next || next.startsWith('--')) {
      flags[key] = true;
    } else {
      flags[key] = next;
      i += 1;
    }
  }
  return { command, flags };
}

function loadEnvFile(envPath) {
  const fileEnv = {};
  if (!envPath || !existsSync(envPath)) return fileEnv;
  const content = readFileSync(envPath, 'utf8');
  for (const rawLine of content.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    const eqIdx = line.indexOf('=');
    if (eqIdx <= 0) continue;
    const key = line.slice(0, eqIdx).trim();
    let val = line.slice(eqIdx + 1).trim();
    if (
      (val.startsWith('"') && val.endsWith('"')) ||
      (val.startsWith("'") && val.endsWith("'"))
    ) {
      val = val.slice(1, -1);
    }
    fileEnv[key] = val;
  }
  return fileEnv;
}

function buildConfig(flags) {
  const defaultEnvPath = existsSync('/etc/hiqeo/backend.env') && !existsSync(resolve(BACKEND_ROOT, '.env'))
    ? '/etc/hiqeo/backend.env'
    : resolve(BACKEND_ROOT, '.env');
  const envPath = typeof flags.env === 'string' ? resolve(flags.env) : defaultEnvPath;
  const fileEnv = loadEnvFile(envPath);
  return {
    envPath,
    get(key, fallback = '') {
      return process.env[key] ?? fileEnv[key] ?? fallback;
    },
  };
}

function buildSslOption(connectionString, cfg) {
  const mode = (cfg.get('PG_SSL_MODE', 'auto') || 'auto').toLowerCase();
  const caPath = cfg.get('PG_SSL_CA_PATH', '').trim();
  let isLoopback = false;
  let isLocalDockerBridge = false;
  let uriSslMode = '';
  try {
    const parsed = new URL(connectionString);
    const host = parsed.hostname.toLowerCase();
    isLoopback = LOOPBACK_HOSTS.has(host);
    isLocalDockerBridge = LOCAL_DOCKER_DB_HOSTS.has(host);
    uriSslMode = (parsed.searchParams.get('sslmode') ?? '').toLowerCase();
  } catch {
    isLoopback = false;
  }

  if (mode === 'disable' && uriSslMode !== 'verify-full' && uriSslMode !== 'require') {
    if (!isLoopback && !isLocalDockerBridge) {
      throw new Error('PG_SSL_MODE=disable ditolak untuk koneksi PostgreSQL lintas host.');
    }
    return undefined;
  }

  const enableSsl =
    mode === 'verify-full' ||
    mode === 'require' ||
    uriSslMode === 'verify-full' ||
    uriSslMode === 'require' ||
    (mode === 'auto' && !isLoopback);

  if (!enableSsl) return undefined;

  const tls = { rejectUnauthorized: true, minVersion: 'TLSv1.3' };
  if (caPath) {
    tls.ca = readFileSync(caPath, 'utf8');
  }
  return tls;
}

async function withDbClient(cfg, fn) {
  const connStr = (cfg.get('MIGRATION_DATABASE_URL') || cfg.get('DATABASE_URL')).trim();
  if (!connStr) {
    throw new Error(
      `DATABASE_URL / MIGRATION_DATABASE_URL tidak ditemukan (env: ${cfg.envPath}).`,
    );
  }
  const ssl = buildSslOption(connStr, cfg);
  const client = new Client({
    connectionString: connStr,
    connectionTimeoutMillis: 10_000,
    ...(ssl ? { ssl } : {}),
  });
  client.on('notice', (msg) => {
    if (msg?.message) {
      console.log(`[pg-notice] ${msg.message}`);
    }
  });
  await client.connect();
  try {
    return await fn(client);
  } finally {
    await client.end();
  }
}

// ---------------------------------------------------------------------------
// TOTP RFC 6238 + AES-256-GCM (100% compatible with src/services/adminSecurity.ts)
// ---------------------------------------------------------------------------
export function encodeBase32(bytes) {
  let bits = 0;
  let value = 0;
  let out = '';
  for (const byte of bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      out += BASE32_ALPHABET[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) {
    out += BASE32_ALPHABET[(value << (5 - bits)) & 31];
  }
  return out;
}

export function decodeBase32(str) {
  const clean = str.toUpperCase().replace(/=+$/g, '').replace(/[^A-Z2-7]/g, '');
  let bits = 0;
  let value = 0;
  const out = [];
  for (const ch of clean) {
    const idx = BASE32_ALPHABET.indexOf(ch);
    if (idx < 0) continue;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      out.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Buffer.from(out);
}

export function generateTotpSecret() {
  return encodeBase32(randomBytes(20));
}

export function computeTotpCode(base32Secret, stepCounter) {
  const key = decodeBase32(base32Secret);
  const counterBuf = Buffer.alloc(8);
  counterBuf.writeBigUInt64BE(BigInt(Math.max(0, Math.floor(stepCounter))));
  const digest = createHmac('sha1', key).update(counterBuf).digest();
  const offset = digest[digest.length - 1] & 0x0f;
  const binary =
    ((digest[offset] & 0x7f) << 24) |
    ((digest[offset + 1] & 0xff) << 16) |
    ((digest[offset + 2] & 0xff) << 8) |
    (digest[offset + 3] & 0xff);
  return String(binary % 1_000_000).padStart(6, '0');
}

export function verifyTotpCode(base32Secret, code, nowMs = Date.now()) {
  const clean = String(code ?? '').trim();
  if (!/^\d{6}$/.test(clean)) return false;
  const step = Math.floor(nowMs / 30_000);
  const candBuf = Buffer.from(clean, 'utf8');
  for (let delta = -1; delta <= 1; delta += 1) {
    const expBuf = Buffer.from(computeTotpCode(base32Secret, step + delta), 'utf8');
    if (expBuf.length === candBuf.length && timingSafeEqual(expBuf, candBuf)) {
      return true;
    }
  }
  return false;
}

export function encryptMfaSecret(plainSecret, keyMaterial) {
  const key = createHash('sha256').update(`hiqeo-mfa-aes256:${keyMaterial}`).digest();
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  const enc = Buffer.concat([cipher.update(plainSecret, 'utf8'), cipher.final()]);
  const tag = cipher.getAuthTag();
  return `v1.${iv.toString('base64url')}.${tag.toString('base64url')}.${enc.toString('base64url')}`;
}

// ---------------------------------------------------------------------------
// Subcommands
// ---------------------------------------------------------------------------
async function cmdMigrate(cfg, flags) {
  const relFile =
    typeof flags.file === 'string'
      ? flags.file
      : 'migrations/0026_security_hardening.sql';
  const sqlPath = resolve(BACKEND_ROOT, relFile);
  if (!existsSync(sqlPath)) {
    throw new Error(`Berkas migrasi tidak ditemukan: ${sqlPath}`);
  }
  const sql = readFileSync(sqlPath, 'utf8');
  console.log(`[migrate] Menjalankan ${sqlPath} ...`);

  await withDbClient(cfg, async (client) => {
    await client.query(sql);
    const check = await client.query(`
      SELECT
        to_regclass('public.admin_sessions') IS NOT NULL AS has_admin_sessions,
        to_regclass('public.admin_mfa_factors') IS NOT NULL AS has_admin_mfa_factors,
        to_regprocedure('public.admin_delete_allowlisted_row(text,text,uuid,text,inet,text)') IS NOT NULL AS has_delete_rpc,
        exists(SELECT 1 FROM pg_roles WHERE rolname = 'hiqeo_admin_panel') AS has_admin_role,
        exists(
          SELECT 1 FROM pg_trigger
          WHERE tgrelid = 'public.admin_audit_logs'::regclass
            AND tgname = 'trg_admin_audit_logs_no_truncate'
            AND NOT tgisinternal
        ) AS has_no_truncate_trg
    `);
    const r = check.rows[0];
    console.log('[migrate] Verifikasi objek DB:');
    console.log(`  - public.admin_sessions             : ${r.has_admin_sessions ? 'OK' : 'MISSING'}`);
    console.log(`  - public.admin_mfa_factors          : ${r.has_admin_mfa_factors ? 'OK' : 'MISSING'}`);
    console.log(`  - public.admin_delete_allowlisted_row: ${r.has_delete_rpc ? 'OK' : 'MISSING'}`);
    console.log(`  - role hiqeo_admin_panel            : ${r.has_admin_role ? 'OK' : 'MISSING'}`);
    console.log(`  - trigger immutable TRUNCATE guard  : ${r.has_no_truncate_trg ? 'OK' : 'MISSING'}`);
  });
  console.log('[migrate] SELESAI.');
}

async function cmdSetAdminRolePassword(cfg) {
  let newPassword = (process.env.ADMIN_PANEL_DB_PASSWORD ?? '').trim();
  if (!newPassword) {
    const rl = createInterface({ input, output });
    try {
      newPassword = (await rl.question('Masukkan sandi baru hiqeo_admin_panel (min 24 karakter): ')).trim();
    } finally {
      rl.close();
    }
  }
  if (newPassword.length < 24) {
    throw new Error('Sandi hiqeo_admin_panel wajib minimal 24 karakter acak.');
  }

  await withDbClient(cfg, async (client) => {
    await client.query('BEGIN');
    try {
      await client.query(`SET LOCAL password_encryption = 'scram-sha-256'`);
      await client.query(`SELECT pg_catalog.set_config('hiqeo.new_pw', $1, true)`, [newPassword]);
      await client.query(`
        DO $$
        BEGIN
          IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hiqeo_admin_panel') THEN
            RAISE EXCEPTION 'Role hiqeo_admin_panel belum ada. Jalankan subcommand migrate terlebih dahulu.';
          END IF;
          EXECUTE format(
            'ALTER ROLE hiqeo_admin_panel WITH PASSWORD %L',
            current_setting('hiqeo.new_pw')
          );
        END
        $$;
      `);
      await client.query('COMMIT');
    } catch (err) {
      await client.query('ROLLBACK').catch(() => {});
      throw err;
    }
  });
  console.log('[set-admin-role-password] SUKSES: sandi hiqeo_admin_panel diperbarui (scram-sha-256).');
  console.log('Jangan lupa perbarui ADMIN_DATABASE_URL di /etc/hiqeo/backend.env dan restart hiqeo-api.');
}

async function cmdEnrollMfa(cfg, flags) {
  const email = typeof flags.email === 'string' ? flags.email.trim().toLowerCase() : '';
  const userIdArg = typeof flags['user-id'] === 'string' ? flags['user-id'].trim() : '';
  if (!email && !userIdArg) {
    throw new Error('Sertakan --email <admin@domain> atau --user-id <uuid>.');
  }

  const keyMaterial = (
    cfg.get('ADMIN_MFA_ENCRYPTION_KEY') || cfg.get('JWT_ACCESS_SECRET')
  ).trim();
  if (!keyMaterial || keyMaterial.startsWith('change_me') || keyMaterial.length < 16) {
    throw new Error(
      'ADMIN_MFA_ENCRYPTION_KEY (atau JWT_ACCESS_SECRET) valid wajib tersedia di env agar enkripsi AES-256-GCM cocok dengan server API.',
    );
  }

  const secret = generateTotpSecret();
  const encrypted = encryptMfaSecret(secret, keyMaterial);

  const enrolled = await withDbClient(cfg, async (client) => {
    const profileRes = email
      ? await client.query(
          `SELECT id, email, username, role FROM public.profiles WHERE lower(email) = lower($1) LIMIT 1`,
          [email],
        )
      : await client.query(
          `SELECT id, email, username, role FROM public.profiles WHERE id = $1::uuid LIMIT 1`,
          [userIdArg],
        );

    const user = profileRes.rows[0];
    if (!user) {
      throw new Error('Akun tidak ditemukan pada public.profiles.');
    }
    if (user.role !== 'admin' && user.role !== 'moderator') {
      throw new Error(`Akun memiliki role '${user.role}', bukan admin/moderator.`);
    }

    await client.query('BEGIN');
    try {
      await client.query(
        `INSERT INTO public.admin_mfa_factors (user_id, totp_secret_enc, totp_enabled, last_used_totp_step, updated_at)
         VALUES ($1, $2, true, NULL, now())
         ON CONFLICT (user_id) DO UPDATE
           SET totp_secret_enc = excluded.totp_secret_enc,
               totp_enabled = true,
               last_used_totp_step = NULL,
               updated_at = now()`,
        [user.id, encrypted],
      );

      await client.query(
        `INSERT INTO public.admin_audit_logs (
           admin_id, action, target_type, target_table, target_id, metadata
         ) VALUES ($1, 'security.mfa_enrolled', 'admin_mfa_factors', 'admin_mfa_factors', $1::text, $2::jsonb)`,
        [user.id, JSON.stringify({ method: 'totp', via: 'admin_security_cli' })],
      );
      await client.query('COMMIT');
    } catch (err) {
      await client.query('ROLLBACK').catch(() => {});
      throw err;
    }
    return user;
  });

  const label = encodeURIComponent(enrolled.email || enrolled.username || enrolled.id);
  const otpauthUri = `otpauth://totp/HiqeoAdmin:${label}?secret=${secret}&issuer=HiqeoAdmin&algorithm=SHA1&digits=6&period=30`;

  console.log('\n[enroll-mfa] TOTP MFA berhasil didaftarkan untuk akun admin:');
  console.log(`  User ID    : ${enrolled.id}`);
  console.log(`  Email      : ${enrolled.email ?? '-'}`);
  console.log(`  Role       : ${enrolled.role}`);
  console.log(`  Secret     : ${secret}`);
  console.log(`  otpauthURI : ${otpauthUri}\n`);
  console.log('Simpan secret di aplikasi autentikator (Google Authenticator / 1Password / Bitwarden) lalu bersihkan riwayat terminal.');

  if (flags.verify) {
    const rl = createInterface({ input, output });
    try {
      const code = (await rl.question('Uji verifikasi — ketik 6 digit kode TOTP dari aplikasi Anda: ')).trim();
      if (!verifyTotpCode(secret, code)) {
        throw new Error('Kode TOTP tidak cocok. Periksa sinkronisasi waktu (NTP) atau ulangi input secret.');
      }
      console.log('[enroll-mfa] VERIFIKASI OK: kode TOTP valid. Aman menyalakan ADMIN_MFA_REQUIRED=true.');
    } finally {
      rl.close();
    }
  }
}

async function cmdStatus(cfg) {
  await withDbClient(cfg, async (client) => {
    const [objectsRes, grantsRes, adminsRes] = await Promise.all([
      client.query(`
        SELECT
          current_user AS db_user,
          current_setting('server_version') AS pg_version,
          current_setting('ssl') AS pg_ssl,
          to_regclass('public.admin_sessions') IS NOT NULL AS has_admin_sessions,
          to_regclass('public.admin_mfa_factors') IS NOT NULL AS has_admin_mfa_factors,
          to_regprocedure('public.admin_delete_allowlisted_row(text,text,uuid,text,inet,text)') IS NOT NULL AS has_delete_rpc,
          exists(
            SELECT 1 FROM pg_trigger
            WHERE tgrelid = 'public.admin_audit_logs'::regclass
              AND tgname = 'trg_admin_audit_logs_immutable'
              AND NOT tgisinternal
          ) AS has_immutable_row_trg,
          exists(
            SELECT 1 FROM pg_trigger
            WHERE tgrelid = 'public.admin_audit_logs'::regclass
              AND tgname = 'trg_admin_audit_logs_no_truncate'
              AND NOT tgisinternal
          ) AS has_immutable_trunc_trg
      `),
      client.query(`
        SELECT
          exists(SELECT 1 FROM pg_roles WHERE rolname = 'hiqeo_admin_panel') AS role_exists,
          coalesce((
            SELECT count(*)::int
            FROM information_schema.role_table_grants
            WHERE grantee = 'hiqeo_admin_panel'
              AND privilege_type IN ('DELETE', 'TRUNCATE')
          ), 0) AS dangerous_table_grants,
          CASE
            WHEN exists(SELECT 1 FROM pg_roles WHERE rolname = 'hiqeo_admin_panel')
              AND to_regprocedure('public.admin_delete_allowlisted_row(text,text,uuid,text,inet,text)') IS NOT NULL
            THEN has_function_privilege(
              'hiqeo_admin_panel',
              'public.admin_delete_allowlisted_row(text,text,uuid,text,inet,text)',
              'EXECUTE'
            )
            ELSE false
          END AS has_delete_rpc_exec
      `),
      client.query(`
        SELECT
          count(*) FILTER (WHERE p.role IN ('admin', 'moderator'))::int AS total_privileged,
          count(*) FILTER (WHERE p.role IN ('admin', 'moderator') AND coalesce(m.totp_enabled, false))::int AS mfa_enrolled
        FROM public.profiles p
        LEFT JOIN public.admin_mfa_factors m ON m.user_id = p.id
      `).catch(() => ({ rows: [{ total_privileged: 0, mfa_enrolled: 0 }] })),
    ]);

    const obj = objectsRes.rows[0];
    const gr = grantsRes.rows[0];
    const adm = adminsRes.rows[0];

    console.log('=== Hiqeo PostgreSQL Security Readiness ===');
    console.log(`DB User / PG Version   : ${obj.db_user} / PostgreSQL ${obj.pg_version} (ssl=${obj.pg_ssl})`);
    console.log(`admin_sessions         : ${obj.has_admin_sessions ? 'OK' : 'MISSING'}`);
    console.log(`admin_mfa_factors      : ${obj.has_admin_mfa_factors ? 'OK' : 'MISSING'}`);
    console.log(`audit immutable (row)  : ${obj.has_immutable_row_trg ? 'OK' : 'MISSING'}`);
    console.log(`audit immutable (trunc): ${obj.has_immutable_trunc_trg ? 'OK' : 'MISSING'}`);
    console.log(`hard-delete RPC        : ${obj.has_delete_rpc ? 'OK' : 'MISSING'}`);
    console.log(`role hiqeo_admin_panel : ${gr.role_exists ? 'OK' : 'MISSING'}`);
    console.log(`direct DELETE/TRUNCATE : ${gr.dangerous_table_grants === 0 ? 'OK (0 grants)' : `WARN (${gr.dangerous_table_grants} grants!)`}`);
    console.log(`RPC EXECUTE grant      : ${gr.has_delete_rpc_exec ? 'OK' : 'MISSING'}`);
    console.log(`Admin MFA enrolled     : ${adm.mfa_enrolled} / ${adm.total_privileged} akun`);
    if (adm.mfa_enrolled === 0) {
      console.log('[WARN] Belum ada akun admin dengan TOTP aktif. Jalankan enroll-mfa sebelum menyalakan ADMIN_MFA_REQUIRED=true.');
    }
  });
}

function printHelp() {
  console.log(`Hiqeo Admin Security CLI (tanpa psql manual)

Penggunaan:
  node scripts/admin_security_cli.mjs migrate [--file migrations/0026_security_hardening.sql] [--env .env]
  node scripts/admin_security_cli.mjs set-admin-role-password [--env .env]
  node scripts/admin_security_cli.mjs enroll-mfa --email <admin@domain> [--verify] [--env .env]
  node scripts/admin_security_cli.mjs status [--env .env]

Tips:
  - Setel MIGRATION_DATABASE_URL jika role DDL/owner berbeda dari DATABASE_URL aplikasi.
  - Setel ADMIN_PANEL_DB_PASSWORD untuk mengisi sandi role secara non-interaktif.
`);
}

async function main() {
  const { command, flags } = parseArgs(process.argv.slice(2));
  if (command === 'help' || command === '--help' || command === '-h') {
    printHelp();
    return;
  }

  const cfg = buildConfig(flags);
  switch (command) {
    case 'migrate':
      await cmdMigrate(cfg, flags);
      break;
    case 'set-admin-role-password':
      await cmdSetAdminRolePassword(cfg);
      break;
    case 'enroll-mfa':
      await cmdEnrollMfa(cfg, flags);
      break;
    case 'status':
      await cmdStatus(cfg);
      break;
    default:
      printHelp();
      process.exitCode = 1;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((err) => {
    console.error('[admin_security_cli] ERROR:', err instanceof Error ? err.message : String(err));
    process.exit(1);
  });
}
