-- ============================================================================
-- HIQEO PRE-PRODUCTION STOP-SHIP SECURITY HARDENING (IDEMPOTENT)
-- Addresses: [CRIT-01], [CRIT-02], [CRIT-03], [HIGH-01], [HIGH-02], [HIGH-03],
--            [HIGH-05], [HIGH-06], [MED-01], [MED-02], [MED-04]
-- Compatible with both Supabase SQL Editor and `npx supabase db push`.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. [CRIT-01] Fix `guard_profile_sensitive_columns()` & lock column UPDATEs
-- ----------------------------------------------------------------------------
-- NOTE: Previous versions declared SECURITY DEFINER and checked `current_user`,
-- which inside a postgres-owned SECURITY DEFINER trigger ALWAYS evaluates to
-- `'postgres'`, silently disabling the privilege-escalation guard. We check
-- PostgREST JWT claim role + `session_user` instead and pin `search_path = ''`.
create or replace function public.guard_profile_sensitive_columns()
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
    or (
      v_jwt_role = ''
      and session_user in ('postgres', 'supabase_admin', 'supabase_auth_admin')
    )
  );
begin
  if tg_op = 'INSERT' then
    if not v_is_privileged
       and coalesce(current_setting('app.allow_official_sync', true), '') <> 'on' then
      new.role := 'user';
      new.is_plus := false;
      new.plus_plan_id := null;
      new.plus_expires_at := null;
      new.plus_started_at := null;
      new.is_official := public.is_verified_official_email(new.id);
    end if;
    return new;
  end if;

  if not v_is_privileged then
    if new.id is distinct from old.id
       or new.role is distinct from old.role
       or new.is_plus is distinct from old.is_plus
       or new.plus_plan_id is distinct from old.plus_plan_id
       or new.plus_expires_at is distinct from old.plus_expires_at
       or new.plus_started_at is distinct from old.plus_started_at
       or new.created_at is distinct from old.created_at
       or (to_jsonb(new) ->> 'email') is distinct from (to_jsonb(old) ->> 'email') then
      raise exception 'SENSITIVE_PROFILE_COLUMN_FORBIDDEN'
        using errcode = '42501';
    end if;

    if new.is_official is distinct from old.is_official
       and coalesce(current_setting('app.allow_official_sync', true), '') <> 'on' then
      raise exception 'SENSITIVE_PROFILE_COLUMN_FORBIDDEN'
        using errcode = '42501';
    end if;

    if (
      new.username is distinct from old.username
      or new.username_changed_at is distinct from old.username_changed_at
    ) and coalesce(current_setting('app.allow_username_update', true), '') <> 'on' then
      raise exception 'DIRECT_USERNAME_UPDATE_FORBIDDEN'
        using errcode = '42501';
    end if;
  end if;

  return new;
end;
$$;

do $$
begin
  if to_regclass('public.profiles') is not null then
    drop trigger if exists trg_guard_profile_sensitive_columns on public.profiles;
    create trigger trg_guard_profile_sensitive_columns
      before insert or update on public.profiles
      for each row
      execute function public.guard_profile_sensitive_columns();

    revoke update on table public.profiles from anon, authenticated;
    grant update (fcm_token, last_seen_at, stats_visibility)
      on table public.profiles to authenticated;
  end if;
end;
$$;

revoke all on function public.guard_profile_sensitive_columns() from public, anon;

