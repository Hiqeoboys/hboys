import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { cacheDelPrefix } from '../redis/client.js';
import { hasFullPlusSocial, normalizeUsername, USERNAME_REGEX } from '../utils/plus.js';
import { privacyRadiusM, readRoute, trimRouteForPrivacy } from '../utils/routePrivacy.js';
import { blockBetween, blockedSql, canView, officialSql, type Visibility } from '../utils/visibility.js';
import type { AppDeps } from './deps.js';

const X25519_B64_REGEX = /^[A-Za-z0-9+/]{43}=$/;

const RECENT_HIKE_COLUMNS = `id, mountain_name, trail_name, activity_type, distance_m,
                  moving_seconds, elevation_gain_m, max_elevation_m, reached_summit,
                  started_at, ended_at`;

async function checkUsernameBlockedOrTaken(
  deps: AppDeps,
  rawUsername: string,
  excludeUserId?: string,
): Promise<{ available: boolean; reason?: string; normalized: string }> {
  const clean = rawUsername.trim().toLowerCase();
  if (!USERNAME_REGEX.test(clean)) {
    return {
      available: false,
      normalized: clean,
      reason: 'Username harus 3-20 karakter (huruf kecil, angka, _ atau .).',
    };
  }

  const normalized = normalizeUsername(clean);
  const blocked = await deps.db.query<{ term: string }>(
    `SELECT term FROM public.blocked_terms
     WHERE (match_mode = 'exact' AND term = $1)
        OR (match_mode = 'substring' AND $1 LIKE '%' || term || '%')
     LIMIT 1`,
    [normalized],
  );
  if (blocked.rows.length > 0) {
    return {
      available: false,
      normalized,
      reason: 'Username tidak memenuhi kebijakan komunitas Hiqeo.',
    };
  }

  const existing = await deps.db.query<{ id: string }>(
    `SELECT id FROM public.profiles
     WHERE lower(username) = $1
       AND ($2::uuid IS NULL OR id <> $2::uuid)
     LIMIT 1`,
    [clean, excludeUserId ?? null],
  );
  if (existing.rows.length > 0) {
    return {
      available: false,
      normalized,
      reason: 'Username sudah dipakai oleh pendaki lain.',
    };
  }

  return { available: true, normalized };
}

