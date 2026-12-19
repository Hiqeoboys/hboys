import type { FastifyInstance } from 'fastify';
import type { AppEnv } from '../config/env.js';
import { resolveTrustedClientIp } from '../services/adminSecurity.js';
import type { SecurityMonitorService } from '../services/securityMonitor.js';

const FORBIDDEN_KEYS = new Set(['__proto__', 'constructor', 'prototype']);

export function findDangerousPrototypeKey(
  value: unknown,
  depth = 0,
  visited = new Set<unknown>(),
): string | null {
  if (depth > 12 || value === null || value === undefined || typeof value !== 'object') {
    return null;
  }
  if (visited.has(value)) return null;
  visited.add(value);

  if (Array.isArray(value)) {
    for (let i = 0; i < Math.min(value.length, 500); i += 1) {
      const hit = findDangerousPrototypeKey(value[i], depth + 1, visited);
      if (hit) return hit;
    }
    return null;
  }

  for (const key of Object.getOwnPropertyNames(value)) {
    if (FORBIDDEN_KEYS.has(key)) {
      return key;
    }
    const nested = (value as Record<string, unknown>)[key];
    const hit = findDangerousPrototypeKey(nested, depth + 1, visited);
    if (hit) return hit;
  }
  return null;
}

export function registerPrototypePollutionGuard(
  app: FastifyInstance,
  monitor: SecurityMonitorService,
  env: Pick<AppEnv, 'TRUST_CLOUDFLARE_PROXY'>,
): void {
  app.addHook('preValidation', async (request, reply) => {
    const badKey =
      findDangerousPrototypeKey(request.body) ??
      findDangerousPrototypeKey(request.query) ??
      findDangerousPrototypeKey(request.params);

    if (!badKey) return;

    const rawUrl = request.raw.url ?? request.url ?? '/';
    const pathOnly = rawUrl.split('?')[0] ?? '/';
    const clientIp = resolveTrustedClientIp(request, env);

    await monitor.recordSecurityEvent({
      eventType: 'injection_probe',
      severity: 'critical',
      riskScore: 95,
      ip: clientIp,
      userId: request.authUser?.id ?? null,
      httpMethod: request.method,
      targetEndpoint: pathOnly,
      userAgent: typeof request.headers['user-agent'] === 'string' ? request.headers['user-agent'] : null,
      evidenceSummary: `Percobaan prototype pollution terdeteksi menggunakan key berbahaya "${badKey}" pada ${pathOnly}.`,
      evidenceMetadata: {
        probe_category: 'prototype_pollution',
        forbidden_key: badKey,
      },
      dedupeWindowSec: 30,
    });

    return reply.code(400).send({
      code: 'FORBIDDEN_PROTOTYPE_KEY',
      message: 'Payload mengandung properti terlarang.',
    });
  });
}
