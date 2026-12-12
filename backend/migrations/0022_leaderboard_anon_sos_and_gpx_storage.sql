-- Hiqeo Migration 0022 (PostgreSQL 16 + PostGIS Self-Hosted AWS EC2, Idempotent)
-- 1. Canonical leaderboard eligibility & leaderboard_rankings() for PostgreSQL 16 (no Supabase roles)
-- 2. Anonymous device registrations for SOS nearby radius (5 km PostGIS GIST)
-- 3. trail_gpx_files table to store all GPX payloads in AWS PostgreSQL

-- ----------------------------------------------------------------------------
-- 1. Canonical Plus eligibility & Leaderboard RPC function
-- ----------------------------------------------------------------------------
create or replace function public.has_full_plus_social(p_uid uuid)
returns boolean
language sql
stable
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = p_uid
      and p.is_plus = true
      and lower(btrim(coalesce(p.plus_plan_id, ''))) in (
        'student',
        'student_annual',
        'student_yearly',
        'student_alam',
        'mahasiswa',
        'mahasiswa_tahunan',
        'pelajar',
        'pelajar_tahunan',
        'plus_student',
        'plus_student_annual',
        'plus_student_yearly',
        'hiqeo_plus_student',
        'annual',
        'tahunan',
        'yearly',
        'plus_annual',
        'plus_yearly',
        'hiqeo_plus_annual',
        'lifetime',
        'founding',
        'founder',
        'ultima',
        'plus_ultima',
        'plus_founding',
        'lifetime_ultima',
        'hiqeo_plus_ultima',
        'hiqeo_plus_lifetime'
      )
      and (
        lower(btrim(coalesce(p.plus_plan_id, ''))) in (
          'lifetime',
          'founding',
          'founder',
          'ultima',
          'plus_ultima',
          'plus_founding',
          'lifetime_ultima',
          'hiqeo_plus_ultima',
          'hiqeo_plus_lifetime'
        )
        or p.plus_expires_at is null
        or p.plus_expires_at > now()
      )
  );
$$;

-- Preserve API-side route verification rejections (leaderboard_eligible = false).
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
      and coalesce(new.distance_m, 0) >= greatest(250.0::double precision, new.trail_distance_m * 0.40)
    );
  else
    new.leaderboard_eligible := false;
  end if;

  return new;
end;
$$;

drop function if exists public.leaderboard_rankings(text, text);
drop function if exists public.leaderboard_rankings(text, text, integer);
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

-- ----------------------------------------------------------------------------
-- 2. Anonymous Device Registrations for Nearby SOS
-- ----------------------------------------------------------------------------
create table if not exists public.anonymous_device_registrations (
  device_id  text primary key check (char_length(btrim(device_id)) between 8 and 128),
  fcm_token  text not null check (char_length(btrim(fcm_token)) between 10 and 512),
  lat        double precision check (lat is null or (lat >= -90 and lat <= 90)),
  lon        double precision check (lon is null or (lon >= -180 and lon <= 180)),
  location   geography(Point, 4326),
  accuracy_m double precision check (accuracy_m is null or (accuracy_m >= 0 and accuracy_m <= 5000)),
  platform   text not null default 'android' check (platform in ('android', 'ios')),
  updated_at timestamptz not null default now()
);

create unique index if not exists idx_anon_device_reg_fcm_token
  on public.anonymous_device_registrations (fcm_token);

create index if not exists idx_anon_device_reg_geog
  on public.anonymous_device_registrations using gist (location)
  where location is not null;

create index if not exists idx_anon_device_reg_updated_at
  on public.anonymous_device_registrations (updated_at desc);

drop trigger if exists trg_anon_device_reg_geog on public.anonymous_device_registrations;
create trigger trg_anon_device_reg_geog
  before insert or update of lat, lon on public.anonymous_device_registrations
  for each row
  execute function public.sync_geog_point();

alter table public.sos_dispatch_log
  add column if not exists target_device_id text;

alter table public.sos_dispatch_log
  alter column target_ref drop not null;

do $$
declare
  v_con record;
begin
  for v_con in
    select conname
    from pg_constraint
    where conrelid = 'public.sos_dispatch_log'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%target_kind%'
  loop
    execute format('alter table public.sos_dispatch_log drop constraint if exists %I', v_con.conname);
  end loop;

  alter table public.sos_dispatch_log
    add constraint sos_dispatch_log_target_kind_check
    check (target_kind in ('emergency_contact', 'group_member', 'nearby_user', 'anonymous_nearby'));
end;
$$;

-- ----------------------------------------------------------------------------
-- 3. Trail GPX File Storage in PostgreSQL
-- ----------------------------------------------------------------------------
create table if not exists public.trail_gpx_files (
  trail_id       text primary key references public.mountain_trail_guides (trail_id) on delete cascade,
  mountain_id    text not null check (char_length(btrim(mountain_id)) between 1 and 120),
  gpx_filename   text not null check (char_length(btrim(gpx_filename)) between 1 and 260),
  gpx_content    text not null check (char_length(gpx_content) > 0),
  gpx_version    integer not null default 1 check (gpx_version >= 1),
  gpx_checksum   text not null check (gpx_checksum ~ '^[0-9a-f]{64}$'),
  gpx_size_bytes integer not null check (gpx_size_bytes > 0),
  updated_at     timestamptz not null default now()
);

create index if not exists idx_trail_gpx_files_mountain_id
  on public.trail_gpx_files (mountain_id);

drop trigger if exists trg_trail_gpx_files_touch_updated on public.trail_gpx_files;
create trigger trg_trail_gpx_files_touch_updated
  before update on public.trail_gpx_files
  for each row
  execute function public.hiqeo_touch_updated_at();