export async function registerProfileRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  app.get(
    '/v1/profiles/me',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const uid = request.authUser!.id;
      const res = await deps.db.query(
        `SELECT id, username, public_key, full_name, avatar_url, email, birth_date::text,
                role, is_plus, plus_plan_id, plus_started_at, plus_expires_at,
                is_official, last_seen_at, username_changed_at, stats_visibility, jejak_visibility,
                student_verified_at, student_verification_method,
                student_institution_domain, created_at, updated_at
         FROM public.profiles WHERE id = $1 LIMIT 1`,
        [uid],
      );
      const row = res.rows[0];
      if (!row) return { profile: null };
      const { password_hash: _pw, ...safeRow } = row as Record<string, unknown>;
      return {
        profile: { ...safeRow, is_official: Boolean(safeRow.is_official || safeRow.role === 'admin') },
      };
    },
  );

  app.patch(
    '/v1/profiles/me',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const schema = z
        .object({
          full_name: z.string().trim().min(1).max(80).optional(),
          avatar_url: z.string().url().max(512).refine((u) => u.startsWith('https://')).optional(),
          birth_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable().optional(),
          stats_visibility: z.enum(['everyone', 'friends', 'none']).optional(),
          jejak_visibility: z.enum(['everyone', 'friends', 'none']).optional(),
          public_key: z.string().regex(X25519_B64_REGEX).optional(),
        })
        .strict();
      const body = schema.safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'INVALID_PROFILE_UPDATE' });
      }
      const d = body.data;
      const uid = request.authUser!.id;

      const updated = await deps.db.query(
        `UPDATE public.profiles
         SET
           full_name = coalesce($2, full_name),
           avatar_url = coalesce($3, avatar_url),
           birth_date = CASE WHEN $4::boolean THEN $5::date ELSE birth_date END,
           stats_visibility = coalesce($6, stats_visibility),
           public_key = coalesce($7, public_key),
           jejak_visibility = coalesce($8, jejak_visibility),
           updated_at = now()
         WHERE id = $1
         RETURNING id, username, public_key, full_name, avatar_url, email, birth_date::text,
                   role, is_plus, plus_plan_id, plus_started_at, plus_expires_at,
                   is_official, last_seen_at, username_changed_at, stats_visibility, jejak_visibility,
                   student_verified_at, student_verification_method,
                   student_institution_domain, created_at, updated_at`,
        [
          uid,
          d.full_name ?? null,
          d.avatar_url ?? null,
          d.birth_date !== undefined,
          d.birth_date ?? null,
          d.stats_visibility ?? null,
          d.public_key ?? null,
          d.jejak_visibility ?? null,
        ],
      );
      await deps.guards.invalidateUserCache(uid);
      if (d.jejak_visibility) await cacheDelPrefix(deps.redis, 'jejak:feed:');
      const row = updated.rows[0];
      if (!row) return { profile: row };
      const { password_hash: _pw, ...safeRow } = row as Record<string, unknown>;
      return {
        profile: { ...safeRow, is_official: Boolean(safeRow.is_official || safeRow.role === 'admin') },
      };
    },
  );

  app.get('/v1/profiles/username-availability', async (request, reply) => {
    const q = z.object({ username: z.string().min(1).max(32) }).strict().safeParse(request.query);
    if (!q.success) {
      return reply.code(400).send({ available: false, reason: 'Username kosong.' });
    }
    const result = await checkUsernameBlockedOrTaken(
      deps,
      q.data.username,
      request.authUser?.id,
    );
    return { available: result.available, reason: result.reason ?? null };
  });

  app.post(
    '/v1/profiles/register',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({
          username: z.string().min(3).max(20),
          publicKeyBase64: z.string().regex(X25519_B64_REGEX),
        })
        .strict()
        .safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({
          code: 'INVALID_REGISTRATION_INPUT',
          message: 'Username atau publicKey X25519 tidak valid.',
        });
      }

      const uid = request.authUser!.id;
      const check = await checkUsernameBlockedOrTaken(deps, body.data.username, uid);
      if (!check.available) {
        return reply.code(409).send({
          code: 'USERNAME_UNAVAILABLE',
          message: check.reason,
        });
      }

      const clean = body.data.username.trim().toLowerCase();
      const updated = await deps.db.query(
        `UPDATE public.profiles
         SET username = coalesce(username, $2),
             public_key = $3,
             updated_at = now()
         WHERE id = $1
         RETURNING id, username, public_key, full_name, avatar_url, email, birth_date::text,
                   role, is_plus, plus_plan_id, plus_started_at, plus_expires_at,
                   ${officialSql('profiles')} AS is_official, last_seen_at, username_changed_at, stats_visibility, jejak_visibility,
                   student_verified_at, student_verification_method,
                   student_institution_domain, created_at, updated_at`,
        [uid, clean, body.data.publicKeyBase64],
      );
      await deps.guards.invalidateUserCache(uid);
      return { profile: updated.rows[0] };
    },
  );

  app.post(
    '/v1/profiles/username',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z.object({ username: z.string().min(3).max(20) }).strict().safeParse(request.body);
      if (!body.success) {
        return reply.code(400).send({ code: 'INVALID_USERNAME' });
      }

      const uid = request.authUser!.id;
      const currentRes = await deps.db.query<{
        username: string | null;
        username_changed_at: string | null;
      }>(`SELECT username, username_changed_at FROM public.profiles WHERE id = $1`, [uid]);
      const current = currentRes.rows[0];
      if (current?.username && current.username_changed_at) {
        const diffMs = Date.now() - Date.parse(current.username_changed_at);
        if (diffMs < 7 * 86_400_000) {
          return reply.code(429).send({
            code: 'USERNAME_COOLDOWN',
            message: 'Username hanya bisa diubah 1 kali setiap 7 hari.',
          });
        }
      }

      const check = await checkUsernameBlockedOrTaken(deps, body.data.username, uid);
      if (!check.available) {
        return reply.code(409).send({
          code: 'USERNAME_UNAVAILABLE',
          message: check.reason,
        });
      }

      const clean = body.data.username.trim().toLowerCase();
      const updated = await deps.db.query(
        `UPDATE public.profiles
         SET username = $2,
             username_changed_at = now(),
             updated_at = now()
         WHERE id = $1
         RETURNING id, username, public_key, full_name, avatar_url, email, birth_date::text,
                   role, is_plus, plus_plan_id, plus_started_at, plus_expires_at,
                   ${officialSql('profiles')} AS is_official, last_seen_at, username_changed_at, stats_visibility, jejak_visibility,
                   student_verified_at, student_verification_method,
                   student_institution_domain, created_at, updated_at`,
        [uid, clean],
      );
      await deps.guards.invalidateUserCache(uid);
      return { profile: updated.rows[0] };
    },
  );

  app.post(
    '/v1/profiles/lookup',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z.object({ username: z.string().min(1).max(32) }).strict().safeParse(request.body);
      if (!body.success) return reply.code(400).send({ entry: null });

      const res = await deps.db.query<{
        id: string;
        username: string;
        public_key: string | null;
      }>(
        `SELECT id, username, public_key
         FROM public.profiles
         WHERE lower(username) = lower($1)
         LIMIT 1`,
        [body.data.username.trim()],
      );
      const row = res.rows[0];
      if (!row || !row.public_key) return { entry: null };
      return {
        entry: {
          userId: row.id,
          username: row.username,
          publicKeyBase64: row.public_key,
        },
      };
    },
  );

  app.post(
    '/v1/profiles/batch',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const body = z
        .object({ userIds: z.array(z.string().uuid()).min(1).max(100) })
        .strict()
        .safeParse(request.body);
      if (!body.success) return reply.code(400).send({ profiles: [] });

      const res = await deps.db.query<{
        id: string;
        username: string | null;
        full_name: string | null;
        avatar_url: string | null;
        last_seen_at: string | null;
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string;
        plus_expires_at: string | null;
      }>(
        `SELECT id, username, full_name, avatar_url, last_seen_at,
                ${officialSql('profiles')} AS is_official, is_plus, plus_plan_id, plus_expires_at
         FROM public.profiles
         WHERE id = ANY($1::uuid[])`,
        [body.data.userIds],
      );

      const profiles = res.rows.map((p) => ({
        ...p,
        has_plus_rim: hasFullPlusSocial(p),
      }));
      return { profiles };
    },
  );

  app.get(
    '/v1/profiles/search',
    { preHandler: deps.guards.requireAuth },
    async (request) => {
      const q = z
        .object({
          q: z.string().trim().min(1).max(32),
          limit: z.coerce.number().int().min(1).max(15).default(15),
        })
        .strict()
        .safeParse(request.query);
      if (!q.success) return { users: [] };

      const pattern = `${q.data.q.toLowerCase()}%`;
      const res = await deps.db.query<{
        id: string;
        username: string;
        full_name: string | null;
        avatar_url: string | null;
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string;
        plus_expires_at: string | null;
      }>(
        `SELECT id, username, full_name, avatar_url, ${officialSql('profiles')} AS is_official,
                is_plus, plus_plan_id, plus_expires_at
         FROM public.profiles
         WHERE username IS NOT NULL
           AND lower(username) LIKE $1
           AND id <> $2
           AND NOT ${blockedSql('$2', 'profiles.id')}
         ORDER BY lower(username) ASC
         LIMIT $3`,
        [pattern, request.authUser!.id, q.data.limit],
      );
      return {
        users: res.rows.map((p) => ({
          ...p,
          has_plus_rim: hasFullPlusSocial(p),
        })),
      };
    },
  );

  app.get(
    '/v1/profiles/:userId',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z.object({ userId: z.string().uuid() }).strict().safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_USER_ID' });

      const targetId = params.data.userId;
      const viewerId = request.authUser!.id;

      const pRes = await deps.db.query<{
        id: string;
        username: string | null;
        full_name: string | null;
        avatar_url: string | null;
        role: 'user' | 'moderator' | 'admin';
        is_official: boolean;
        is_plus: boolean;
        plus_plan_id: string;
        plus_expires_at: string | null;
        stats_visibility: Visibility;
        jejak_visibility: Visibility;
        last_seen_at: string | null;
      }>(
        `SELECT id, username, full_name, avatar_url, role, is_official,
                is_plus, plus_plan_id, plus_expires_at, stats_visibility, jejak_visibility, last_seen_at
         FROM public.profiles WHERE id = $1 LIMIT 1`,
        [targetId],
      );
      const profile = pRes.rows[0];
      const block = await blockBetween(deps.db, viewerId, targetId);
      // Yang memblokir tetap melihat nama supaya bisa membuka blokir; yang diblokir tidak diberi tahu.
      if (!profile || (block.byOther && !block.byViewer)) {
        return reply.code(404).send({ code: 'PROFILE_NOT_FOUND' });
      }

      const canViewStats =
        !block.byViewer && (await canView(deps.db, viewerId, targetId, profile.stats_visibility));

      let stats = {
        mountains_climbed: 0,
        total_distance_m: 0,
        total_moving_seconds: 0,
        recent_hikes: [] as unknown[],
      };

      if (canViewStats) {
        const aggRes = await deps.db.query<{
          mountains_climbed: number;
          total_distance_m: number;
          total_moving_seconds: number;
        }>(
          `SELECT
             count(DISTINCT coalesce(nullif(btrim(mountain_name), ''), id))::int AS mountains_climbed,
             coalesce(sum(distance_m), 0)::double precision AS total_distance_m,
             coalesce(sum(moving_seconds), 0)::int AS total_moving_seconds
           FROM public.hike_sessions
           WHERE user_id = $1 AND activity_type = 'hiking'`,
          [targetId],
        );
        const recentRes = await deps.db.query(
          // Ketentuan API Strava melarang aktivitasnya ditampilkan ke pengguna lain.
          `SELECT ${RECENT_HIKE_COLUMNS},
                  COALESCE((route_polyline_b64 IS NOT NULL OR jsonb_array_length(route_points) >= 2)
                    AND ($2::boolean OR source <> 'strava'), false) AS has_route
           FROM public.hike_sessions
           WHERE user_id = $1
           ORDER BY started_at DESC
           LIMIT 10`,
          [targetId, targetId === viewerId],
        );
        if (aggRes.rows[0]) {
          stats = { ...aggRes.rows[0], recent_hikes: recentRes.rows };
        }
      }

      return {
        profile: {
          ...profile,
          is_official: Boolean(profile.is_official || profile.role === 'admin'),
          has_plus_rim: hasFullPlusSocial(profile),
          can_view_stats: canViewStats,
          blocked_by_me: block.byViewer,
          ...stats,
        },
      };
    },
  );

  // Semua penolakan dijawab 404 yang sama supaya keberadaan sesi orang lain tidak bisa ditebak.
  app.get(
    '/v1/profiles/:userId/hikes/:hikeId/route',
    { preHandler: deps.guards.requireAuth },
    async (request, reply) => {
      const params = z
        .object({ userId: z.string().uuid(), hikeId: z.string().min(1).max(128) })
        .strict()
        .safeParse(request.params);
      if (!params.success) return reply.code(400).send({ code: 'INVALID_ROUTE_ID' });

      const { userId, hikeId } = params.data;
      const viewerId = request.authUser!.id;
      const isOwner = userId === viewerId;
      const notFound = () => reply.code(404).send({ code: 'ROUTE_NOT_FOUND' });

      const target = await deps.db.query<{ id: string; stats_visibility: Visibility }>(
        `SELECT id, stats_visibility FROM public.profiles WHERE id = $1 LIMIT 1`,
        [userId],
      );
      if (!target.rows[0]) return notFound();
      const block = await blockBetween(deps.db, viewerId, userId);
      if (block.byViewer || block.byOther) return notFound();
      if (!(await canView(deps.db, viewerId, userId, target.rows[0].stats_visibility))) return notFound();

      const res = await deps.db.query<{
        source: string;
        route_points: unknown;
        route_polyline_b64: string | null;
      }>(
        `SELECT ${RECENT_HIKE_COLUMNS}, source, route_points, route_polyline_b64
         FROM public.hike_sessions
         WHERE id = $1 AND user_id = $2
         LIMIT 1`,
        [hikeId, userId],
      );
      if (!res.rows[0]) return notFound();
      const { source, route_points, route_polyline_b64, ...hike } = res.rows[0];
      if (!isOwner && source === 'strava') return notFound();

      const route = readRoute(route_points, route_polyline_b64);
      const points = isOwner
        ? route
        : trimRouteForPrivacy(route, privacyRadiusM(deps.env.JWT_ACCESS_SECRET, hikeId));
      if (points.length < 2) return notFound();
      return { hike, points };
    },
  );
}
