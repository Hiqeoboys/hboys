import assert from 'node:assert/strict';
import test from 'node:test';
import { gzipSync } from 'node:zlib';
import { buildApp } from '../app.js';
import { loadEnv } from '../config/env.js';
import type { DbPoolLike, QueryOutput } from '../db/pool.js';
import type { RedisLike } from '../redis/client.js';
import { signAccessToken } from '../services/jwt.js';
import { haversineDistanceM } from '../utils/plus.js';
import {
  privacyRadiusM,
  readRoute,
  trimRouteForPrivacy,
  type RoutePoint,
} from '../utils/routePrivacy.js';

const OWNER = '11111111-1111-4111-8111-111111111111';
const VIEWER = '22222222-2222-4222-8222-222222222222';
const HOME: RoutePoint = [-7.5, 110.4, 900];

/** Rute lurus ke utara, satu titik tiap ±111 m. */
const line = (count: number, from = HOME): RoutePoint[] =>
  Array.from({ length: count }, (_, i) => [from[0] + i * 0.001, from[1], 900 + i]);
const gz = (points: unknown) => gzipSync(JSON.stringify(points)).toString('base64');
const metersFrom = (a: RoutePoint, b: RoutePoint) => haversineDistanceM(a[0], a[1], b[0], b[1]);

function createContext(opts: {
  visibility?: 'everyone' | 'friends' | 'none';
  friends?: boolean;
  source?: string;
  route?: RoutePoint[];
}) {
  const env = loadEnv({ NODE_ENV: 'test' });
  const route = opts.route ?? line(40);
  const db: DbPoolLike = {
    async query<T extends Record<string, unknown>>(
      sql: string,
      params?: unknown[],
    ): Promise<QueryOutput<T>> {
      const rows = (r: unknown[]) => ({ rows: r as T[], rowCount: r.length });
      if (sql.includes('FROM public.profiles') && sql.includes('WHERE id = $1')) {
        if (params?.[0] !== OWNER && params?.[0] !== VIEWER) return rows([]);
        return rows([
          { id: params[0], role: 'user', stats_visibility: opts.visibility ?? 'everyone' },
        ]);
      }
      if (sql.includes('FROM public.friendships')) {
        return rows(opts.friends ? [{ status: 'accepted' }] : []);
      }
      if (sql.includes('FROM public.hike_sessions') && sql.includes('WHERE id = $1')) {
        if (params?.[0] !== 'hike-1' || params?.[1] !== OWNER) return rows([]);
        return rows([
          {
            id: 'hike-1',
            mountain_name: 'Merbabu',
            distance_m: 4300,
            source: opts.source ?? 'hiqeo',
            route_points: [],
            route_polyline_b64: gz(route),
          },
        ]);
      }
      return rows([]);
    },
  };
  const kv = new Map<string, string>();
  const redis: RedisLike = {
    get: async (k) => kv.get(k) ?? null,
    set: async (k, v) => kv.set(k, v),
    del: async () => 0,
    ping: async () => 'PONG',
    lpush: async () => 1,
    publish: async () => 1,
  };
  return { env, db, redis, route };
}

async function getRoute(
  opts: Parameters<typeof createContext>[0],
  as: string = VIEWER,
  path = `${OWNER}/hikes/hike-1`,
) {
  const ctx = createContext(opts);
  const app = await buildApp({ ...ctx, logger: false });
  const token = await signAccessToken(
    { id: as, role: 'user', is_plus: false, plus_plan_id: 'free' },
    ctx.env,
  );
  const res = await app.inject({
    method: 'GET',
    url: `/v1/profiles/${path}/route`,
    headers: { authorization: `Bearer ${token}` },
  });
  await app.close();
  return { status: res.statusCode, body: res.json(), route: ctx.route };
}

