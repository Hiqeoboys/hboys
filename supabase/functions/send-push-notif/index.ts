// Supabase Edge Function: send-push-notif
// Sends Firebase Cloud Messaging (FCM HTTP v1 API) push notifications triggered
// by Supabase Database Webhooks or direct authenticated SOS invocation, and
// records Home Inbox items in `user_notifications`.
//
// Supported tables:
//   - community_messages -> data.type = "community_mention" | "community_chat" | "community_message_deleted"
//   - friendships        -> data.type = "friend_request"
//   - emergency_contacts -> data.type = "emergency_contact_request"
//   - sos_events         -> data.type = "sos" | "sos_nearby" (5 km radius + emergency contacts; NEVER muted)

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

interface ServiceAccount {
  projectId: string;
  clientEmail: string;
  privateKey: string;
}

interface WebhookPayload {
  type?: string;
  table?: string;
  record?: Record<string, unknown>;
  old_record?: Record<string, unknown> | null;
}

interface SenderProfile {
  name: string;
  username: string;
  avatarUrl: string;
}

interface MuteState {
  muted: boolean;
  forever: boolean;
}

interface InboxInsertRow {
  user_id: string;
  type: string;
  title: string;
  body: string;
  actor_id?: string | null;
  target_id?: string | null;
  room_type?: "community" | null;
  room_id?: string | null;
  message_id?: string | null;
  data: Record<string, string>;
}

interface FcmDispatch {
  userIds: string[];
  topic?: string;
  title: string;
  body: string;
  data: Record<string, string>;
  channelId: string;
  urgent: boolean;
  silent?: boolean;
  category?: "nearby" | "emergency" | "general";
}

interface RequestAuthResult {
  mode: "webhook" | "user_jwt";
  callerUserId: string | null;
}

const MAX_NEARBY_SOS_RADIUS_M = 5000;
const MAX_NEARBY_SOS_AGE_HOURS = 2;

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-webhook-secret, x-hiqeo-webhook-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function loadServiceAccount(): ServiceAccount | null {
  const projectId = Deno.env.get("FIREBASE_PROJECT_ID")?.trim() ?? "";
  const clientEmail = Deno.env.get("FIREBASE_CLIENT_EMAIL")?.trim() ?? "";
  const rawPrivateKey = Deno.env.get("FIREBASE_PRIVATE_KEY") ?? "";
  if (projectId && clientEmail && rawPrivateKey) {
    return {
      projectId,
      clientEmail,
      privateKey: rawPrivateKey.replace(/\\n/g, "\n"),
    };
  }
  const rawJson = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON")?.trim() ?? "";
  if (!rawJson) return null;
  try {
    const parsed = JSON.parse(rawJson) as {
      project_id?: string;
      client_email?: string;
      private_key?: string;
    };
    if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
      return null;
    }
    return {
      projectId: parsed.project_id,
      clientEmail: parsed.client_email,
      privateKey: parsed.private_key.replace(/\\n/g, "\n"),
    };
  } catch {
    return null;
  }
}

function b64Url(data: Uint8Array | string): string {
  const bytes =
    typeof data === "string" ? new TextEncoder().encode(data) : data;
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const body = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const raw = atob(body);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out.buffer;
}

let cachedFcmOAuthToken: {
  token: string;
  clientEmail: string;
  expiresAtMs: number;
} | null = null;
const OAUTH_CACHE_TTL_MS = 50 * 60 * 1000;

function chunkArray<T>(items: T[], size = 200): T[][] {
  if (items.length === 0) return [];
  const chunks: T[][] = [];
  for (let i = 0; i < items.length; i += size) {
    chunks.push(items.slice(i, i + size));
  }
  return chunks;
}

async function runWithConcurrency<T>(
  items: T[],
  concurrency: number,
  worker: (item: T) => Promise<void>,
): Promise<void> {
  if (items.length === 0) return;
  let nextIndex = 0;
  const workerCount = Math.min(Math.max(1, concurrency), items.length);
  await Promise.allSettled(
    Array.from({ length: workerCount }, async () => {
      while (nextIndex < items.length) {
        const idx = nextIndex++;
        await worker(items[idx]);
      }
    }),
  );
}

async function fetchGoogleAccessToken(sa: ServiceAccount): Promise<string> {
  const nowMs = Date.now();
  if (
    cachedFcmOAuthToken &&
    cachedFcmOAuthToken.clientEmail === sa.clientEmail &&
    nowMs < cachedFcmOAuthToken.expiresAtMs
  ) {
    return cachedFcmOAuthToken.token;
  }

  const now = Math.floor(nowMs / 1000);
  const header = b64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64Url(
    JSON.stringify({
      iss: sa.clientEmail,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    }),
  );
  const unsigned = `${header}.${claim}`;
  const cryptoKey = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(sa.privateKey),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      cryptoKey,
      new TextEncoder().encode(unsigned),
    ),
  );
  const jwt = `${unsigned}.${b64Url(signature)}`;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!res.ok) {
    const errText = await res.text();
    throw new Error(`oauth_token_failed_${res.status}: ${errText}`);
  }
  const data = await res.json();
  const accessToken = String(data.access_token ?? "");
  if (accessToken) {
    cachedFcmOAuthToken = {
      token: accessToken,
      clientEmail: sa.clientEmail,
      expiresAtMs: nowMs + OAUTH_CACHE_TTL_MS,
    };
  }
  return accessToken;
}

function isUnregisteredFcmError(status: number, bodyText: string): boolean {
  if (status === 404) return true;
  if (!bodyText) return false;
  try {
    const parsed = JSON.parse(bodyText) as {
      error?: {
        status?: string;
        message?: string;
        details?: Array<{ errorCode?: string }>;
      };
    };
    const err = parsed.error;
    if (!err) return false;
    if (err.status === "NOT_FOUND") return true;
    for (const d of err.details ?? []) {
      if (d.errorCode === "UNREGISTERED") return true;
    }
    const msg = (err.message ?? "").toLowerCase();
    return (
      msg.includes("unregistered") ||
      msg.includes("not a valid fcm registration token")
    );
  } catch {
    return bodyText.includes("UNREGISTERED");
  }
}

function stringifyData(raw: Record<string, unknown>): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [k, v] of Object.entries(raw)) {
    if (v !== null && v !== undefined) {
      const s = String(v).trim();
      if (s.length > 0) out[k] = s;
    }
  }
  return out;
}

function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  const maxLen = Math.max(ab.length, bb.length);
  let diff = ab.length ^ bb.length;
  for (let i = 0; i < maxLen; i++) {
    diff |= (ab[i] ?? 0) ^ (bb[i] ?? 0);
  }
  return diff === 0;
}