-- Ensure validated RPCs exist with `search_path = ''` so full_name / birth_date
-- updates work without direct table UPDATE grants.
create or replace function public.update_my_full_name(p_full_name text)
returns table (
  id uuid,
  full_name text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_name text := btrim(coalesce(p_full_name, ''));
  v_norm text := public.normalize_username_moderation(v_name);
  v_is_official boolean := public.is_verified_official_email(auth.uid());
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if v_name = '' then
    raise exception 'FULL_NAME_EMPTY' using errcode = '22023';
  end if;

  if char_length(v_name) > 40 then
    raise exception 'FULL_NAME_TOO_LONG' using errcode = '22023';
  end if;

  if not v_is_official and (
    lower(v_name) like '%hiqeo official%'
    or v_norm like '%hiqeofficial%'
    or v_norm = 'hiqeo'
  ) then
    raise exception 'USERNAME_BLOCKED' using errcode = '42501';
  end if;

  perform set_config('app.allow_official_sync', 'on', true);

  update public.profiles p
  set full_name = v_name,
      is_official = v_is_official,
      updated_at = now()
  where p.id = v_uid;

  return query
    select p.id, p.full_name
    from public.profiles p
    where p.id = v_uid;
end;
$$;

revoke all on function public.update_my_full_name(text) from public, anon;
grant execute on function public.update_my_full_name(text) to authenticated, service_role;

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
    raise exception 'BIRTH_DATE_INVALID' using errcode = '22023';
  end if;

  update public.profiles
  set birth_date = p_birth_date,
      updated_at = now()
  where id = v_uid;
end;
$$;

revoke all on function public.update_my_birth_date(date) from public, anon;
grant execute on function public.update_my_birth_date(date) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. [CRIT-02] & [CRIT-03] Protect `emergency_contacts` & `sos_events`
-- ----------------------------------------------------------------------------
create or replace function public.guard_emergency_contacts_limit()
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
  v_count integer;
begin
  if not v_is_privileged then
    select count(*) into v_count
    from public.emergency_contacts ec
    where ec.user_id = new.user_id;

    if v_count >= 5 then
      raise exception 'EMERGENCY_CONTACTS_LIMIT_EXCEEDED'
        using errcode = 'P0001',
              detail = 'Maksimal 5 kontak darurat per akun.';
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.guard_emergency_contacts_limit() from public, anon;

do $$
begin
  if to_regclass('public.emergency_contacts') is not null then
    drop trigger if exists trg_emergency_contacts_max_limit on public.emergency_contacts;
    create trigger trg_emergency_contacts_max_limit
      before insert on public.emergency_contacts
      for each row
      execute function public.guard_emergency_contacts_limit();
  end if;
end;
$$;

alter table if exists public.sos_events
  add column if not exists whatsapp_dispatched_at timestamptz,
  add column if not exists push_dispatched_at timestamptz;

create or replace function public.guard_sos_events_insert()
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
  v_recent_exists boolean := false;
begin
  if new.lat is null or new.lon is null
     or new.lat < -90 or new.lat > 90
     or new.lon < -180 or new.lon > 180 then
    raise exception 'SOS_COORDINATES_INVALID' using errcode = '22023';
  end if;

  if new.area_label is not null and char_length(new.area_label) > 240 then
    raise exception 'SOS_AREA_LABEL_TOO_LONG' using errcode = '22023';
  end if;

  if new.message is not null and char_length(new.message) > 240 then
    raise exception 'SOS_MESSAGE_TOO_LONG' using errcode = '22023';
  end if;

  if not v_is_privileged then
    new.push_dispatched_at := null;
    new.whatsapp_dispatched_at := null;

    select exists (
      select 1
      from public.sos_events s
      where s.author_id = new.author_id
        and s.id <> new.id
        and (
          s.received_at >= now() - interval '15 minutes'
          or (s.status = 'active' and s.created_at >= now() - interval '15 minutes')
        )
    ) into v_recent_exists;

    if v_recent_exists then
      raise exception 'SOS_COOLDOWN_ACTIVE'
        using errcode = 'P0001',
              detail = 'Tunggu 15 menit sebelum mengirim sinyal SOS baru.';
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_sos_events_insert() from public, anon;

do $$
begin
  if to_regclass('public.sos_events') is not null then
    drop trigger if exists trg_guard_sos_events_insert on public.sos_events;
    create trigger trg_guard_sos_events_insert
      before insert on public.sos_events
      for each row
      execute function public.guard_sos_events_insert();
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 3. [HIGH-01] & [HIGH-02] Lock `student_verifications`, storage buckets & R2 quota
-- ----------------------------------------------------------------------------
do $$
declare
  v_con record;
begin
  if to_regclass('public.student_verifications') is not null then
    alter table public.student_verifications
      alter column document_path drop not null;

    for v_con in
      select conname
      from pg_constraint
      where conrelid = 'public.student_verifications'::regclass
        and contype = 'c'
        and pg_get_constraintdef(oid) ilike '%document_path%'
    loop
      execute format(
        'alter table public.student_verifications drop constraint if exists %I',
        v_con.conname
      );
    end loop;

    alter table public.student_verifications
      drop constraint if exists student_verifications_bucket_chk;
    alter table public.student_verifications
      add constraint student_verifications_bucket_chk
      check (document_bucket = 'student-verifications') not valid;

    alter table public.student_verifications
      drop constraint if exists student_verifications_path_chk;
    alter table public.student_verifications
      add constraint student_verifications_path_chk
      check (
        document_path is null
        or document_path = '__purged__'
        or (
          document_path ~ '^[0-9a-fA-F-]{36}/[a-zA-Z0-9._-]+$'
          and lower(split_part(document_path, '/', 1)) = lower(user_id::text)
        )
      ) not valid;

    drop policy if exists student_verifications_insert_own on public.student_verifications;
    create policy student_verifications_insert_own
      on public.student_verifications
      for insert
      to authenticated
      with check (
        user_id = (select auth.uid())
        and status = 'pending'
        and document_bucket = 'student-verifications'
        and document_path is not null
        and document_path <> '__purged__'
        and reviewed_by is null
        and reviewed_at is null
        and admin_notes is null
        and rejection_reason is null
      );
  end if;
end;
$$;

do $$
declare
  v_pol record;
begin
  if to_regclass('storage.buckets') is not null then
    update storage.buckets
    set public = false,
        file_size_limit = 5242880,
        allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
    where id = 'student-verifications';
  end if;

  if to_regclass('storage.objects') is not null then
    -- Allow admin review action (`role = 'admin'`) to purge verified KTM files from storage.
    drop policy if exists student_verifications_storage_admin_delete on storage.objects;
    create policy student_verifications_storage_admin_delete
      on storage.objects
      for delete
      to authenticated
      using (
        bucket_id = 'student-verifications'
        and exists (
          select 1
          from public.profiles p
          where p.id = (select auth.uid())
            and p.role = 'admin'
        )
      );

    -- Remove all legacy client upload/update policies on public `community-media` bucket (now R2-only).
    for v_pol in
      select policyname
      from pg_policies
      where schemaname = 'storage'
        and tablename = 'objects'
        and cmd in ('INSERT', 'UPDATE')
        and (
          coalesce(qual, '') ilike '%community-media%'
          or coalesce(with_check, '') ilike '%community-media%'
        )
    loop
      execute format('drop policy if exists %I on storage.objects', v_pol.policyname);
    end loop;
  end if;
end;
$$;

create table if not exists public.r2_upload_events (
  id         bigserial primary key,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  kind       text not null,
  bytes      bigint not null check (bytes > 0),
  created_at timestamptz not null default now()
);

create index if not exists idx_r2_upload_events_user_created
  on public.r2_upload_events (user_id, created_at desc);

alter table public.r2_upload_events enable row level security;
revoke all on table public.r2_upload_events from public, anon, authenticated;
grant all on table public.r2_upload_events to service_role;

-- ----------------------------------------------------------------------------
-- 4. [HIGH-03] Lock `community_room_visits` writes to server RPC only
-- ----------------------------------------------------------------------------
do $$
begin
  if to_regclass('public.community_room_visits') is not null then
    revoke insert, update, delete on table public.community_room_visits from anon, authenticated;
    drop policy if exists community_room_visits_self_insert on public.community_room_visits;
    drop policy if exists community_room_visits_self_update on public.community_room_visits;
  end if;
end;
$$;

create or replace function public.record_community_first_entry(
  p_community_id uuid
)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_first_entered timestamptz;
  v_member_ts timestamptz;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if not exists (
    select 1 from public.communities c where c.id = p_community_id
  ) then
    raise exception 'COMMUNITY_NOT_FOUND' using errcode = 'P0002';
  end if;

  select v.first_entered_at into v_first_entered
  from public.community_room_visits v
  where v.user_id = v_uid
    and v.community_id = p_community_id;

  if v_first_entered is not null then
    return v_first_entered;
  end if;

  select coalesce(cm.first_entered_at, cm.joined_at) into v_member_ts
  from public.community_members cm
  where cm.user_id = v_uid
    and cm.community_id = p_community_id;

  v_first_entered := coalesce(v_member_ts, now());

  insert into public.community_room_visits (
    user_id,
    community_id,
    first_entered_at
  ) values (
    v_uid,
    p_community_id,
    v_first_entered
  )
  on conflict (user_id, community_id) do nothing;

  select v.first_entered_at into v_first_entered
  from public.community_room_visits v
  where v.user_id = v_uid
    and v.community_id = p_community_id;

  return coalesce(v_first_entered, now());
end;
$$;

revoke all on function public.record_community_first_entry(uuid) from public, anon;
grant execute on function public.record_community_first_entry(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. [HIGH-05] Anti-Spam DB Constraints, Rate Limits & Bounded Public Profiles
-- ----------------------------------------------------------------------------
do $$
begin
  if to_regclass('public.community_messages') is not null then
    alter table public.community_messages
      drop constraint if exists community_messages_content_len_chk;
    alter table public.community_messages
      add constraint community_messages_content_len_chk
      check (content is null or char_length(content) <= 2000) not valid;

    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public'
        and table_name = 'community_messages'
        and column_name = 'mentioned_user_ids'
    ) then
      alter table public.community_messages
        drop constraint if exists community_messages_mentions_cap_chk;
      alter table public.community_messages
        add constraint community_messages_mentions_cap_chk
        check (mentioned_user_ids is null or cardinality(mentioned_user_ids) <= 20) not valid;
    end if;

    alter table public.community_messages
      drop constraint if exists community_messages_media_url_host_chk;
    alter table public.community_messages
      add constraint community_messages_media_url_host_chk
      check (
        media_url is null
        or (
          media_url ~* '^https://([a-z0-9-]+\.r2\.dev|(?:[a-z0-9-]+\.)?hiqeo\.(?:com|id|app)|[a-z0-9-]+\.supabase\.co/storage/v1/object/)'
          and media_url !~* '(x-amz-signature|x-amz-credential|r2\.cloudflarestorage\.com)'
        )
      ) not valid;

    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public'
        and table_name = 'community_messages'
        and column_name = 'media_thumbnail_url'
    ) then
      alter table public.community_messages
        drop constraint if exists community_messages_thumb_url_host_chk;
      alter table public.community_messages
        add constraint community_messages_thumb_url_host_chk
        check (
          media_thumbnail_url is null
          or (
            media_thumbnail_url ~* '^https://([a-z0-9-]+\.r2\.dev|(?:[a-z0-9-]+\.)?hiqeo\.(?:com|id|app)|[a-z0-9-]+\.supabase\.co/storage/v1/object/)'
            and media_thumbnail_url !~* '(x-amz-signature|x-amz-credential|r2\.cloudflarestorage\.com)'
          )
        ) not valid;
    end if;
  end if;
