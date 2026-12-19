-- Hiqeo Migration 0024 (PostgreSQL 16 Self-Hosted AWS EC2, Idempotent)
-- 1. Enforce minimum distance on new hike_sessions inserts/updates (NOT VALID so legacy rows don't block migration):
--    - hiking: distance_m > 1000
--    - jogging: distance_m >= 500
-- 2. Align guard_hike_sessions_integrity(), leaderboard_rankings(), and partial leaderboard index with distance_m > 1000.

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'chk_hike_sessions_min_distance'
      and conrelid = 'public.hike_sessions'::regclass
  ) then
    alter table public.hike_sessions
      add constraint chk_hike_sessions_min_distance
      check (
        (coalesce(activity_type, 'hiking') = 'jogging' and distance_m >= 500.0::double precision)
        or (coalesce(activity_type, 'hiking') <> 'jogging' and distance_m > 1000.0::double precision)
      ) not valid;
  end if;
end $$;

create or replace function public.guard_hike_sessions_integrity()
returns trigger
language plpgsql
as $$
declare
  v_start_tol double precision;
  v_summit_tol double precision;
begin
  if coalesce(new.source, 'hiqeo') = 'hiqeo'
     and coalesce(new.activity_type, 'hiking') = 'hiking'
     and new.trail_distance_m is not null
     and new.trail_distance_m > 0 then
    v_start_tol := least(1000.0::double precision, greatest(150.0::double precision, new.trail_distance_m * 0.12));
    v_summit_tol := least(350.0::double precision, greatest(100.0::double precision, new.trail_distance_m * 0.08));
    new.start_tolerance_m := v_start_tol;
    new.summit_tolerance_m := v_summit_tol;

    new.leaderboard_eligible := (
      coalesce(new.leaderboard_eligible, true) = true
      and coalesce(new.reached_summit, false) = true
      and new.start_distance_m is not null
      and new.start_distance_m >= 0
      and new.start_distance_m <= v_start_tol
      and new.summit_distance_m is not null
      and new.summit_distance_m >= 0
      and new.summit_distance_m <= v_summit_tol
      and coalesce(new.distance_m, 0) > 1000.0::double precision
      and coalesce(new.distance_m, 0) >= greatest(250.0::double precision, new.trail_distance_m * 0.40)
    );
  else
    new.leaderboard_eligible := false;
  end if;

  return new;
end;
$$;

create or replace function public.leaderboard_rankings(
  p_category text default 'mountains',
  p_period text default 'yearly',
  p_limit integer default 100
)
returns table (
  rank_pos bigint,
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  mountains_count bigint,
  total_distance_m double precision,
  max_elevation_m double precision,
  is_official boolean,
  is_plus boolean,
  plus_plan_id text,
  plus_expires_at timestamptz
)
language plpgsql
stable
as $fn$
declare
  v_since timestamptz;
  v_category text := lower(coalesce(nullif(btrim(p_category), ''), 'mountains'));
  v_period text := lower(coalesce(nullif(btrim(p_period), ''), 'yearly'));
  v_limit integer := least(greatest(coalesce(p_limit, 100), 1), 500);
begin
  if v_category in ('summits', 'gunung') then
    v_category := 'mountains';
  elsif v_category = 'jarak' then
    v_category := 'distance';
  elsif v_category = 'elevasi' then
    v_category := 'elevation';
  end if;

  if v_period in ('all', 'all_time') then
    v_since := '-infinity'::timestamptz;
  elsif v_period = 'weekly' then
    v_since := date_trunc('week', now());
  elsif v_period = 'monthly' then
    v_since := date_trunc('month', now());
  else
    v_since := date_trunc('year', now());
  end if;

  return query
    with aggregated as (
      select
        p.id as uid,
        coalesce(p.username, '') as uname,
        coalesce(nullif(btrim(p.full_name), ''), p.username, 'Pendaki Hiqeo') as dname,
        p.avatar_url as aurl,
        count(
          distinct coalesce(
            nullif(lower(btrim(hs.mountain_id)), ''),
            nullif(
              lower(btrim(regexp_replace(coalesce(hs.mountain_name, ''), '^(gunung|gn\.?)[[:space:]]+', '', 'i'))),
              ''
            ),
            hs.id::text
          )
        )::bigint as mcount,
        coalesce(sum(hs.distance_m), 0)::double precision as dist_m,
        coalesce(
          max(
            case
              when coalesce(hs.max_elevation_m, 0) > 0 then hs.max_elevation_m
              else hs.elevation_gain_m
            end
          ),
          0
        )::double precision as elev_m,
        p.is_official as official_flag,
        p.is_plus as plus_flag,
        p.plus_plan_id as plan_id,
        p.plus_expires_at as plan_exp
      from public.hike_sessions hs
      join public.profiles p on p.id = hs.user_id
      where coalesce(hs.source, 'hiqeo') = 'hiqeo'
        and coalesce(hs.activity_type, 'hiking') = 'hiking'
        and coalesce(hs.distance_m, 0) > 1000.0::double precision
        and coalesce(hs.reached_summit, false) = true
        and coalesce(hs.leaderboard_eligible, false) = true
        and coalesce(hs.ended_at, hs.started_at) >= v_since
        and coalesce(p.stats_visibility, 'everyone') = 'everyone'
        and public.has_full_plus_social(p.id)
      group by p.id, p.username, p.full_name, p.avatar_url, p.is_official,
               p.is_plus, p.plus_plan_id, p.plus_expires_at
      having (
        case
          when v_category = 'distance' then coalesce(sum(hs.distance_m), 0) > 0
          when v_category = 'elevation' then coalesce(
            max(
              case
                when coalesce(hs.max_elevation_m, 0) > 0 then hs.max_elevation_m
                else hs.elevation_gain_m
              end
            ),
            0
          ) > 0
          else count(hs.id) > 0
        end
      )
    )
    select
      row_number() over (
        order by
          case
            when v_category = 'distance' then a.dist_m
            when v_category = 'elevation' then a.elev_m
            else a.mcount::double precision
          end desc,
          case
            when v_category = 'distance' then a.mcount::double precision
            when v_category = 'elevation' then a.mcount::double precision
            else a.dist_m
          end desc,
          a.uid asc
      )::bigint as rank_pos,
      a.uid as user_id,
      a.uname as username,
      a.dname as display_name,
      a.aurl as avatar_url,
      a.mcount as mountains_count,
      a.dist_m as total_distance_m,
      a.elev_m as max_elevation_m,
      a.official_flag as is_official,
      a.plus_flag as is_plus,
      a.plan_id as plus_plan_id,
      a.plan_exp as plus_expires_at
    from aggregated a
    order by rank_pos asc
    limit v_limit;
end;
$fn$;

drop index if exists public.idx_hike_sessions_leaderboard_eligible_period;
create index if not exists idx_hike_sessions_leaderboard_eligible_period
  on public.hike_sessions (ended_at desc, user_id)
  where source = 'hiqeo'
    and activity_type = 'hiking'
    and distance_m > 1000
    and reached_summit = true
    and leaderboard_eligible = true;
