-- ============================================================================
-- HIQEO 2.1 - POLISH 6: ENRICH PUBLIC CLIMBER ACTIVITY HISTORY & RPC
-- ============================================================================
-- 1. Ensures `public.hike_sessions` stores full telemetry (`calories`, `steps`,
--    `avg_pace_sec_per_km`, simplified `route_points` jsonb, `created_at`)
--    alongside `mountain_name`, `trail_name`, `elevation_gain_m`, `max_elevation_m`.
-- 2. Adds non-destructive check constraints & composite ordering index.
-- 3. Updates SECURITY DEFINER RPC `public.get_climber_public_profile(uuid)`
--    so `recent_history` returns complete telemetry + route points while strictly
--    enforcing `profiles.stats_visibility` ('everyone' | 'friends' | 'none').
-- ============================================================================

-- 1. Add telemetry & route preview columns idempotently
alter table if exists public.hike_sessions
  add column if not exists calories double precision,
  add column if not exists steps integer,
  add column if not exists avg_pace_sec_per_km double precision,
  add column if not exists route_points jsonb,
  add column if not exists created_at timestamptz not null default now();

-- Backfill avg_pace_sec_per_km where absent on valid historical rows
update public.hike_sessions
set avg_pace_sec_per_km = (moving_seconds::double precision / (distance_m / 1000.0))
where avg_pace_sec_per_km is null
  and coalesce(distance_m, 0) >= 50
  and coalesce(moving_seconds, 0) > 0;

do $$
begin
  if to_regclass('public.hike_sessions') is not null then
    alter table public.hike_sessions
      drop constraint if exists hike_sessions_calories_nonneg;
    alter table public.hike_sessions
      add constraint hike_sessions_calories_nonneg
      check (calories is null or calories >= 0);

    alter table public.hike_sessions
      drop constraint if exists hike_sessions_steps_nonneg;
    alter table public.hike_sessions
      add constraint hike_sessions_steps_nonneg
      check (steps is null or steps >= 0);

    alter table public.hike_sessions
      drop constraint if exists hike_sessions_avg_pace_pos;
    alter table public.hike_sessions
      add constraint hike_sessions_avg_pace_pos
      check (avg_pace_sec_per_km is null or avg_pace_sec_per_km > 0);

    alter table public.hike_sessions
      drop constraint if exists hike_sessions_route_points_array;
    alter table public.hike_sessions
      add constraint hike_sessions_route_points_array
      check (route_points is null or jsonb_typeof(route_points) = 'array');

    create index if not exists idx_hike_sessions_user_activity_order
      on public.hike_sessions (user_id, coalesce(ended_at, started_at) desc);
  end if;
end;
$$;