async function verifyRequestAuth(
  req: Request,
  supabaseUrl: string,
  anonOrServiceKey: string,
): Promise<RequestAuthResult | null> {
  const expectedSecret = Deno.env.get("WEBHOOK_SECRET")?.trim() ?? "";
  const headerSecret =
    req.headers.get("x-webhook-secret")?.trim() ??
    req.headers.get("x-hiqeo-webhook-secret")?.trim() ??
    "";
  if (
    expectedSecret.length > 0 &&
    headerSecret.length > 0 &&
    timingSafeEqual(headerSecret, expectedSecret)
  ) {
    return { mode: "webhook", callerUserId: null };
  }

  const authHeader = req.headers.get("authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return null;
  }

  try {
    const authClient = createClient(supabaseUrl, anonOrServiceKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });
    const { data, error } = await authClient.auth.getUser(token);
    if (error || !data?.user?.id) {
      return null;
    }
    return { mode: "user_jwt", callerUserId: data.user.id };
  } catch {
    return null;
  }
}

function parseUuidArray(raw: unknown): string[] {
  if (Array.isArray(raw)) {
    return raw
      .map((item) => String(item ?? "").trim())
      .filter((s) => UUID_RE.test(s));
  }
  if (typeof raw === "string") {
    const trimmed = raw.trim();
    if (trimmed.startsWith("{") && trimmed.endsWith("}")) {
      return trimmed
        .slice(1, -1)
        .split(",")
        .map((s) => s.replace(/^"+|"+$/g, "").trim())
        .filter((s) => UUID_RE.test(s));
    }
  }
  return [];
}

async function fetchSenderProfile(
  admin: ReturnType<typeof createClient>,
  userId: string,
  fallbackName = "Pendaki",
): Promise<SenderProfile> {
  if (!UUID_RE.test(userId)) {
    return { name: fallbackName, username: "", avatarUrl: "" };
  }
  try {
    const { data } = await admin
      .from("profiles")
      .select("full_name, username, avatar_url")
      .eq("id", userId)
      .maybeSingle();
    const fullName = String(data?.full_name ?? "").trim();
    const username = String(data?.username ?? "").trim();
    const avatarUrl = String(data?.avatar_url ?? "").trim();
    const name = fullName || (username ? username : fallbackName);
    return { name, username, avatarUrl };
  } catch {
    return { name: fallbackName, username: "", avatarUrl: "" };
  }
}

async function fetchRoomMutes(
  admin: ReturnType<typeof createClient>,
  roomId: string,
): Promise<Map<string, MuteState>> {
  const mutes = new Map<string, MuteState>();
  if (!roomId) return mutes;

  const nowMs = Date.now();
  const applyMuteRow = (row: {
    user_id?: string;
    is_muted?: boolean | null;
    muted_until?: string | null;
  }) => {
    const uid = String(row.user_id ?? "").trim().toLowerCase();
    if (!uid) return;
    const rawUntil = row.muted_until;
    if (rawUntil) {
      const untilDate = new Date(rawUntil);
      const untilMs = untilDate.getTime();
      if (!Number.isFinite(untilMs) || untilMs <= nowMs) return;
      const forever = untilDate.getUTCFullYear() >= 9999;
      const existing = mutes.get(uid);
      mutes.set(uid, {
        muted: true,
        forever: forever || Boolean(existing?.forever),
      });
      return;
    }
    if (row.is_muted === true) {
      const existing = mutes.get(uid);
      mutes.set(uid, { muted: true, forever: Boolean(existing?.forever) });
    }
  };

  try {
    const res = await admin
      .from("chat_notification_mutes")
      .select("user_id, is_muted, muted_until")
      .eq("room_type", "community")
      .eq("room_id", roomId);

    if (res.error) {
      const fallback = await admin
        .from("chat_notification_mutes")
        .select("user_id, muted_until")
        .eq("room_type", "community")
        .eq("room_id", roomId);
      for (const row of fallback.data ?? []) {
        applyMuteRow(row as { user_id?: string; muted_until?: string | null });
      }
    } else {
      for (const row of res.data ?? []) {
        applyMuteRow(
          row as {
            user_id?: string;
            is_muted?: boolean | null;
            muted_until?: string | null;
          },
        );
      }
    }
  } catch {
    // Best-effort mute lookup; membership fallback runs below.
  }

  try {
    const memberRes = await admin
      .from("community_members")
      .select("user_id, is_muted, muted_until")
      .eq("community_id", roomId);
    if (!memberRes.error) {
      for (const row of memberRes.data ?? []) {
        applyMuteRow(
          row as {
            user_id?: string;
            is_muted?: boolean | null;
            muted_until?: string | null;
          },
        );
      }
    }
  } catch {
    // Ignore when membership mute columns are not yet migrated.
  }

  return mutes;
}

function isUserMuted(mutes: Map<string, MuteState>, userId: string): boolean {
  return Boolean(mutes.get(userId.trim().toLowerCase())?.muted);
}

async function insertInboxNotifications(
  admin: ReturnType<typeof createClient>,
  rows: InboxInsertRow[],
  errors: string[],
): Promise<number> {
  if (rows.length === 0) return 0;
  try {
    const { error } = await admin.from("user_notifications").insert(rows);
    if (error) {
      const msg = `user_notifications_insert: ${error.message}`;
      console.error("[send-push-notif]", msg);
      errors.push(msg);
      return 0;
    }
    return rows.length;
  } catch (e) {
    const msg = `user_notifications_exception: ${String(e)}`;
    console.error("[send-push-notif]", msg);
    errors.push(msg);
    return 0;
  }
}

