-- ============================================================================
-- HIQEO 2.1: Fix End-to-End Online SOS Notifications (5 km Radius + Emergency)
-- Idempotent migration repairing sos_events columns, user_fcm_tokens table,
-- user_device_locations RPCs, user_notifications constraints, and triggers.
-- ============================================================================

-- 1. Ensure `public.sos_events` has all required telemetry & dispatch columns
alter table if exists public.sos_events
  add column if not exists sos_mode text not null default 'nearby',
  add column if not exists area_label text,
  add column if not exists local_time_hhmm text,
  add column if not exists altitude_m double precision,
  add column if not exists mountain_name text,
  add column if not exists message text,
  add column if not exists push_dispatched_at timestamptz;

do $$
declare
  v_con record;
  v_has_hiqeo_contacts boolean := false;
begin
  if to_regclass('public.sos_events') is not null then
    for v_con in
      select conname
      from pg_constraint
      where conrelid = 'public.sos_events'::regclass
        and contype = 'c'
        and pg_get_constraintdef(oid) ilike '%sos_mode%'
    loop
      execute format(
        'alter table public.sos_events drop constraint if exists %I',
        v_con.conname
      );
    end loop;

    update public.sos_events
    set sos_mode = 'nearby'
    where sos_mode is null
       or sos_mode not in ('solo_hike', 'nearby');

    alter table public.sos_events
      alter column sos_mode set default 'nearby';

    alter table public.sos_events
      add constraint sos_events_mode_check
      check (sos_mode in ('solo_hike', 'nearby'));

    alter table public.sos_events
      drop column if exists group_id cascade;

    create index if not exists idx_sos_events_active_mode
      on public.sos_events (sos_mode, received_at desc)
      where status = 'active';

    alter table public.sos_events enable row level security;

    revoke all on table public.sos_events from public, anon;
    grant select, insert, update on table public.sos_events to authenticated;

    drop policy if exists sos_author_or_group_read on public.sos_events;
    drop policy if exists sos_author_or_contact_read on public.sos_events;
    drop policy if exists sos_author_insert on public.sos_events;
    drop policy if exists sos_author_update on public.sos_events;

    select exists (
      select 1
      from information_schema.columns
      where table_schema = 'public'
        and table_name = 'emergency_contacts'
        and column_name = 'contact_kind'
    ) into v_has_hiqeo_contacts;

    if v_has_hiqeo_contacts then
      execute $pol$
        create policy sos_author_or_contact_read
          on public.sos_events
          for select
          to authenticated
          using (
            author_id = (select auth.uid())
            or exists (
              select 1
              from public.emergency_contacts ec
              where ec.user_id = sos_events.author_id
                and ec.contact_kind = 'hiqeo_account'
                and ec.contact_user_id = (select auth.uid())
                and ec.consent_status = 'granted'
            )
          )
      $pol$;
    else
      execute $pol$
        create policy sos_author_or_contact_read
          on public.sos_events
          for select
          to authenticated
          using (author_id = (select auth.uid()))
      $pol$;
    end if;

    create policy sos_author_insert
      on public.sos_events
      for insert
      to authenticated
      with check (author_id = (select auth.uid()));

    create policy sos_author_update
      on public.sos_events
      for update
      to authenticated
      using (author_id = (select auth.uid()))
      with check (author_id = (select auth.uid()));

    if to_regprocedure('public.dispatch_fcm_webhook()') is not null then
      drop trigger if exists trg_sos_events_fcm on public.sos_events;
      create trigger trg_sos_events_fcm
        after insert or update on public.sos_events
        for each row
        execute function public.dispatch_fcm_webhook();
    end if;
  end if;
end;
$$;

-- 2. Ensure `public.user_fcm_tokens` table & `public.profiles.fcm_token` grants
create table if not exists public.user_fcm_tokens (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  token      text not null,
  platform   text not null default 'android' check (platform in ('android', 'ios')),
  updated_at timestamptz not null default now(),
  unique (user_id, token)
);

create index if not exists idx_user_fcm_tokens_user_id
  on public.user_fcm_tokens (user_id);

create index if not exists idx_user_fcm_tokens_token
  on public.user_fcm_tokens (token);

alter table public.user_fcm_tokens enable row level security;

revoke all on table public.user_fcm_tokens from public, anon;
grant select, insert, update, delete on table public.user_fcm_tokens to authenticated;

drop policy if exists user_fcm_tokens_self_select on public.user_fcm_tokens;
create policy user_fcm_tokens_self_select
  on public.user_fcm_tokens
  for select
  to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists user_fcm_tokens_self_insert on public.user_fcm_tokens;
create policy user_fcm_tokens_self_insert
  on public.user_fcm_tokens
  for insert
  to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists user_fcm_tokens_self_update on public.user_fcm_tokens;
create policy user_fcm_tokens_self_update
  on public.user_fcm_tokens
  for update
  to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists user_fcm_tokens_self_delete on public.user_fcm_tokens;
create policy user_fcm_tokens_self_delete
  on public.user_fcm_tokens
  for delete
  to authenticated
  using (user_id = (select auth.uid()));

