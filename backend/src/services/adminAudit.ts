import type { FastifyRequest } from 'fastify';
import type { DbQueryable } from '../db/pool.js';
import {
  normalizeIp,
  redactSnapshot,
  redactStructuredValue,
  scrubTextForLog,
} from './privacyScrubber.js';

export interface RequestAuditContext {
  ipAddress: string | null;
  userAgent: string | null;
}

export interface AdminAuditEntry {
  adminId: string;
  action: string;
  targetType?: string;
  targetTable: string;
  targetId: string;
  beforeSnapshot?: Record<string, unknown> | null;
  afterSnapshot?: Record<string, unknown> | null;
  metadata?: Record<string, unknown>;
  ipAddress?: string | null;
  userAgent?: string | null;
}

export function extractRequestAuditContext(request: FastifyRequest): RequestAuditContext {
  const rawUa = request.headers['user-agent'];
  const ua = typeof rawUa === 'string' ? scrubTextForLog(rawUa, 512) : null;
  return {
    ipAddress: normalizeIp(request.trustedIp ?? request.ip),
    userAgent: ua && ua.length > 0 ? ua : null,
  };
}

export async function recordAdminAudit(
  tx: DbQueryable,
  entry: AdminAuditEntry,
): Promise<void> {
  const targetTable = entry.targetTable.trim().slice(0, 80);
  const targetType = (entry.targetType ?? targetTable).trim().slice(0, 80);
  const targetId = String(entry.targetId).trim().slice(0, 120) || 'collection';
  const beforeSafe = redactSnapshot(entry.beforeSnapshot);
  const afterSafe = redactSnapshot(entry.afterSnapshot);
  const metaSafe = redactStructuredValue(entry.metadata ?? {}, {
    maxDepth: 4,
    maxStringLength: 400,
  });
  const cleanIp = normalizeIp(entry.ipAddress);
  const cleanUa = entry.userAgent ? scrubTextForLog(entry.userAgent, 512) : null;

  await tx.query(
    `INSERT INTO public.admin_audit_logs (
       admin_id,
       action,
       target_type,
       target_table,
       target_id,
       before_snapshot,
       after_snapshot,
       ip_address,
       user_agent,
       metadata
     )
     VALUES (
       $1,
       $2,
       $3,
       $4,
       $5,
       $6::jsonb,
       $7::jsonb,
       $8::inet,
       $9,
       $10::jsonb
     )`,
    [
      entry.adminId,
      entry.action.slice(0, 120),
      targetType,
      targetTable,
      targetId,
      beforeSafe ? JSON.stringify(beforeSafe) : null,
      afterSafe ? JSON.stringify(afterSafe) : null,
      cleanIp,
      cleanUa,
      JSON.stringify(metaSafe ?? {}),
    ],
  );
}
