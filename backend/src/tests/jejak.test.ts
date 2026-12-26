import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import { signAccessToken } from '../services/jwt.js';

const OWNER = '11111111-1111-4111-8111-111111111111';
const VIEWER = '22222222-2222-4222-8222-222222222222';
const POST = '33333333-3333-4333-8333-333333333333';
const COMMENT = '44444444-4444-4444-8444-444444444444';

type Visibility = 'everyone' | 'friends' | 'none';
interface Scenario {
  visibility?: Visibility;
  friends?: boolean;
  blocks?: Array<[blocker: string, blocked: string]>;
  posts?: number;
  canAccessPost?: boolean;
  session?: { id: string; source: string } | null;
  commentUpdated?: boolean;
  role?: string;
}

function postRow(i: number) {
  return {
    id: `33333333-3333-4333-8333-${String(i).padStart(12, '0')}`,
    author_id: OWNER,
    caption: `Jejak ${i}`,
    created_at: `2026-12-${String(28 - i).padStart(2, '0')}T03:00:00.123456Z`,
    likes_count: 0,
    comments_count: 0,
    is_plus: false,
    plus_plan_id: 'free',
    plus_expires_at: null,
    session: null,
    is_hidden: false,
  };
}

function createContext(s: Scenario) {
  const env = loadEnv({ NODE_ENV: 'test' });
  const queries: Array<{ sql: string; params: unknown[] }> = [];
  const db: DbPoolLike = {
    async query<T extends Record<string, unknown>>(
      sql: string,
      params: unknown[] = [],
    ): Promise<QueryOutput<T>> {
      queries.push({ sql, params });
      const rows = (r: unknown[]) => ({ rows: r as T[], rowCount: r.length });
      if (sql.includes('INSERT INTO public.jejak_post_comments')) {
        return rows([{ id: COMMENT, post_id: params[0], author_id: params[1], content: params[2] }]);
      }
      if (sql.includes('UPDATE public.jejak_post_comments')) {
        return rows(s.commentUpdated ? [{ id: COMMENT }] : []);
      }
      if (sql.includes('FROM public.jejak_post_comments')) {
        return rows([
          { id: 'baru', content: 'baru', is_hidden: false },
          { id: 'lama', content: 'lama', is_hidden: true },
        ]);
      }
      if (sql.includes('INSERT INTO public.jejak_posts')) return rows([{ id: POST }]);
      if (sql.includes('SELECT 1\n     FROM public.jejak_posts jp')) {
        return rows(s.canAccessPost === false ? [] : [{ ok: 1 }]);
      }
      if (sql.includes('FROM public.jejak_posts jp')) {
        return rows(
          Array.from({ length: Math.min(s.posts ?? 0, Number(params[4] ?? 120)) }, (_, i) => postRow(i)),
        );
      }
      if (sql.includes('SELECT blocker_id FROM public.user_blocks')) {
        const pair = [params[0], params[1]];
        return rows(
          (s.blocks ?? [])
            .filter(([a, b]) => pair.includes(a) && pair.includes(b))
            .map(([blocker_id]) => ({ blocker_id })),
        );
      }
      if (sql.includes('SELECT status FROM public.friendships')) {
        return rows(s.friends ? [{ status: 'accepted' }] : []);
      }
      if (sql.includes('FROM public.hike_sessions') && sql.includes('local_uuid = $1')) {
        return rows(s.session ? [s.session] : []);
      }
      if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
        if (params[0] !== OWNER && params[0] !== VIEWER) return rows([]);
        return rows([
          {
            id: params[0],
            role: s.role ?? 'user',
            is_plus: true,
            plus_plan_id: 'annual',
            plus_expires_at: new Date(Date.now() + 86_400_000).toISOString(),
            stats_visibility: 'everyone',
            jejak_visibility: s.visibility ?? 'everyone',
          },
        ]);
      }
      return rows([]);
    },
  };
  const kv = new Map<string, string>();
  const counters = new Map<string, number>();
  const redis = {
    get: async (k: string) => kv.get(k) ?? null,
    set: async (k: string, v: string) => kv.set(k, v),
    del: async (...keys: string[]) => keys.filter((k) => kv.delete(k)).length,
    keys: async (p: string) => [...kv.keys()].filter((k) => k.startsWith(p.slice(0, -1))),
    incr: async (k: string) => {
      counters.set(k, (counters.get(k) ?? 0) + 1);
      return counters.get(k)!;
    },
    expire: async () => 1,
    ping: async () => 'PONG',
    lpush: async () => 1,
    publish: async () => 1,
  } as unknown as RedisLike;
  return { env, db, redis, queries, kv };
}

