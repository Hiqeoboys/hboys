import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../db/pool.js';
import type { AppDeps } from './deps.js';

export const VALID_BADGE_IDS = [
  'hobbit_adventure',
  'high_ground',
  'limgrave_caelid',
  'no_waypoint',
  'climb_em_all',
  'lima_cm',
  'erdtree_height',
  'foolish_ambitions',
  'porter_bridges',
  'walk_mordor',
  'marauder_map',
  'spawn_point',
  'balanced_thanos',
  'vibranium_knees',
  'bonfire_lit',
  'bravo_six',
  'chihiro_lantern',
  'yuru_camp',
  'miller_planet',
  'carl_balloons',
  'run_forrest',
  'saitama_steps',
  'training_arc',
  'cj_stamina',
  'arrow_knee',
] as const;

export const MAX_PINNED_BADGES = 3;

const badgeIdSchema = z.enum(VALID_BADGE_IDS);

const isoDatetimeSchema = z
  .string()
  .min(8)
  .max(64)
  .refine((v) => Number.isFinite(Date.parse(v)), {
    message: 'Format timestamp ISO tidak valid.',
  });

const streakPayloadSchema = z
  .object({
    weekly_current: z.number().int().min(0).max(520),
    weekly_longest: z.number().int().min(0).max(520),
    weekly_status: z.enum(['ACTIVE', 'AT_RISK', 'SHIELDED', 'INACTIVE', 'BROKEN']),
    has_recovery_shield: z.boolean(),
    shield_earned_session_id: z.string().max(128).nullable().optional(),
    monthly_current: z.number().int().min(0).max(600),
    monthly_longest: z.number().int().min(0).max(600),
    monthly_status: z.enum(['ACTIVE', 'AT_RISK', 'INACTIVE', 'BROKEN']),
    computed_at: isoDatetimeSchema,
  })
  .strict();

const unlockedBadgePayloadSchema = z
  .object({
    badge_id: badgeIdSchema,
    unlocked_at: isoDatetimeSchema,
    session_id: z.string().max(128).nullable().optional(),
    mountain_name: z.string().max(160).nullable().optional(),
    is_pinned: z.boolean().optional(),
  })
  .strict();

const syncAchievementsSchema = z
  .object({
    streak: streakPayloadSchema,
    unlocked_badges: z.array(unlockedBadgePayloadSchema).max(VALID_BADGE_IDS.length),
    pinned_badge_ids: z.array(badgeIdSchema).max(MAX_PINNED_BADGES).optional(),
  })
  .strict();

const patchPinsSchema = z
  .object({
    badge_ids: z.array(badgeIdSchema),
  })
  .strict();