-- 2. Enriched SECURITY DEFINER RPC for Climber Public Profile
drop function if exists public.get_climber_public_profile(uuid);
create or replace function public.get_climber_public_profile(
  p_target_user_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_profile record;
  v_is_owner boolean := false;
  v_is_friend boolean := false;
  v_visibility text := 'everyone';
  v_can_view_stats boolean := false;
  v_has_plus_badge boolean := false;
  v_is_ultima boolean := false;
  v_stats jsonb := null;
  v_recent_history jsonb := '[]'::jsonb;
begin
  if v_caller is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if p_target_user_id is null then
    return null;
  end if;

  select
    p.id,
    p.username::text as username,
    p.full_name::text as full_name,
    p.avatar_url::text as avatar_url,
    coalesce(p.is_plus, false) as is_plus,
    p.plus_plan_id::text as plus_plan_id,
    p.plus_expires_at,
    coalesce(p.is_official, false) as is_official,
    coalesce(nullif(btrim(p.stats_visibility::text), ''), 'everyone') as stats_visibility
  into v_profile
  from public.profiles p
  where p.id = p_target_user_id;

  if not found then
    return null;
  end if;

  v_is_owner := (v_caller = p_target_user_id);

  if not v_is_owner and to_regclass('public.friendships') is not null then
    select exists (
      select 1
      from public.friendships f
      where f.status = 'accepted'
        and (
          (f.requester_id = v_caller and f.addressee_id = p_target_user_id)
          or (f.requester_id = p_target_user_id and f.addressee_id = v_caller)
        )
    ) into v_is_friend;
  end if;

  v_visibility := case
    when v_profile.stats_visibility in ('everyone', 'friends', 'none')
      then v_profile.stats_visibility
    else 'everyone'
  end;

  v_can_view_stats :=
    v_is_owner
    or v_visibility = 'everyone'
    or (v_visibility = 'friends' and v_is_friend);

  v_has_plus_badge := public.has_full_plus_social(v_profile.id);
  v_is_ultima := v_profile.is_plus
    and (
      v_profile.plus_expires_at is null
      or lower(coalesce(v_profile.plus_plan_id, '')) in ('lifetime', 'founding', 'ultima')
    );

  if v_can_view_stats and to_regclass('public.hike_sessions') is not null then
    select jsonb_build_object(
      'mountains_climbed',
      coalesce(
        count(
          distinct coalesce(
            nullif(lower(btrim(hs.mountain_id)), ''),
            nullif(lower(btrim(hs.mountain_name)), ''),
            hs.id::text
          )
        ) filter (where coalesce(hs.activity_type, 'hiking') = 'hiking'),
        0
      )::integer,
      'total_distance_m',
      coalesce(sum(hs.distance_m), 0)::double precision,
      'total_moving_seconds',
      coalesce(sum(hs.moving_seconds), 0)::bigint,
      'highest_elevation_m',
      coalesce(
        max(hs.max_elevation_m) filter (where coalesce(hs.activity_type, 'hiking') = 'hiking'),
        max(hs.max_elevation_m),
        0
      )::double precision
    )
    into v_stats
    from public.hike_sessions hs
    where hs.user_id = p_target_user_id;

    select coalesce(
      jsonb_agg(
        jsonb_build_object(
          'id', item.id,
          'activity_type', item.activity_type,
          'title', item.title,
          'mountain_name', item.mountain_name,
          'trail_name', item.trail_name,
          'distance_m', item.distance_m,
          'distance_km', round((item.distance_m / 1000.0)::numeric, 2)::double precision,
          'moving_seconds', item.moving_seconds,
          'duration_seconds', item.moving_seconds,
          'avg_pace_sec_per_km', item.avg_pace_sec_per_km,
          'calories', item.calories,
          'steps', item.steps,
          'elevation_gain_m', item.elevation_gain_m,
          'max_elevation_m', item.max_elevation_m,
          'route_points', item.route_points,
          'route_polyline_b64', item.route_polyline_b64,
          'started_at', item.started_at,
          'ended_at', item.ended_at,
          'created_at', item.created_at
        )
        order by coalesce(item.ended_at, item.started_at) desc
      ),
      '[]'::jsonb
    )
    into v_recent_history
    from (
      select
        hs.id::text as id,
        coalesce(nullif(btrim(hs.activity_type::text), ''), 'hiking') as activity_type,
        case
          when coalesce(nullif(btrim(hs.activity_type::text), ''), 'hiking') = 'jogging'
            then 'Catatan Jogging'
          else coalesce(nullif(btrim(hs.mountain_name::text), ''), 'Pendakian Gunung')
        end as title,
        nullif(btrim(hs.mountain_name::text), '') as mountain_name,
        nullif(btrim(hs.trail_name::text), '') as trail_name,
        coalesce(hs.distance_m, 0)::double precision as distance_m,
        coalesce(hs.moving_seconds, 0)::bigint as moving_seconds,
        coalesce(
          hs.avg_pace_sec_per_km,
          case
            when coalesce(hs.distance_m, 0) >= 50 and coalesce(hs.moving_seconds, 0) > 0
              then (hs.moving_seconds::double precision / (hs.distance_m / 1000.0))
            else null
          end
        )::double precision as avg_pace_sec_per_km,
        hs.calories::double precision as calories,
        hs.steps::integer as steps,
        coalesce(hs.elevation_gain_m, 0)::double precision as elevation_gain_m,
        hs.max_elevation_m::double precision as max_elevation_m,
        hs.route_points,
        hs.route_polyline_b64::text as route_polyline_b64,
        hs.started_at,
        hs.ended_at,
        coalesce(hs.created_at, hs.started_at) as created_at
      from public.hike_sessions hs
      where hs.user_id = p_target_user_id
      order by coalesce(hs.ended_at, hs.started_at) desc
      limit 20
    ) as item;
  else
    v_stats := null;
    v_recent_history := '[]'::jsonb;
  end if;

  return jsonb_build_object(
    'user_id', v_profile.id,
    'username', v_profile.username,
    'full_name', coalesce(nullif(btrim(v_profile.full_name), ''), v_profile.username),
    'avatar_url', v_profile.avatar_url,
    'is_plus', v_profile.is_plus,
    'has_plus_badge', v_has_plus_badge,
    'plus_plan_id', v_profile.plus_plan_id,
    'is_ultima', v_is_ultima,
    'is_official', v_profile.is_official,
    'is_owner', v_is_owner,
    'is_friend', v_is_friend,
    'stats_visibility', v_visibility,
    'can_view_stats', v_can_view_stats,
    'stats', v_stats,
    'recent_history', v_recent_history
  );
end;
$$;

revoke all on function public.get_climber_public_profile(uuid) from public, anon;
grant execute on function public.get_climber_public_profile(uuid) to authenticated, service_role;

notify pgrst, 'reload schema';