end;
$$;

create or replace function public.guard_insert_rate_limit()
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
  v_recent integer := 0;
begin
  if v_is_privileged then
    return new;
  end if;

  if tg_table_name = 'community_messages' then
    select count(*) into v_recent
    from public.community_messages m
    where m.sender_id = new.sender_id
      and m.created_at >= now() - interval '10 seconds';
    if v_recent >= 10 then
      raise exception 'CHAT_RATE_LIMITED'
        using errcode = 'P0001',
              detail = 'Terlalu banyak pesan dalam waktu singkat.';
    end if;
  elsif tg_table_name = 'friendships' then
    select count(*) into v_recent
    from public.friendships f
    where f.requester_id = new.requester_id
      and f.created_at >= now() - interval '1 hour';
    if v_recent >= 20 then
      raise exception 'FRIEND_REQUEST_RATE_LIMITED'
        using errcode = 'P0001',
              detail = 'Batas permintaan pertemanan per jam tercapai.';
    end if;
  elsif tg_table_name = 'moderation_reports' then
    select count(*) into v_recent
    from public.moderation_reports r
    where r.reporter_id = new.reporter_id
      and r.created_at >= now() - interval '1 hour';
    if v_recent >= 5 then
      raise exception 'REPORT_RATE_LIMITED'
        using errcode = 'P0001',
              detail = 'Batas laporan per jam tercapai.';
    end if;
  elsif tg_table_name = 'user_reports' then
    select count(*) into v_recent
    from public.user_reports r
    where r.reporter_id = new.reporter_id
      and r.created_at >= now() - interval '1 hour';
    if v_recent >= 5 then
      raise exception 'REPORT_RATE_LIMITED'
        using errcode = 'P0001',
              detail = 'Batas laporan per jam tercapai.';
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_insert_rate_limit() from public, anon;