async function sendFcmDispatches(
  admin: ReturnType<typeof createClient>,
  sa: ServiceAccount,
  dispatches: FcmDispatch[],
  errors: string[],
): Promise<{
  sent: number;
  total: number;
  sentNearbyCount: number;
  sentEmergencyCount: number;
  cleanedStaleTokens: number;
}> {
  const topicDispatches = dispatches.filter((d) => Boolean(d.topic));
  const tokenDispatches = dispatches.filter((d) => !d.topic);

  const allRecipients = new Set<string>();
  for (const d of tokenDispatches) {
    for (const uid of d.userIds) {
      if (uid) allRecipients.add(uid);
    }
  }
  if (allRecipients.size === 0 && topicDispatches.length === 0) {
    return {
      sent: 0,
      total: 0,
      sentNearbyCount: 0,
      sentEmergencyCount: 0,
      cleanedStaleTokens: 0,
    };
  }

  const tokensByUser = new Map<string, Map<string, "android" | "ios">>();
  const recipientChunks = chunkArray(Array.from(allRecipients), 200);
  await Promise.all(
    recipientChunks.map(async (chunk) => {
      const [profileRes, deviceTokenRes] = await Promise.all([
        admin.from("profiles").select("id, fcm_token").in("id", chunk),
        admin
          .from("user_fcm_tokens")
          .select("user_id, token, platform")
          .in("user_id", chunk),
      ]);

      if (profileRes.error) {
        const msg = `profiles_token_query: ${profileRes.error.message}`;
        console.error("[send-push-notif]", msg);
        errors.push(msg);
      }
      if (deviceTokenRes.error) {
        const msg = `user_fcm_tokens_query: ${deviceTokenRes.error.message}`;
        console.error("[send-push-notif]", msg);
        errors.push(msg);
      }

      for (const row of profileRes.data ?? []) {
        const uid = String((row as { id?: string }).id ?? "").trim();
        const token = String(
          (row as { fcm_token?: string | null }).fcm_token ?? "",
        ).trim();
        if (uid && token) {
          let map = tokensByUser.get(uid);
          if (!map) {
            map = new Map<string, "android" | "ios">();
            tokensByUser.set(uid, map);
          }
          if (!map.has(token)) {
            map.set(token, "android");
          }
        }
      }
      for (const row of deviceTokenRes.data ?? []) {
        const uid = String((row as { user_id?: string }).user_id ?? "").trim();
        const token = String((row as { token?: string | null }).token ?? "")
          .trim();
        const rawPlatform = String(
          (row as { platform?: string | null }).platform ?? "",
        ).trim().toLowerCase();
        const platform: "android" | "ios" =
          rawPlatform === "ios" ? "ios" : "android";
        if (uid && token) {
          let map = tokensByUser.get(uid);
          if (!map) {
            map = new Map<string, "android" | "ios">();
            tokensByUser.set(uid, map);
          }
          map.set(token, platform);
        }
      }
    }),
  );

  let totalTargets = topicDispatches.length;
  const seenPhysicalTokens = new Set<string>();
  const dispatchTokenLists: Array<{
    dispatch: FcmDispatch;
    tokens: Array<{ token: string; platform: "android" | "ios" }>;
  }> = [];

  for (const d of tokenDispatches) {
    const tokenMap = new Map<string, "android" | "ios">();
    for (const uid of d.userIds) {
      const userTokens = tokensByUser.get(uid);
      if (userTokens) {
        for (const [t, plat] of userTokens.entries()) {
          if (seenPhysicalTokens.has(t)) continue;
          if (!tokenMap.has(t) || plat === "ios") {
            tokenMap.set(t, plat);
          }
        }
      }
    }
    if (tokenMap.size > 0) {
      const tokens = Array.from(tokenMap.entries()).map(([token, platform]) => {
        seenPhysicalTokens.add(token);
        return { token, platform };
      });
      totalTargets += tokens.length;
      dispatchTokenLists.push({ dispatch: d, tokens });
    }
  }

  if (totalTargets === 0) {
    return {
      sent: 0,
      total: 0,
      sentNearbyCount: 0,
      sentEmergencyCount: 0,
      cleanedStaleTokens: 0,
    };
  }

  let accessToken = "";
  try {
    accessToken = await fetchGoogleAccessToken(sa);
  } catch (e) {
    const msg = `fcm_oauth_error: ${String(e)}`;
    console.error("[send-push-notif]", msg);
    errors.push(msg);
    return {
      sent: 0,
      total: totalTargets,
      sentNearbyCount: 0,
      sentEmergencyCount: 0,
      cleanedStaleTokens: 0,
    };
  }

  const endpoint =
    `https://fcm.googleapis.com/v1/projects/${sa.projectId}/messages:send`;

  type SendJob = {
    dispatch: FcmDispatch;
    label: string;
    token?: string;
    payload: Record<string, unknown>;
  };

  const buildBaseData = (dispatch: FcmDispatch) => ({
    ...dispatch.data,
    title: dispatch.title,
    body: dispatch.body,
    channel_id: dispatch.channelId,
    urgent: dispatch.urgent ? "true" : "false",
    silent: dispatch.silent ? "true" : "false",
  });

  const jobs: SendJob[] = [];

  for (const dispatch of topicDispatches) {
    const baseData = buildBaseData(dispatch);
    const threadId =
      dispatch.data.room_type && dispatch.data.room_id
        ? `${dispatch.data.room_type}:${dispatch.data.room_id}`
        : undefined;
    jobs.push({
      dispatch,
      label: `topic ${dispatch.topic}`,
      payload: {
        message: {
          topic: dispatch.topic,
          data: baseData,
          android: { priority: "HIGH" },
          apns: {
            headers: { "apns-priority": "10" },
            payload: {
              aps: {
                alert: { title: dispatch.title, body: dispatch.body },
                sound: "default",
                "mutable-content": 1,
                ...(threadId ? { "thread-id": threadId } : {}),
              },
            },
          },
        },
      },
    });
  }

  for (const item of dispatchTokenLists) {
    const { dispatch, tokens } = item;
    const baseData = buildBaseData(dispatch);
    const threadId =
      dispatch.data.room_type && dispatch.data.room_id
        ? `${dispatch.data.room_type}:${dispatch.data.room_id}`
        : undefined;

    for (const { token, platform } of tokens) {
      const fcmMessage =
        platform === "ios"
          ? dispatch.silent
            ? {
                message: {
                  token,
                  data: baseData,
                  apns: {
                    headers: {
                      "apns-push-type": "background",
                      "apns-priority": "5",
                    },
                    payload: {
                      aps: {
                        "content-available": 1,
                      },
                    },
                  },
                },
              }
            : {
                message: {
                  token,
                  notification: { title: dispatch.title, body: dispatch.body },
                  data: baseData,
                  apns: {
                    headers: {
                      "apns-priority": "10",
                      ...(dispatch.urgent ? { "apns-push-type": "alert" } : {}),
                    },
                    payload: {
                      aps: {
                        ...(dispatch.urgent
                          ? {
                              alert: {
                                title: dispatch.title,
                                body: dispatch.body,
                              },
                            }
                          : {}),
                        sound: "default",
                        ...(threadId ? { "thread-id": threadId } : {}),
                        ...(dispatch.urgent
                          ? { "interruption-level": "time-sensitive" }
                          : {}),
                      },
                    },
                  },
                },
              }
          : dispatch.urgent && dispatch.category !== "nearby"
          ? {
              // High-priority urgent SOS message for registered Emergency Contacts
              // with explicit notification block so Android delivers promptly even under Doze.
              message: {
                token,
                notification: {
                  title: dispatch.title,
                  body: dispatch.body,
                },
                data: baseData,
                android: {
                  priority: "HIGH",
                  notification: {
                    channel_id: dispatch.channelId,
                    sound: "default",
                    default_vibrate_timings: true,
                    notification_priority: "PRIORITY_MAX",
                    visibility: "PUBLIC",
                    color: "#B3412F",
                  },
                },
              },
            }
          : {
              // Android data-only HIGH priority for nearby 5 km SOS (enforces client GPS guard)
              // and community/social grouping notifications.
              message: {
                token,
                data: baseData,
                android: {
                  priority: "HIGH",
                },
              },
            };

      jobs.push({
        dispatch,
        token,
        label: `${platform} ${token.slice(0, 10)}...`,
        payload: fcmMessage,
      });
    }
  }

  let sent = 0;
  let sentNearbyCount = 0;
  let sentEmergencyCount = 0;
  const staleTokens = new Set<string>();

  await runWithConcurrency(jobs, 25, async (job) => {
    try {
      const res = await fetch(endpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(job.payload),
      });

      if (res.ok) {
        sent++;
        if (job.dispatch.category === "nearby") sentNearbyCount++;
        if (job.dispatch.category === "emergency") sentEmergencyCount++;
      } else {
        const errText = await res.text();
        const msg = `FCM HTTP ${res.status} (${job.label}): ${errText.slice(0, 300)}`;
        console.error("[send-push-notif]", msg);
        errors.push(msg);
        if (job.token && isUnregisteredFcmError(res.status, errText)) {
          staleTokens.add(job.token);
        }
      }
    } catch (e) {
      const msg = `FCM fetch error: ${String(e)}`;
      console.error("[send-push-notif]", msg);
      errors.push(msg);
    }
  });

  const staleList = Array.from(staleTokens);
  if (staleList.length > 0) {
    await Promise.all(
      chunkArray(staleList, 200).map((chunk) =>
        Promise.all([
          admin
            .from("profiles")
            .update({ fcm_token: null })
            .in("fcm_token", chunk),
          admin.from("user_fcm_tokens").delete().in("token", chunk),
        ]),
      ),
    );
  }

  return {
    sent,
    total: totalTargets,
    sentNearbyCount,
    sentEmergencyCount,
    cleanedStaleTokens: staleList.length,
  };
}

