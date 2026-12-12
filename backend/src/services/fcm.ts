import { SignJWT, importPKCS8 } from 'jose';
import type { AppEnv } from '../config/env.js';
import type { DbQueryable } from '../db/pool.js';

export interface FcmMessageInput {
  token?: string;
  topic?: string;
  title: string;
  body: string;
  channelId: string;
  priority?: 'high' | 'normal';
  data?: Record<string, string>;
  silentDataOnly?: boolean;
  /** Default true so Android renders a single deduplicated MessagingStyle/local card. */
  androidDataOnly?: boolean;
}

let cachedAccessToken: { token: string; expiresAtMs: number } | null = null;

async function getFcmAccessToken(env: AppEnv): Promise<string | null> {
  if (!env.FCM_PROJECT_ID || !env.FCM_CLIENT_EMAIL || !env.FCM_PRIVATE_KEY) {
    return null;
  }
  const now = Date.now();
  if (cachedAccessToken && cachedAccessToken.expiresAtMs - 60_000 > now) {
    return cachedAccessToken.token;
  }

  const key = await importPKCS8(env.FCM_PRIVATE_KEY, 'RS256');
  const assertion = await new SignJWT({
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
  })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(env.FCM_CLIENT_EMAIL)
    .setSubject(env.FCM_CLIENT_EMAIL)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(key);

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }).toString(),
  });

  if (!res.ok) {
    throw new Error(`FCM_OAUTH_FAILED_${res.status}`);
  }
  const json = (await res.json()) as { access_token?: string; expires_in?: number };
  if (!json.access_token) {
    throw new Error('FCM_OAUTH_EMPTY_TOKEN');
  }
  cachedAccessToken = {
    token: json.access_token,
    expiresAtMs: now + (json.expires_in ?? 3600) * 1000,
  };
  return cachedAccessToken.token;
}

export async function sendFcmMessage(
  db: DbQueryable,
  env: AppEnv,
  msg: FcmMessageInput,
): Promise<boolean> {
  const oauthToken = await getFcmAccessToken(env);
  if (!oauthToken) return false;

  const useAndroidDataOnly = msg.silentDataOnly || msg.androidDataOnly !== false;
  const mergedData: Record<string, string> = {
    ...(msg.data ?? {}),
    ...(msg.silentDataOnly
      ? {}
      : {
          title: msg.title,
          body: msg.body,
          channel_id: msg.channelId,
        }),
  };

  const rawCollapseId =
    msg.data?.message_id?.trim() || msg.data?.sos_id?.trim() || '';
  const collapseId = rawCollapseId ? rawCollapseId.slice(0, 64) : undefined;
  const threadId = msg.data?.community_id
    ? `community:${msg.data.community_id}`
    : msg.channelId === 'hiqeo_sos_urgent'
      ? 'hiqeo_sos'
      : undefined;

  // Omit Android notification block when androidDataOnly=true so FirebaseMessagingService
  // does not post a duplicate OS notification alongside flutter_local_notifications.
  const messagePayload: Record<string, unknown> = {
    ...(msg.token ? { token: msg.token } : { topic: msg.topic }),
    data: mergedData,
    android: {
      priority: msg.priority === 'high' ? 'HIGH' : 'NORMAL',
      ...(useAndroidDataOnly
        ? {}
        : {
            notification: {
              channel_id: msg.channelId,
              title: msg.title,
              body: msg.body,
            },
          }),
    },
    apns: {
      headers: {
        // APNs requires priority 5 for background push types.
        'apns-priority': msg.silentDataOnly ? '5' : msg.priority === 'high' ? '10' : '5',
        'apns-push-type': msg.silentDataOnly ? 'background' : 'alert',
        ...(collapseId ? { 'apns-collapse-id': collapseId } : {}),
      },
      payload: {
        aps: msg.silentDataOnly
          ? { 'content-available': 1 }
          : {
              alert: { title: msg.title, body: msg.body },
              sound: 'default',
              'mutable-content': 1,
              ...(threadId ? { 'thread-id': threadId } : {}),
              ...(msg.channelId === 'hiqeo_sos_urgent'
                ? { 'interruption-level': 'time-sensitive' }
                : {}),
            },
      },
    },
  };

  const url = `https://fcm.googleapis.com/v1/projects/${env.FCM_PROJECT_ID}/messages:send`;
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${oauthToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ message: messagePayload }),
  });

  if (res.ok) return true;

  const text = await res.text();
  if (
    msg.token &&
    (text.includes('UNREGISTERED') || text.includes('INVALID_ARGUMENT'))
  ) {
    await db.query(`DELETE FROM public.user_fcm_tokens WHERE token = $1`, [msg.token]);
    await db.query(
      `UPDATE public.profiles SET fcm_token = NULL WHERE fcm_token = $1`,
      [msg.token],
    );
    await db.query(
      `DELETE FROM public.anonymous_device_registrations WHERE fcm_token = $1`,
      [msg.token],
    );
  } else {
    console.error('[fcm] send error:', res.status, text.slice(0, 300));
  }
  return false;
}

export async function loadUserTokens(
  db: DbQueryable,
  userIds: string[],
): Promise<Array<{ userId: string; token: string }>> {
  if (userIds.length === 0) return [];
  const res = await db.query<{ user_id: string; token: string }>(
    `SELECT DISTINCT user_id, token
     FROM (
       SELECT user_id, token FROM public.user_fcm_tokens WHERE user_id = ANY($1::uuid[])
       UNION ALL
       SELECT id AS user_id, fcm_token AS token FROM public.profiles
       WHERE id = ANY($1::uuid[]) AND fcm_token IS NOT NULL AND fcm_token <> ''
     ) t`,
    [userIds],
  );
  return res.rows.map((r) => ({ userId: r.user_id, token: r.token }));
}