do $$
begin
  if to_regclass('public.community_messages') is not null then
    drop trigger if exists trg_community_messages_rate_limit on public.community_messages;
    create trigger trg_community_messages_rate_limit
      before insert on public.community_messages
      for each row
      execute function public.guard_insert_rate_limit();
  end if;

  if to_regclass('public.friendships') is not null then
    drop trigger if exists trg_friendships_rate_limit on public.friendships;
    create trigger trg_friendships_rate_limit
      before insert on public.friendships
      for each row
      execute function public.guard_insert_rate_limit();
  end if;

  if to_regclass('public.moderation_reports') is not null then
    drop trigger if exists trg_moderation_reports_rate_limit on public.moderation_reports;
    create trigger trg_moderation_reports_rate_limit
      before insert on public.moderation_reports
      for each row
      execute function public.guard_insert_rate_limit();
  end if;

  if to_regclass('public.user_reports') is not null then
    drop trigger if exists trg_user_reports_rate_limit on public.user_reports;
    create trigger trg_user_reports_rate_limit
      before insert on public.user_reports
      for each row
      execute function public.guard_insert_rate_limit();
  end if;
end;
$$;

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
declare
  v_ids uuid[];
begin
  if auth.uid() is null
     and coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if p_user_ids is null or cardinality(p_user_ids) = 0 then
    return;
  end if;

  v_ids := p_user_ids[1:200];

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
    where p.id = any(v_ids)
    limit 200;
