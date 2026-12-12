import { Redis } from 'ioredis';

export interface RedisLike {
  get(key: string): Promise<string | null>;
  set(key: string, value: string, mode: 'EX', seconds: number): Promise<unknown>;
  del(...keys: string[]): Promise<number>;
  incr?(key: string): Promise<number>;
  expire?(key: string, seconds: number): Promise<number>;
  ping(): Promise<string>;
  lpush(key: string, ...values: string[]): Promise<number>;
  brpop?(key: string, timeoutSeconds: number): Promise<[string, string] | null>;
  publish(channel: string, message: string): Promise<number>;
  keys?(pattern: string): Promise<string[]>;
  scan?(
    cursor: string,
    matchFlag: 'MATCH',
    pattern: string,
    countFlag: 'COUNT',
    count: number,
  ): Promise<[string, string[]]>;
  duplicate?(): RedisLike;
  on?(event: string, listener: (...args: unknown[]) => void): unknown;
  subscribe?(...channels: string[]): Promise<unknown>;
  unsubscribe?(...channels: string[]): Promise<unknown>;
  quit?(): Promise<unknown>;
}

export const JOB_QUEUE_KEY = 'hiqeo:jobs';

export type WorkerJob =
  | {
      type: 'fcm_community_message';
      communityId: string;
      communityName: string;
      messageId: string;
      senderId: string;
      senderName: string;
      messageType: 'text' | 'image' | 'video';
      content: string | null;
      mentionedUserIds: string[];
    }
  | {
      type: 'fcm_direct';
      userIds: string[];
      notificationType: string;
      title: string;
      body: string;
      data?: Record<string, string>;
    }
  | {
      type: 'fcm_sos';
      sosId: string;
      authorId: string;
      authorName: string;
      sosMode: string;
      category: number;
      lat: number;
      lon: number;
      mountainName?: string | null;
      areaLabel?: string | null;
      message?: string | null;
      batteryPct?: number | null;
      localTimeHhmm?: string | null;
      emergencyContactUserIds: string[];
      nearbyUserIds: string[];
      nearbyRecipients?: Array<{ userId: string; distanceM: number }>;
      anonymousNearbyRecipients?: Array<{
        deviceId: string;
        fcmToken: string;
        distanceM: number;
      }>;
    }
  | {
      type: 'whatsapp_sos';
      sosId: string;
    }
  | {
      type: 'moderation_webhook';
      reportId: string;
      reportType: string;
      targetId: string;
      reporterId: string;
      reason: string;
      snippet?: string | null;
    }
  | {
      type: 'r2_delete_objects';
      keys: string[];
    }
  | {
      type: 'gpx_postprocess';
      hikeSessionId: string;
      userId: string;
    };

export function createRedis(redisUrl: string): Redis {
  const client = new Redis(redisUrl, {
    maxRetriesPerRequest: 2,
    enableReadyCheck: true,
    lazyConnect: false,
  });

  client.on('error', (err) => {
    console.error('[redis] error:', err.message);
  });

  return client;
}

export async function cacheGetJson<T>(redis: RedisLike, key: string): Promise<T | null> {
  try {
    const raw = await redis.get(key);
    if (!raw) return null;
    return JSON.parse(raw) as T;
  } catch {
    return null;
  }
}

export async function cacheSetJson(
  redis: RedisLike,
  key: string,
  value: unknown,
  ttlSeconds: number,
): Promise<void> {
  try {
    await redis.set(key, JSON.stringify(value), 'EX', Math.max(1, ttlSeconds));
  } catch {
    // non-fatal cache miss on Redis write hiccup
  }
}

export async function cacheDelPrefix(redis: RedisLike, prefix: string): Promise<void> {
  try {
    if (typeof redis.scan === 'function') {
      let cursor = '0';
      do {
        const [nextCursor, batch] = await redis.scan(cursor, 'MATCH', `${prefix}*`, 'COUNT', 100);
        cursor = nextCursor;
        if (batch.length > 0) {
          await redis.del(...batch);
        }
      } while (cursor !== '0');
      return;
    }
    if (typeof redis.keys === 'function') {
      const matched = await redis.keys(`${prefix}*`);
      if (matched.length > 0) {
        await redis.del(...matched);
      }
    }
  } catch {
    // Non-fatal cache invalidation.
  }
}

export async function enqueueJob(redis: RedisLike, job: WorkerJob): Promise<void> {
  try {
    await redis.lpush(JOB_QUEUE_KEY, JSON.stringify(job));
  } catch (err) {
    console.error('[redis-queue] enqueue failed:', (err as Error).message);
  }
}

export async function publishEvent(
  redis: RedisLike,
  channel: string,
  payload: Record<string, unknown>,
): Promise<void> {
  try {
    await redis.publish(channel, JSON.stringify(payload));
  } catch {
    // non-fatal realtime publish failure
  }
}

export async function incrementRateCounter(
  redis: RedisLike,
  key: string,
  windowSeconds: number,
): Promise<number> {
  const ttl = Math.max(1, Math.trunc(windowSeconds));
  if (typeof redis.incr === 'function') {
    const count = await redis.incr(key);
    if (count === 1) {
      await redis.expire?.(key, ttl);
    }
    return count;
  }
  const existing = Number.parseInt((await redis.get(key)) ?? '0', 10);
  const next = (Number.isFinite(existing) ? existing : 0) + 1;
  await redis.set(key, String(next), 'EX', ttl);
  return next;
}
