import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import { cacheDelPrefix } from '../redis/client.js';
import { extractRequestAuditContext, recordAdminAudit } from '../services/adminAudit.js';
import { matchSqlInjectionPattern } from '../services/securityMonitor.js';
import {
  ADMIN_DB_TABLES,
  decodeDbCursor,
  encodeDbCursor,
  escapeIlikePattern,
  EXCLUDED_SENSITIVE_TABLES,
  getAllowlistedTable,
  getSelectColumnListSql,
  getTableColumn,
  maskRowForList,
  serializeTableDescriptor,
  sqlParamCastForType,
  validateColumnValue,
  validatePrimaryKeyValue,
  type AdminFilterOp,
  type AdminTableDef,
} from '../services/adminDbRegistry.js';
import type { AppDeps } from './deps.js';

const FILTER_OPS = new Set<AdminFilterOp>(['eq', 'neq', 'ilike', 'is_null', 'not_null']);

function clampExplorerLimit(raw: string | undefined, fallback = 25): number {
  const n = Number(raw);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(100, Math.max(1, Math.trunc(n)));
}

function buildTypedDeleteConfirmation(tableName: string, rowId: string): string {
  return `DELETE ${tableName}:${rowId}`;
}

async function runPostMutationCaches(
  deps: AppDeps,
  tableDef: AdminTableDef,
  rowId: string,
): Promise<void> {
  if (tableDef.invalidateUserCacheOnUpdate) {
    await deps.guards.invalidateUserCache(rowId);
  }
  if (tableDef.cacheInvalidationPrefixes) {
    for (const prefix of tableDef.cacheInvalidationPrefixes) {
      await cacheDelPrefix(deps.redis, prefix);
    }
  }
}

const dbRowsQuerySchema = z
  .object({
    limit: z.string().regex(/^\d+$/).max(8).optional(),
    cursor: z.string().max(512).optional(),
    q: z.string().max(160).optional(),
    filterCol: z.string().max(64).optional(),
    filterOp: z.string().max(16).optional(),
    filterVal: z.string().max(256).optional(),
    sortCol: z.string().max(64).optional(),
    sortDir: z.string().max(8).optional(),
  })
  .strict();