end;
$$;

revoke all on function public.get_public_profiles(uuid[]) from public, anon;
grant execute on function public.get_public_profiles(uuid[]) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. [HIGH-06] Physical Sanity & Anti-Spoof Checks on `public.hike_sessions`
-- ----------------------------------------------------------------------------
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
begin
  if v_is_privileged then
    return new;
  end if;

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

  return new;
end;
$$;

revoke all on function public.guard_hike_sessions_integrity() from public, anon;

do $$
begin
  if to_regclass('public.hike_sessions') is not null then
    alter table public.hike_sessions
      drop constraint if exists hike_sessions_distance_bounds;
    alter table public.hike_sessions
      add constraint hike_sessions_distance_bounds
      check (distance_m is null or (distance_m >= 0 and distance_m <= 250000)) not valid;

    alter table public.hike_sessions
      drop constraint if exists hike_sessions_max_elev_bounds;
    alter table public.hike_sessions
      add constraint hike_sessions_max_elev_bounds
      check (max_elevation_m is null or (max_elevation_m >= -100 and max_elevation_m <= 9000)) not valid;

    alter table public.hike_sessions
      drop constraint if exists hike_sessions_elev_gain_bounds;
    alter table public.hike_sessions
      add constraint hike_sessions_elev_gain_bounds
      check (elevation_gain_m is null or (elevation_gain_m >= 0 and elevation_gain_m <= 15000)) not valid;

    alter table public.hike_sessions
      drop constraint if exists hike_sessions_moving_seconds_min;
    alter table public.hike_sessions
      add constraint hike_sessions_moving_seconds_min
      check (moving_seconds is null or moving_seconds >= 60) not valid;

    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public'
        and table_name = 'hike_sessions'
        and column_name = 'route_points'
    ) then
      alter table public.hike_sessions
        drop constraint if exists hike_sessions_route_points_size_chk;
      alter table public.hike_sessions
        add constraint hike_sessions_route_points_size_chk
        check (
          route_points is null
          or (jsonb_array_length(route_points) <= 3000 and pg_column_size(route_points) <= 262144)
        ) not valid;
    end if;

    drop trigger if exists trg_guard_hike_sessions_integrity on public.hike_sessions;
    create trigger trg_guard_hike_sessions_integrity
      before insert or update on public.hike_sessions
      for each row
      execute function public.guard_hike_sessions_integrity();
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 7. [MED-01], [MED-02], [MED-04] Route Privacy, Creator Anti-Spoof, Avatar & Search Path
-- ----------------------------------------------------------------------------
create or replace function public.trim_jogging_route_points(
  p_points jsonb,
  p_trim_m double precision default 250.0
)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_len integer;
  v_lats double precision[];
  v_lons double precision[];
  v_from_start double precision[];
  v_from_end double precision[];
  v_item jsonb;
  v_lat double precision;
  v_lon double precision;
  v_i integer;
  v_dlat double precision;
  v_dlon double precision;
  v_a double precision;
  v_seg double precision;
  v_out jsonb := '[]'::jsonb;
