-- ============================================================================
-- HIQEO 2.0 - POLISH 2: FIX YEARLY LEADERBOARD RPC & SCHEMA ALIGNMENT
-- ============================================================================
-- Root causes fixed:
--   1. `leaderboard_rankings` lacked support for the `'elevation'`
--      (`Elevasi Tertinggi`) category and omitted `max_elevation_m` /
--      `has_plus_rim` columns in its return table.
--   2. `hike_sessions` & `profiles` columns (`mountain_id`, `activity_type`,
--      `ended_at`, `max_elevation_m`, `is_official`, `plus_plan_id`,
--      `plus_expires_at`) and `has_full_plus_social(uuid)` (including
--      `'pelajar'`) are guaranteed idempotently with zero references to
--      dropped legacy group tables.
--   3. Default period aligned to `'yearly'` and PostgREST schema cache reloaded.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Idempotent `public.hike_sessions` & `public.profiles` column guarantees
-- ----------------------------------------------------------------------------
create table if not exists public.hike_sessions (
  id                 text primary key,
  user_id            uuid not null references public.profiles (id) on delete cascade,
  mountain_name      text,
  trail_name         text,
  mountain_id        text,
  trail_id           text,
  activity_type      text not null default 'hiking',
  local_uuid         text,
  distance_m         double precision not null default 0 check (distance_m >= 0),
  moving_seconds     integer not null default 0 check (moving_seconds >= 0),
  elevation_gain_m   double precision not null default 0 check (elevation_gain_m >= 0),
  elevation_loss_m   double precision not null default 0 check (elevation_loss_m >= 0),
  max_elevation_m    double precision,
  reached_summit     boolean not null default false,
  started_at         timestamptz not null,
  ended_at           timestamptz not null,
  route_polyline_b64 text,
  created_at         timestamptz not null default now()
);

alter table if exists public.hike_sessions
  add column if not exists mountain_name text,
  add column if not exists trail_name text,
  add column if not exists mountain_id text,
  add column if not exists trail_id text,
  add column if not exists activity_type text not null default 'hiking',
  add column if not exists local_uuid text,
  add column if not exists max_elevation_m double precision,
  add column if not exists reached_summit boolean not null default false,
  add column if not exists route_polyline_b64 text;

update public.hike_sessions
set activity_type = 'hiking'
where activity_type is null
   or activity_type not in ('hiking', 'jogging');

alter table if exists public.profiles
  add column if not exists is_plus boolean not null default false,
  add column if not exists plus_plan_id text,
  add column if not exists plus_expires_at timestamptz,
  add column if not exists is_official boolean not null default false;

alter table if exists public.hike_sessions enable row level security;

do $$
begin
  if to_regclass('public.hike_sessions') is not null then
    drop policy if exists hike_sessions_owner_all on public.hike_sessions;
    create policy hike_sessions_owner_all
      on public.hike_sessions
      for all
      to authenticated
      using ((select auth.uid()) = user_id)
      with check ((select auth.uid()) = user_id);
  end if;
end;
$$;

create index if not exists idx_hike_sessions_user_started
  on public.hike_sessions (user_id, started_at desc);

create index if not exists idx_hike_sessions_leaderboard_ended
  on public.hike_sessions (coalesce(ended_at, started_at) desc, user_id)
  where activity_type = 'hiking';

-- ----------------------------------------------------------------------------
-- 2. Align Plus eligibility & avatar rim helpers (`pelajar`, `tahunan`, `ultima`)
-- ----------------------------------------------------------------------------
create or replace function public.has_full_plus_social(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = p_uid
      and coalesce(p.is_plus, false) = true
      and (
        nullif(lower(btrim(coalesce(p.plus_plan_id, ''))), '') is null
        or lower(btrim(p.plus_plan_id)) in (
          'student_annual',
          'mahasiswa',
          'student',
          'pelajar',
          'plus_student',
          'annual',
          'tahunan',
          'yearly',
          'plus_annual',
          'lifetime',
          'founding',
          'ultima'
        )
      )
      and (p.plus_expires_at is null or p.plus_expires_at > now())
  );
$$;

