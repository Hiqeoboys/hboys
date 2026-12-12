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

export function createPool(connectionString: string, max = 25): Pool {
  const pool = new Pool({
    connectionString,
    max,
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 5_000,
    statement_timeout: 15_000,
  });

  pool.on('error', (err) => {
    console.error('[pg-pool] idle client error:', err.message);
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