begin
  if p_points is null or jsonb_typeof(p_points) <> 'array' then
    return null;
  end if;

  v_len := jsonb_array_length(p_points);
  if v_len < 4 then
    return null;
  end if;

  v_lats := array_fill(0.0::double precision, array[v_len]);
  v_lons := array_fill(0.0::double precision, array[v_len]);
  v_from_start := array_fill(0.0::double precision, array[v_len]);
  v_from_end := array_fill(0.0::double precision, array[v_len]);

  for v_i in 1..v_len loop
    v_item := p_points -> (v_i - 1);
    if jsonb_typeof(v_item) = 'array' and jsonb_array_length(v_item) >= 2 then
      v_lat := (v_item ->> 0)::double precision;
      v_lon := (v_item ->> 1)::double precision;
    elsif jsonb_typeof(v_item) = 'object' then
      v_lat := (v_item ->> 'lat')::double precision;
      v_lon := coalesce(v_item ->> 'lon', v_item ->> 'lng')::double precision;
    else
      return null;
    end if;
    if v_lat is null or v_lon is null then
      return null;
    end if;
    v_lats[v_i] := v_lat;
    v_lons[v_i] := v_lon;
  end loop;

  for v_i in 2..v_len loop
    v_dlat := radians(v_lats[v_i] - v_lats[v_i - 1]);
    v_dlon := radians(v_lons[v_i] - v_lons[v_i - 1]);
    v_a := power(sin(v_dlat / 2.0), 2)
           + cos(radians(v_lats[v_i - 1])) * cos(radians(v_lats[v_i]))
           * power(sin(v_dlon / 2.0), 2);
    v_seg := 6371000.0 * 2.0 * atan2(sqrt(least(1.0, greatest(0.0, v_a))), sqrt(greatest(0.0, 1.0 - least(1.0, v_a))));
    v_from_start[v_i] := v_from_start[v_i - 1] + v_seg;
  end loop;

  for v_i in reverse (v_len - 1)..1 loop
    v_from_end[v_i] := v_from_end[v_i + 1] + (v_from_start[v_i + 1] - v_from_start[v_i]);
  end loop;

  for v_i in 1..v_len loop
    if v_from_start[v_i] >= p_trim_m and v_from_end[v_i] >= p_trim_m then
      v_out := v_out || jsonb_build_array(p_points -> (v_i - 1));
    end if;
  end loop;

  if jsonb_array_length(v_out) < 2 then
    return null;
  end if;

  return v_out;
