import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import { signAccessToken } from '../services/jwt.js';

interface StoredBadge {
  user_id: string;
  badge_id: string;
  unlocked_at: string;
  session_id: string | null;
  mountain_name: string | null;
  is_pinned: boolean;
}

interface StoredStreak {
  user_id: string;
  weekly_current: number;
  weekly_longest: number;
  weekly_status: string;
  has_recovery_shield: boolean;
  shield_earned_session_id: string | null;
  monthly_current: number;
  monthly_longest: number;
  monthly_status: string;
  computed_at: string;
  updated_at: string;
}

function createAchievementsTestEnv(opts: {
  targetVisibility?: 'everyone' | 'friends' | 'none';
  areFriends?: boolean;
} = {}) {
  const userId = '11111111-1111-4111-8111-111111111111';
  const otherUserId = '22222222-2222-4222-8222-222222222222';
  const streaks = new Map<string, StoredStreak>();
  const badges = new Map<string, Map<string, StoredBadge>>();
  const kv = new Map<string, string>();

  function userBadges(uid: string): Map<string, StoredBadge> {
    let map = badges.get(uid);
    if (!map) {
      map = new Map<string, StoredBadge>();
      badges.set(uid, map);
    }
    return map;
  }

  const db: DbPoolLike = {
    async query<T extends Record<string, unknown>>(
      sql: string,
      params?: unknown[],
    ): Promise<QueryOutput<T>> {
      if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
        const id = String(params?.[0] ?? '');
        if (id === userId || id === otherUserId) {
          return {
            rows: [
              {
                id,
                email: 'pendaki@hiqeo.app',
                username: id === userId ? 'pendaki_a' : 'pendaki_b',
                full_name: id === userId ? 'Pendaki A' : 'Pendaki B',
                role: 'user',
                is_plus: true,
                plus_plan_id: 'annual',
                plus_expires_at: new Date(Date.now() + 86_400_000).toISOString(),
                stats_visibility:
                  id === otherUserId ? (opts.targetVisibility ?? 'everyone') : 'everyone',
                is_official: false,
              } as unknown as T,
            ],
            rowCount: 1,
          };
        }
        return { rows: [], rowCount: 0 };
      }

      if (sql.includes('FROM public.friendships')) {
        return {
          rows: opts.areFriends ? ([{ status: 'accepted' }] as unknown as T[]) : [],
          rowCount: opts.areFriends ? 1 : 0,
        };
      }

      if (sql.includes('INSERT INTO public.user_streak_summaries')) {
        const uid = String(params?.[0] ?? '');
        const prev = streaks.get(uid);
        const weeklyCurrent = Number(params?.[1] ?? 0);
        const weeklyLongest = Math.max(prev?.weekly_longest ?? 0, Number(params?.[2] ?? 0));
        const monthlyCurrent = Number(params?.[6] ?? 0);
        const monthlyLongest = Math.max(prev?.monthly_longest ?? 0, Number(params?.[7] ?? 0));
        const row: StoredStreak = {
          user_id: uid,
          weekly_current: weeklyCurrent,
          weekly_longest: weeklyLongest,
          weekly_status: String(params?.[3] ?? 'INACTIVE'),
          has_recovery_shield: Boolean(params?.[4]),
          shield_earned_session_id: (params?.[5] as string | null) ?? null,
          monthly_current: monthlyCurrent,
          monthly_longest: monthlyLongest,
          monthly_status: String(params?.[8] ?? 'INACTIVE'),
          computed_at: String(params?.[9] ?? new Date().toISOString()),
          updated_at: new Date().toISOString(),
        };
        streaks.set(uid, row);
        return { rows: [row as unknown as T], rowCount: 1 };
      }

      if (sql.includes('FROM public.user_streak_summaries')) {
        const uid = String(params?.[0] ?? '');
        const row = streaks.get(uid);
        return { rows: row ? ([row] as unknown as T[]) : [], rowCount: row ? 1 : 0 };
      }

      if (sql.includes('UPDATE public.user_unlocked_badges') && sql.includes('SET is_pinned = false')) {
        const uid = String(params?.[0] ?? '');
        for (const b of userBadges(uid).values()) b.is_pinned = false;
        return { rows: [], rowCount: userBadges(uid).size };
      }

      if (sql.includes('UPDATE public.user_unlocked_badges') && sql.includes('SET is_pinned = true')) {
        const uid = String(params?.[0] ?? '');
        const ids = new Set((params?.[1] as string[]) ?? []);
        let count = 0;
        for (const b of userBadges(uid).values()) {
          if (ids.has(b.badge_id)) {
            b.is_pinned = true;
            count++;
          }
        }
        return { rows: [], rowCount: count };
      }

      if (sql.includes('DELETE FROM public.user_unlocked_badges')) {
        const uid = String(params?.[0] ?? '');
        const map = userBadges(uid);
        if (sql.includes('NOT (badge_id = ANY')) {
          const keep = new Set((params?.[1] as string[]) ?? []);
          for (const key of [...map.keys()]) {
            if (!keep.has(key)) map.delete(key);
          }
        } else {
          map.clear();
        }
        return { rows: [], rowCount: 1 };
      }

      if (sql.includes('INSERT INTO public.user_unlocked_badges')) {
        const uid = String(params?.[0] ?? '');
        const badgeId = String(params?.[1] ?? '');
        const row: StoredBadge = {
          user_id: uid,
          badge_id: badgeId,
          unlocked_at: String(params?.[2] ?? new Date().toISOString()),
          session_id: (params?.[3] as string | null) ?? null,
          mountain_name: (params?.[4] as string | null) ?? null,
          is_pinned: Boolean(params?.[5]),
        };
        userBadges(uid).set(badgeId, row);
        return { rows: [], rowCount: 1 };
      }

      if (sql.includes('FROM public.user_unlocked_badges') && sql.includes('AND is_pinned = true')) {
        const uid = String(params?.[0] ?? '');
        const pinned = [...userBadges(uid).values()]
          .filter((b) => b.is_pinned)
          .map((b) => ({ badge_id: b.badge_id }) as unknown as T);
        return { rows: pinned, rowCount: pinned.length };
      }

      if (sql.includes('FROM public.user_unlocked_badges') && sql.includes('badge_id = ANY')) {
        const uid = String(params?.[0] ?? '');
        const wanted = new Set((params?.[1] as string[]) ?? []);
        const matched = [...userBadges(uid).values()]
          .filter((b) => wanted.has(b.badge_id))
          .map((b) => ({ badge_id: b.badge_id }) as unknown as T);
        return { rows: matched, rowCount: matched.length };
      }

      if (sql.includes('FROM public.user_unlocked_badges')) {
        const uid = String(params?.[0] ?? '');
        const all = [...userBadges(uid).values()].sort((a, b) => {
          if (a.is_pinned !== b.is_pinned) return a.is_pinned ? -1 : 1;
          return Date.parse(b.unlocked_at) - Date.parse(a.unlocked_at);
        });
        return { rows: all as unknown as T[], rowCount: all.length };
      }

      return { rows: [], rowCount: 0 };
    },
  };

  const redis: RedisLike = {
    async get(k) {
      return kv.get(k) ?? null;
    },
    async set(k, v) {
      kv.set(k, v);
      return 'OK';
    },
    async del(...keys) {
      let c = 0;
      for (const k of keys) if (kv.delete(k)) c++;
      return c;
    },
    async ping() {
      return 'PONG';
    },
    async lpush() {
      return 1;
    },
    async brpop() {
      return null;
    },
    async publish() {
      return 1;
    },
    async incr() {
      return 1;
    },
    async expire() {
      return 1;
    },
    async keys() {
      return [];
    },
  };

  const env = loadEnv({
    NODE_ENV: 'test',
  });

  return { env, db, redis, userId, otherUserId };
}