test('Hike route: owner gets the full route, everyone else a trimmed one without internal columns', async () => {
  const mine = await getRoute({ visibility: 'none' }, OWNER);
  assert.equal(mine.status, 200);
  assert.deepEqual(mine.body.points, mine.route);

  const other = await getRoute({});
  assert.equal(other.status, 200);
  assert.deepEqual(other.body.hike, { id: 'hike-1', mountain_name: 'Merbabu', distance_m: 4300 });
  assert.ok(other.body.points.length >= 2 && other.body.points.length < other.route.length);
  for (const p of other.body.points as RoutePoint[]) {
    assert.ok(metersFrom(p, other.route[0]) > 300);
    assert.ok(metersFrom(p, other.route[other.route.length - 1]) > 300);
  }
});

test('Hike route: friends-only, private, missing, Strava, and too-short routes share one 404', async () => {
  assert.equal((await getRoute({ visibility: 'friends', friends: true })).status, 200);
  assert.equal((await getRoute({ source: 'strava' }, OWNER)).status, 200);

  const denied = [
    await getRoute({ visibility: 'friends' }),
    await getRoute({ visibility: 'none', friends: true }),
    await getRoute({}, VIEWER, `${OWNER}/hikes/hike-2`),
    await getRoute({}, VIEWER, '33333333-3333-4333-8333-333333333333/hikes/hike-1'),
    // Sesi milik OWNER tidak boleh terbuka lewat id pengguna lain.
    await getRoute({}, VIEWER, `${VIEWER}/hikes/hike-1`),
    await getRoute({ source: 'strava' }),
    await getRoute({ route: line(4) }),
  ];
  for (const res of denied) {
    assert.equal(res.status, 404);
    assert.deepEqual(res.body, { code: 'ROUTE_NOT_FOUND' });
  }
});

test('trimRouteForPrivacy drops home even when the route passes it again', () => {
  const out = line(30);
  const lap = [...out, ...[...out].reverse(), ...line(12), ...line(12).reverse()];
  const trimmed = trimRouteForPrivacy(lap, 450);
  assert.ok(trimmed.length > 2);
  for (const p of trimmed) assert.ok(metersFrom(p, HOME) > 450);
  // Potongan terpanjang saja: tidak ada lompatan yang menyambung dua sisi rumah.
  for (let i = 1; i < trimmed.length; i++) assert.ok(metersFrom(trimmed[i - 1], trimmed[i]) < 150);
  assert.deepEqual(trimRouteForPrivacy([], 300), []);
  assert.deepEqual(trimRouteForPrivacy(line(1), 300), []);
});

test('privacyRadiusM is stable per session, varies between sessions, and depends on the secret', () => {
  const radii = Array.from({ length: 200 }, (_, i) => privacyRadiusM('rahasia', `hike-${i}`));
  assert.ok(radii.every((r) => r >= 300 && r < 600));
  assert.ok(new Set(radii).size > 190);
  assert.equal(privacyRadiusM('rahasia', 'hike-1'), radii[1]);
  assert.notEqual(privacyRadiusM('lain', 'hike-1'), radii[1]);
});

test('readRoute reads both stored shapes, keeps altitude, and ignores broken or oversized data', () => {
  const plain = Buffer.from(JSON.stringify([{ lat: -7.5, lon: 110.4 }, { lat: -7.4, lon: 110.4 }])).toString('base64');
  assert.deepEqual(readRoute([], plain), [[-7.5, 110.4, null], [-7.4, 110.4, null]]);
  const strava = [{ lat: -7.5, lon: 110.4, altitudeM: 900 }, { lat: -7.4, lon: 110.4, altitudeM: null }];
  assert.deepEqual(readRoute(strava, plain), [[-7.5, 110.4, 900], [-7.4, 110.4, null]]);
  assert.deepEqual(readRoute([[-7.5, 110.4]], gz(line(3))), line(3));
  assert.deepEqual(readRoute([[0, 0], [95, 10], ['a', 1], null, [-7.5, 110.4, 'x']], null), [[-7.5, 110.4, null]]);
  for (const broken of ['%%%', gz({ a: 1 }), Buffer.from('{').toString('base64'), gz('x'.repeat(6 * 1024 * 1024))]) {
    assert.deepEqual(readRoute(null, broken), []);
  }
});