exception
  when others then
    return null;
end;
$$;

revoke all on function public.trim_jogging_route_points(jsonb, double precision) from public;
grant execute on function public.trim_jogging_route_points(jsonb, double precision) to authenticated, service_role;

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
        case
          when not v_is_owner
               and coalesce(nullif(btrim(hs.activity_type::text), ''), 'hiking') = 'jogging'
            then public.trim_jogging_route_points(hs.route_points, 250.0)
          else hs.route_points
        end as route_points,
        case
          when not v_is_owner
               and coalesce(nullif(btrim(hs.activity_type::text), ''), 'hiking') = 'jogging'
            then null::text
          else hs.route_polyline_b64::text
        end as route_polyline_b64,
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
        and coalesce(nullif(btrim(p.stats_visibility::text), ''), 'everyone') = 'everyone'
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

create or replace function public.set_community_created_by()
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
begin
  if v_is_privileged then
    new.created_by := coalesce(new.created_by, new.owner_id, auth.uid());
  else
    new.owner_id := auth.uid();
    new.created_by := auth.uid();
  end if;
  return new;
end;
$$;

revoke all on function public.set_community_created_by() from public, anon;

create or replace function public.update_my_avatar(p_avatar_url text)
returns table (
  id uuid,
  avatar_url text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_url text := btrim(coalesce(p_avatar_url, ''));
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if v_url = ''
     or length(v_url) > 512
     or v_url !~* '^https://([a-z0-9-]+\.r2\.dev|(?:[a-z0-9-]+\.)?hiqeo\.(?:com|id|app)|[a-z0-9-]+\.supabase\.co/storage/v1/object/|lh[0-9]*\.googleusercontent\.com/)'
     or v_url ~* '(x-amz-signature|x-amz-credential|r2\.cloudflarestorage\.com)' then
    raise exception 'AVATAR_URL_INVALID' using errcode = '22023';
  end if;

  update public.profiles p
  set avatar_url = v_url,
      updated_at = now()
  where p.id = v_uid;

  return query
    select p.id, p.avatar_url
    from public.profiles p
    where p.id = v_uid;
end;
$$;

revoke all on function public.update_my_avatar(text) from public, anon;
grant execute on function public.update_my_avatar(text) to authenticated, service_role;

-- Harden remaining active SECURITY DEFINER functions to `SET search_path = ''`
-- and ensure trigger functions have zero PUBLIC/anon EXECUTE privileges.
do $$
declare
  v_fn record;
  v_sig text;
begin
  for v_fn in
    select p.oid, p.proname, p.prosecdef, p.prorettype
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prokind = 'f'
  loop
    v_sig := format('public.%I(%s)', v_fn.proname, pg_get_function_identity_arguments(v_fn.oid));

    if v_fn.prosecdef then
      execute format('alter function %s set search_path = ''''', v_sig);
    end if;

    -- Trigger functions (`trigger` return type = 2279) must never be executable by public/anon.
    if v_fn.prorettype = 'trigger'::regtype then
      execute format('revoke all on function %s from public, anon', v_sig);
    end if;
  end loop;
end;
$$;

notify pgrst, 'reload schema';