function buildServerSosWhatsappBody(
  senderName: string,
  record: Record<string, unknown>,
): string {
  const latNum = Number(record.lat);
  const lonNum = Number(record.lon);
  const hasCoords = Number.isFinite(latNum) && Number.isFinite(lonNum);
  const coords = hasCoords
    ? `${latNum.toFixed(5)}, ${lonNum.toFixed(5)} (https://maps.google.com/?q=${latNum.toFixed(5)},${lonNum.toFixed(5)})`
    : "Koordinat belum tersedia";
  const mountain = String(record.mountain_name ?? record.area_label ?? "")
    .replace(/[\r\n\t]+/g, " ")
    .trim()
    .slice(0, 100) || "Lokasi saat ini";
  const altNum = record.altitude_m != null ? Number(record.altitude_m) : NaN;
  const elev = Number.isFinite(altNum) ? `${Math.round(altNum)} mdpl` : "Tidak diketahui";
  const batNum = record.battery_pct != null ? Number(record.battery_pct) : NaN;
  const bat = Number.isFinite(batNum)
    ? `${Math.max(0, Math.min(100, Math.round(batNum)))}%`
    : "Tidak diketahui";
  return [
    "DARURAT SOS HIQEO",
    `Pendaki: ${senderName}`,
    `Lokasi: ${mountain}`,
    `Koordinat: ${coords}`,
    `Elevasi: ${elev}`,
    `Baterai: ${bat}`,
  ].join("\n");
}