async function call(
  s: Scenario,
  method: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE',
  url: string,
  payload?: object,
  as = VIEWER,
) {
  const ctx = createContext(s);
  ctx.kv.set(`jejak:feed:${VIEWER}:all:all:head:20`, JSON.stringify({ items: [], nextCursor: null }));
  const app = await buildApp({ ...ctx, logger: false });
  const token = await signAccessToken(
    { id: as, role: 'user', is_plus: true, plus_plan_id: 'annual' },
    ctx.env,
  );
  const res = await app.inject({
    method,
    url,
    headers: { authorization: `Bearer ${token}` },
    ...(payload ? { payload } : {}),
  });
  await app.close();
  return { status: res.statusCode, body: res.json(), queries: ctx.queries, kv: ctx.kv };
}

const listUrl = `/v1/profiles/${OWNER}/jejak`;

test('Jejak list: account setting decides together with friendship, and the owner always sees it', async () => {
  const cases: Array<[Visibility, boolean, boolean]> = [
    ['everyone', false, true],
    ['everyone', true, true],
    ['friends', false, false],
    ['friends', true, true],
    ['none', false, false],
    ['none', true, false],
  ];
  for (const [visibility, friends, open] of cases) {
    const res = await call({ visibility, friends, posts: 2 }, 'GET', listUrl);
    assert.equal(res.status, 200);
    assert.equal(res.body.can_view_jejak, open, `${visibility} friends=${friends}`);
    assert.equal(res.body.items.length, open ? 2 : 0);
  }
  const mine = await call({ visibility: 'none', posts: 2 }, 'GET', listUrl, undefined, OWNER);
  assert.equal(mine.body.can_view_jejak, true);
  assert.equal(mine.body.items.length, 2);
});

test('Jejak list: a block closes it both ways, and only the blocker still finds the profile', async () => {
  const mine = await call({ posts: 2, friends: true, blocks: [[VIEWER, OWNER]] }, 'GET', listUrl);
  assert.equal(mine.status, 200);
  assert.deepEqual(mine.body, { can_view_jejak: false, items: [], nextCursor: null });

  const theirs = await call({ posts: 2, friends: true, blocks: [[OWNER, VIEWER]] }, 'GET', listUrl);
  assert.equal(theirs.status, 404);

  const profile = `/v1/profiles/${OWNER}`;
  const seen = await call({ blocks: [[VIEWER, OWNER], [OWNER, VIEWER]] }, 'GET', profile);
  assert.equal(seen.status, 200);
  assert.equal(seen.body.profile.blocked_by_me, true);
  assert.equal(seen.body.profile.can_view_stats, false);
  assert.equal((await call({ blocks: [[OWNER, VIEWER]] }, 'GET', profile)).status, 404);
  assert.equal((await call({}, 'GET', profile)).body.profile.blocked_by_me, false);
});

test('Jejak list: cursor resumes after the last item and a broken cursor is rejected', async () => {
  const first = await call({ posts: 5 }, 'GET', `${listUrl}?limit=2`);
  assert.equal(first.body.items.length, 2);
  const next = await call({ posts: 1 }, 'GET', `${listUrl}?limit=2&cursor=${first.body.nextCursor}`);
  assert.equal(next.body.nextCursor, null);
  const q = next.queries.find((x) => x.sql.includes('(jp.created_at, jp.id) <'));
  assert.deepEqual(q?.params.slice(2, 4), [first.body.items[1].created_at, first.body.items[1].id]);

  for (const bad of ['xx', Buffer.from('{"at":"kemarin","id":"1"}').toString('base64url')]) {
    assert.equal((await call({}, 'GET', `${listUrl}?cursor=${bad}`)).status, 400);
  }
});

test('Jejak: every door uses the same access rule', async () => {
  const rule = (sql: string) =>
    sql.includes("p.jejak_visibility <> 'none'") &&
    sql.includes('FROM public.user_blocks') &&
    sql.includes("jp.visibility = 'public' AND p.jejak_visibility = 'everyone'");
  const doors: Array<Awaited<ReturnType<typeof call>>> = [
    await call({}, 'GET', '/v1/jejak/feed?scope=friends'),
    await call({}, 'GET', listUrl),
    await call({}, 'GET', `/v1/jejak/posts/${POST}/comments`),
    await call({}, 'POST', `/v1/jejak/posts/${POST}/like`),
    await call({}, 'POST', `/v1/jejak/posts/${POST}/report`, { reason: 'Spam' }),
    await call({}, 'POST', '/v1/media/get-url', {
      objectKey: `jejak-media/${OWNER}/1_a.webp`,
    }),
  ];
  doors.forEach((d, i) => assert.ok(d.queries.some((q) => rule(q.sql)), `door ${i}`));
});

