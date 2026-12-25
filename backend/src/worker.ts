import { loadEnv, type AppEnv } from './config/env.js';
import { createPool, type DbPoolLike } from './db/pool.js';
import { createRedis, JOB_QUEUE_KEY, type RedisLike, type WorkerJob } from './redis/client.js';
import { sendModerationWebhook } from './services/email.js';
import { loadUserTokens, sendFcmMessage } from './services/fcm.js';
import { createR2Service, type R2Service } from './services/r2.js';
import { dispatchSosWhatsApp } from './services/whatsapp.js';
import { blockedBy } from './utils/visibility.js';

async function handleCommunityMessageFcm(
  db: DbPoolLike,
  env: AppEnv,
  job: Extract<WorkerJob, { type: 'fcm_community_message' }>,
): Promise<void> {
  const preview =
    job.messageType === 'image'
      ? 'Mengirim foto'
      : job.messageType === 'video'
        ? 'Mengirim video'
        : (job.content ?? '').slice(0, 140);
  const messageText = preview || 'Pesan baru';

  // Exclude every FCM token owned by the sender so they never receive their own message push.
  const senderTokens = await loadUserTokens(db, [job.senderId]);
  const excludedTokens = new Set<string>(senderTokens.map((t) => t.token));
  const dispatchedTokens = new Set<string>();

  const eligibleRes = await db.query<{ user_id: string }>(
    `SELECT cm.user_id
     FROM public.community_members cm
     WHERE cm.community_id = $1
       AND cm.user_id <> $2
       AND NOT EXISTS (
         SELECT 1
         FROM public.chat_notification_mutes m
         WHERE m.user_id = cm.user_id
           AND m.room_type = 'community'
           AND m.room_id = $1
           AND m.is_muted = true
           AND (m.muted_until IS NULL OR m.muted_until > now())
       )
       AND NOT ${blockedBy('cm.user_id', '$2')}`,
    [job.communityId, job.senderId],
  );
  const eligibleUserIds = eligibleRes.rows
    .map((r) => r.user_id)
    .filter((id) => id && id !== job.senderId);
  if (eligibleUserIds.length === 0) return;

  const eligibleSet = new Set(eligibleUserIds);
  const mentionUserIds = Array.from(
    new Set(job.mentionedUserIds.filter((id) => id !== job.senderId && eligibleSet.has(id))),
  );
  const mentionSet = new Set(mentionUserIds);
  const regularUserIds = eligibleUserIds.filter((id) => !mentionSet.has(id));

  const sharedData = {
    community_id: job.communityId,
    room_id: job.communityId,
    room_name: job.communityName,
    message_id: job.messageId,
    sender_id: job.senderId,
    sender_name: job.senderName,
    message_text: messageText,
    route: '/grup',
  };

  if (mentionUserIds.length > 0) {
    const mentionTokens = await loadUserTokens(db, mentionUserIds);
    for (const entry of mentionTokens) {
      if (entry.userId === job.senderId) continue;
      if (excludedTokens.has(entry.token) || dispatchedTokens.has(entry.token)) continue;
      dispatchedTokens.add(entry.token);
      await sendFcmMessage(db, env, {
        token: entry.token,
        title: `${job.senderName} menyebut Anda di ${job.communityName}`,
        body: preview || 'Lihat pesan komunitas',
        channelId: 'hiqeo_mentions',
        priority: 'high',
        data: {
          type: 'community_mention',
          ...sharedData,
        },
      });
    }
  }

  if (regularUserIds.length > 0) {
    const regularTokens = await loadUserTokens(db, regularUserIds);
    for (const entry of regularTokens) {
      if (entry.userId === job.senderId) continue;
      if (excludedTokens.has(entry.token) || dispatchedTokens.has(entry.token)) continue;
      dispatchedTokens.add(entry.token);
      await sendFcmMessage(db, env, {
        token: entry.token,
        title: `${job.communityName} - ${job.senderName}`,
        body: `${job.senderName}: ${messageText}`,
        channelId: 'hiqeo_community_messages',
        priority: 'high',
        data: {
          type: 'community_chat',
          ...sharedData,
        },
      });
    }
  }
}

