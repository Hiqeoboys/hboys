import type { AppEnv } from '../config/env.js';
import type { DbQueryable } from '../db/pool.js';

export async function dispatchSosWhatsApp(
  db: DbQueryable,
  env: AppEnv,
  sosId: string,
): Promise<number> {
  if (!env.WHATSAPP_PHONE_NUMBER_ID || !env.WHATSAPP_ACCESS_TOKEN) {
    return 0;
  }

  const claim = await db.query<{
    id: string;
    author_id: string;
    lat: number;
    lon: number;
    mountain_name: string | null;
    area_label: string | null;
    sender_name: string | null;
  }>(
    `UPDATE public.sos_events s
     SET whatsapp_dispatched_at = now()
     FROM public.profiles p
     WHERE s.id = $1
       AND p.id = s.author_id
       AND s.whatsapp_dispatched_at IS NULL
       AND s.received_at >= now() - interval '15 minutes'
       AND s.status = 'active'
     RETURNING s.id, s.author_id, s.lat, s.lon, s.mountain_name, s.area_label,
               coalesce(nullif(btrim(p.full_name), ''), p.username, 'Pendaki Hiqeo') AS sender_name`,
    [sosId],
  );

  const sos = claim.rows[0];
  if (!sos) return 0;

  const contacts = await db.query<{ id: string; phone_e164: string; name: string }>(
    `SELECT id, phone_e164, name
     FROM public.emergency_contacts
     WHERE user_id = $1
       AND contact_kind = 'phone'
       AND channel IN ('whatsapp', 'sms')
       AND consent_status = 'granted'
       AND phone_e164 IS NOT NULL
     ORDER BY created_at ASC
     LIMIT 5`,
    [sos.author_id],
  );

  let sentCount = 0;
  const mapsUrl = `https://maps.google.com/?q=${sos.lat.toFixed(5)},${sos.lon.toFixed(5)}`;
  const locText = sos.mountain_name || sos.area_label || mapsUrl;
  const apiUrl = `https://graph.facebook.com/v21.0/${env.WHATSAPP_PHONE_NUMBER_ID}/messages`;

  for (const contact of contacts.rows) {
    const toDigits = contact.phone_e164.replace(/[^\d]/g, '');
    try {
      const res = await fetch(apiUrl, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${env.WHATSAPP_ACCESS_TOKEN}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          messaging_product: 'whatsapp',
          to: toDigits,
          type: 'template',
          template: {
            name: env.WHATSAPP_SOS_TEMPLATE_NAME,
            language: { code: env.WHATSAPP_SOS_LANGUAGE_CODE },
            components: [
              {
                type: 'body',
                parameters: [
                  { type: 'text', text: sos.sender_name ?? 'Pendaki Hiqeo' },
                  { type: 'text', text: locText },
                  { type: 'text', text: mapsUrl },
                ],
              },
            ],
          },
        }),
      });
      const ok = res.ok;
      if (ok) sentCount++;
      await db.query(
        `INSERT INTO public.sos_dispatch_log (sos_id, target_kind, target_ref, channel, status, detail)
         VALUES ($1, 'emergency_contact', $2, 'whatsapp', $3, $4)`,
        [
          sos.id,
          contact.id,
          ok ? 'sent' : 'failed',
          ok ? null : `HTTP ${res.status}`,
        ],
      );
    } catch (err) {
      await db.query(
        `INSERT INTO public.sos_dispatch_log (sos_id, target_kind, target_ref, channel, status, detail)
         VALUES ($1, 'emergency_contact', $2, 'whatsapp', 'failed', $3)`,
        [sos.id, contact.id, (err as Error).message.slice(0, 200)],
      );
    }
  }
  return sentCount;
}
