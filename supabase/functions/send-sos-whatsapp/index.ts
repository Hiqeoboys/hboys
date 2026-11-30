// Supabase Edge Function: send-sos-whatsapp
// Sends automatic WhatsApp emergency alerts via WhatsApp Business Cloud API
// after validating an active `sos_events` record owned by the caller and
// claiming idempotent dispatch server-side. Message body is built strictly
// from verified server-side profile + `sos_events` data (never client text).

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const E164_RE = /^\+[0-9]{8,15}$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SOS_FRESH_WINDOW_MS = 15 * 60 * 1000;
const MAX_WHATSAPP_CONTACTS = 5;

const SOS_CATEGORY_LABELS: Record<number, string> = {
  0: "Cedera",
  1: "Tersesat",
  2: "Cuaca ekstrem",
  3: "Medis",
  4: "Darurat",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function toWaNumber(phoneE164: string): string {
  return phoneE164.replace(/^\+/, "").trim();
}

function sanitizeLabel(raw: unknown, maxLen: number): string {
  return String(raw ?? "")
    .replace(/[\r\n\t]+/g, " ")
    .trim()
    .slice(0, maxLen);
}

function buildServerSosWhatsappMessage(
  senderName: string,
  sosRow: Record<string, unknown>,
): string {
  const latNum = Number(sosRow.lat);
  const lonNum = Number(sosRow.lon);
  const hasCoords = Number.isFinite(latNum) && Number.isFinite(lonNum);
  const latStr = hasCoords ? latNum.toFixed(5) : "";
  const lonStr = hasCoords ? lonNum.toFixed(5) : "";
  const coords = hasCoords
    ? `${latStr}, ${lonStr} (https://maps.google.com/?q=${latStr},${lonStr})`
    : "Koordinat belum tersedia";

  const mountain =
    sanitizeLabel(sosRow.mountain_name, 100) ||
    sanitizeLabel(sosRow.area_label, 100) ||
    "Lokasi saat ini";

  const altNum =
    sosRow.altitude_m != null ? Number(sosRow.altitude_m) : NaN;
  const elev = Number.isFinite(altNum)
    ? `${Math.round(altNum)} mdpl`
    : "Tidak diketahui";

  const batNum =
    sosRow.battery_pct != null ? Number(sosRow.battery_pct) : NaN;
  const bat = Number.isFinite(batNum)
    ? `${Math.max(0, Math.min(100, Math.round(batNum)))}%`
    : "Tidak diketahui";

  const categoryIdx = Number(sosRow.category);
  const categoryLabel = SOS_CATEGORY_LABELS[categoryIdx] ?? "Darurat";

  const timestampMs = Date.parse(
    String(sosRow.received_at ?? sosRow.created_at ?? ""),
  );
  const effectiveMs = Number.isFinite(timestampMs) ? timestampMs : Date.now();
  const wib = new Date(effectiveMs + 7 * 60 * 60 * 1000);
  const timeWib = `${String(wib.getUTCHours()).padStart(2, "0")}:${
    String(wib.getUTCMinutes()).padStart(2, "0")
  } WIB`;

  return [
    "DARURAT SOS HIQEO",
    `Pendaki: ${senderName}`,
    `Lokasi: ${mountain}`,
    `Koordinat: ${coords}`,
    `Elevasi: ${elev}`,
    `Baterai: ${bat}`,
    `Kategori: ${categoryLabel}`,
    `Waktu: ${timeWib}`,
  ].join("\n");
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { status: 200, headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? serviceRoleKey;
  if (!supabaseUrl || !serviceRoleKey || !anonKey) {
    return json({ error: "supabase_not_configured" }, 500);
  }

  const authHeader = req.headers.get("authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return json({ error: "unauthorized" }, 401);
  }

  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: userData, error: userErr } = await authClient.auth.getUser(
    token,
  );
  if (userErr || !userData?.user?.id || !UUID_RE.test(userData.user.id)) {
    return json({ error: "unauthorized" }, 401);
  }

  const callerId = userData.user.id;

  let body: { sos_id?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  const sosId = String(body.sos_id ?? "").trim();
  if (!UUID_RE.test(sosId)) {
    return json({ error: "invalid_sos_id" }, 400);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);
  const { data: sosRow, error: sosErr } = await admin
    .from("sos_events")
    .select(
      "id, author_id, status, lat, lon, altitude_m, battery_pct, category, mountain_name, area_label, received_at, created_at, whatsapp_dispatched_at",
    )
    .eq("id", sosId)
    .maybeSingle();

  if (sosErr || !sosRow) {
    return json({ error: "sos_not_found" }, 404);
  }

  if (String(sosRow.author_id ?? "").trim() !== callerId) {
    return json({ error: "forbidden_author_mismatch" }, 403);
  }

  if (sosRow.status !== "active") {
    return json({ error: "sos_not_active" }, 400);
  }

  const receivedMs = Date.parse(
    String(sosRow.received_at ?? sosRow.created_at ?? ""),
  );
  if (!Number.isFinite(receivedMs) || Date.now() - receivedMs > SOS_FRESH_WINDOW_MS) {
    return json({ error: "sos_expired" }, 400);
  }

  if (sosRow.whatsapp_dispatched_at) {
    return json({
      configured: true,
      sent: 0,
      skipped: "whatsapp_already_dispatched",
    });
  }

  const accessToken = Deno.env.get("WHATSAPP_ACCESS_TOKEN")?.trim() ?? "";
  const phoneNumberId =
    Deno.env.get("WHATSAPP_PHONE_NUMBER_ID")?.trim() ?? "";
  const templateName = Deno.env.get("WHATSAPP_SOS_TEMPLATE_NAME")?.trim() ?? "";

  if (!accessToken || !phoneNumberId) {
    return json({
      configured: false,
      sent: 0,
      skipped: "whatsapp_not_configured",
    });
  }

  const [{ data: contactRows }, { data: profileRow }] = await Promise.all([
    admin
      .from("emergency_contacts")
      .select("phone_e164")
      .eq("user_id", callerId)
      .eq("contact_kind", "phone")
      .eq("consent_status", "granted")
      .limit(MAX_WHATSAPP_CONTACTS),
    admin
      .from("profiles")
      .select("full_name, username")
      .eq("id", callerId)
      .maybeSingle(),
  ]);

  const phones = Array.from(
    new Set(
      (contactRows ?? [])
        .map((r: { phone_e164?: string | null }) =>
          String(r.phone_e164 ?? "").trim()
        )
        .filter((p: string) => E164_RE.test(p)),
    ),
  ).slice(0, MAX_WHATSAPP_CONTACTS);

  if (phones.length === 0) {
    return json({
      configured: true,
      sent: 0,
      total: 0,
      reason: "no_granted_phone_contacts",
    });
  }

  // Atomic idempotency claim prevents duplicate or repeated WhatsApp blasts.
  const claimRes = await admin
    .from("sos_events")
    .update({ whatsapp_dispatched_at: new Date().toISOString() })
    .eq("id", sosId)
    .eq("author_id", callerId)
    .is("whatsapp_dispatched_at", null)
    .select("id");

  if (claimRes.error) {
    return json({ error: "whatsapp_claim_failed" }, 500);
  }
  if (!claimRes.data || claimRes.data.length === 0) {
    return json({
      configured: true,
      sent: 0,
      skipped: "whatsapp_already_dispatched",
    });
  }

  const senderName =
    sanitizeLabel(profileRow?.full_name, 60) ||
    (profileRow?.username ? `@${sanitizeLabel(profileRow.username, 30)}` : "Pendaki");
  const serverMessage = buildServerSosWhatsappMessage(
    senderName,
    sosRow as Record<string, unknown>,
  );

  const endpoint =
    `https://graph.facebook.com/v21.0/${phoneNumberId}/messages`;

  const results = await Promise.allSettled(
    phones.map(async (phone) => {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 5000);
      try {
        const waPayload = templateName
          ? {
              messaging_product: "whatsapp",
              to: toWaNumber(phone),
              type: "template",
              template: {
                name: templateName,
                language: { code: "id" },
                components: [
                  {
                    type: "body",
                    parameters: [
                      { type: "text", text: serverMessage.slice(0, 900) },
                    ],
                  },
                ],
              },
            }
          : {
              messaging_product: "whatsapp",
              to: toWaNumber(phone),
              type: "text",
              text: { preview_url: false, body: serverMessage },
            };

        const res = await fetch(endpoint, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify(waPayload),
          signal: controller.signal,
        });
        return res.ok;
      } finally {
        clearTimeout(timeout);
      }
    }),
  );

  const sent = results.filter(
    (r) => r.status === "fulfilled" && r.value === true,
  ).length;

  if (sent === 0) {
    await admin
      .from("sos_events")
      .update({ whatsapp_dispatched_at: null })
      .eq("id", sosId);
  }

  return json({
    configured: true,
    sent,
    total: phones.length,
  });
});
