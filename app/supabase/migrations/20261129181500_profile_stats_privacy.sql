-- ============================================================================
-- HIQEO 2.1 - POLISH 4: PROFILE STATS & ACTIVITY HISTORY PRIVACY + RPC
-- ============================================================================
-- 1. Adds `public.profiles.stats_visibility` ('everyone' | 'friends' | 'none')
-- 2. Grants safe self-update on `stats_visibility` under owner-only RLS
-- 3. Adds composite indexes on `public.friendships` for pair lookups
-- 4. Creates SECURITY DEFINER RPC `public.get_climber_public_profile(uuid)`
--    that enforces visibility in SQL and omits stats & history when private
-- 5. Updates `public.user_public_profile(uuid)` to obey the same privacy rules
-- ============================================================================

-- 1. Add `stats_visibility` column + constraint idempotently
alter table if exists public.profiles
  add column if not exists stats_visibility text not null default 'everyone';

update public.profiles
set stats_visibility = 'everyone'
where stats_visibility is null
   or stats_visibility not in ('everyone', 'friends', 'none');

do $$
begin
  if to_regclass('public.profiles') is not null then
    alter table public.profiles
      drop constraint if exists profiles_stats_visibility_check;
    alter table public.profiles
      add constraint profiles_stats_visibility_check
      check (stats_visibility in ('everyone', 'friends', 'none'));

    -- 2. Allow owner to update `stats_visibility` while keeping sensitive columns locked
    grant update (stats_visibility)
      on table public.profiles to authenticated;

    drop policy if exists profiles_self_update_safe on public.profiles;
    create policy profiles_self_update_safe
      on public.profiles
      for update
      to authenticated
      using (id = (select auth.uid()))
      with check (id = (select auth.uid()));
  end if;
end;
$$;

-- 3. Composite indexes on `public.friendships` for bidirectional accepted-friend lookups
do $$
begin
  if to_regclass('public.friendships') is not null then
    create index if not exists idx_friendships_pair_status
      on public.friendships (requester_id, addressee_id, status);
    create index if not exists idx_friendships_addressee_requester_status
      on public.friendships (addressee_id, requester_id, status);
  end if;
end;
$$;

-- 4. Full climber public profile RPC with stats, recent public history, and privacy gate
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
        count(distinct lower(coalesce(nullif(btrim(hs.mountain_name), ''), hs.id::text)))
          filter (where coalesce(hs.activity_type, 'hiking') = 'hiking'),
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
          'mountain_name', item.mountain_name,
          'trail_name', item.trail_name,
          'distance_m', item.distance_m,
          'moving_seconds', item.moving_seconds,
          'elevation_gain_m', item.elevation_gain_m,
          'max_elevation_m', item.max_elevation_m,
          'started_at', item.started_at,
          'ended_at', item.ended_at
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
        hs.mountain_name::text as mountain_name,
        hs.trail_name::text as trail_name,
        coalesce(hs.distance_m, 0)::double precision as distance_m,
        coalesce(hs.moving_seconds, 0)::bigint as moving_seconds,
        coalesce(hs.elevation_gain_m, 0)::double precision as elevation_gain_m,
        hs.max_elevation_m::double precision as max_elevation_m,
        hs.started_at,
        hs.ended_at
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

-- 5. Keep legacy `user_public_profile(uuid)` consistent with privacy rules
drop function if exists public.user_public_profile(uuid);
create or replace function public.user_public_profile(p_user_id uuid)
returns table (
  user_id uuid,
  username text,
  full_name text,
  avatar_url text,
  has_plus_badge boolean,
  mountains_climbed integer,
  total_distance_m double precision,
  total_moving_seconds bigint,
  plus_plan_id text,
  is_ultima boolean,
  is_official boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_is_owner boolean := false;
  v_is_friend boolean := false;
begin
  if v_caller is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  v_is_owner := (v_caller = p_user_id);

  if not v_is_owner and to_regclass('public.friendships') is not null then
    select exists (
      select 1
      from public.friendships f
      where f.status = 'accepted'
        and (
          (f.requester_id = v_caller and f.addressee_id = p_user_id)
          or (f.requester_id = p_user_id and f.addressee_id = v_caller)
        )
    ) into v_is_friend;
  end if;

  return query
    select
      p.id as user_id,
      p.username::text as username,
      coalesce(nullif(btrim(p.full_name), ''), p.username::text) as full_name,
      p.avatar_url,
      public.has_full_plus_social(p.id) as has_plus_badge,
      case
        when v_is_owner
             or coalesce(p.stats_visibility, 'everyone') = 'everyone'
             or (coalesce(p.stats_visibility, 'everyone') = 'friends' and v_is_friend)
          then coalesce(
            count(distinct lower(coalesce(nullif(btrim(hs.mountain_name), ''), hs.id::text)))
              filter (where hs.id is not null and coalesce(hs.activity_type, 'hiking') = 'hiking'),
            0
          )::integer
        else 0
      end as mountains_climbed,
      case
        when v_is_owner
             or coalesce(p.stats_visibility, 'everyone') = 'everyone'
             or (coalesce(p.stats_visibility, 'everyone') = 'friends' and v_is_friend)
          then coalesce(sum(hs.distance_m), 0)::double precision
        else 0::double precision
      end as total_distance_m,
      case
        when v_is_owner
             or coalesce(p.stats_visibility, 'everyone') = 'everyone'
             or (coalesce(p.stats_visibility, 'everyone') = 'friends' and v_is_friend)
          then coalesce(sum(hs.moving_seconds), 0)::bigint
        else 0::bigint
      end as total_moving_seconds,
      p.plus_plan_id,
      (
        p.is_plus = true
        and (
          p.plus_expires_at is null
          or lower(coalesce(p.plus_plan_id, '')) in ('lifetime', 'founding', 'ultima')
        )
      ) as is_ultima,
      p.is_official
    from public.profiles p
    left join public.hike_sessions hs on hs.user_id = p.id
    where p.id = p_user_id
    group by
      p.id,
      p.username,
      p.full_name,
      p.avatar_url,
      p.plus_plan_id,
      p.is_plus,
      p.plus_expires_at,
      p.is_official,
      p.stats_visibility;
end;
$$;

revoke all on function public.user_public_profile(uuid) from public, anon;
grant execute on function public.user_public_profile(uuid) to authenticated, service_role;

notify pgrst, 'reload schema';