async function handleSosFcm(
  db: DbPoolLike,
  env: AppEnv,
  job: Extract<WorkerJob, { type: 'fcm_sos' }>,
): Promise<void> {
  const claimed = await db.query<{ id: string }>(
    `UPDATE public.sos_events
     SET push_dispatched_at = now()
     WHERE id = $1 AND push_dispatched_at IS NULL AND status = 'active'
     RETURNING id`,
    [job.sosId],
  );
  if (!claimed.rows[0]) return;

  const place = job.mountainName || job.areaLabel || `${job.lat.toFixed(4)}, ${job.lon.toFixed(4)}`;

  const sharedFields: Record<string, string> = {
    sosId: job.sosId,
    sos_id: job.sosId,
    sender_id: job.authorId,
    sender_name: job.authorName,
    sos_mode: job.sosMode,
    lat: String(job.lat),
    lon: String(job.lon),
    mountainName: job.mountainName ?? '',
    mountain_name: job.mountainName ?? '',
    area_label: job.areaLabel ?? '',
    ...(job.batteryPct != null ? { battery_pct: String(job.batteryPct) } : {}),
    ...(job.localTimeHhmm ? { sos_time_hhmm: job.localTimeHhmm } : {}),
  };

  // Deduplicate by fcm_token across sender exclusion, emergency contacts, logged-in nearby, and anonymous nearby.
  const authorTokens = await loadUserTokens(db, [job.authorId]);
  const dispatchedTokens = new Set<string>(authorTokens.map((t) => t.token));

  if (job.emergencyContactUserIds.length > 0) {
    const tokens = await loadUserTokens(db, job.emergencyContactUserIds);
    for (const entry of tokens) {
      if (entry.userId === job.authorId || dispatchedTokens.has(entry.token)) continue;
      dispatchedTokens.add(entry.token);
      const ok = await sendFcmMessage(db, env, {
        token: entry.token,
        title: `DARURAT SOS: ${job.authorName}`,
        body: `${job.authorName} membutuhkan pertolongan di ${place}.`,
        channelId: 'hiqeo_sos_urgent',
        priority: 'high',
        data: {
          type: 'sos',
          ...sharedFields,
        },
      });
      await db.query(
        `INSERT INTO public.sos_dispatch_log (sos_id, target_kind, target_ref, channel, status)
         VALUES ($1, 'emergency_contact', $2, 'fcm', $3)`,
        [job.sosId, entry.userId, ok ? 'sent' : 'failed'],
      );
    }
  }

  const nearbyDistanceByUid = new Map<string, number>();
  for (const r of job.nearbyRecipients ?? []) {
    nearbyDistanceByUid.set(r.userId, r.distanceM);
  }
  const nearbyOnly = job.nearbyUserIds.filter(
    (uid) => uid !== job.authorId && !job.emergencyContactUserIds.includes(uid),
  );
  if (nearbyOnly.length > 0) {
    const tokens = await loadUserTokens(db, nearbyOnly);
    for (const entry of tokens) {
      if (entry.userId === job.authorId || dispatchedTokens.has(entry.token)) continue;
      dispatchedTokens.add(entry.token);
      const distM = nearbyDistanceByUid.get(entry.userId);
      const ok = await sendFcmMessage(db, env, {
        token: entry.token,
        title: `SOS Pendaki Sekitar (<= 5 km)`,
        body: `${job.authorName} memicu SOS dekat ${place}.`,
        channelId: 'hiqeo_sos_urgent',
        priority: 'high',
        data: {
          type: 'sos_nearby',
          ...sharedFields,
          ...(distM != null ? { distance_m: String(distM) } : {}),
        },
      });
      await db.query(
        `INSERT INTO public.sos_dispatch_log (sos_id, target_kind, target_ref, channel, status)
         VALUES ($1, 'nearby_user', $2, 'fcm', $3)`,
        [job.sosId, entry.userId, ok ? 'sent' : 'failed'],
      );
    }
  }

  for (const anon of job.anonymousNearbyRecipients ?? []) {
    if (!anon.fcmToken || dispatchedTokens.has(anon.fcmToken)) continue;
    dispatchedTokens.add(anon.fcmToken);
    const ok = await sendFcmMessage(db, env, {
      token: anon.fcmToken,
      title: `SOS Pendaki Sekitar (<= 5 km)`,
      body: `${job.authorName} memicu SOS dekat ${place}.`,
      channelId: 'hiqeo_sos_urgent',
      priority: 'high',
      data: {
        type: 'sos_nearby',
        ...sharedFields,
        distance_m: String(anon.distanceM),
      },
    });
    await db.query(
      `INSERT INTO public.sos_dispatch_log (sos_id, target_kind, target_device_id, channel, status)
       VALUES ($1, 'anonymous_nearby', $2, 'fcm', $3)`,
      [job.sosId, anon.deviceId, ok ? 'sent' : 'failed'],
    );
  }
}