test('Jejak create: resolves the local session id and refuses Strava sessions', async () => {
  const body = { caption: 'Puncak', hikeSessionId: 'lokal-1' };
  const ok = await call({ session: { id: 'server-1', source: 'hiqeo' } }, 'POST', '/v1/jejak/posts', body);
  assert.equal(ok.status, 201);
  const insert = ok.queries.find((q) => q.sql.includes('INSERT INTO public.jejak_posts'));
  assert.equal(insert?.params[5], 'server-1');

  const strava = await call({ session: { id: 's', source: 'strava' } }, 'POST', '/v1/jejak/posts', body);
  assert.equal(strava.status, 400);
  assert.equal(strava.body.code, 'STRAVA_SESSION_NOT_SHAREABLE');
  assert.equal((await call({ session: null }, 'POST', '/v1/jejak/posts', body)).status, 403);
});

test('Jejak comments: newest page in reading order, with hidden ones limited to author and post owner', async () => {
  const res = await call({}, 'GET', `/v1/jejak/posts/${POST}/comments?before=2026-12-25T01:02:03.123456Z`);
  assert.deepEqual(res.body.comments.map((c: { id: string }) => c.id), ['lama', 'baru']);
  const q = res.queries.find((x) => x.sql.includes('FROM public.jejak_post_comments c'))!;
  assert.match(q.sql, /ORDER BY c\.created_at DESC/);
  assert.match(q.sql, /c\.hidden_at IS NULL OR c\.author_id = \$4 OR jp\.author_id = \$4/);
  assert.equal(q.params[1], '2026-12-25T01:02:03.123456Z');
  assert.equal(q.params[3], VIEWER);

  const closed = await call({ canAccessPost: false }, 'GET', `/v1/jejak/posts/${POST}/comments`);
  assert.equal(closed.status, 404);
  assert.equal((await call({}, 'GET', `/v1/jejak/posts/${POST}/comments?before=kemarin`)).status, 400);
});

test('Jejak comments: create returns the author fields, and closed posts reject it', async () => {
  const url = `/v1/jejak/posts/${POST}/comments`;
  const made = await call({}, 'POST', url, { content: '  Mantap  ' });
  assert.equal(made.status, 201);
  assert.equal(made.body.comment.content, 'Mantap');
  assert.equal(typeof made.body.comment.has_plus_rim, 'boolean');
  assert.equal((await call({ canAccessPost: false }, 'POST', url, { content: 'Hai' })).status, 404);
  assert.equal((await call({}, 'POST', url, { content: '   ' })).status, 400);
});

test('Jejak comments: only the author deletes, only the post owner hides', async () => {
  const url = `/v1/jejak/posts/${POST}/comments/${COMMENT}`;
  const deleted = await call({ commentUpdated: true }, 'DELETE', url);
  assert.equal(deleted.status, 200);
  const del = deleted.queries.find((q) => q.sql.includes('SET deleted_at = now()'))!;
  assert.match(del.sql, /author_id = \$3 OR \$4::boolean/);
  assert.deepEqual(del.params, [COMMENT, POST, VIEWER, false]);
  assert.equal((await call({ commentUpdated: false }, 'DELETE', url)).status, 404);

  for (const hidden of [true, false]) {
    const res = await call({ commentUpdated: true }, 'PUT', `${url}/hidden`, { hidden });
    assert.deepEqual(res.body, { ok: true, hidden });
    const upd = res.queries.find((q) => q.sql.includes('SET hidden_at ='))!;
    assert.match(upd.sql, /jp\.author_id = \$3/);
    assert.deepEqual(upd.params, [COMMENT, POST, VIEWER, hidden]);
    assert.equal([...res.kv.keys()].some((k) => k.startsWith('jejak:feed:')), false);
  }
  const stranger = await call({ commentUpdated: false }, 'PUT', `${url}/hidden`, { hidden: true });
  assert.equal(stranger.status, 404);
  assert.equal((await call({}, 'PUT', `${url}/hidden`, {})).status, 400);
});

