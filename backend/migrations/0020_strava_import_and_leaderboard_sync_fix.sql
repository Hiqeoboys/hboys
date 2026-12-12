-- Hiqeo Migration 0020 (Idempotent & Production-Safe)
-- 1. Sumber sesi aktivitas (`hiqeo` vs `strava`) + kuota impor Strava persisten (maks 3x Gratis)
-- 2. Token OAuth Strava opsional
-- 3. Perbaikan kelayakan Leaderboard untuk paket Ultima/Lifetime, Pelajar, dan Tahunan

alter table public.hike_sessions
  add column if not exists source text not null default 'hiqeo';

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'hike_sessions_source_check'
      and conrelid = 'public.hike_sessions'::regclass
  ) then
    alter table public.hike_sessions
      add constraint hike_sessions_source_check check (source in ('hiqeo', 'strava'));
  end if;
end;
$$;

create index if not exists idx_hike_sessions_source
  on public.hike_sessions (user_id, source, started_at desc);

alter table public.profiles
  add column if not exists strava_import_count integer not null default 0;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'profiles_strava_import_count_check'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_strava_import_count_check check (strava_import_count >= 0);
  end if;
end;
$$;

create table if not exists public.strava_imports (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references public.profiles (id) on delete cascade,
  hike_session_id text references public.hike_sessions (id) on delete set null,
  external_key    text not null,
  source_format   text not null check (source_format in ('gpx', 'tcx', 'fit', 'oauth')),
  activity_name   text,
  created_at      timestamptz not null default now(),
  unique (user_id, external_key)
);

create index if not exists idx_strava_imports_user_created
  on public.strava_imports (user_id, created_at desc);

create table if not exists public.strava_oauth_tokens (
  user_id       uuid primary key references public.profiles (id) on delete cascade,
  athlete_id    bigint,
  athlete_name  text,
  access_token  text not null,
  refresh_token text not null,
  expires_at    timestamptz not null,
  scope         text,
  updated_at    timestamptz not null default now()
);

-- Pastikan impor Strava tidak pernah mencemari validasi leaderboard resmi Hiqeo.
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
      coalesce(new.reached_summit, false) = true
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

-- Normalisasi data produksi: akun Ultima / Lifetime aktif tidak boleh punya
-- `plus_expires_at` kedaluwarsa yang menghalangi leaderboard & fitur Plus.
update public.profiles
set plus_expires_at = null
where is_plus = true
  and plus_expires_at is not null
  and lower(btrim(coalesce(plus_plan_id, ''))) in (
    'lifetime',
    'ultima',
    'plus_ultima',
    'founding',
    'founder',
    'plus_founding',
    'lifetime_ultima'
  );

-- Paket Pelajar/Mahasiswa, Tahunan, dan Ultima/Lifetime WAJIB lolos; Free & Starter dikecualikan.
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
      and p.is_plus = true
      and lower(btrim(coalesce(p.plus_plan_id, ''))) in (
        'student',
        'student_annual',
        'student_alam',
        'mahasiswa',
        'pelajar',
        'plus_student',
        'annual',
        'tahunan',
        'yearly',
        'plus_annual',
        'lifetime',
        'founding',
        'founder',
        'ultima',
        'plus_ultima',
        'plus_founding',
        'lifetime_ultima'
      )
      and (
        lower(btrim(coalesce(p.plus_plan_id, ''))) in (
          'lifetime',
          'founding',
          'founder',
          'ultima',
          'plus_ultima',
          'plus_founding',
          'lifetime_ultima'
        )
        or p.plus_expires_at is null
        or p.plus_expires_at > now()
      )
  );
$$;

revoke all on function public.has_full_plus_social(uuid) from public;
grant execute on function public.has_full_plus_social(uuid) to authenticated, service_role;

drop function if exists public.leaderboard_rankings(text, text);
create or replace function public.leaderboard_rankings(
  p_category text default 'mountains',
  p_period text default 'monthly'
)
returns table (
  rank_pos bigint,
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  mountains_count bigint,
  total_distance_m double precision,
  is_official boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_since timestamptz;
  v_category text := lower(coalesce(nullif(btrim(p_category), ''), 'mountains'));
  v_period text := lower(coalesce(nullif(btrim(p_period), ''), 'monthly'));
begin
  if auth.uid() is null
     and coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if v_period in ('all', 'all_time') then
    v_since := '-infinity'::timestamptz;
  elsif v_period = 'yearly' then
    v_since := date_trunc('year', now());
  elsif v_period = 'weekly' then
    v_since := date_trunc('week', now());
  else
    v_since := date_trunc('month', now());
  end if;

  if v_category = 'summits' then
    v_category := 'mountains';
  end if;

  return query
    with aggregated as (
      select
        p.id as uid,
        p.username::text as uname,
        nullif(btrim(p.full_name), '') as dname,
        p.avatar_url as aurl,
        p.is_official as official_flag,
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
        coalesce(sum(hs.distance_m), 0)::double precision as dist_m
      from public.hike_sessions hs
      join public.profiles p on p.id = hs.user_id
      where coalesce(hs.source, 'hiqeo') = 'hiqeo'
        and coalesce(hs.activity_type, 'hiking') = 'hiking'
        and coalesce(hs.reached_summit, false) = true
        and coalesce(hs.leaderboard_eligible, false) = true
        and coalesce(hs.ended_at, hs.started_at) >= v_since
        and coalesce(p.stats_visibility, 'everyone') = 'everyone'
        and public.has_full_plus_social(p.id)
      group by p.id, p.username, p.full_name, p.avatar_url, p.is_official
      having (
        case
          when v_category = 'distance' then coalesce(sum(hs.distance_m), 0) > 0
          else count(hs.id) > 0
        end
      )
    )
    select
      row_number() over (
        order by
          case
            when v_category = 'distance' then a.dist_m
            else a.mcount::double precision
          end desc,
          a.dist_m desc,
          a.mcount desc,
          coalesce(a.dname, a.uname) asc
      )::bigint as rank_pos,
      a.uid as user_id,
      a.uname as username,
      a.dname as display_name,
      a.aurl as avatar_url,
      a.mcount as mountains_count,
      a.dist_m as total_distance_m,
      a.official_flag as is_official
    from aggregated a
    order by rank_pos asc
    limit 100;
end;
$fn$;

revoke all on function public.leaderboard_rankings(text, text) from public, anon;
grant execute on function public.leaderboard_rankings(text, text) to authenticated, service_role;
