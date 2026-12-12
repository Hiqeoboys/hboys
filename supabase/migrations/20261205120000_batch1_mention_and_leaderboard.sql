-- ============================================================================
-- HIQEO Batch 1 Migration:
--   Poin 5: Hapus notifikasi in-app 'community_mention' dari user_notifications
--           (mention komunitas dikirim HANYA lewat FCM / device push).
--   Poin 7: Validasi kelayakan Leaderboard Start-to-Summit + toleransi dinamis
--           (ditambahkan pada langkah Poin 7).
-- ============================================================================

do $$
declare
  v_con record;
begin
  if to_regclass('public.user_notifications') is not null then
    delete from public.user_notifications
    where type = 'community_mention';

    for v_con in
      select conname
      from pg_constraint
      where conrelid = 'public.user_notifications'::regclass
        and contype = 'c'
        and pg_get_constraintdef(oid) ilike '%type%'
    loop
      execute format(
        'alter table public.user_notifications drop constraint if exists %I',
        v_con.conname
      );
    end loop;

    alter table public.user_notifications
      add constraint user_notifications_type_check
      check (
        type in (
          'friend_request',
          'emergency_contact_request',
          'sos',
          'sos_nearby'
        )
      );
  end if;
end;
$$;

-- ============================================================================
-- Poin 7: Validasi Start-to-Summit + Toleransi Dinamis Papan Leaderboard
-- ============================================================================

do $$
begin
  if to_regclass('public.hike_sessions') is not null then
    alter table public.hike_sessions
      add column if not exists trail_distance_m double precision,
      add column if not exists start_distance_m double precision,
      add column if not exists summit_distance_m double precision,
      add column if not exists start_tolerance_m double precision,
      add column if not exists summit_tolerance_m double precision,
      add column if not exists leaderboard_eligible boolean not null default false;
  end if;
end;
$$;

create index if not exists idx_hike_sessions_leaderboard_eligible_period
  on public.hike_sessions (user_id, ended_at desc)
  where activity_type = 'hiking'
    and reached_summit = true
    and leaderboard_eligible = true;

create or replace function public.guard_hike_sessions_integrity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_raw_claims text := nullif(btrim(coalesce(current_setting('request.jwt.claims', true), '')), '');
  v_jwt_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    case
      when v_raw_claims is not null and left(v_raw_claims, 1) = '{'
        then nullif(v_raw_claims::jsonb ->> 'role', '')
      else null
    end,
    ''
  );
  v_is_privileged boolean := (
    v_jwt_role = 'service_role'
    or (v_jwt_role = '' and session_user in ('postgres', 'supabase_admin'))
  );
  v_daily_count integer := 0;
  v_start_tol double precision;
  v_summit_tol double precision;
begin
  if not v_is_privileged then
    if coalesce(new.moving_seconds, 0) < 60 then
      raise exception 'HIKE_SESSION_DURATION_TOO_SHORT'
        using errcode = '22023',
              detail = 'Durasi aktivitas minimal 60 detik.';
    end if;

    if coalesce(new.distance_m, 0) > 0
       and coalesce(new.moving_seconds, 0) > 0
       and (new.distance_m / new.moving_seconds::double precision) > 7.0 then
      raise exception 'HIKE_SESSION_SPEED_UNREALISTIC'
        using errcode = '22023',
              detail = 'Kecepatan rata-rata aktivitas melebihi batas wajar pendakian/jogging.';
    end if;

    if tg_op = 'INSERT' then
      select count(*) into v_daily_count
      from public.hike_sessions hs
      where hs.user_id = new.user_id
        and coalesce(hs.created_at, hs.started_at) >= now() - interval '24 hours';
      if v_daily_count >= 10 then
        raise exception 'HIKE_SESSION_DAILY_LIMIT'
          using errcode = 'P0001',
                detail = 'Batas sinkronisasi aktivitas harian tercapai.';
      end if;
    end if;
  end if;

  if coalesce(new.activity_type, 'hiking') = 'hiking'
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
  elsif v_is_privileged and coalesce(new.leaderboard_eligible, false) = true
        and coalesce(new.activity_type, 'hiking') = 'hiking'
        and coalesce(new.reached_summit, false) = true then
    new.leaderboard_eligible := true;
  else
    new.leaderboard_eligible := false;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_hike_sessions_integrity() from public, anon;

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
        case
          when coalesce(p.is_plus, false) = false then null::text
          when p.plus_expires_at is not null and p.plus_expires_at <= now() then null::text
          when lower(coalesce(btrim(p.plus_plan_id), '')) in (
            'starter', 'trip_pass_3d', 'plus_starter', 'free',
            'single', 'single_hike', 'one_time', 'ticket', '1x',
            'monthly', 'monthly_starter'
          ) then null::text
          when p.plus_expires_at is null
            or lower(coalesce(btrim(p.plus_plan_id), '')) in (
              'lifetime', 'founding', 'founder', 'ultima', 'plus_ultima', 'plus_founding'
            ) then 'ultima'
          when lower(coalesce(btrim(p.plus_plan_id), '')) in (
            'annual', 'tahunan', 'yearly', 'plus_annual'
          ) then 'annual'
          when lower(coalesce(btrim(p.plus_plan_id), '')) in (
            'student_annual', 'mahasiswa', 'student', 'pelajar', 'plus_student'
          ) then 'student_annual'
          else null::text
        end as calc_plan_id,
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
      where hs.activity_type = 'hiking'
        and hs.reached_summit = true
        and hs.leaderboard_eligible = true
        and coalesce(hs.ended_at, hs.started_at) >= v_since
        and coalesce(nullif(btrim(p.stats_visibility::text), ''), 'everyone') = 'everyone'
        and p.is_plus = true
        and (p.plus_expires_at is null or p.plus_expires_at > now())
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
            'founder',
            'ultima',
            'plus_ultima',
            'plus_founding'
          )
        )
      group by
        p.id,
        p.username,
        p.full_name,
        p.avatar_url,
        p.is_official,
        p.is_plus,
        p.plus_expires_at,
        p.plus_plan_id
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
      (a.calc_plan_id is not null) as has_plus_rim,
      a.calc_plan_id as plus_plan_id
    from aggregated a
    order by rank_pos asc
    limit 100;
end;
$fn$;

revoke all on function public.leaderboard_rankings(text, text) from public, anon;
grant execute on function public.leaderboard_rankings(text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