export async function processWorkerJob(
  job: WorkerJob,
  deps: { db: DbPoolLike; env: AppEnv; r2: R2Service },
): Promise<void> {
  switch (job.type) {
    case 'fcm_community_message':
      await handleCommunityMessageFcm(deps.db, deps.env, job);
      return;
    case 'fcm_direct': {
      const tokens = await loadUserTokens(deps.db, job.userIds);
      for (const entry of tokens) {
        await sendFcmMessage(deps.db, deps.env, {
          token: entry.token,
          title: job.title,
          body: job.body,
          channelId: 'hiqeo_social_prep',
          priority: 'high',
          data: job.data,
        });
      }
      return;
    }
    case 'fcm_sos':
      await handleSosFcm(deps.db, deps.env, job);
      return;
    case 'whatsapp_sos':
      await dispatchSosWhatsApp(deps.db, deps.env, job.sosId);
      return;
    case 'moderation_webhook':
      await sendModerationWebhook(deps.env, {
        reportId: job.reportId,
        reportType: job.reportType,
        targetId: job.targetId,
        reporterId: job.reporterId,
        reason: job.reason,
        snippet: job.snippet ?? null,
      });
      return;
    case 'r2_delete_objects':
      await deps.r2.deleteObjects(job.keys);
      return;
    case 'gpx_postprocess':
      // Placeholder hook for async elevation/track summarization; session metrics are already persisted.
      return;
  }
}

async function runPeriodicCleanup(db: DbPoolLike): Promise<void> {
  try {
    await db.query(
      `DELETE FROM public.auth_refresh_tokens
       WHERE expires_at < now() - interval '7 days' OR (revoked_at IS NOT NULL AND revoked_at < now() - interval '7 days')`,
    );
    await db.query(
      `DELETE FROM public.academic_email_otps WHERE created_at < now() - interval '24 hours'`,
    );
    await db.query(
      `DELETE FROM public.r2_upload_events WHERE created_at < now() - interval '30 days'`,
    );
    await db.query(
      `DELETE FROM public.anonymous_device_registrations WHERE updated_at < now() - interval '30 days'`,
    );
  } catch (err) {
    console.error('[worker-cleanup] error:', (err as Error).message);
  }
}

async function main(): Promise<void> {
  const env = loadEnv();
  const db = createPool(env.DATABASE_URL, env.WORKER_PG_POOL_MAX, {
    statementTimeoutMs: env.PG_STATEMENT_TIMEOUT_MS,
    idleInTransactionTimeoutMs: env.PG_IDLE_IN_TX_TIMEOUT_MS,
    sslMode: env.PG_SSL_MODE,
    sslCaPath: env.PG_SSL_CA_PATH || undefined,
  });
  const redis: RedisLike = createRedis(env.REDIS_URL);
  const r2 = createR2Service(env);

  let running = true;
  const cleanupTimer = setInterval(() => void runPeriodicCleanup(db), 6 * 3_600_000);

  const stop = async (signal: string) => {
    console.log(`[worker] stopping (${signal})...`);
    running = false;
    clearInterval(cleanupTimer);
    await Promise.allSettled([db.end(), redis.quit?.()]);
    process.exit(0);
  };
  process.on('SIGTERM', () => void stop('SIGTERM'));
  process.on('SIGINT', () => void stop('SIGINT'));

  console.log('[worker] started, polling', JOB_QUEUE_KEY);
  await runPeriodicCleanup(db);

  while (running) {
    try {
      const popped = await redis.brpop?.(JOB_QUEUE_KEY, 5);
      if (!popped) continue;
      const job = JSON.parse(popped[1]) as WorkerJob;
      await processWorkerJob(job, { db, env, r2 });
    } catch (err) {
      if (!running) break;
      console.error('[worker] job loop error:', (err as Error).message);
      await new Promise((r) => setTimeout(r, 1000));
    }
  }
}

if (process.argv[1]?.endsWith('worker.js') || process.argv[1]?.endsWith('worker.ts')) {
  main().catch((err) => {
    console.error('[worker] fatal:', err);
    process.exit(1);
  });
}
