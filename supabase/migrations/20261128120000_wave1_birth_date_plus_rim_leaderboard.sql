-- Wave 1: Tambah birth_date profil, helper has_plus_avatar_rim untuk frame 2dp
-- Plus Pelajar/Tahunan, get_public_profiles, dan leaderboard all-time.

alter table public.profiles
  add column if not exists birth_date date;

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
      and p.is_plus = true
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

create or replace function public.update_my_birth_date(p_birth_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;
  if p_birth_date is null
     or p_birth_date < date '1900-01-01'
     or p_birth_date > current_date then
    raise exception 'BIRTH_DATE_INVALID';
  end if;

  update public.profiles
  set birth_date = p_birth_date,
      updated_at = now()
  where id = v_uid;
end;
$$;

revoke all on function public.update_my_birth_date(date) from public, anon;
grant execute on function public.update_my_birth_date(date) to authenticated, service_role;

drop function if exists public.get_public_profiles(uuid[]);
create or replace function public.get_public_profiles(p_user_ids uuid[])
returns table (
  id uuid,
  username text,
  full_name text,
  avatar_url text,
  last_seen_at timestamptz,
  is_official boolean,
  has_plus_rim boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null
     and coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if p_user_ids is null or cardinality(p_user_ids) = 0 then
    return;
  end if;

  return query
    select
      p.id,
      p.username::text,
      nullif(btrim(p.full_name), '') as full_name,
      p.avatar_url,
      p.last_seen_at,
      coalesce(p.is_official, false) as is_official,
      public.has_plus_avatar_rim(p.id) as has_plus_rim
    from public.profiles p
    where p.id = any(p_user_ids);
end;
$$;

revoke all on function public.get_public_profiles(uuid[]) from public, anon;
grant execute on function public.get_public_profiles(uuid[]) to authenticated, service_role;

drop function if exists public.leaderboard_rankings(text, text);
create or replace function public.leaderboard_rankings(
  p_category text default 'mountains',
  p_period text default 'all_time'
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
  v_period text := lower(coalesce(nullif(btrim(p_period), ''), 'all_time'));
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
      where coalesce(hs.activity_type, 'hiking') = 'hiking'
        and coalesce(hs.ended_at, hs.started_at) >= v_since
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
