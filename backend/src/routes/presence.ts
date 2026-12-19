import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { incrementRateCounter } from '../redis/client.js';
import type { AppDeps } from './deps.js';

export async function registerPresenceRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.post(
    '/v1/presence/heartbeat',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const res = await deps.db.query<{ last_seen_at: string }>(
        `UPDATE public.profiles SET last_seen_at = now() WHERE id = $1 RETURNING last_seen_at`,
        [request.authUser!.id],
      );
      return { lastSeenAt: res.rows[0]?.last_seen_at ?? new Date().toISOString() };
    },
  );

  app.put(
    '/v1/presence/device-location',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          lat: z.number().min(-90).max(90),
          lon: z.number().min(-180).max(180),
          accuracyM: z.number().min(0).max(5000).nullable().optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'INVALID_LOCATION' });
      }
      const { lat, lon, accuracyM } = body.data;
      if (!Number.isFinite(lat) || !Number.isFinite(lon) || (Math.abs(lat) < 0.0001 && Math.abs(lon) < 0.0001)) {
        return reply.code(400).send({ code: 'NULL_ISLAND_REJECTED' });
      }

      await deps.db.query(
        `INSERT INTO public.user_device_locations (user_id, lat, lon, accuracy_m, updated_at)
         VALUES ($1, $2, $3, $4, now())
         ON CONFLICT (user_id) DO UPDATE
           SET lat = excluded.lat,
               lon = excluded.lon,
               accuracy_m = excluded.accuracy_m,
               updated_at = now()`,
        [request.authUser!.id, lat, lon, accuracyM ?? null],
      );
      return { ok: true };
    },
  );

  app.post(
    '/v1/presence/anonymous-device',
    async (request, reply) => {
      const body = z
        .object({
          device_id: z.string().trim().min(8).max(128),
          fcm_token: z.string().trim().min(10).max(512),
          platform: z.enum(['android', 'ios']).default('android'),
          lat: z.number().min(-90).max(90).nullable().optional(),
          lon: z.number().min(-180).max(180).nullable().optional(),
          accuracy_m: z.number().min(0).max(5000).nullable().optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'INVALID_ANONYMOUS_DEVICE' });
      }
      const d = body.data;
      if ((d.lat != null) !== (d.lon != null)) {
        return reply.code(400).send({ code: 'INVALID_COORDINATES' });
      }
      if (
        d.lat != null &&
        d.lon != null &&
        (!Number.isFinite(d.lat) ||
          !Number.isFinite(d.lon) ||
          (Math.abs(d.lat) < 0.0001 && Math.abs(d.lon) < 0.0001))
      ) {
        return reply.code(400).send({ code: 'NULL_ISLAND_REJECTED' });
      }

      const clientIp = request.trustedIp ?? request.ip;
      const [ipHits, devHits] = await Promise.all([
        incrementRateCounter(deps.redis, `anon_dev:ip:${clientIp}`, 3600),
        incrementRateCounter(deps.redis, `anon_dev:id:${d.device_id}`, 3600),
      ]);
      if (ipHits > 60 || devHits > 30) {
        return reply.code(429).send({
          code: 'ANONYMOUS_DEVICE_RATE_LIMITED',
          message: 'Terlalu banyak pembaruan perangkat anonim.',
        });
      }

      // Skip anonymous registration when token already belongs to a signed-in account.
      const linkedAccount = await deps.db.query<{ id: string }>(
        `SELECT user_id::text AS id FROM public.user_fcm_tokens WHERE token = $1
         UNION ALL
         SELECT id::text AS id FROM public.profiles WHERE fcm_token = $1
         LIMIT 1`,
        [d.fcm_token],
      );
      if (linkedAccount.rows.length > 0) {
        await deps.db.query(
          `DELETE FROM public.anonymous_device_registrations
           WHERE fcm_token = $1 OR device_id = $2`,
          [d.fcm_token, d.device_id],
        );
        return { ok: true, linkedToAccount: true };
      }

      await deps.db.query(
        `DELETE FROM public.anonymous_device_registrations
         WHERE fcm_token = $1 AND device_id <> $2`,
        [d.fcm_token, d.device_id],
      );
      await deps.db.query(
        `INSERT INTO public.anonymous_device_registrations
           (device_id, fcm_token, lat, lon, accuracy_m, platform, updated_at)
         VALUES ($1, $2, $3, $4, $5, $6, now())
         ON CONFLICT (device_id) DO UPDATE
           SET fcm_token = excluded.fcm_token,
               lat = coalesce(excluded.lat, public.anonymous_device_registrations.lat),
               lon = coalesce(excluded.lon, public.anonymous_device_registrations.lon),
               accuracy_m = coalesce(excluded.accuracy_m, public.anonymous_device_registrations.accuracy_m),
               platform = excluded.platform,
               updated_at = now()`,
        [d.device_id, d.fcm_token, d.lat ?? null, d.lon ?? null, d.accuracy_m ?? null, d.platform],
      );
      return { ok: true, linkedToAccount: false };
    },
  );

  app.post(
    '/v1/notifications/fcm-token',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          token: z.string().trim().min(10).max(512),
          platform: z.enum(['android', 'ios']).default('android'),
          device_id: z.string().trim().min(8).max(128).optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'INVALID_FCM_TOKEN' });
      }
      const uid = request.authUser!.id;
      await deps.db.query(
        `INSERT INTO public.user_fcm_tokens (user_id, token, platform, updated_at)
         VALUES ($1, $2, $3, now())
         ON CONFLICT (user_id, token) DO UPDATE
           SET platform = excluded.platform,
               updated_at = now()`,
        [uid, body.data.token, body.data.platform],
      );
      await deps.db.query(`UPDATE public.profiles SET fcm_token = $2 WHERE id = $1`, [
        uid,
        body.data.token,
      ]);
      // Migrate/remove anonymous registration once the device logs in to prevent duplicate SOS push.
      await deps.db.query(
        `DELETE FROM public.anonymous_device_registrations
         WHERE fcm_token = $1 OR ($2::text IS NOT NULL AND device_id = $2)`,
        [body.data.token, body.data.device_id ?? null],
      );
      return { ok: true };
    },
  );

  app.delete(
    '/v1/notifications/fcm-token',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const body = z
        .object({ token: z.string().trim().optional() })
        .strict()
        .safeParse(request.body ?? {});
      const uid = request.authUser!.id;
      if (body.success && body.data.token) {
        await deps.db.query(
          `DELETE FROM public.user_fcm_tokens WHERE user_id = $1 AND token = $2`,
          [uid, body.data.token],
        );
      } else {
        await deps.db.query(`DELETE FROM public.user_fcm_tokens WHERE user_id = $1`, [uid]);
      }
      await deps.db.query(`UPDATE public.profiles SET fcm_token = NULL WHERE id = $1`, [uid]);
      return { ok: true };
    },
  );
}
