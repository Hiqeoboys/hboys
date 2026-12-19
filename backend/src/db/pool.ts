import { readFileSync } from 'node:fs';
import type { ConnectionOptions as TlsConnectionOptions } from 'node:tls';
import { Pool, type PoolClient, type QueryResultRow } from 'pg';

export interface QueryOutput<T extends QueryResultRow = Record<string, unknown>> {
  rows: T[];
  rowCount: number | null;
}

export interface DbQueryable {
  query<T extends QueryResultRow = Record<string, unknown>>(
    text: string,
    params?: unknown[],
  ): Promise<QueryOutput<T>>;
}

export interface DbPoolLike extends DbQueryable {
  connect?: () => Promise<PoolClient>;
  end?: () => Promise<void>;
}

export interface PgPoolSecurityOptions {
  statementTimeoutMs?: number;
  idleInTransactionTimeoutMs?: number;
  sslMode?: 'auto' | 'disable' | 'require' | 'verify-full';
  sslCaPath?: string;
}

const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '::1', '[::1]']);
const LOCAL_DOCKER_DB_HOSTS = new Set(['postgres', 'hiqeo_postgres']);

export function isLoopbackDbConnection(connectionString: string): boolean {
  try {
    const parsed = new URL(connectionString);
    return LOOPBACK_HOSTS.has(parsed.hostname.toLowerCase());
  } catch {
    return false;
  }
}

export function isLocalDockerBridgeDbConnection(connectionString: string): boolean {
  try {
    const parsed = new URL(connectionString);
    return LOCAL_DOCKER_DB_HOSTS.has(parsed.hostname.toLowerCase());
  } catch {
    return false;
  }
}

export function buildPgSslConfig(
  connectionString: string,
  opts: Pick<PgPoolSecurityOptions, 'sslMode' | 'sslCaPath'> = {},
): TlsConnectionOptions | undefined {
  const mode = opts.sslMode ?? 'auto';
  const isLoopback = isLoopbackDbConnection(connectionString);
  const isLocalDockerBridge = isLocalDockerBridgeDbConnection(connectionString);

  let uriSslMode = '';
  try {
    const parsed = new URL(connectionString);
    uriSslMode = (parsed.searchParams.get('sslmode') ?? '').toLowerCase();
  } catch {
    uriSslMode = '';
  }

  if (mode === 'disable' && uriSslMode !== 'verify-full' && uriSslMode !== 'require') {
    if (!isLoopback && !isLocalDockerBridge) {
      throw new Error('PG_SSL_MODE=disable tidak diizinkan untuk koneksi PostgreSQL lintas host.');
    }
    return undefined;
  }

  const shouldEnableSsl =
    mode === 'verify-full' ||
    mode === 'require' ||
    uriSslMode === 'verify-full' ||
    uriSslMode === 'require' ||
    (mode === 'auto' && !isLoopback);

  if (!shouldEnableSsl) {
    return undefined;
  }

  const tlsConfig: TlsConnectionOptions = {
    rejectUnauthorized: true,
    minVersion: 'TLSv1.3',
  };

  if (opts.sslCaPath) {
    tlsConfig.ca = readFileSync(opts.sslCaPath, 'utf8');
  }

  return tlsConfig;
}

export function createPool(
  connectionString: string,
  max = 25,
  opts: PgPoolSecurityOptions = {},
): Pool {
  const statementTimeoutMs = opts.statementTimeoutMs ?? 5_000;
  const idleInTxMs = opts.idleInTransactionTimeoutMs ?? 10_000;
  const ssl = buildPgSslConfig(connectionString, opts);

  const pool = new Pool({
    connectionString,
    max,
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 5_000,
    statement_timeout: statementTimeoutMs,
    query_timeout: statementTimeoutMs + 1_000,
    options: `-c idle_in_transaction_session_timeout=${idleInTxMs}`,
    ...(ssl ? { ssl } : {}),
  });

  pool.on('error', (err) => {
    console.error('[pg-pool] idle client error:', err.message);
  });

  return pool;
}

export function createAdminPool(
  connectionString: string,
  max = 5,
  opts: PgPoolSecurityOptions = {},
): Pool {
  const statementTimeoutMs = opts.statementTimeoutMs ?? 5_000;
  const idleInTxMs = opts.idleInTransactionTimeoutMs ?? 10_000;
  const ssl = buildPgSslConfig(connectionString, opts);

  const pool = new Pool({
    connectionString,
    max,
    idleTimeoutMillis: 15_000,
    connectionTimeoutMillis: 5_000,
    statement_timeout: statementTimeoutMs,
    query_timeout: statementTimeoutMs + 1_000,
    options: `-c idle_in_transaction_session_timeout=${idleInTxMs}`,
    application_name: 'hiqeo_admin_panel',
    ...(ssl ? { ssl } : {}),
  });

  pool.on('error', (err) => {
    console.error('[pg-admin-pool] idle client error:', err.message);
  });

  return pool;
}

export async function withTransaction<T>(
  db: DbPoolLike,
  fn: (tx: DbQueryable) => Promise<T>,
): Promise<T> {
  if (typeof db.connect !== 'function') {
    return fn(db);
  }
  const client = await db.connect();
  try {
    await client.query('BEGIN');
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    try {
      await client.query('ROLLBACK');
    } catch {
      // ignore rollback error on broken socket
    }
    throw err;
  } finally {
    client.release();
  }
}