interface StreakRow {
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

interface UnlockedBadgeRow {
  badge_id: string;
  unlocked_at: string;
  session_id: string | null;
  mountain_name: string | null;
  is_pinned: boolean;
}

export async function registerAchievementRoutes(
  app: FastifyInstance,
  deps: AppDeps,
): Promise<void> {
  const prefixes = ['/api', '/v1'] as const;

  for (const prefix of prefixes) {
    app.post(
      `${prefix}/achievements/sync`,
      { preHandler: deps.guards.requireAuth },
      async (request, reply) => {
        const parsed = syncAchievementsSchema.safeParse(request.body);
        if (!parsed.success) {
          return reply.code(400).send({
            code: 'INVALID_ACHIEVEMENTS_PAYLOAD',
            message: 'Payload pencapaian atau streak tidak valid.',
          });
        }

        const uid = request.authUser!.id;
        const { streak, unlocked_badges, pinned_badge_ids } = parsed.data;

        const dedupedBadges = new Map<
          (typeof VALID_BADGE_IDS)[number],
          z.infer<typeof unlockedBadgePayloadSchema>
        >();
        for (const item of unlocked_badges) {
          dedupedBadges.set(item.badge_id, item);
        }

        const badgeList = [...dedupedBadges.values()];
        const unlockedIdSet = new Set<string>(badgeList.map((b) => b.badge_id));

        const result = await withTransaction(deps.db, async (tx) => {
          const streakRes = await tx.query<StreakRow>(
            `INSERT INTO public.user_streak_summaries (
               user_id, weekly_current, weekly_longest, weekly_status,
               has_recovery_shield, shield_earned_session_id,
               monthly_current, monthly_longest, monthly_status,
               computed_at, updated_at
             ) VALUES (
               $1, $2, $3, $4,
               $5, $6,
               $7, $8, $9,
               $10::timestamptz, now()
             )
             ON CONFLICT (user_id) DO UPDATE SET
               weekly_current = excluded.weekly_current,
               weekly_longest = greatest(public.user_streak_summaries.weekly_longest, excluded.weekly_longest),
               weekly_status = excluded.weekly_status,
               has_recovery_shield = excluded.has_recovery_shield,
               shield_earned_session_id = excluded.shield_earned_session_id,
               monthly_current = excluded.monthly_current,
               monthly_longest = greatest(public.user_streak_summaries.monthly_longest, excluded.monthly_longest),
               monthly_status = excluded.monthly_status,
               computed_at = excluded.computed_at,
               updated_at = now()
             RETURNING user_id, weekly_current, weekly_longest, weekly_status,
                       has_recovery_shield, shield_earned_session_id,
                       monthly_current, monthly_longest, monthly_status,
                       computed_at, updated_at`,
            [
              uid,
              streak.weekly_current,
              Math.max(streak.weekly_longest, streak.weekly_current),
              streak.weekly_status,
              streak.has_recovery_shield,
              streak.shield_earned_session_id ?? null,
              streak.monthly_current,
              Math.max(streak.monthly_longest, streak.monthly_current),
              streak.monthly_status,
              streak.computed_at,
            ],
          );

          let effectivePinnedIds: string[];
          if (pinned_badge_ids !== undefined) {
            effectivePinnedIds = [...new Set(pinned_badge_ids)]
              .filter((id) => unlockedIdSet.has(id))
              .slice(0, MAX_PINNED_BADGES);
          } else {
            const explicitFromItems = badgeList
              .filter((b) => b.is_pinned === true)
              .map((b) => b.badge_id);
            if (explicitFromItems.length > 0) {
              effectivePinnedIds = [...new Set(explicitFromItems)].slice(0, MAX_PINNED_BADGES);
            } else {
              const existingPins = await tx.query<{ badge_id: string }>(
                `SELECT badge_id FROM public.user_unlocked_badges
                 WHERE user_id = $1 AND is_pinned = true`,
                [uid],
              );
              effectivePinnedIds = existingPins.rows
                .map((r) => r.badge_id)
                .filter((id) => unlockedIdSet.has(id))
                .slice(0, MAX_PINNED_BADGES);
            }
          }
          const pinnedSet = new Set<string>(effectivePinnedIds);

          // Reset pins first to avoid transient trigger violation while reordering upserts.
          await tx.query(
            `UPDATE public.user_unlocked_badges SET is_pinned = false WHERE user_id = $1`,
            [uid],
          );

          if (badgeList.length === 0) {
            await tx.query(
              `DELETE FROM public.user_unlocked_badges WHERE user_id = $1`,
              [uid],
            );
          } else {
            await tx.query(
              `DELETE FROM public.user_unlocked_badges
               WHERE user_id = $1 AND NOT (badge_id = ANY($2::text[]))`,
              [uid, badgeList.map((b) => b.badge_id)],
            );

            for (const item of badgeList) {
              await tx.query(
                `INSERT INTO public.user_unlocked_badges (
                   user_id, badge_id, unlocked_at, session_id, mountain_name, is_pinned
                 ) VALUES ($1, $2, $3::timestamptz, $4, $5, $6)
                 ON CONFLICT (user_id, badge_id) DO UPDATE SET
                   unlocked_at = excluded.unlocked_at,
                   session_id = excluded.session_id,
                   mountain_name = excluded.mountain_name,
                   is_pinned = excluded.is_pinned`,
                [
                  uid,
                  item.badge_id,
                  item.unlocked_at,
                  item.session_id ?? null,
                  item.mountain_name ?? null,
                  pinnedSet.has(item.badge_id),
                ],
              );
            }
          }

          return {
            streak: streakRes.rows[0] ?? {
              user_id: uid,
              weekly_current: streak.weekly_current,
              weekly_longest: Math.max(streak.weekly_longest, streak.weekly_current),
              weekly_status: streak.weekly_status,
              has_recovery_shield: streak.has_recovery_shield,
              shield_earned_session_id: streak.shield_earned_session_id ?? null,
              monthly_current: streak.monthly_current,
              monthly_longest: Math.max(streak.monthly_longest, streak.monthly_current),
              monthly_status: streak.monthly_status,
              computed_at: streak.computed_at,
              updated_at: new Date().toISOString(),
            },
            pinnedBadgeIds: effectivePinnedIds,
            unlockedBadges: badgeList.map((b) => ({
              badge_id: b.badge_id,
              unlocked_at: b.unlocked_at,
              session_id: b.session_id ?? null,
              mountain_name: b.mountain_name ?? null,
              is_pinned: pinnedSet.has(b.badge_id),
            })),
          };
        });

        return {
          ok: true,
          server_time: new Date().toISOString(),
          streak: result.streak,
          unlocked_badges: result.unlockedBadges,
          pinned_badge_ids: result.pinnedBadgeIds,
        };
      },
    );

    app.patch(
      `${prefix}/achievements/pins`,
      { preHandler: deps.guards.requireAuth },
      async (request, reply) => {
        const parsed = patchPinsSchema.safeParse(request.body);
        if (!parsed.success) {
          return reply.code(400).send({
            code: 'INVALID_PIN_PAYLOAD',
            message: 'Daftar badge_ids tidak valid.',
          });
        }

        const uniqueIds = [...new Set(parsed.data.badge_ids)];
        if (uniqueIds.length > MAX_PINNED_BADGES) {
          return reply.code(400).send({
            code: 'MAX_PINNED_BADGES_EXCEEDED',
            message: 'Maksimal 3 lencana dapat disematkan ke profil.',
          });
        }

        const uid = request.authUser!.id;
        const outcome = await withTransaction(deps.db, async (tx) => {
          if (uniqueIds.length > 0) {
            const owned = await tx.query<{ badge_id: string }>(
              `SELECT badge_id FROM public.user_unlocked_badges
               WHERE user_id = $1 AND badge_id = ANY($2::text[])`,
              [uid, uniqueIds],
            );
            const ownedSet = new Set(owned.rows.map((r) => r.badge_id));
            const missing = uniqueIds.filter((id) => !ownedSet.has(id));
            if (missing.length > 0) {
              return { ok: false as const, missing };
            }
          }

          await tx.query(
            `UPDATE public.user_unlocked_badges
             SET is_pinned = false
             WHERE user_id = $1`,
            [uid],
          );
          if (uniqueIds.length > 0) {
            await tx.query(
              `UPDATE public.user_unlocked_badges
               SET is_pinned = true
               WHERE user_id = $1 AND badge_id = ANY($2::text[])`,
              [uid, uniqueIds],
            );
          }

          return { ok: true as const, pinnedBadgeIds: uniqueIds };
        });

        if (!outcome.ok) {
          return reply.code(400).send({
            code: 'BADGE_NOT_UNLOCKED',
            message: 'Hanya lencana yang sudah terbuka yang bisa disematkan.',
            missing_badge_ids: outcome.missing,
          });
        }

        return {
          ok: true,
          pinned_badge_ids: outcome.pinnedBadgeIds,
        };
      },
    );

    app.get(
      `${prefix}/users/:userId/achievements`,
      { preHandler: deps.guards.requireAuth },
      async (request, reply) => {
        const params = z.object({ userId: z.string().uuid() }).strict().safeParse(request.params);
        if (!params.success) {
          return reply.code(400).send({ code: 'INVALID_USER_ID' });
        }

        const targetId = params.data.userId;
        const viewerId = request.authUser!.id;

        const profileRes = await deps.db.query<{
          id: string;
          stats_visibility: 'everyone' | 'friends' | 'none' | null;
        }>(
          `SELECT id, stats_visibility FROM public.profiles WHERE id = $1 LIMIT 1`,
          [targetId],
        );
        const target = profileRes.rows[0];
        if (!target) {
          return reply.code(404).send({ code: 'PROFILE_NOT_FOUND' });
        }

        const visibility = target.stats_visibility ?? 'everyone';
        let canView = targetId === viewerId || visibility === 'everyone';
        if (!canView && visibility === 'friends') {
          const fr = await deps.db.query<{ status: string }>(
            `SELECT status FROM public.friendships
             WHERE least(requester_id, addressee_id) = least($1::uuid, $2::uuid)
               AND greatest(requester_id, addressee_id) = greatest($1::uuid, $2::uuid)
               AND status = 'accepted'
             LIMIT 1`,
            [viewerId, targetId],
          );
          canView = fr.rows.length > 0;
        }

        if (!canView) {
          return {
            can_view: false,
            server_time: new Date().toISOString(),
            streak: null,
            pinned_badges: [],
            unlocked_badges: [],
            unlocked_count: 0,
            total_badges: VALID_BADGE_IDS.length,
          };
        }

        const streakRes = await deps.db.query<StreakRow>(
          `SELECT user_id, weekly_current, weekly_longest, weekly_status,
                  has_recovery_shield, shield_earned_session_id,
                  monthly_current, monthly_longest, monthly_status,
                  computed_at, updated_at
           FROM public.user_streak_summaries
           WHERE user_id = $1
           LIMIT 1`,
          [targetId],
        );

        const badgesRes = await deps.db.query<UnlockedBadgeRow>(
          `SELECT badge_id, unlocked_at, session_id, mountain_name, is_pinned
           FROM public.user_unlocked_badges
           WHERE user_id = $1
           ORDER BY is_pinned DESC, unlocked_at DESC`,
          [targetId],
        );

        const unlockedBadges = badgesRes.rows;
        const pinnedBadges = unlockedBadges
          .filter((b) => b.is_pinned)
          .slice(0, MAX_PINNED_BADGES);

        return {
          can_view: true,
          server_time: new Date().toISOString(),
          streak: streakRes.rows[0] ?? {
            user_id: targetId,
            weekly_current: 0,
            weekly_longest: 0,
            weekly_status: 'INACTIVE',
            has_recovery_shield: false,
            shield_earned_session_id: null,
            monthly_current: 0,
            monthly_longest: 0,
            monthly_status: 'INACTIVE',
            computed_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          },
          pinned_badges: pinnedBadges,
          unlocked_badges: unlockedBadges,
          unlocked_count: unlockedBadges.length,
          total_badges: VALID_BADGE_IDS.length,
        };
      },
    );
  }
}