test('POST /api/achievements/sync, PATCH /api/achievements/pins, and GET /api/users/:id/achievements work end-to-end', async () => {
  const ctx = createAchievementsTestEnv();
  const app = await buildApp({ env: ctx.env, db: ctx.db, redis: ctx.redis, logger: false });
  const token = await signAccessToken(
    {
      id: ctx.userId,
      role: 'user',
      is_plus: true,
      plus_plan_id: 'annual',
    },
    ctx.env,
  );
  const headers = { authorization: `Bearer ${token}` };

  const syncRes = await app.inject({
    method: 'POST',
    url: '/api/achievements/sync',
    headers,
    payload: {
      streak: {
        weekly_current: 4,
        weekly_longest: 6,
        weekly_status: 'ACTIVE',
        has_recovery_shield: true,
        shield_earned_session_id: 'sesi-1',
        monthly_current: 2,
        monthly_longest: 3,
        monthly_status: 'ACTIVE',
        computed_at: '2026-12-18T10:00:00.000Z',
      },
      unlocked_badges: [
        {
          badge_id: 'hobbit_adventure',
          unlocked_at: '2026-12-01T06:00:00.000Z',
          session_id: 'sesi-1',
          mountain_name: 'Gunung Prau',
        },
        {
          badge_id: 'high_ground',
          unlocked_at: '2026-12-08T06:00:00.000Z',
          session_id: 'sesi-2',
          mountain_name: 'Gunung Merbabu',
        },
        {
          badge_id: 'run_forrest',
          unlocked_at: '2026-12-10T06:00:00.000Z',
          session_id: 'sesi-3',
        },
        {
          badge_id: 'lima_cm',
          unlocked_at: '2026-12-15T06:00:00.000Z',
          session_id: 'sesi-4',
        },
      ],
      pinned_badge_ids: ['high_ground', 'hobbit_adventure'],
    },
  });
  assert.equal(syncRes.statusCode, 200);
  const syncBody = syncRes.json();
  assert.equal(syncBody.ok, true);
  assert.equal(syncBody.streak.weekly_current, 4);
  assert.deepEqual(syncBody.pinned_badge_ids, ['high_ground', 'hobbit_adventure']);

  // Reject > 3 pinned badges
  const tooManyPins = await app.inject({
    method: 'PATCH',
    url: '/api/achievements/pins',
    headers,
    payload: {
      badge_ids: ['hobbit_adventure', 'high_ground', 'run_forrest', 'lima_cm'],
    },
  });
  assert.equal(tooManyPins.statusCode, 400);
  assert.equal(tooManyPins.json().code, 'MAX_PINNED_BADGES_EXCEEDED');

  // Reject pinning a badge not unlocked
  const lockedPin = await app.inject({
    method: 'PATCH',
    url: '/api/achievements/pins',
    headers,
    payload: {
      badge_ids: ['arrow_knee'],
    },
  });
  assert.equal(lockedPin.statusCode, 400);
  assert.equal(lockedPin.json().code, 'BADGE_NOT_UNLOCKED');

  // Accept 3 valid unlocked badges
  const pinRes = await app.inject({
    method: 'PATCH',
    url: '/api/achievements/pins',
    headers,
    payload: {
      badge_ids: ['high_ground', 'run_forrest', 'lima_cm'],
    },
  });
  assert.equal(pinRes.statusCode, 200);
  assert.equal(pinRes.json().pinned_badge_ids.length, 3);

  // GET user achievements returns streak + 3 pinned badges
  const getRes = await app.inject({
    method: 'GET',
    url: `/api/users/${ctx.userId}/achievements`,
    headers,
  });
  assert.equal(getRes.statusCode, 200);
  const getBody = getRes.json();
  assert.equal(getBody.can_view, true);
  assert.equal(getBody.streak.weekly_current, 4);
  assert.equal(getBody.pinned_badges.length, 3);
  assert.equal(getBody.unlocked_count, 4);
  assert.equal(getBody.total_badges, 25);

  await app.close();
});

test('GET /api/users/:userId/achievements respects stats_visibility=none for other viewers', async () => {
  const ctx = createAchievementsTestEnv({ targetVisibility: 'none' });
  const app = await buildApp({ env: ctx.env, db: ctx.db, redis: ctx.redis, logger: false });
  const token = await signAccessToken(
    {
      id: ctx.userId,
      role: 'user',
      is_plus: true,
      plus_plan_id: 'annual',
    },
    ctx.env,
  );

  const res = await app.inject({
    method: 'GET',
    url: `/api/users/${ctx.otherUserId}/achievements`,
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(res.statusCode, 200);
  assert.equal(res.json().can_view, false);
  assert.equal(res.json().streak, null);
  assert.deepEqual(res.json().pinned_badges, []);

  await app.close();
});