export async function registerAdminDatabaseRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  const requireSuperAdmin = async (request: FastifyRequest, reply: FastifyReply) => {
    await deps.guards.requireAdmin(request, reply);
    if (reply.sent || !request.authUser) return;
    if (request.authUser.role !== 'admin') {
      await reply.code(403).send({
        code: 'ADMIN_ONLY',
        message: 'Database Explorer hanya dapat diakses oleh akun role admin.',
      });
    }
  };

  const pre = { preHandler: requireSuperAdmin };
  const prefixes = ['/v1', '/api'] as const;

  for (const prefix of prefixes) {
  app.get(`${prefix}/admin/db/tables`, pre, async () => {
    return {
      tables: ADMIN_DB_TABLES.map(serializeTableDescriptor),
      excludedTables: EXCLUDED_SENSITIVE_TABLES,
      roleIsolation: deps.adminDbIsolated ? 'dedicated_pool' : 'shared_fallback',
      maxRowsPerRequest: 100,
    };
  });

  app.get(`${prefix}/admin/db/tables/:table/rows`, pre, async (request, reply) => {
    const params = z.object({ table: z.string().min(1).max(64) }).strict().safeParse(request.params);
    if (!params.success) {
      return reply.code(400).send({ code: 'INVALID_TABLE_NAME', message: 'Nama tabel tidak valid.' });
    }
    const tableDef = getAllowlistedTable(params.data.table);
    if (!tableDef) {
      return reply.code(403).send({
        code: 'TABLE_NOT_ALLOWLISTED',
        message: 'Tabel tidak termasuk dalam daftar allowlist panel admin.',
      });
    }

    const parsedQ = dbRowsQuerySchema.safeParse(request.query ?? {});
    if (!parsedQ.success) {
      return reply.code(400).send({ code: 'INVALID_QUERY', message: 'Parameter query tidak valid.' });
    }
    const q = parsedQ.data;

    const limit = clampExplorerLimit(q.limit, 25);
    const search = (q.q ?? '').trim().slice(0, 120);

    // Explicitly reject SQLi probe strings in free-text query/filter inputs
    const sqliHit =
      (search ? matchSqlInjectionPattern(search) : null) ??
      (q.filterVal ? matchSqlInjectionPattern(q.filterVal) : null);
    if (sqliHit) {
      await deps.securityMonitor.recordSecurityEvent({
        eventType: 'injection_probe',
        severity: 'critical',
        riskScore: 94,
        ip: request.trustedIp ?? request.ip,
        userId: request.authUser?.id ?? null,
        httpMethod: request.method,
        targetEndpoint: `${prefix}/admin/db/tables/${tableDef.name}/rows`,
        userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
        evidenceSummary: `Payload SQLi (${sqliHit.name}) ditolak pada Admin DB Explorer tabel ${tableDef.name}.`,
        evidenceMetadata: { probe_category: 'sqli', indicator: sqliHit.name, snippet: sqliHit.snippet },
        dedupeWindowSec: 30,
      });
      return reply.code(400).send({
        code: 'SQLI_PAYLOAD_REJECTED',
        message: 'Parameter pencarian atau filter mengandung pola tidak diizinkan.',
      });
    }

    // Resolve sort column strictly via allowlist
    let sortColQuoted = tableDef.defaultSort.quoted;
    let sortColName = tableDef.defaultSort.column;
    let sortColType: 'timestamptz' | 'bigint' | 'text' | 'integer' | 'number' | 'boolean' | 'uuid' | 'enum' =
      tableDef.defaultSort.type;
    let sortDir: 'ASC' | 'DESC' = tableDef.defaultSort.direction;

    if (q.sortCol) {
      const requestedSort = getTableColumn(tableDef, q.sortCol);
      if (!requestedSort || !requestedSort.sortable) {
        return reply.code(400).send({
          code: 'INVALID_SORT_COLUMN',
          message: 'Kolom pengurutan tidak tersedia di allowlist tabel ini.',
        });
      }
      sortColQuoted = requestedSort.quoted;
      sortColName = requestedSort.name;
      sortColType = requestedSort.type;
    }
    if (q.sortDir) {
      const upper = q.sortDir.toUpperCase();
      if (upper !== 'ASC' && upper !== 'DESC') {
        return reply.code(400).send({
          code: 'INVALID_SORT_DIRECTION',
          message: 'Arah pengurutan harus ASC atau DESC.',
        });
      }
      sortDir = upper;
    }

    const whereClauses: string[] = [];
    const values: unknown[] = [];
    const pushParam = (val: unknown): string => {
      values.push(val);
      return `$${values.length}`;
    };

    // Whitelisted full-row search across searchable columns only
    if (search.length > 0) {
      const searchableCols = tableDef.columns.filter((c) => c.searchable);
      if (searchableCols.length === 0) {
        return reply.code(400).send({
          code: 'SEARCH_NOT_SUPPORTED',
          message: 'Tabel ini tidak memiliki kolom pencarian teks.',
        });
      }
      const pRef = pushParam(`%${escapeIlikePattern(search)}%`);
      const ors = searchableCols.map((c) => `coalesce(${c.quoted}::text, '') ILIKE ${pRef} ESCAPE '\\'`);
      whereClauses.push(`(${ors.join(' OR ')})`);
    }

    // Whitelisted column filter
    let appliedFilter: Record<string, string | null> | null = null;
    if (q.filterCol) {
      const filterCol = getTableColumn(tableDef, q.filterCol);
      if (!filterCol || !filterCol.filterable) {
        return reply.code(400).send({
          code: 'INVALID_FILTER_COLUMN',
          message: 'Kolom filter tidak masuk allowlist tabel ini.',
        });
      }
      const op = ((q.filterOp ?? 'eq').toLowerCase()) as AdminFilterOp;
      if (!FILTER_OPS.has(op)) {
        return reply.code(400).send({
          code: 'INVALID_FILTER_OP',
          message: 'Operator filter tidak diizinkan.',
        });
      }

      if (op === 'is_null') {
        whereClauses.push(`${filterCol.quoted} IS NULL`);
        appliedFilter = { col: filterCol.name, op, val: null };
      } else if (op === 'not_null') {
        whereClauses.push(`${filterCol.quoted} IS NOT NULL`);
        appliedFilter = { col: filterCol.name, op, val: null };
      } else if (op === 'ilike') {
        const rawVal = (q.filterVal ?? '').trim().slice(0, 120);
        if (!rawVal) {
          return reply.code(400).send({
            code: 'MISSING_FILTER_VALUE',
            message: 'Nilai filter wajib diisi.',
          });
        }
        const pRef = pushParam(`%${escapeIlikePattern(rawVal)}%`);
        whereClauses.push(`coalesce(${filterCol.quoted}::text, '') ILIKE ${pRef} ESCAPE '\\'`);
        appliedFilter = { col: filterCol.name, op, val: rawVal };
      } else {
        const checked = validateColumnValue(filterCol, q.filterVal);
        if (!checked.ok || checked.value === null) {
          return reply.code(400).send({
            code: 'INVALID_FILTER_VALUE',
            message: checked.ok ? 'Nilai filter tidak boleh kosong.' : checked.message,
          });
        }
        const cast = sqlParamCastForType(filterCol.type);
        const pRef = pushParam(checked.value);
        const sqlOp = op === 'neq' ? '<>' : '=';
        whereClauses.push(`${filterCol.quoted} ${sqlOp} ${pRef}${cast}`);
        appliedFilter = { col: filterCol.name, op, val: String(checked.value) };
      }
    }

    // Strict keyset cursor pagination (zero OFFSET!)
    if (q.cursor) {
      const decoded = decodeDbCursor(q.cursor);
      if (!decoded) {
        return reply.code(400).send({
          code: 'INVALID_CURSOR',
          message: 'Cursor pagination tidak valid.',
        });
      }
      const pkCheck = validatePrimaryKeyValue(tableDef, decoded.id);
      if (!pkCheck.ok) {
        return reply.code(400).send({ code: 'INVALID_CURSOR', message: pkCheck.message });
      }
      const cmp = sortDir === 'DESC' ? '<' : '>';
      const pkCast = sqlParamCastForType(tableDef.primaryKey.type);

      if (sortColName === tableDef.primaryKey.name) {
        const pPk = pushParam(pkCheck.value);
        whereClauses.push(`${tableDef.primaryKey.quoted} ${cmp} ${pPk}${pkCast}`);
      } else {
        const sortColDef = getTableColumn(tableDef, sortColName);
        if (!sortColDef) {
          return reply.code(400).send({ code: 'INVALID_CURSOR', message: 'Cursor tidak valid.' });
        }
        const sortCheck = validateColumnValue(sortColDef, decoded.s);
        if (!sortCheck.ok || sortCheck.value === null) {
          return reply.code(400).send({ code: 'INVALID_CURSOR', message: 'Cursor sort tidak valid.' });
        }
        const sortCast = sqlParamCastForType(sortColType);
        const pSort = pushParam(sortCheck.value);
        const pPk = pushParam(pkCheck.value);
        whereClauses.push(
          `(${sortColQuoted}, ${tableDef.primaryKey.quoted}) ${cmp} (${pSort}${sortCast}, ${pPk}${pkCast})`,
        );
      }
    }

    const whereSql = whereClauses.length > 0 ? `WHERE ${whereClauses.join(' AND ')}` : '';
    const selectColsSql = getSelectColumnListSql(tableDef);
    const orderBySql =
      sortColName === tableDef.primaryKey.name
        ? `${tableDef.primaryKey.quoted} ${sortDir}`
        : `${sortColQuoted} ${sortDir} NULLS LAST, ${tableDef.primaryKey.quoted} ${sortDir}`;

    const limitParam = pushParam(limit + 1);
    const auditCtx = extractRequestAuditContext(request);

    const rows = await withTransaction(deps.adminDb, async (tx) => {
      const result = await tx.query<Record<string, unknown>>(
        `SELECT ${selectColsSql}
         FROM ${tableDef.quotedTable}
         ${whereSql}
         ORDER BY ${orderBySql}
         LIMIT ${limitParam}`,
        values,
      );

      if (tableDef.sensitiveRead) {
        await recordAdminAudit(tx, {
          adminId: request.authUser!.id,
          action: 'db.read_sensitive',
          targetTable: tableDef.name,
          targetId: 'list',
          metadata: {
            row_count: Math.min(result.rows.length, limit),
            has_search: search.length > 0,
            filter: appliedFilter,
            sort: `${sortColName}:${sortDir}`,
            has_cursor: Boolean(q.cursor),
          },
          ipAddress: auditCtx.ipAddress,
          userAgent: auditCtx.userAgent,
        });
      }

      return result.rows;
    });

    const hasMore = rows.length > limit;
    const pageRows = hasMore ? rows.slice(0, limit) : rows;
    const lastRow = pageRows[pageRows.length - 1];
    const nextCursor =
      hasMore && lastRow
        ? encodeDbCursor(lastRow[sortColName], lastRow[tableDef.primaryKey.name])
        : null;

    return {
      table: tableDef.name,
      rows: pageRows.map((r) => maskRowForList(tableDef, r)),
      hasMore,
      nextCursor,
      limit,
      sortCol: sortColName,
      sortDir,
    };
  });

  app.get(`${prefix}/admin/db/tables/:table/rows/:id`, pre, async (request, reply) => {
    const params = z
      .object({ table: z.string().min(1).max(64), id: z.string().min(1).max(160) })
      .strict()
      .safeParse(request.params);
    if (!params.success) {
      return reply.code(400).send({ code: 'INVALID_PARAMS' });
    }
    const tableDef = getAllowlistedTable(params.data.table);
    if (!tableDef) {
      return reply.code(403).send({ code: 'TABLE_NOT_ALLOWLISTED' });
    }
    const pkCheck = validatePrimaryKeyValue(tableDef, params.data.id);
    if (!pkCheck.ok) {
      return reply.code(400).send({ code: 'INVALID_PRIMARY_KEY', message: pkCheck.message });
    }

    const selectColsSql = getSelectColumnListSql(tableDef);
    const pkCast = sqlParamCastForType(tableDef.primaryKey.type);
    const auditCtx = extractRequestAuditContext(request);

    const row = await withTransaction(deps.adminDb, async (tx) => {
      const res = await tx.query<Record<string, unknown>>(
        `SELECT ${selectColsSql}
         FROM ${tableDef.quotedTable}
         WHERE ${tableDef.primaryKey.quoted} = $1${pkCast}
         LIMIT 1`,
        [pkCheck.value],
      );
      const found = res.rows[0] ?? null;
      if (found && tableDef.sensitiveRead) {
        await recordAdminAudit(tx, {
          adminId: request.authUser!.id,
          action: 'db.row_read',
          targetTable: tableDef.name,
          targetId: pkCheck.value,
          metadata: { sensitive_read: true },
          ipAddress: auditCtx.ipAddress,
          userAgent: auditCtx.userAgent,
        });
      }
      return found;
    });

    if (!row) {
      return reply.code(404).send({ code: 'ROW_NOT_FOUND', message: 'Baris data tidak ditemukan.' });
    }

    return { table: tableDef.name, row };
  });

  app.post(`${prefix}/admin/db/tables/:table/rows`, pre, async (request, reply) => {
    const params = z.object({ table: z.string().min(1).max(64) }).strict().safeParse(request.params);
    const body = z
      .object({
        values: z.record(z.unknown()),
        reason: z.string().trim().min(3).max(500).optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!params.success || !body.success) {
      return reply.code(400).send({ code: 'INVALID_PAYLOAD', message: 'Payload pembuatan baris tidak valid.' });
    }

    const tableDef = getAllowlistedTable(params.data.table);
    if (!tableDef) {
      return reply.code(403).send({ code: 'TABLE_NOT_ALLOWLISTED', message: 'Tabel tidak ada dalam allowlist.' });
    }
    if (!tableDef.canCreate) {
      return reply.code(403).send({
        code: 'CREATE_NOT_ALLOWED',
        message: `Penambahan baris baru dinonaktifkan untuk tabel ${tableDef.name}.`,
      });
    }

    const creatableCols = new Map(
      tableDef.columns.filter((c) => c.creatable).map((c) => [c.name, c]),
    );

    const inputEntries = Object.entries(body.data.values);
    const disallowed = inputEntries.map(([k]) => k).filter((k) => !creatableCols.has(k));
    if (disallowed.length > 0) {
      return reply.code(400).send({
        code: 'DISALLOWED_COLUMNS',
        message: `Kolom tidak diizinkan saat membuat baris: ${disallowed.join(', ')}.`,
      });
    }

    const insertCols: string[] = [];
    const placeholders: string[] = [];
    const sqlValues: unknown[] = [];

    for (const colDef of creatableCols.values()) {
      const hasField = Object.prototype.hasOwnProperty.call(body.data.values, colDef.name);
      if (!hasField) {
        if (colDef.requiredOnCreate) {
          return reply.code(400).send({
            code: 'REQUIRED_COLUMN_MISSING',
            message: `Kolom wajib "${colDef.name}" harus diisi.`,
          });
        }
        continue;
      }
      const checked = validateColumnValue(colDef, body.data.values[colDef.name]);
      if (!checked.ok) {
        return reply.code(400).send({ code: 'INVALID_COLUMN_VALUE', message: checked.message });
      }
      insertCols.push(colDef.quoted);
      sqlValues.push(checked.value);
      placeholders.push(`$${sqlValues.length}${sqlParamCastForType(colDef.type)}`);
    }

    if (insertCols.length === 0) {
      return reply.code(400).send({
        code: 'NO_VALID_FIELDS',
        message: 'Minimal satu kolom valid harus diisi.',
      });
    }

    const selectColsSql = getSelectColumnListSql(tableDef);
    const auditCtx = extractRequestAuditContext(request);

    try {
      const created = await withTransaction(deps.adminDb, async (tx) => {
        const res = await tx.query<Record<string, unknown>>(
          `INSERT INTO ${tableDef.quotedTable} (${insertCols.join(', ')})
           VALUES (${placeholders.join(', ')})
           RETURNING ${selectColsSql}`,
          sqlValues,
        );
        const insertedRow = res.rows[0];
        const newId = String(insertedRow?.[tableDef.primaryKey.name] ?? 'created');

        await recordAdminAudit(tx, {
          adminId: request.authUser!.id,
          action: 'db.row_created',
          targetTable: tableDef.name,
          targetId: newId,
          beforeSnapshot: null,
          afterSnapshot: insertedRow,
          metadata: {
            reason: body.data.reason ?? null,
            columns: insertCols.map((c) => c.replace(/"/g, '')),
          },
          ipAddress: auditCtx.ipAddress,
          userAgent: auditCtx.userAgent,
        });

        return insertedRow;
      });

      const createdId = String(created?.[tableDef.primaryKey.name] ?? '');
      await runPostMutationCaches(deps, tableDef, createdId);
      return reply.code(201).send({ ok: true, table: tableDef.name, row: created });
    } catch (err) {
      const pgErr = err as { code?: string };
      if (pgErr.code === '23505') {
        return reply.code(409).send({
          code: 'DUPLICATE_KEY',
          message: 'Baris dengan nilai unik tersebut sudah ada.',
        });
      }
      if (pgErr.code === '23503' || pgErr.code === '23514') {
        return reply.code(400).send({
          code: 'CONSTRAINT_VIOLATION',
          message: 'Data melanggar relasi atau batasan integritas database.',
        });
      }
      throw err;
    }
  });

  app.patch(`${prefix}/admin/db/tables/:table/rows/:id`, pre, async (request, reply) => {
    const params = z
      .object({ table: z.string().min(1).max(64), id: z.string().min(1).max(160) })
      .strict()
      .safeParse(request.params);
    const body = z
      .object({
        values: z.record(z.unknown()),
        reason: z.string().trim().min(3).max(500).optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!params.success || !body.success) {
      return reply.code(400).send({ code: 'INVALID_PAYLOAD', message: 'Payload pembaruan baris tidak valid.' });
    }

    const tableDef = getAllowlistedTable(params.data.table);
    if (!tableDef) {
      return reply.code(403).send({ code: 'TABLE_NOT_ALLOWLISTED', message: 'Tabel tidak ada dalam allowlist.' });
    }
    if (!tableDef.canUpdate) {
      return reply.code(403).send({
        code: 'UPDATE_NOT_ALLOWED',
        message: `Perubahan baris dinonaktifkan untuk tabel ${tableDef.name}.`,
      });
    }

    const pkCheck = validatePrimaryKeyValue(tableDef, params.data.id);
    if (!pkCheck.ok) {
      return reply.code(400).send({ code: 'INVALID_PRIMARY_KEY', message: pkCheck.message });
    }

    const editableCols = new Map(
      tableDef.columns.filter((c) => c.editable).map((c) => [c.name, c]),
    );
    const inputKeys = Object.keys(body.data.values);
    if (inputKeys.length === 0) {
      return reply.code(400).send({ code: 'NO_CHANGES', message: 'Tidak ada kolom yang dikirim untuk diubah.' });
    }
    const disallowed = inputKeys.filter((k) => !editableCols.has(k));
    if (disallowed.length > 0) {
      return reply.code(400).send({
        code: 'DISALLOWED_COLUMNS',
        message: `Kolom tidak boleh diubah melalui Database Explorer: ${disallowed.join(', ')}.`,
      });
    }

    // Prevent admin self-demotion lockout on profiles
    if (
      tableDef.name === 'profiles' &&
      pkCheck.value === request.authUser!.id &&
      Object.prototype.hasOwnProperty.call(body.data.values, 'role') &&
      body.data.values.role !== 'admin'
    ) {
      return reply.code(400).send({
        code: 'SELF_ROLE_CHANGE_FORBIDDEN',
        message: 'Admin tidak diperbolehkan menurunkan role akunnya sendiri.',
      });
    }

    const setClauses: string[] = [];
    const sqlValues: unknown[] = [pkCheck.value];
    const changedColumnNames: string[] = [];

    for (const key of inputKeys) {
      const colDef = editableCols.get(key)!;
      const checked = validateColumnValue(colDef, body.data.values[key]);
      if (!checked.ok) {
        return reply.code(400).send({ code: 'INVALID_COLUMN_VALUE', message: checked.message });
      }
      sqlValues.push(checked.value);
      setClauses.push(`${colDef.quoted} = $${sqlValues.length}${sqlParamCastForType(colDef.type)}`);
      changedColumnNames.push(colDef.name);
    }

    if (tableDef.columns.some((c) => c.name === 'updated_at')) {
      setClauses.push(`"updated_at" = now()`);
    }

    const selectColsSql = getSelectColumnListSql(tableDef);
    const pkCast = sqlParamCastForType(tableDef.primaryKey.type);
    const auditCtx = extractRequestAuditContext(request);

    try {
      const updated = await withTransaction(deps.adminDb, async (tx) => {
        const beforeRes = await tx.query<Record<string, unknown>>(
          `SELECT ${selectColsSql}
           FROM ${tableDef.quotedTable}
           WHERE ${tableDef.primaryKey.quoted} = $1${pkCast}
           FOR UPDATE`,
          [pkCheck.value],
        );
        const beforeRow = beforeRes.rows[0];
        if (!beforeRow) return null;

        const afterRes = await tx.query<Record<string, unknown>>(
          `UPDATE ${tableDef.quotedTable}
           SET ${setClauses.join(', ')}
           WHERE ${tableDef.primaryKey.quoted} = $1${pkCast}
           RETURNING ${selectColsSql}`,
          sqlValues,
        );
        const afterRow = afterRes.rows[0];

        await recordAdminAudit(tx, {
          adminId: request.authUser!.id,
          action: 'db.row_updated',
          targetTable: tableDef.name,
          targetId: pkCheck.value,
          beforeSnapshot: beforeRow,
          afterSnapshot: afterRow,
          metadata: {
            reason: body.data.reason ?? null,
            changed_columns: changedColumnNames,
          },
          ipAddress: auditCtx.ipAddress,
          userAgent: auditCtx.userAgent,
        });

        return afterRow;
      });

      if (!updated) {
        return reply.code(404).send({ code: 'ROW_NOT_FOUND', message: 'Baris tidak ditemukan.' });
      }

      await runPostMutationCaches(deps, tableDef, pkCheck.value);
      return { ok: true, table: tableDef.name, row: updated };
    } catch (err) {
      const pgErr = err as { code?: string };
      if (pgErr.code === '23505') {
        return reply.code(409).send({
          code: 'DUPLICATE_KEY',
          message: 'Perubahan bentrok dengan nilai unik yang sudah ada.',
        });
      }
      if (pgErr.code === '23503' || pgErr.code === '23514') {
        return reply.code(400).send({
          code: 'CONSTRAINT_VIOLATION',
          message: 'Perubahan melanggar batasan integritas database.',
        });
      }
      throw err;
    }
  });

  app.delete(`${prefix}/admin/db/tables/:table/rows/:id`, pre, async (request, reply) => {
    const params = z
      .object({ table: z.string().min(1).max(64), id: z.string().min(1).max(160) })
      .strict()
      .safeParse(request.params);
    const body = z
      .object({
        reason: z.string().trim().min(3).max(500),
        confirm_text: z.string().max(240).optional(),
      })
      .strict()
      .safeParse(request.body);
    if (!params.success || !body.success) {
      return reply.code(400).send({
        code: 'INVALID_DELETE_PAYLOAD',
        message: 'Alasan penghapusan minimal 3 karakter wajib diisi.',
      });
    }

    const tableDef = getAllowlistedTable(params.data.table);
    if (!tableDef) {
      return reply.code(403).send({ code: 'TABLE_NOT_ALLOWLISTED', message: 'Tabel tidak ada dalam allowlist.' });
    }
    if (tableDef.deleteMode === 'none') {
      return reply.code(403).send({
        code: 'DELETE_FORBIDDEN',
        message: `Penghapusan baris dinonaktifkan untuk tabel ${tableDef.name}.`,
      });
    }

    const pkCheck = validatePrimaryKeyValue(tableDef, params.data.id);
    if (!pkCheck.ok) {
      return reply.code(400).send({ code: 'INVALID_PRIMARY_KEY', message: pkCheck.message });
    }

    if (tableDef.deleteMode === 'typed_confirm') {
      const expected = buildTypedDeleteConfirmation(tableDef.name, pkCheck.value);
      if ((body.data.confirm_text ?? '').trim() !== expected) {
        return reply.code(400).send({
          code: 'CONFIRMATION_MISMATCH',
          expectedConfirmation: expected,
          message: `Konfirmasi ganda gagal. Ketik persis: ${expected}`,
        });
      }
    }

    const selectColsSql = getSelectColumnListSql(tableDef);
    const pkCast = sqlParamCastForType(tableDef.primaryKey.type);
    const auditCtx = extractRequestAuditContext(request);

    const outcome = await withTransaction(deps.adminDb, async (tx) => {
      if (tableDef.deleteMode === 'soft' && tableDef.softDeleteSetSql) {
        const beforeRes = await tx.query<Record<string, unknown>>(
          `SELECT ${selectColsSql}
           FROM ${tableDef.quotedTable}
           WHERE ${tableDef.primaryKey.quoted} = $1${pkCast}
           FOR UPDATE`,
          [pkCheck.value],
        );
        const beforeRow = beforeRes.rows[0];
        if (!beforeRow) return null;

        const afterRes = await tx.query<Record<string, unknown>>(
          `UPDATE ${tableDef.quotedTable}
           SET ${tableDef.softDeleteSetSql}
           WHERE ${tableDef.primaryKey.quoted} = $1${pkCast}
           RETURNING ${selectColsSql}`,
          [pkCheck.value],
        );
        const afterRow = afterRes.rows[0] ?? null;

        await recordAdminAudit(tx, {
          adminId: request.authUser!.id,
          action: 'db.row_soft_deleted',
          targetTable: tableDef.name,
          targetId: pkCheck.value,
          beforeSnapshot: beforeRow,
          afterSnapshot: afterRow,
          metadata: {
            mode: 'soft_delete',
            reason: body.data.reason,
          },
          ipAddress: auditCtx.ipAddress,
          userAgent: auditCtx.userAgent,
        });

        return { mode: 'soft' as const, row: afterRow };
      }

      // Hard-delete uses SECURITY DEFINER single-row RPC so hiqeo_admin_panel never needs table-level GRANT DELETE.
      // The RPC validates admin role + table allowlist, deletes 1 row by PK, and inserts admin_audit_logs atomically.
      const rpcRes = await tx.query<{ deleted_row: Record<string, unknown> | null }>(
        `SELECT public.admin_delete_allowlisted_row($1, $2, $3::uuid, $4, $5::inet, $6) AS deleted_row`,
        [
          tableDef.name,
          pkCheck.value,
          request.authUser!.id,
          body.data.reason,
          auditCtx.ipAddress,
          auditCtx.userAgent,
        ],
      );
      if (!rpcRes.rows[0]?.deleted_row) return null;

      return { mode: 'hard' as const, row: null };
    });

    if (!outcome) {
      return reply.code(404).send({ code: 'ROW_NOT_FOUND', message: 'Baris tidak ditemukan.' });
    }

    await runPostMutationCaches(deps, tableDef, pkCheck.value);
    return {
      ok: true,
      table: tableDef.name,
      mode: outcome.mode,
      row: outcome.row,
    };
  });
  }
}