alter table if exists public.profiles
  add column if not exists fcm_token text;

create index if not exists idx_profiles_fcm_token_present
  on public.profiles (id)
  where fcm_token is not null;

do $$
begin
  if to_regclass('public.profiles') is not null then
    revoke update on table public.profiles from anon, authenticated;
    grant update (fcm_token, full_name, last_seen_at, birth_date)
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

-- 3. Ensure `public.user_device_locations` & geospatial RPCs (`upsert_my_device_location`, `find_nearby_sos_recipients`)
create table if not exists public.user_device_locations (
  user_id    uuid primary key references public.profiles (id) on delete cascade,
  lat        double precision not null check (lat between -90 and 90),
  lon        double precision not null check (lon between -180 and 180),
  accuracy_m integer,
  updated_at timestamptz not null default now()
);

create index if not exists idx_user_device_locations_updated_lat_lon
  on public.user_device_locations (updated_at desc, lat, lon);

alter table public.user_device_locations enable row level security;

revoke all on table public.user_device_locations from public, anon;
grant select, insert, update on table public.user_device_locations to authenticated;

drop policy if exists user_device_locations_self_select on public.user_device_locations;
create policy user_device_locations_self_select
  on public.user_device_locations
  for select
  to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists user_device_locations_self_insert on public.user_device_locations;
create policy user_device_locations_self_insert
  on public.user_device_locations
  for insert
  to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists user_device_locations_self_update on public.user_device_locations;
create policy user_device_locations_self_update
  on public.user_device_locations
  for update
  to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create or replace function public.upsert_my_device_location(
  p_lat double precision,
  p_lon double precision,
  p_accuracy_m integer default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if p_lat is null or p_lon is null
     or p_lat < -90 or p_lat > 90
     or p_lon < -180 or p_lon > 180 then
    raise exception 'INVALID_COORDS' using errcode = '22023';
  end if;

  insert into public.user_device_locations (
    user_id, lat, lon, accuracy_m, updated_at
  ) values (
    v_uid, p_lat, p_lon, p_accuracy_m, now()
  )
  on conflict (user_id) do update set
    lat = excluded.lat,
    lon = excluded.lon,
    accuracy_m = coalesce(excluded.accuracy_m, public.user_device_locations.accuracy_m),
    updated_at = now();
end;
$fn$;

revoke all on function public.upsert_my_device_location(double precision, double precision, integer) from public, anon;
grant execute on function public.upsert_my_device_location(double precision, double precision, integer) to authenticated;

create or replace function public.find_nearby_sos_recipients(
  p_author_id uuid,
  p_lat double precision,
  p_lon double precision,
  p_radius_m double precision default 5000,
  p_max_age_hours integer default 24
)
returns table (
  user_id uuid,
  distance_m double precision
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_radius double precision := greatest(100.0, least(coalesce(p_radius_m, 5000.0), 50000.0));
  v_dlat double precision := v_radius / 111000.0;
  v_dlon double precision := v_radius / (111000.0 * greatest(cos(radians(p_lat)), 0.01));
  v_cutoff timestamptz := now() - make_interval(hours => greatest(1, coalesce(p_max_age_hours, 24)));
begin
  if p_lat is null or p_lon is null
     or p_lat < -90 or p_lat > 90
     or p_lon < -180 or p_lon > 180 then
    return;
  end if;

  return query
    with candidates as (
      select
        udl.user_id as uid,
        (
          6371000.0 * 2.0 * asin(
            least(
              1.0,
              sqrt(
                power(sin(radians((udl.lat - p_lat) / 2.0)), 2) +
                cos(radians(p_lat)) * cos(radians(udl.lat)) *
                power(sin(radians((udl.lon - p_lon) / 2.0)), 2)
              )
            )
          )
        ) as dist_m
      from public.user_device_locations udl
      where udl.updated_at >= v_cutoff
        and udl.lat between (p_lat - v_dlat) and (p_lat + v_dlat)
        and udl.lon between (p_lon - v_dlon) and (p_lon + v_dlon)
        and (p_author_id is null or udl.user_id <> p_author_id)
    )
    select c.uid as user_id, c.dist_m as distance_m
    from candidates c
    where c.dist_m <= v_radius
    order by c.dist_m asc
    limit 200;
end;
$fn$;

revoke all on function public.find_nearby_sos_recipients(uuid, double precision, double precision, double precision, integer) from public, anon, authenticated;
grant execute on function public.find_nearby_sos_recipients(uuid, double precision, double precision, double precision, integer) to service_role;

-- 4. Ensure `public.user_notifications` check constraint & deduplication index
do $$
declare
  v_con record;
begin
  if to_regclass('public.user_notifications') is not null then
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
          'community_mention',
          'emergency_contact_request',
          'sos',
          'sos_nearby'
        )
      );

    create index if not exists idx_user_notifications_message_type
      on public.user_notifications (message_id, type)
      where message_id is not null;
  end if;
end;
$$;

-- 5. Reload PostgREST schema cache so new columns & tables take effect immediately
notify pgrst, 'reload schema';