revoke all on function public.has_full_plus_social(uuid) from public;
grant execute on function public.has_full_plus_social(uuid) to authenticated, service_role;

create or replace function public.has_plus_avatar_rim(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = p_uid
      and coalesce(p.is_plus, false) = true
      and (p.plus_expires_at is null or p.plus_expires_at > now())
      and lower(coalesce(btrim(p.plus_plan_id), '')) in (
        'student_annual',
        'mahasiswa',
        'student',
        'pelajar',
        'plus_student',
        'annual',
        'tahunan',
        'yearly',
        'plus_annual',
        'lifetime',
        'founding',
        'ultima'
      )
  );
$$;

revoke all on function public.has_plus_avatar_rim(uuid) from public;
grant execute on function public.has_plus_avatar_rim(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Recreate `public.leaderboard_rankings` for all 3 yearly categories
-- ----------------------------------------------------------------------------
drop function if exists public.leaderboard_rankings(text, text);

create or replace function public.leaderboard_rankings(
  p_category text default 'mountains',
  p_period text default 'yearly'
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
  has_plus_rim boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_since timestamptz;
  v_category text := lower(coalesce(nullif(btrim(p_category), ''), 'mountains'));
  v_period text := lower(coalesce(nullif(btrim(p_period), ''), 'yearly'));
begin
  if auth.uid() is null
     and coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if v_period = 'yearly' then
    v_since := date_trunc('year', now());
  elsif v_period = 'monthly' then
    v_since := date_trunc('month', now());
  elsif v_period = 'weekly' then
    v_since := date_trunc('week', now());
  else
    v_since := '-infinity'::timestamptz;
  end if;

  if v_category in ('summits', 'gunung') then
    v_category := 'mountains';
  elsif v_category = 'jarak' then
    v_category := 'distance';
  elsif v_category in ('elevasi', 'max_elevation') then
    v_category := 'elevation';
  end if;

  return query
    with aggregated as (
      select
        p.id as uid,
        p.username::text as uname,
        nullif(btrim(p.full_name), '') as dname,
        p.avatar_url as aurl,
        coalesce(p.is_official, false) as official_flag,
        count(
          distinct coalesce(
            nullif(lower(btrim(hs.mountain_id)), ''),
            nullif(
              lower(btrim(regexp_replace(coalesce(hs.mountain_name, ''), '^(gunung|gn\.?)\s+', '', 'i'))),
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
              else coalesce(hs.elevation_gain_m, 0)
            end
          ),
          0
        )::double precision as max_ele_m
      from public.hike_sessions hs
      join public.profiles p on p.id = hs.user_id
      where coalesce(hs.activity_type, 'hiking') = 'hiking'
        and coalesce(hs.ended_at, hs.started_at) >= v_since
        and public.has_full_plus_social(p.id)
      group by p.id, p.username, p.full_name, p.avatar_url, p.is_official
      having (
        case
          when v_category = 'distance' then coalesce(sum(hs.distance_m), 0) > 0
          when v_category = 'elevation' then coalesce(
            max(
              case
                when coalesce(hs.max_elevation_m, 0) > 0 then hs.max_elevation_m
                else coalesce(hs.elevation_gain_m, 0)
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
            when v_category = 'elevation' then a.max_ele_m
            else a.mcount::double precision
          end desc,
          a.dist_m desc,
          a.mcount desc,
          a.max_ele_m desc,
          coalesce(a.dname, a.uname) asc
      )::bigint as rank_pos,
      a.uid as user_id,
      a.uname as username,
      a.dname as display_name,
      a.aurl as avatar_url,
      a.mcount as mountains_count,
      a.dist_m as total_distance_m,
      a.max_ele_m as max_elevation_m,
      a.official_flag as is_official,
      public.has_plus_avatar_rim(a.uid) as has_plus_rim
    from aggregated a
    order by rank_pos asc
    limit 100;
end;
$fn$;

revoke all on function public.leaderboard_rankings(text, text) from public, anon;
grant execute on function public.leaderboard_rankings(text, text) to authenticated, service_role;

-- Refresh PostgREST schema cache immediately
notify pgrst, 'reload schema';
