import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { enqueueJob, incrementRateCounter, publishEvent } from '../redis/client.js';
import { blockBetween } from '../utils/visibility.js';
import type { AppDeps } from './deps.js';

export async function registerSafetyRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get(
    '/v1/safety/contacts',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const res = await deps.db.query(
        `SELECT ec.*,
                op.username AS owner_username,
                op.full_name AS owner_full_name
         FROM public.emergency_contacts ec
         LEFT JOIN public.profiles op ON op.id = ec.user_id
         WHERE ec.user_id = $1 OR ec.contact_user_id = $1
         ORDER BY ec.created_at DESC`,
        [uid],
      );
      return { contacts: res.rows };
    },
  );

  app.post(
    '/v1/safety/contacts',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          name: z.string().trim().min(1).max(80),
          contact_kind: z.enum(['phone', 'hiqeo_account']),
          phone_e164: z.string().regex(/^\+[0-9]{8,15}$/).optional(),
          channel: z.enum(['sms', 'whatsapp']).default('whatsapp'),
          contact_user_id: z.string().uuid().optional(),
          contact_username: z.string().max(32).optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_CONTACT' });

      const d = body.data;
      const uid = request.authUser!.id;
      const contactHits = await incrementRateCounter(deps.redis, `safety:contacts:${uid}`, 3600);
      if (contactHits > 15) {
        return reply.code(429).send({
          code: 'SAFETY_CONTACTS_RATE_LIMITED',
          message: 'Terlalu banyak penambahan kontak darurat. Coba lagi nanti.',
        });
      }
      if (d.contact_kind === 'phone' && !d.phone_e164) {
        return reply.code(400).send({ code: 'PHONE_REQUIRED' });
      }
      if (d.contact_kind === 'hiqeo_account') {
        if (!d.contact_user_id || d.contact_user_id === uid) {
          return reply.code(400).send({ code: 'INVALID_HIQEO_CONTACT' });
        }
        const block = await blockBetween(deps.db, uid, d.contact_user_id);
        if (block.byViewer || block.byOther) {
          return reply.code(403).send({
            code: 'USER_UNAVAILABLE',
            message: 'Pengguna ini tidak bisa dijadikan kontak darurat.',
          });
        }
        const existingContact = await deps.db.query<{ id: string }>(
          `SELECT id FROM public.emergency_contacts
           WHERE user_id = $1
             AND contact_kind = 'hiqeo_account'
             AND contact_user_id = $2
             AND consent_status IN ('pending', 'granted')
           LIMIT 1`,
          [uid, d.contact_user_id],
        );
        if (existingContact.rows.length > 0) {
          return reply.code(409).send({
            code: 'CONTACT_ALREADY_EXISTS',
            message: 'Pengguna ini sudah terdaftar sebagai kontak darurat Anda.',
          });
        }
      }

      const consentStatus = d.contact_kind === 'phone' ? 'granted' : 'pending';
      const inserted = await deps.db.query<{ id: string }>(
        `INSERT INTO public.emergency_contacts
           (user_id, name, phone_e164, channel, contact_kind, contact_user_id, contact_username, consent_status, consent_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, CASE WHEN $8 = 'granted' THEN now() ELSE NULL END)
         RETURNING *`,
        [
          uid,
          d.name,
          d.contact_kind === 'phone' ? d.phone_e164! : null,
          d.channel,
          d.contact_kind,
          d.contact_kind === 'hiqeo_account' ? d.contact_user_id! : null,
          d.contact_username ?? null,
          consentStatus,
        ],
      );

      if (d.contact_kind === 'hiqeo_account' && d.contact_user_id) {
        const sender = request.authUser!.fullName || request.authUser!.username || 'Pendaki Hiqeo';
        await deps.db.query(
          `INSERT INTO public.user_notifications (user_id, type, title, body, actor_id, target_id)
           VALUES ($1, 'emergency_contact_request', 'Permintaan Kontak Darurat', $2, $3, $4)`,
          [
            d.contact_user_id,
            `${sender} menambahkan Anda sebagai kontak darurat SOS.`,
            uid,
            inserted.rows[0].id,
          ],
        );
        await publishEvent(deps.redis, `user:${d.contact_user_id}`, {
          event: 'emergency_contact',
          contact: inserted.rows[0],
        });
        await enqueueJob(deps.redis, {
          type: 'fcm_direct',
          userIds: [d.contact_user_id],
          notificationType: 'emergency_contact_request',
          title: 'Permintaan Kontak Darurat',
          body: `${sender} menambahkan Anda sebagai kontak darurat.`,
          data: { type: 'emergency_contact_request', contactId: inserted.rows[0].id },
        });
      }

      return reply.code(201).send({ contact: inserted.rows[0] });
    },
  );

  app.post(
    '/v1/safety/contacts/:id/respond',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).strict().safeParse(request.params);
      const body = z.object({ accept: z.boolean() }).strict().safeParse(request.body);
      if (!params.success || !body.success) return reply.code(400).send({ code: 'INVALID_INPUT' });

      const status = body.data.accept ? 'granted' : 'revoked';
      const res = await deps.db.query(
        `UPDATE public.emergency_contacts
         SET consent_status = $3, consent_at = now()
         WHERE id = $1 AND contact_user_id = $2
         RETURNING *`,
        [params.data.id, request.authUser!.id, status],
      );
      if (!res.rows[0]) return reply.code(403).send({ code: 'CONTACT_TARGET_REQUIRED' });
      return { contact: res.rows[0] };
    },
  );

  app.delete(
    '/v1/safety/contacts/:id',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ID' });

      await deps.db.query(
        `DELETE FROM public.emergency_contacts
         WHERE id = $1 AND (user_id = $2 OR contact_user_id = $2)`,
        [params.data.id, request.authUser!.id],
      );
      return { ok: true };
    },
  );

  app.post(
    '/v1/sos/activate',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          id: z.string().uuid(),
          category: z.number().int().min(0).max(20).default(1),
          lat: z.number().min(-90).max(90),
          lon: z.number().min(-180).max(180),
          accuracy_m: z.number().int().min(0).nullable().optional(),
          altitude_m: z.number().nullable().optional(),
          battery_pct: z.number().int().min(0).max(100).nullable().optional(),
          sos_mode: z.enum(['solo_hike', 'group_hike', 'nearby']).default('nearby'),
          area_label: z.string().max(160).nullable().optional(),
          local_time_hhmm: z.string().max(16).nullable().optional(),
          mountain_name: z.string().max(160).nullable().optional(),
          message: z.string().max(500).nullable().optional(),
          created_at: z
            .string()
            .min(8)
            .max(64)
            .refine((v) => Number.isFinite(Date.parse(v)), {
              message: 'Timestamp SOS tidak valid.',
            })
            .optional(),
          signature: z.string().max(512).nullable().optional(),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ code: 'INVALID_SOS_PAYLOAD' });

      const s = body.data;
      if (
        !Number.isFinite(s.lat) ||
        !Number.isFinite(s.lon) ||
        (Math.abs(s.lat) < 0.0001 && Math.abs(s.lon) < 0.0001)
      ) {
        return reply.code(400).send({
          code: 'INVALID_SOS_COORDINATES',
          message: 'Koordinat SOS tidak valid atau (0,0).',
        });
      }
      if (s.accuracy_m != null && s.accuracy_m > 1500) {
        return reply.code(400).send({
          code: 'SOS_ACCURACY_TOO_POOR',
          message: 'Akurasi GPS melebihi batas 1.500 meter.',
        });
      }

      const uid = request.authUser!.id;
      const existingSos = await deps.db.query<{
        id: string;
        author_id: string;
        push_dispatched_at: string | null;
      }>(
        `SELECT id, author_id, push_dispatched_at::text
         FROM public.sos_events
         WHERE id = $1
         LIMIT 1`,
        [s.id],
      );
      const existingRow = existingSos.rows[0];
      if (existingRow && existingRow.author_id !== uid) {
        return reply.code(403).send({
          code: 'SOS_ID_OWNERSHIP_CONFLICT',
          message: 'ID SOS sudah dimiliki akun lain.',
        });
      }
      if (existingRow) {
        const updateHits = await incrementRateCounter(deps.redis, `sos:update:${uid}:${s.id}`, 300);
        if (updateHits > 6) {
          return reply.code(429).send({
            code: 'SOS_RATE_LIMITED',
            message: 'Pembaruan SOS terlalu sering. Tunggu beberapa saat.',
          });
        }
      } else {
        const activateHits = await incrementRateCounter(deps.redis, `sos:activate:${uid}`, 900);
        if (activateHits > 3) {
          return reply.code(429).send({
            code: 'SOS_RATE_LIMITED',
            message: 'Batas aktivasi SOS sementara tercapai. Tunggu sebelum mengirim lagi.',
          });
        }
      }

      const upsertRes = await deps.db.query<{ id: string }>(
        `INSERT INTO public.sos_events (
           id, author_id, category, lat, lon, accuracy_m, altitude_m,
           battery_pct, sos_mode, area_label, local_time_hhmm,
           mountain_name, message, created_at, signature, status
         ) VALUES (
           $1, $2, $3, $4, $5, $6, $7,
           $8, $9, $10, $11,
           $12, $13, coalesce($14::timestamptz, now()), $15, 'active'
         )
         ON CONFLICT (id) DO UPDATE
           SET lat = excluded.lat,
               lon = excluded.lon,
               accuracy_m = excluded.accuracy_m,
               altitude_m = excluded.altitude_m,
               battery_pct = excluded.battery_pct,
               message = coalesce(excluded.message, public.sos_events.message)
         WHERE public.sos_events.author_id = $2
         RETURNING id`,
        [
          s.id,
          uid,
          s.category,
          s.lat,
          s.lon,
          s.accuracy_m ?? null,
          s.altitude_m ?? null,
          s.battery_pct ?? null,
          s.sos_mode,
          s.area_label ?? null,
          s.local_time_hhmm ?? null,
          s.mountain_name ?? null,
          s.message ?? null,
          s.created_at ?? null,
          s.signature ?? null,
        ],
      );
      if (upsertRes.rows.length === 0) {
        return reply.code(403).send({
          code: 'SOS_ID_OWNERSHIP_CONFLICT',
          message: 'ID SOS sudah dimiliki akun lain.',
        });
      }
      if (existingRow?.push_dispatched_at) {
        return {
          ok: true,
          sosId: s.id,
          nearbyCount: 0,
          emergencyContactsNotified: 0,
          deduplicated: true,
        };
      }

      // Strict 5 km (5,000 m) PostGIS proximity search (locations fresh <= 2 hours)
      let nearbyRows: Array<{ user_id: string; distance_m: number }> = [];
      let nearbyUserIds: string[] = [];
      let anonNearbyRows: Array<{
        device_id: string;
        fcm_token: string;
        distance_m: number;
      }> = [];
      if (s.sos_mode === 'nearby' || s.sos_mode === 'solo_hike' || s.sos_mode === 'group_hike') {
        const [nearbyRes, anonRes] = await Promise.all([
          deps.db.query<{ user_id: string; distance_m: number }>(
            `SELECT
               udl.user_id,
               ST_Distance(
                 udl.location,
                 ST_SetSRID(ST_MakePoint($2, $1), 4326)::geography
               ) AS distance_m
             FROM public.user_device_locations udl
             WHERE udl.user_id <> $3
               AND udl.location IS NOT NULL
               AND udl.updated_at >= now() - interval '2 hours'
               AND (udl.accuracy_m IS NULL OR (udl.accuracy_m >= 0 AND udl.accuracy_m <= 1500))
               AND ST_DWithin(
                 udl.location,
                 ST_SetSRID(ST_MakePoint($2, $1), 4326)::geography,
                 5000.0
               )
             ORDER BY distance_m ASC
             LIMIT 200`,
            [s.lat, s.lon, uid],
          ),
          deps.db.query<{ device_id: string; fcm_token: string; distance_m: number }>(
            `SELECT
               adr.device_id,
               adr.fcm_token,
               ST_Distance(
                 adr.location,
                 ST_SetSRID(ST_MakePoint($2, $1), 4326)::geography
               ) AS distance_m
             FROM public.anonymous_device_registrations adr
             WHERE adr.location IS NOT NULL
               AND adr.fcm_token IS NOT NULL
               AND adr.fcm_token <> ''
               AND adr.updated_at >= now() - interval '2 hours'
               AND (adr.accuracy_m IS NULL OR (adr.accuracy_m >= 0 AND adr.accuracy_m <= 1500))
               AND ST_DWithin(
                 adr.location,
                 ST_SetSRID(ST_MakePoint($2, $1), 4326)::geography,
                 5000.0
               )
             ORDER BY distance_m ASC
             LIMIT 200`,
            [s.lat, s.lon],
          ),
        ]);
        nearbyRows = nearbyRes.rows.filter((r) => typeof r.user_id === 'string' && r.user_id.length > 0);
        nearbyUserIds = nearbyRows.map((r) => r.user_id);
        anonNearbyRows = anonRes.rows.filter(
          (r) =>
            typeof r.device_id === 'string' &&
            r.device_id.length > 0 &&
            typeof r.fcm_token === 'string' &&
            r.fcm_token.length > 0,
        );
      }

      const ecRes = await deps.db.query<{ contact_user_id: string }>(
        `SELECT contact_user_id FROM public.emergency_contacts
         WHERE user_id = $1
           AND contact_kind = 'hiqeo_account'
           AND consent_status = 'granted'
           AND contact_user_id IS NOT NULL`,
        [uid],
      );
      const emergencyContactUserIds = ecRes.rows.map((r) => r.contact_user_id);
      const emergencyContactSet = new Set(emergencyContactUserIds);
      const nearbyOnlyRecipients = nearbyRows.filter(
        (r) => !emergencyContactSet.has(r.user_id),
      );
      const nearbyOnlyUserIds = nearbyOnlyRecipients.map((r) => r.user_id);

      const authorName = request.authUser!.fullName || request.authUser!.username || 'Pendaki Hiqeo';
      const place = s.mountain_name || s.area_label || `${s.lat.toFixed(4)}, ${s.lon.toFixed(4)}`;
      const notifDataJson = JSON.stringify({
        lat: s.lat,
        lon: s.lon,
        sosId: s.id,
        sos_id: s.id,
        mountain_name: s.mountain_name ?? null,
        area_label: s.area_label ?? null,
      });

      if (emergencyContactUserIds.length > 0) {
        await deps.db.query(
          `INSERT INTO public.user_notifications (user_id, type, title, body, actor_id, target_id, data)
           SELECT u, 'sos', 'DARURAT SOS', $2, $3, $4, $5::jsonb
           FROM unnest($1::uuid[]) AS u`,
          [
            emergencyContactUserIds,
            `${authorName} memicu SOS di ${place}.`,
            uid,
            s.id,
            notifDataJson,
          ],
        );
        await Promise.all(
          emergencyContactUserIds.map((ecUid) =>
            publishEvent(deps.redis, `user:${ecUid}`, { event: 'sos', sosId: s.id }),
          ),
        );
      }

      if (nearbyOnlyUserIds.length > 0) {
        await deps.db.query(
          `INSERT INTO public.user_notifications (user_id, type, title, body, actor_id, target_id, data)
           SELECT u, 'sos_nearby', 'SOS Pendaki Sekitar (<= 5 km)', $2, $3, $4, $5::jsonb
           FROM unnest($1::uuid[]) AS u`,
          [
            nearbyOnlyUserIds,
            `${authorName} membutuhkan bantuan dekat lokasi Anda (${place}).`,
            uid,
            s.id,
            notifDataJson,
          ],
        );
        await Promise.all(
          nearbyOnlyUserIds.map((nUid) =>
            publishEvent(deps.redis, `user:${nUid}`, { event: 'sos_nearby', sosId: s.id }),
          ),
        );
      }

      await enqueueJob(deps.redis, {
        type: 'fcm_sos',
        sosId: s.id,
        authorId: uid,
        authorName,
        sosMode: s.sos_mode,
        category: s.category,
        lat: s.lat,
        lon: s.lon,
        mountainName: s.mountain_name,
        areaLabel: s.area_label,
        message: s.message,
        batteryPct: s.battery_pct ?? null,
        localTimeHhmm: s.local_time_hhmm ?? null,
        emergencyContactUserIds,
        nearbyUserIds,
        nearbyRecipients: nearbyOnlyRecipients.map((r) => ({
          userId: r.user_id,
          distanceM: Math.round(r.distance_m),
        })),
        anonymousNearbyRecipients: anonNearbyRows.map((r) => ({
          deviceId: r.device_id,
          fcmToken: r.fcm_token,
          distanceM: Math.round(r.distance_m),
        })),
      });
      await enqueueJob(deps.redis, { type: 'whatsapp_sos', sosId: s.id });

      return {
        ok: true,
        sosId: s.id,
        nearbyCount: nearbyUserIds.length + anonNearbyRows.length,
        anonymousNearbyCount: anonNearbyRows.length,
        emergencyContactsNotified: emergencyContactUserIds.length,
      };
    },
  );

  app.post(
    '/v1/sos/:id/cancel',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ id: z.string().uuid() }).safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_SOS_ID' });

      const res = await deps.db.query(
        `UPDATE public.sos_events
         SET status = 'cancelled', cancelled_at = now()
         WHERE id = $1 AND author_id = $2
         RETURNING id, status, cancelled_at`,
        [params.data.id, request.authUser!.id],
      );
      if (!res.rows[0]) return reply.code(404).send({ code: 'SOS_NOT_FOUND' });
      return { ok: true, sos: res.rows[0] };
    },
  );
}