test('Jejak comments: a burst is rate limited', async () => {
  const ctx = createContext({});
  const app = await buildApp({ ...ctx, logger: false });
  const token = await signAccessToken(
    { id: VIEWER, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );
  const codes: number[] = [];
  for (let i = 0; i < 31; i++) {
    const res = await app.inject({
      method: 'POST',
      url: `/v1/jejak/posts/${POST}/comments`,
      headers: { authorization: `Bearer ${token}` },
      payload: { content: 'Hai' },
    });
    codes.push(res.statusCode);
  }
  await app.close();
  assert.equal(codes[29], 201);
  assert.equal(codes[30], 429);
});

test('Blocks: blocking ends the friendship and its inbox item, but never touches emergency contacts', async () => {
  const res = await call({}, 'PUT', `/v1/blocks/${OWNER}`);
  assert.equal(res.status, 200);
  const sql = res.queries.map((q) => q.sql).join('\n');
  assert.match(sql, /INSERT INTO public\.user_blocks/);
  assert.match(sql, /DELETE FROM public\.friendships/);
  assert.match(sql, /DELETE FROM public\.user_notifications\s+WHERE type = 'friend_request'/);
  assert.doesNotMatch(sql, /emergency_contacts|sos_events/);
  assert.equal([...res.kv.keys()].some((k) => k.startsWith(`jejak:feed:${VIEWER}`)), false);

  assert.equal((await call({}, 'PUT', `/v1/blocks/${VIEWER}`)).status, 400);
  assert.equal((await call({}, 'DELETE', `/v1/blocks/${OWNER}`)).status, 200);
  assert.deepEqual((await call({}, 'GET', '/v1/blocks')).body, { users: [] });
});

test('Blocks: no friend request or emergency contact request in either direction', async () => {
  for (const pair of [[VIEWER, OWNER], [OWNER, VIEWER]] as Array<[string, string]>) {
    const s: Scenario = { blocks: [pair] };
    const friend = await call(s, 'POST', '/v1/friends/request', { targetUserId: OWNER });
    assert.equal(friend.status, 403);
    assert.equal(friend.body.code, 'USER_UNAVAILABLE');
    const contact = await call(s, 'POST', '/v1/safety/contacts', {
      name: 'Rani',
      contact_kind: 'hiqeo_account',
      contact_user_id: OWNER,
    });
    assert.equal(contact.status, 403);
    assert.equal(contact.body.code, 'USER_UNAVAILABLE');
    const badges = await call(s, 'GET', `/v1/users/${OWNER}/achievements`);
    assert.equal(badges.body.can_view, false);
    assert.equal((await call(s, 'GET', `/v1/profiles/${OWNER}/hikes/h/route`)).status, 404);
  }
});

test('Jejak setting: PATCH stores it and drops every cached feed', async () => {
  const res = await call({}, 'PATCH', '/v1/profiles/me', { jejak_visibility: 'friends' });
  assert.equal(res.status, 200);
  const upd = res.queries.find((q) => q.sql.includes('jejak_visibility = coalesce($8'))!;
  assert.equal(upd.params[7], 'friends');
  assert.equal([...res.kv.keys()].some((k) => k.startsWith('jejak:feed:')), false);
  assert.equal((await call({}, 'PATCH', '/v1/profiles/me', { jejak_visibility: 'semua' })).status, 400);
});

test('Official badge: every list that names a user also marks admins, not only is_official', async () => {
  const lists: Array<['GET' | 'POST', string, object?]> = [
    ['GET', '/v1/jejak/feed?limit=10'],
    ['GET', listUrl],
    ['GET', `/v1/jejak/posts/${POST}/comments`],
    ['GET', `/v1/communities/${POST}/members`],
    ['GET', `/v1/communities/${POST}/messages`],
    ['GET', '/v1/leaderboard?category=mountains&period=yearly'],
    ['GET', '/v1/friends'],
    ['GET', '/v1/blocks'],
    ['GET', '/v1/profiles/search?q=kal'],
    ['POST', '/v1/profiles/batch', { userIds: [OWNER] }],
  ];
  for (const [method, url, payload] of lists) {
    const res = await call({ posts: 1 }, method, url, payload);
    assert.equal(res.status, 200, url);
    const badge = res.queries.filter((q) => /AS (sender_)?is_official/.test(q.sql));
    assert.equal(badge.length, 1, url);
    assert.match(badge[0].sql, /\((p|profiles)\.is_official OR \1\.role = 'admin'\) AS (sender_)?is_official/, url);
  }
  const profile = await call({ role: 'admin' }, 'GET', `/v1/profiles/${OWNER}`);
  assert.equal(profile.body.profile.is_official, true);
});