async function dispatchSosWhatsAppHook(
  admin: ReturnType<typeof createClient>,
  sosId: string,
  authorId: string,
  message: string,
): Promise<{ configured: boolean; sent: number }> {
  const accessToken = Deno.env.get("WHATSAPP_ACCESS_TOKEN")?.trim() ?? "";
  const phoneNumberId =
    Deno.env.get("WHATSAPP_PHONE_NUMBER_ID")?.trim() ?? "";
  const templateName =
    Deno.env.get("WHATSAPP_SOS_TEMPLATE_NAME")?.trim() ?? "";
  if (
    !accessToken ||
    !phoneNumberId ||
    !UUID_RE.test(sosId) ||
    !UUID_RE.test(authorId) ||
    !message
  ) {
    return { configured: false, sent: 0 };
  }

  try {
    const { data: rows } = await admin
      .from("emergency_contacts")
      .select("phone_e164")
      .eq("user_id", authorId)
      .eq("contact_kind", "phone")
      .eq("consent_status", "granted")
      .limit(5);

    const e164Re = /^\+[0-9]{8,15}$/;
    const phones = Array.from(
      new Set(
        (rows ?? [])
          .map((r: { phone_e164?: string | null }) =>
            String(r.phone_e164 ?? "").trim()
          )
          .filter((p: string) => e164Re.test(p)),
      ),
    ).slice(0, 5);
    if (phones.length === 0) return { configured: true, sent: 0 };

    // Atomic idempotency claim prevents duplicate WhatsApp dispatches with `send-sos-whatsapp`.
    const waClaim = await admin
      .from("sos_events")
      .update({ whatsapp_dispatched_at: new Date().toISOString() })
      .eq("id", sosId)
      .is("whatsapp_dispatched_at", null)
      .select("id");
    if (waClaim.error || !waClaim.data || waClaim.data.length === 0) {
      return { configured: true, sent: 0 };
    }

    const endpoint =
      `https://graph.facebook.com/v21.0/${phoneNumberId}/messages`;
    const settled = await Promise.allSettled(
      phones.map(async (phone) => {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 4000);
        try {
          const waBody = templateName
            ? {
                messaging_product: "whatsapp",
                to: phone.replace(/^\+/, ""),
                type: "template",
                template: {
                  name: templateName,
                  language: { code: "id" },
                  components: [
                    {
                      type: "body",
                      parameters: [{ type: "text", text: message.slice(0, 900) }],
                    },
                  ],
                },
              }
            : {
                messaging_product: "whatsapp",
                to: phone.replace(/^\+/, ""),
                type: "text",
                text: { preview_url: false, body: message },
              };
          const res = await fetch(endpoint, {
            method: "POST",
            headers: {
              Authorization: `Bearer ${accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify(waBody),
            signal: controller.signal,
          });
          return res.ok;
        } finally {
          clearTimeout(timer);
        }
      }),
    );
    const sent = settled.filter(
      (r) => r.status === "fulfilled" && r.value === true,
    ).length;
    if (sent === 0) {
      await admin
        .from("sos_events")
        .update({ whatsapp_dispatched_at: null })
        .eq("id", sosId);
    }
    return { configured: true, sent };
  } catch {
    return { configured: true, sent: 0 };
  }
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

  const auth = await verifyRequestAuth(req, supabaseUrl, anonKey);
  if (!auth) {
    return json({ error: "unauthorized" }, 401);
  }

  let payload: WebhookPayload;
  try {
    payload = await req.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  const table = String(payload.table ?? "").trim();
  const eventType = String(payload.type ?? "INSERT").toUpperCase();
  const rawRecord = payload.record;
  const oldRecord = payload.old_record ?? null;
  if (!rawRecord) {
    return json({ error: "missing_record" }, 400);
  }

  if (auth.mode === "user_jwt" && table !== "sos_events") {
    return json({ error: "forbidden_table" }, 403);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);
  const errors: string[] = [];

  let record: Record<string, unknown> = rawRecord;
  let claimedSosId: string | null = null;
  let nearbyCandidatesCount = 0;
  let emergencyContactsCount = 0;
  let sosSenderNameForWhatsapp = "Pendaki";

  if (table === "sos_events" && auth.mode === "user_jwt") {
    const sosId = String(rawRecord.id ?? "").trim();
    if (!UUID_RE.test(sosId)) {
      return json({ error: "invalid_sos_id" }, 400);
    }
    const { data: dbRow, error: dbErr } = await admin
      .from("sos_events")
      .select("*")
      .eq("id", sosId)
      .maybeSingle();
    if (dbErr || !dbRow) {
      return json({ error: "sos_not_found" }, 404);
    }
    const dbAuthor = String(
      (dbRow as Record<string, unknown>).author_id ?? "",
    ).trim();
    if (!dbAuthor || dbAuthor !== auth.callerUserId) {
      return json({ error: "forbidden_author_mismatch" }, 403);
    }
    if ((dbRow as Record<string, unknown>).status !== "active") {
      return json({ ok: true, dispatched: false, skipped: "sos_not_active" });
    }
    const receivedMs = Date.parse(
      String(
        (dbRow as Record<string, unknown>).received_at ??
          (dbRow as Record<string, unknown>).created_at ??
          "",
      ),
    );
    if (!Number.isFinite(receivedMs) || Date.now() - receivedMs > 15 * 60 * 1000) {
      return json({ ok: true, dispatched: false, skipped: "sos_expired" });
    }
    const cleanDbRow: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(dbRow as Record<string, unknown>)) {
      if (v !== null && v !== undefined) {
        cleanDbRow[k] = v;
      }
    }
    record = cleanDbRow;
  }

  const dispatches: FcmDispatch[] = [];
  const inboxRows: InboxInsertRow[] = [];

  if (table === "community_messages") {
    const isSoftDelete =
      eventType === "UPDATE" &&
      record.is_deleted === true &&
      oldRecord?.is_deleted !== true;
    if (!isSoftDelete && (eventType !== "INSERT" || record.is_deleted === true)) {
      return json({ skipped: "community_message_not_new_active_insert" });
    }
    const communityId = String(record.community_id ?? "").trim();
    const senderId = String(record.sender_id ?? "").trim();
    const messageId = String(record.id ?? "").trim();
    if (!communityId) return json({ skipped: "missing_community_id" });

    const [{ data: commRow }, { data: members }, senderProf] =
      await Promise.all([
        admin
          .from("communities")
          .select("name, avatar_url")
          .eq("id", communityId)
          .maybeSingle(),
        admin
          .from("community_members")
          .select("user_id")
          .eq("community_id", communityId),
        fetchSenderProfile(
          admin,
          senderId,
          String(record.sender_name ?? "Pendaki").trim() || "Pendaki",
        ),
      ]);

    const memberIds = (members ?? [])
      .map((m: { user_id?: string }) => String(m.user_id ?? ""))
      .filter((uid: string) => uid.length > 0 && uid !== senderId);
    const commName = String(commRow?.name ?? "Komunitas Hiqeo");
    const commAvatarUrl = String(commRow?.avatar_url ?? "").trim();

    const mutes = await fetchRoomMutes(admin, communityId);

    if (isSoftDelete) {
      if (messageId) {
        try {
          await admin
            .from("user_notifications")
            .update({ body: "Pesan telah dihapus" })
            .eq("room_type", "community")
            .eq("room_id", communityId)
            .eq("message_id", messageId);
        } catch {
          // Best-effort inbox text alignment.
        }
      }

      const activeMemberIds = memberIds.filter((uid) => !isUserMuted(mutes, uid));
      if (activeMemberIds.length > 0 && messageId) {
        dispatches.push({
          userIds: activeMemberIds,
          title: commName,
          body: "Pesan telah dihapus",
          channelId: "hiqeo_community_messages",
          urgent: false,
          silent: true,
          category: "general",
          data: stringifyData({
            type: "community_message_deleted",
            target_id: communityId,
            community_id: communityId,
            room_type: "community",
            room_id: communityId,
            room_name: commName,
            room_avatar_url: commAvatarUrl,
            sender_id: senderId,
            message_id: messageId,
            replacement_text: "Pesan telah dihapus",
          }),
        });
      }
    } else {
      const memberSet = new Set(memberIds);

      const mentionedSet = new Set(
        parseUuidArray(record.mentioned_user_ids)
          .slice(0, 20)
          .filter((uid) => memberSet.has(uid)),
      );
      const mentionRecipients = Array.from(mentionedSet);
      const regularRecipients = memberIds.filter((uid) => !mentionedSet.has(uid));

      const msgType = String(record.message_type ?? "text");
      const content = String(record.content ?? "").trim();
      const snippet =
        msgType === "image"
          ? "Foto baru"
          : msgType === "video"
          ? "Video baru"
          : content.length > 80
          ? `${content.slice(0, 77)}...`
          : content || "Pesan baru";

      if (mentionRecipients.length > 0) {
        const mentionTitle = `${senderProf.name} menyebutmu di ${commName}`;
        const mentionBody = snippet;
        const mentionData = stringifyData({
          type: "community_mention",
          target_id: communityId,
          community_id: communityId,
          room_type: "community",
          room_id: communityId,
          room_name: commName,
          room_avatar_url: commAvatarUrl,
          sender_id: senderId,
          sender_name: senderProf.name,
          sender_avatar_url: senderProf.avatarUrl,
          message_text: snippet,
          message_id: messageId,
          sent_at: String(record.created_at ?? ""),
        });

        for (const uid of mentionRecipients) {
          inboxRows.push({
            user_id: uid,
            type: "community_mention",
            title: mentionTitle,
            body: mentionBody,
            actor_id: UUID_RE.test(senderId) ? senderId : null,
            target_id: communityId,
            room_type: "community",
            room_id: communityId,
            message_id: messageId || null,
            data: mentionData,
          });
        }

        const mentionPushIds = mentionRecipients.filter(
          (uid) => !isUserMuted(mutes, uid),
        );
        if (mentionPushIds.length > 0) {
          dispatches.push({
            userIds: mentionPushIds,
            title: mentionTitle,
            body: mentionBody,
            channelId: "hiqeo_mentions",
            urgent: false,
            category: "general",
            data: mentionData,
          });
        }
      }

      const regularPushIds = regularRecipients.filter(
        (uid) => !isUserMuted(mutes, uid),
      );
      if (regularPushIds.length > 0) {
        dispatches.push({
          userIds: [],
          topic: `community_${communityId}`,
          title: commName,
          body: `${senderProf.name}: ${snippet}`,
          channelId: "hiqeo_community_messages",
          urgent: false,
          category: "general",
          data: stringifyData({
            type: "community_chat",
            target_id: communityId,
            community_id: communityId,
            room_type: "community",
            room_id: communityId,
            room_name: commName,
            room_avatar_url: commAvatarUrl,
            sender_id: senderId,
            sender_name: senderProf.name,
            sender_avatar_url: senderProf.avatarUrl,
            message_text: snippet,
            message_id: messageId,
            sent_at: String(record.created_at ?? ""),
          }),
        });
      }
    }
  } else if (table === "friendships") {
    if (record.status !== "pending") {
      return json({ skipped: "friendship_not_pending" });
    }
    const requesterId = String(record.requester_id ?? "").trim();
    const addresseeId = String(record.addressee_id ?? "").trim();
    const friendshipId = String(record.id ?? "").trim();
    if (!addresseeId) return json({ skipped: "missing_addressee" });

    const reqProf = await fetchSenderProfile(admin, requesterId, "Pendaki");
    const title = "Permintaan Pertemanan";
    const body = `${reqProf.name} ingin berteman denganmu.`;
    const payloadData = stringifyData({
      type: "friend_request",
      target_id: friendshipId || requesterId,
      friendship_id: friendshipId,
      requester_id: requesterId,
      sender_id: requesterId,
      sender_name: reqProf.name,
      sender_avatar_url: reqProf.avatarUrl,
      message_id: friendshipId,
    });

    inboxRows.push({
      user_id: addresseeId,
      type: "friend_request",
      title,
      body,
      actor_id: UUID_RE.test(requesterId) ? requesterId : null,
      target_id: friendshipId || requesterId,
      message_id: friendshipId || null,
      data: payloadData,
    });

    dispatches.push({
      userIds: [addresseeId],
      title,
      body,
      channelId: "hiqeo_social_prep",
      urgent: false,
      category: "general",
      data: payloadData,
    });
  } else if (table === "sos_events") {
    if (record.status && record.status !== "active") {
      return json({ skipped: "sos_not_active" });
    }
    if (
      auth.mode === "webhook" &&
      eventType === "UPDATE" &&
      oldRecord?.status === "active"
    ) {
      return json({ skipped: "sos_already_active" });
    }

    const sosId = String(record.id ?? "").trim();
    if (UUID_RE.test(sosId)) {
      const claimRes = await admin
        .from("sos_events")
        .update({ push_dispatched_at: new Date().toISOString() })
        .eq("id", sosId)
        .is("push_dispatched_at", null)
        .select("id");
      if (claimRes.error) {
        return json({ error: "sos_claim_failed" }, 500);
      }
      if (!claimRes.data || claimRes.data.length === 0) {
        if (auth.mode === "user_jwt") {
          return json({
            ok: true,
            dispatched: false,
            skipped: "sos_already_dispatched",
          });
        }
        return json({
          skipped: "sos_already_dispatched",
          sent: 0,
          sent_nearby_count: 0,
          sent_emergency_count: 0,
          errors: [],
        });
      }
      claimedSosId = sosId;
    }

    const releaseSosClaim = async () => {
      if (claimedSosId) {
        await admin
          .from("sos_events")
          .update({ push_dispatched_at: null })
          .eq("id", claimedSosId);
      }
    };

    try {
      const authorId = String(record.author_id ?? record.user_id ?? "").trim();
      const rawMode = String(record.sos_mode ?? "").trim().toLowerCase();
      const sosMode = rawMode === "solo_hike" ? "solo_hike" : "nearby";
      const mountainName = String(record.mountain_name ?? "").trim();
      const areaLabel = String(record.area_label ?? "").trim();
      const latNum = record.lat != null ? Number(record.lat) : NaN;
      const lonNum = record.lon != null ? Number(record.lon) : NaN;
      const lat = Number.isFinite(latNum) ? latNum.toFixed(5) : "";
      const lon = Number.isFinite(lonNum) ? lonNum.toFixed(5) : "";
      const alt =
        record.altitude_m != null && Number.isFinite(Number(record.altitude_m))
          ? `${Math.round(Number(record.altitude_m))} mdpl`
          : "";
      const batteryPctNum =
        record.battery_pct != null && Number.isFinite(Number(record.battery_pct))
          ? Math.round(Number(record.battery_pct))
          : null;
      const bat = batteryPctNum != null ? `Baterai ${batteryPctNum}%` : "";

      const rawHhmm = String(record.local_time_hhmm ?? "").trim();
      let timeHhMm = /^\d{2}:\d{2}$/.test(rawHhmm) ? rawHhmm : "";
      if (!timeHhMm) {
        const parsedAt = new Date(
          String(record.created_at ?? new Date().toISOString()),
        );
        const validMs = Number.isFinite(parsedAt.getTime())
          ? parsedAt.getTime()
          : Date.now();
        const wib = new Date(validMs + 7 * 60 * 60 * 1000);
        timeHhMm =
          `${String(wib.getUTCHours()).padStart(2, "0")}:${
            String(wib.getUTCMinutes()).padStart(2, "0")
          }`;
      }

      const formatDistId = (meters: number): string => {
        if (!Number.isFinite(meters) || meters < 0) return "dekat sini";
        if (meters < 1000) return `${Math.round(meters)} m`;
        return `${(meters / 1000).toFixed(1).replace(".", ",")} km`;
      };

      const hasValidSenderCoords =
        Number.isFinite(latNum) &&
        Number.isFinite(lonNum) &&
        latNum >= -90 &&
        latNum <= 90 &&
        lonNum >= -180 &&
        lonNum <= 180 &&
        !(Math.abs(latNum) < 0.0001 && Math.abs(lonNum) < 0.0001);

      const nearbyPromise = hasValidSenderCoords
        ? admin.rpc("find_nearby_sos_recipients", {
            p_author_id: UUID_RE.test(authorId) ? authorId : null,
            p_lat: latNum,
            p_lon: lonNum,
            p_radius_m: MAX_NEARBY_SOS_RADIUS_M,
            p_max_age_hours: MAX_NEARBY_SOS_AGE_HOURS,
          })
        : Promise.resolve({ data: [], error: null });

      const contactsPromise = UUID_RE.test(authorId)
        ? admin
            .from("emergency_contacts")
            .select("contact_user_id")
            .eq("user_id", authorId)
            .eq("contact_kind", "hiqeo_account")
            .eq("consent_status", "granted")
        : Promise.resolve({ data: [], error: null });

      const [senderProf, nearbyRes, contactsRes] = await Promise.all([
        fetchSenderProfile(admin, authorId, "Pendaki"),
        nearbyPromise,
        contactsPromise,
      ]);
      sosSenderNameForWhatsapp = senderProf.name;

      const nearbyMap = new Map<string, number>();
      if (nearbyRes.error) {
        const msg = `find_nearby_sos_recipients_error: ${nearbyRes.error.message}`;
        console.error("[send-push-notif]", msg);
        errors.push(msg);
      } else if (Array.isArray(nearbyRes.data)) {
        for (const row of nearbyRes.data as Array<{
          user_id?: string;
          distance_m?: number | string | null;
        }>) {
          const uid = String(row.user_id ?? "").trim();
          if (!uid || uid === authorId) continue;
          if (row.distance_m == null || row.distance_m === "") continue;
          const distM = Number(row.distance_m);
          // Hard-lock proximity SOS strictly inside 5,000 m in Edge Function as well.
          if (!Number.isFinite(distM) || distM < 0 || distM > MAX_NEARBY_SOS_RADIUS_M) {
            continue;
          }
          if (!nearbyMap.has(uid) || distM < (nearbyMap.get(uid) ?? Infinity)) {
            nearbyMap.set(uid, distM);
          }
        }
      }
      nearbyCandidatesCount = nearbyMap.size;

      const emergencySet = new Set<string>();
      if (contactsRes.error) {
        const msg = `emergency_contacts_query_error: ${contactsRes.error.message}`;
        console.error("[send-push-notif]", msg);
        errors.push(msg);
      } else {
        for (const c of contactsRes.data ?? []) {
          const uid = String(
            (c as { contact_user_id?: string }).contact_user_id ?? "",
          ).trim();
          if (uid && uid !== authorId) emergencySet.add(uid);
        }
      }
      emergencyContactsCount = emergencySet.size;

      const coordText = lat && lon ? `${lat}, ${lon}` : "";
      const areaText = areaLabel || mountainName;
      const locationPoint =
        areaText && coordText
          ? `${areaText} (${coordText})`
          : coordText || areaText || "lokasi saat ini";
      const batteryLabel =
        batteryPctNum != null ? `${batteryPctNum}%` : "tidak diketahui";

      // (a) Dispatches for registered Hiqeo Emergency Contacts
      if (emergencySet.size > 0) {
        const title = "DARURAT SOS HIQEO";
        const metaParts = [mountainName, coordText, alt, bat].filter(
          (s) => s.length > 0,
        );
        const baseBody =
          metaParts.length > 0
            ? `${senderProf.name} mengirim sinyal SOS (${metaParts.join(" · ")})`
            : `${senderProf.name} membutuhkan bantuan darurat sekarang!`;

        for (const uid of emergencySet) {
          const rawDistM = nearbyMap.get(uid);
          const hasDist =
            rawDistM !== undefined &&
            Number.isFinite(rawDistM) &&
            rawDistM >= 0 &&
            rawDistM <= MAX_NEARBY_SOS_RADIUS_M;
          const distanceLabel = hasDist ? formatDistId(rawDistM!) : "";
          const payloadData = stringifyData({
            type: "sos",
            sos_channel: "emergency_contact",
            sos_mode: sosMode,
            target_id: sosId,
            sos_id: sosId,
            sender_id: authorId,
            sender_name: senderProf.name,
            sender_avatar_url: senderProf.avatarUrl,
            message_id: sosId,
            mountain_name: mountainName,
            area_label: areaText,
            lat,
            lon,
            altitude_m:
              record.altitude_m != null ? String(record.altitude_m) : "",
            battery_pct: batteryPctNum != null ? String(batteryPctNum) : "",
            distance_m: hasDist ? String(Math.round(rawDistM!)) : "",
            distance_label: distanceLabel,
            sos_time_hhmm: timeHhMm,
            sent_at: String(record.created_at ?? ""),
          });

          inboxRows.push({
            user_id: uid,
            type: "sos",
            title,
            body: baseBody,
            actor_id: UUID_RE.test(authorId) ? authorId : null,
            target_id: sosId || null,
            room_type: null,
            room_id: null,
            message_id: sosId || null,
            data: payloadData,
          });

          dispatches.push({
            userIds: [uid],
            title,
            body: baseBody,
            channelId: "hiqeo_sos_urgent",
            urgent: true,
            category: "emergency",
            data: payloadData,
          });
        }
      }

      // (b) Dispatches for nearby users within 5 km (excluding users already handled as Emergency Contacts)
      const nearbyOnlyEntries = Array.from(nearbyMap.entries()).filter(
        ([uid, distM]) =>
          !emergencySet.has(uid) &&
          Number.isFinite(distM) &&
          distM >= 0 &&
          distM <= MAX_NEARBY_SOS_RADIUS_M,
      );
      if (nearbyOnlyEntries.length > 0) {
        const title = "DARURAT SOS TERDEKAT";
        for (const [uid, distM] of nearbyOnlyEntries) {
          const distanceLabel = formatDistId(distM);
          const body =
            `Seseorang dalam jarak ${distanceLabel} mengirimkan SOS pada titik lokasi ${locationPoint} pukul ${timeHhMm} dengan sisa baterai ${batteryLabel}. Ayo kita periksa keadaannya.`;
          const nearbyData = stringifyData({
            type: "sos_nearby",
            sos_channel: "nearby_5km",
            max_radius_m: String(MAX_NEARBY_SOS_RADIUS_M),
            sos_mode: sosMode,
            target_id: sosId,
            sos_id: sosId,
            sender_id: authorId,
            sender_name: senderProf.name,
            sender_avatar_url: senderProf.avatarUrl,
            message_id: sosId,
            mountain_name: mountainName,
            area_label: areaText,
            lat,
            lon,
            altitude_m:
              record.altitude_m != null ? String(record.altitude_m) : "",
            battery_pct: batteryPctNum != null ? String(batteryPctNum) : "",
            distance_m: Number.isFinite(distM) ? String(Math.round(distM)) : "",
            distance_label: distanceLabel,
            sos_time_hhmm: timeHhMm,
            sent_at: String(record.created_at ?? ""),
          });

          inboxRows.push({
            user_id: uid,
            type: "sos_nearby",
            title,
            body,
            actor_id: UUID_RE.test(authorId) ? authorId : null,
            target_id: sosId || null,
            room_type: null,
            room_id: null,
            message_id: sosId || null,
            data: nearbyData,
          });
          dispatches.push({
            userIds: [uid],
            title,
            body,
            channelId: "hiqeo_sos_urgent",
            urgent: true,
            category: "nearby",
            data: nearbyData,
          });
        }
      }
    } catch (e) {
      await releaseSosClaim();
      const msg = `sos_prepare_error: ${String(e)}`;
      console.error("[send-push-notif]", msg);
      if (auth.mode === "user_jwt") {
        return json({ ok: false, error: "sos_prepare_error" }, 500);
      }
      return json({
        error: msg,
        sent: 0,
        sent_nearby_count: 0,
        sent_emergency_count: 0,
        errors: [msg],
      }, 500);
    }
  } else if (table === "emergency_contacts") {
    if (
      record.contact_kind !== "hiqeo_account" ||
      record.consent_status !== "pending"
    ) {
      return json({ skipped: "not_pending_hiqeo_request" });
    }
    const requesterId = String(record.user_id ?? "").trim();
    const targetId = String(record.contact_user_id ?? "").trim();
    const reqId = String(record.id ?? "").trim();
    if (!targetId) return json({ skipped: "missing_target" });

    const reqProf = await fetchSenderProfile(admin, requesterId, "Pengguna Hiqeo");
    const senderLabel = reqProf.username ? `@${reqProf.username}` : reqProf.name;
    const title = "Permintaan Kontak Darurat";
    const body = `${senderLabel} ingin menambahkanmu sebagai kontak darurat SOS.`;
    const payloadData = stringifyData({
      type: "emergency_contact_request",
      target_id: reqId,
      requester_id: requesterId,
      sender_id: requesterId,
      sender_name: reqProf.name,
      sender_avatar_url: reqProf.avatarUrl,
      message_id: reqId,
    });

    inboxRows.push({
      user_id: targetId,
      type: "emergency_contact_request",
      title,
      body,
      actor_id: UUID_RE.test(requesterId) ? requesterId : null,
      target_id: reqId || null,
      message_id: reqId || null,
      data: payloadData,
    });

    dispatches.push({
      userIds: [targetId],
      title,
      body,
      channelId: "hiqeo_social_prep",
      urgent: false,
      category: "general",
      data: payloadData,
    });
  } else {
    return json({ skipped: `unhandled_table_${table}` });
  }

  const inboxRecorded = await insertInboxNotifications(admin, inboxRows, errors);

  if (dispatches.length === 0) {
    console.info("[send-push-notif] no_push_recipients", {
      table,
      nearbyCandidatesCount,
      emergencyContactsCount,
      inboxRecorded,
    });
    if (auth.mode === "user_jwt") {
      return json({
        ok: true,
        dispatched: false,
        reason: "no_push_recipients",
      });
    }
    return json({
      sent: 0,
      total: 0,
      sent_nearby_count: 0,
      sent_emergency_count: 0,
      nearby_candidates_count: nearbyCandidatesCount,
      emergency_contacts_count: emergencyContactsCount,
      inboxRecorded,
      reason: "no_push_recipients",
      errors,
    });
  }

  const sa = loadServiceAccount();
  if (!sa) {
    if (claimedSosId) {
      await admin
        .from("sos_events")
        .update({ push_dispatched_at: null })
        .eq("id", claimedSosId);
    }
    errors.push("fcm_service_account_missing");
    if (auth.mode === "user_jwt") {
      return json({
        ok: true,
        dispatched: false,
        skipped: "fcm_not_configured",
      });
    }
    return json({
      skipped: "fcm_not_configured",
      sent: 0,
      sent_nearby_count: 0,
      sent_emergency_count: 0,
      nearby_candidates_count: nearbyCandidatesCount,
      emergency_contacts_count: emergencyContactsCount,
      inboxRecorded,
      dispatches: dispatches.length,
      errors,
    });
  }

  const fcmPromise = sendFcmDispatches(admin, sa, dispatches, errors);
  const sosRecordId = String(record.id ?? "").trim();
  const sosAuthorId = String(record.author_id ?? record.user_id ?? "").trim();
  const waPromise =
    table === "sos_events" &&
    (!record.status || record.status === "active") &&
    UUID_RE.test(sosRecordId) &&
    UUID_RE.test(sosAuthorId)
      ? dispatchSosWhatsAppHook(
          admin,
          sosRecordId,
          sosAuthorId,
          buildServerSosWhatsappBody(sosSenderNameForWhatsapp, record),
        )
      : Promise.resolve({ configured: false, sent: 0 });

  const [fcmResult, whatsappResult] = await Promise.all([fcmPromise, waPromise]);
  console.info("[send-push-notif] dispatched", {
    table,
    mode: auth.mode,
    sent: fcmResult.sent,
    total: fcmResult.total,
    sentNearbyCount: fcmResult.sentNearbyCount,
    sentEmergencyCount: fcmResult.sentEmergencyCount,
    nearbyCandidatesCount,
    emergencyContactsCount,
    whatsappSent: whatsappResult.sent,
  });

  if (auth.mode === "user_jwt") {
    return json({
      ok: true,
      dispatched: fcmResult.sent > 0 || whatsappResult.sent > 0,
    });
  }

  return json({
    sent: fcmResult.sent,
    total: fcmResult.total,
    sent_nearby_count: fcmResult.sentNearbyCount,
    sent_emergency_count: fcmResult.sentEmergencyCount,
    nearby_candidates_count: nearbyCandidatesCount,
    emergency_contacts_count: emergencyContactsCount,
    cleanedStaleTokens: fcmResult.cleanedStaleTokens,
    inboxRecorded,
    whatsapp: whatsappResult,
    errors,
  });
});
