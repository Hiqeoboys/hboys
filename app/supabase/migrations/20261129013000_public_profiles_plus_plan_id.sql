-- ============================================================================
-- HIQEO 2.1: EXPOSE NORMALIZED ACTIVE PLUS PLAN ID FOR PUBLIC AVATAR BORDERS
-- ============================================================================
-- Exposes `plus_plan_id` in `get_public_profiles(uuid[])` and
-- `leaderboard_rankings(text, text)` so Student, Annual, and Ultima (Founder)
-- profile borders render accurately for all users across Community Chat,
-- Leaderboard, Friends, and Profile screens.
-- ============================================================================

create or replace function public.active_plus_avatar_plan(p_uid uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select
    case
      when coalesce(p.is_plus, false) = false then null::text
      when p.plus_expires_at is not null and p.plus_expires_at <= now() then null::text
      when lower(coalesce(btrim(p.plus_plan_id), '')) in ('starter', 'trip_pass_3d') then null::text
      when p.plus_expires_at is null
        or lower(coalesce(btrim(p.plus_plan_id), '')) in ('lifetime', 'founding', 'ultima') then 'ultima'
      when lower(coalesce(btrim(p.plus_plan_id), '')) in ('annual', 'tahunan', 'yearly', 'plus_annual') then 'annual'
      when lower(coalesce(btrim(p.plus_plan_id), '')) in ('student_annual', 'mahasiswa', 'student', 'pelajar', 'plus_student') then 'student_annual'
      else null::text
    end
  from public.profiles p
  where p.id = p_uid
  limit 1;
$$;

revoke all on function public.active_plus_avatar_plan(uuid) from public;
grant execute on function public.active_plus_avatar_plan(uuid) to authenticated, service_role;

drop function if exists public.get_public_profiles(uuid[]);
create or replace function public.get_public_profiles(p_user_ids uuid[])
returns table (
  id uuid,
  username text,
  full_name text,
  avatar_url text,
  last_seen_at timestamptz,
  is_official boolean,
  has_plus_rim boolean,
  plus_plan_id text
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
      public.has_plus_avatar_rim(p.id) as has_plus_rim,
      public.active_plus_avatar_plan(p.id) as plus_plan_id
    from public.profiles p
    where p.id = any(p_user_ids);
end;
$$;

revoke all on function public.get_public_profiles(uuid[]) from public, anon;
grant execute on function public.get_public_profiles(uuid[]) to authenticated, service_role;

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
  has_plus_rim boolean,
  plus_plan_id text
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
      public.has_plus_avatar_rim(a.uid) as has_plus_rim,
      public.active_plus_avatar_plan(a.uid) as plus_plan_id
    from aggregated a
    order by rank_pos asc
    limit 100;
end;
$fn$;

revoke all on function public.leaderboard_rankings(text, text) from public, anon;
grant execute on function public.leaderboard_rankings(text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
