-- ============================================================================
-- HIQEO 2.1 — WAVE 1: CLEANUP GROUP CHAT, HIKING PARTY & HIQEO MESH / VAULT
--                     + PREPARE `profiles.birth_date` FOR ACCOUNT SETUP
-- ============================================================================
-- Preserved 100% intact:
--   * Community Chat (`communities`, `community_members`, `community_messages`,
--     `community_room_visits`)
--   * Leaderboard (`leaderboard_rankings`, `hike_sessions`)
--   * Friends (`friendships`)
--   * Emergency Contacts (`emergency_contacts`)
--   * 5 km Online SOS (`sos_events`, `user_device_locations`,
--     `upsert_my_device_location`, `find_nearby_sos_recipients`, `sos_nearby`)
--   * Google/Apple Auth, Profiles, Cloud Backup, Hiqeo Plus (`subscription_history`)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- PART A: Ensure `public.profiles.birth_date` column, grants & RLS
-- ----------------------------------------------------------------------------
alter table if exists public.profiles
  add column if not exists birth_date date;

comment on column public.profiles.birth_date is
  'Tanggal lahir pengguna (ISO date) yang diisi saat Account Setup.';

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

-- ----------------------------------------------------------------------------
-- PART B: Detach shared tables, RLS policies, & RPCs from Group/Mesh deps
-- ----------------------------------------------------------------------------

-- 1. `public.sos_events` & `public.sos_dispatch_log`: remove `group_id` & `group_hike`
do $$
declare
  v_con record;
  v_has_hiqeo_contacts boolean := false;
begin
  if to_regclass('public.sos_events') is not null then
    drop policy if exists sos_author_or_group_read on public.sos_events;
    drop policy if exists sos_author_or_contact_read on public.sos_events;
    drop policy if exists sos_author_insert on public.sos_events;
    drop policy if exists sos_author_update on public.sos_events;

    if exists (
      select 1
      from information_schema.columns
      where table_schema = 'public'
        and table_name = 'sos_events'
        and column_name = 'sos_mode'
    ) then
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
      where sos_mode = 'group_hike'
         or sos_mode not in ('solo_hike', 'nearby');

      alter table public.sos_events
        alter column sos_mode set default 'nearby';

      alter table public.sos_events
        add constraint sos_events_mode_check
        check (sos_mode in ('solo_hike', 'nearby'));
    end if;

    alter table public.sos_events
      drop column if exists group_id cascade;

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
  end if;

  if to_regclass('public.sos_dispatch_log') is not null then
    drop policy if exists sos_dispatch_read on public.sos_dispatch_log;

    for v_con in
      select conname
      from pg_constraint
      where conrelid = 'public.sos_dispatch_log'::regclass
        and contype = 'c'
        and pg_get_constraintdef(oid) ilike '%target_kind%'
    loop
      execute format(
        'alter table public.sos_dispatch_log drop constraint if exists %I',
        v_con.conname
      );
    end loop;

    delete from public.sos_dispatch_log
    where target_kind = 'group_member';

    alter table public.sos_dispatch_log
      add constraint sos_dispatch_log_target_kind_check
      check (target_kind in ('emergency_contact'));

    create policy sos_dispatch_read
      on public.sos_dispatch_log
      for select
      to authenticated
      using (
        exists (
          select 1
          from public.sos_events s
          where s.id = sos_id
            and s.author_id = (select auth.uid())
        )
      );
  end if;
end;
$$;

-- 2. `public.register_profile`: remove delete on `group_key_blobs`
create or replace function public.register_profile(
  p_username text,
  p_public_key text
)
returns table (id uuid, username text, public_key text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_clean text := lower(btrim(regexp_replace(coalesce(p_username, ''), '^@+', '')));
  v_is_official boolean := public.is_verified_official_email(auth.uid());
  v_existing public.profiles%rowtype;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if v_clean = ''
     or char_length(v_clean) < 3
     or char_length(v_clean) > 20
     or v_clean !~ '^[a-z0-9_.]+$'
     or v_clean ~ '^[._]|[._]$'
     or v_clean ~ '\.\.' then
    raise exception 'USERNAME_INVALID' using errcode = '22023';
  end if;

  if public.is_username_reserved_or_blocked(v_clean, v_uid) then
    raise exception 'USERNAME_BLOCKED' using errcode = '42501';
  end if;

  if p_public_key is null
     or length(p_public_key) <> 44
     or p_public_key !~ '^[A-Za-z0-9+/]{43}=$'
     or length(decode(p_public_key, 'base64')) <> 32 then
    raise exception 'PUBLIC_KEY_INVALID' using errcode = '22023';
  end if;

  perform set_config('app.allow_username_update', 'on', true);
  perform set_config('app.allow_official_sync', 'on', true);

  select * into v_existing from public.profiles p where p.id = v_uid for update;

  if found then
    if coalesce(v_existing.username::text, '') = '' then
      update public.profiles p
      set username = v_clean,
          public_key = p_public_key,
          is_official = v_is_official,
          updated_at = now()
      where p.id = v_uid;
    else
      if lower(v_existing.username::text) <> v_clean then
        raise exception 'USERNAME_IMMUTABLE' using errcode = '42501';
      end if;
      if v_existing.public_key is distinct from p_public_key
         or v_existing.is_official is distinct from v_is_official then
        update public.profiles p
        set public_key = p_public_key,
            is_official = v_is_official,
            updated_at = now()
        where p.id = v_uid;
      end if;
    end if;
  else
    insert into public.profiles (id, username, public_key, is_official)
    values (v_uid, v_clean, p_public_key, v_is_official);
  end if;

  return query
    select p.id, p.username::text, p.public_key
    from public.profiles p
    where p.id = v_uid;
exception
  when unique_violation then
    raise exception 'USERNAME_TAKEN' using errcode = '23505';
end;
$$;

revoke all on function public.register_profile(text, text) from public, anon;
grant execute on function public.register_profile(text, text) to authenticated;

-- 3. `public.chat_notification_mutes` + mute RPCs: community-only
do $$
declare
  v_con record;
begin
  if to_regclass('public.chat_notification_mutes') is not null then
    for v_con in
      select conname
      from pg_constraint
      where conrelid = 'public.chat_notification_mutes'::regclass
        and contype = 'c'
        and pg_get_constraintdef(oid) ilike '%room_type%'
    loop
      execute format(
        'alter table public.chat_notification_mutes drop constraint if exists %I',
        v_con.conname
      );
    end loop;

    delete from public.chat_notification_mutes
    where room_type <> 'community';

    alter table public.chat_notification_mutes
      add constraint chat_notification_mutes_room_type_check
      check (room_type in ('community'));
  end if;
end;
$$;

create or replace function public.sync_chat_mute_to_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    if old.room_type = 'community' then
      update public.community_members
      set is_muted = false,
          muted_until = null
      where community_id = old.room_id
        and user_id = old.user_id;
    end if;
    return old;
  end if;

  if new.muted_until is null then
    new.is_muted := coalesce(new.is_muted, false);
  else
    new.is_muted := true;
  end if;
  new.updated_at := coalesce(new.updated_at, now());

  if new.room_type = 'community' then
    update public.community_members
    set is_muted = new.is_muted,
        muted_until = new.muted_until
    where community_id = new.room_id
      and user_id = new.user_id;
  end if;

  return new;
end;
$$;

revoke all on function public.sync_chat_mute_to_membership() from public, anon;

create or replace function public.set_room_mute(
  p_room_type text,
  p_room_id uuid,
  p_is_muted boolean default true,
  p_muted_until timestamptz default null
)
returns table (
  room_type text,
  room_id uuid,
  is_muted boolean,
  muted_until timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_type text := lower(btrim(coalesce(p_room_type, '')));
  v_until timestamptz;
  v_muted boolean;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;
  if v_type <> 'community' then
    raise exception 'INVALID_ROOM_TYPE' using errcode = '22023';
  end if;
  if p_room_id is null then
    raise exception 'INVALID_ROOM_ID' using errcode = '22023';
  end if;

  if coalesce(p_is_muted, false) = false then
    v_muted := false;
    v_until := null;
  else
    v_muted := true;
    v_until := coalesce(p_muted_until, '9999-12-31T23:59:59Z'::timestamptz);
  end if;

  insert into public.chat_notification_mutes as cnm (
    user_id,
    room_type,
    room_id,
    is_muted,
    muted_until,
    updated_at
  )
  values (
    v_uid,
    v_type,
    p_room_id,
    v_muted,
    v_until,
    now()
  )
  on conflict (user_id, room_type, room_id) do update
    set is_muted = excluded.is_muted,
        muted_until = excluded.muted_until,
        updated_at = now();

  return query
    select v_type, p_room_id, v_muted, v_until;
end;
$$;

revoke all on function public.set_room_mute(text, uuid, boolean, timestamptz) from public, anon;
grant execute on function public.set_room_mute(text, uuid, boolean, timestamptz) to authenticated;

create or replace function public.my_chat_mutes()
returns table (
  room_type text,
  room_id uuid,
  is_muted boolean,
  muted_until timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  return query
    select
      m.room_type,
      m.room_id,
      (m.is_muted or (m.muted_until is not null and m.muted_until > now())) as is_muted,
      m.muted_until
    from public.chat_notification_mutes m
    where m.user_id = v_uid
      and m.room_type = 'community'
      and (m.is_muted = true or (m.muted_until is not null and m.muted_until > now()))
    union
    select
      'community'::text as room_type,
      cm.community_id as room_id,
      true as is_muted,
      coalesce(cm.muted_until, '9999-12-31T23:59:59Z'::timestamptz) as muted_until
    from public.community_members cm
    where cm.user_id = v_uid
      and (cm.is_muted = true or (cm.muted_until is not null and cm.muted_until > now()));
end;
$$;

revoke all on function public.my_chat_mutes() from public, anon;
grant execute on function public.my_chat_mutes() to authenticated;

-- 4. `public.mark_room_read` & `public.social_latest_messages`: community-only
create or replace function public.mark_room_read(
  p_room_kind text,
  p_room_id uuid,
  p_last_read_at timestamptz default now(),
  p_last_read_message_id text default null
)
returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_kind text := lower(btrim(coalesce(p_room_kind, '')));
  v_read_at timestamptz := coalesce(p_last_read_at, now());
  v_msg_id text := nullif(btrim(coalesce(p_last_read_message_id, '')), '');
  v_stored timestamptz;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;
  if p_room_id is null then
    return v_read_at;
  end if;

  if v_kind = 'community' then
    if not exists (select 1 from public.communities c where c.id = p_room_id) then
      return v_read_at;
    end if;

    perform public.record_community_first_entry(p_room_id);

    update public.community_room_visits v
    set
      last_read_at = greatest(coalesce(v.last_read_at, '-infinity'::timestamptz), v_read_at),
      last_read_message_id = coalesce(v_msg_id, v.last_read_message_id)
    where v.user_id = v_uid
      and v.community_id = p_room_id
    returning v.last_read_at into v_stored;

    update public.community_members cm
    set
      last_read_at = greatest(coalesce(cm.last_read_at, '-infinity'::timestamptz), v_read_at),
      last_read_message_id = coalesce(v_msg_id, cm.last_read_message_id)
    where cm.user_id = v_uid
      and cm.community_id = p_room_id;

    return coalesce(v_stored, v_read_at);
  end if;

  return v_read_at;
end;
$$;

revoke all on function public.mark_room_read(text, uuid, timestamptz, text) from public, anon;
grant execute on function public.mark_room_read(text, uuid, timestamptz, text) to authenticated;

drop function if exists public.social_latest_messages();
create function public.social_latest_messages()
returns table (
  room_kind text,
  room_id uuid,
  message_id text,
  sender_id uuid,
  sender_name text,
  message_type text,
  content text,
  ciphertext text,
  key_version integer,
  is_deleted boolean,
  is_cancelled boolean,
  created_at timestamptz,
  last_read_at timestamptz,
  last_read_message_id text
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  return query
    select distinct on (cm.community_id)
      'community'::text as room_kind,
      cm.community_id as room_id,
      cm.id::text as message_id,
      cm.sender_id,
      coalesce(
        nullif(btrim(p.full_name), ''),
        nullif(btrim(p.username::text), ''),
        nullif(btrim(cm.sender_name), ''),
        'Pendaki'
      ) as sender_name,
      cm.message_type,
      case when cm.is_deleted then null else cm.content end as content,
      null::text as ciphertext,
      null::integer as key_version,
      coalesce(cm.is_deleted, false) as is_deleted,
      false as is_cancelled,
      cm.created_at,
      case
        when v.last_read_at is null then m.last_read_at
        when m.last_read_at is null then v.last_read_at
        else greatest(v.last_read_at, m.last_read_at)
      end as last_read_at,
      coalesce(v.last_read_message_id, m.last_read_message_id) as last_read_message_id
    from public.community_messages cm
    join public.community_members m
      on m.community_id = cm.community_id and m.user_id = v_uid
    left join public.community_room_visits v
      on v.community_id = cm.community_id and v.user_id = v_uid
    left join public.profiles p on p.id = cm.sender_id
    where cm.created_at >= coalesce(v.first_entered_at, m.first_entered_at, m.joined_at)
    order by cm.community_id, cm.created_at desc;
end;
$$;

revoke all on function public.social_latest_messages() from public, anon;
grant execute on function public.social_latest_messages() to authenticated;

-- 5. `public.user_notifications`: remove legacy group notification types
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

    delete from public.user_notifications
    where type in (
      'group_invitation',
      'group_ready',
      'group_hike_cancelled',
      'hike_started',
      'group_chat',
      'group_message',
      'group_hike_invite'
    );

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
  end if;
end;
$$;

-- 6. `public.dispatch_fcm_webhook()`: community, friendships, emergency_contacts & SOS only
create or replace function public.dispatch_fcm_webhook()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_url text := coalesce(
    nullif(btrim(current_setting('app.settings.fcm_webhook_url', true)), ''),
    nullif(btrim(current_setting('app.fcm_edge_url', true)), '')
  );
  v_secret text := coalesce(
    nullif(btrim(current_setting('app.settings.fcm_webhook_secret', true)), ''),
    nullif(btrim(current_setting('app.fcm_webhook_secret', true)), '')
  );
begin
  if v_url is null or v_secret is null or to_regnamespace('net') is null then
    return new;
  end if;

  if tg_table_name = 'community_messages' then
    if tg_op = 'INSERT' then
      if coalesce(new.is_deleted, false) then
        return new;
      end if;
    elsif tg_op = 'UPDATE' then
      if not (
        coalesce(new.is_deleted, false) = true
        and coalesce(old.is_deleted, false) = false
      ) then
        return new;
      end if;
    else
      return new;
    end if;
  end if;

  if tg_table_name = 'friendships' and new.status <> 'pending' then
    return new;
  end if;

  if tg_table_name = 'sos_events' then
    if new.status <> 'active' then
      return new;
    end if;
    if tg_op = 'UPDATE' and old.status = 'active' then
      return new;
    end if;
  end if;

  perform net.http_post(
    url := v_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-webhook-secret', v_secret,
      'x-hiqeo-webhook-secret', v_secret
    ),
    body := jsonb_build_object(
      'type', tg_op,
      'table', tg_table_name,
      'record', row_to_json(new),
      'old_record', case when tg_op = 'UPDATE' then row_to_json(old) else null end
    )
  );
  return new;
exception when others then
  return new;
end;
$$;

revoke all on function public.dispatch_fcm_webhook() from public, anon;

-- ----------------------------------------------------------------------------
-- PART C: Drop legacy storage policies, realtime publications, RPCs & tables
-- ----------------------------------------------------------------------------

-- 1. Drop RLS policies for legacy voice buckets (`group-voice`, `chat-voice-notes`)
--    NOTE: Buckets themselves and existing files must be emptied & deleted via
--    Supabase Dashboard / Storage API (never `DELETE FROM storage.*` in SQL).
do $$
begin
  drop policy if exists group_voice_select_member on storage.objects;
  drop policy if exists group_voice_insert_member on storage.objects;
  drop policy if exists group_voice_update_own on storage.objects;
  drop policy if exists group_voice_delete_own on storage.objects;
  drop policy if exists chat_voice_notes_member_select on storage.objects;
  drop policy if exists chat_voice_notes_member_insert on storage.objects;
  drop policy if exists chat_voice_notes_member_update on storage.objects;
  drop policy if exists chat_voice_notes_member_delete on storage.objects;
exception when insufficient_privilege then
  raise notice 'Skipped dropping storage.objects group/chat voice policies due to privilege.';
end;
$$;

-- 2. Detach legacy Group/Mesh tables from `supabase_realtime`
do $$
declare
  v_table text;
  v_tables text[] := array[
    'groups',
    'group_members',
    'invitations',
    'group_key_blobs',
    'group_messages',
    'member_locations',
    'last_known_locations',
    'group_hike_prep',
    'group_key_vault'
  ];
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach v_table in array v_tables loop
      if exists (
        select 1
        from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = v_table
      ) then
        execute format(
          'alter publication supabase_realtime drop table public.%I',
          v_table
        );
      end if;
    end loop;
  end if;
end;
$$;

-- 3. Drop triggers attached to legacy group tables (if tables still exist)
do $$
begin
  if to_regclass('public.groups') is not null then
    drop trigger if exists trg_groups_cleanup_voice on public.groups;
  end if;
  if to_regclass('public.group_messages') is not null then
    drop trigger if exists trg_group_messages_e2ee_upsert on public.group_messages;
    drop trigger if exists trg_group_messages_idempotency on public.group_messages;
  end if;
  if to_regclass('public.member_locations') is not null then
    drop trigger if exists trg_member_locations_guard_chronology on public.member_locations;
  end if;
  if to_regclass('public.invitations') is not null then
    drop trigger if exists trg_invitations_fcm on public.invitations;
  end if;
end;
$$;

-- 4. Drop legacy Group Chat, Party Prep, & E2EE Group Key Vault functions
drop function if exists public.create_group(text, text);
drop function if exists public.create_group(text, text, text);
drop function if exists public.delete_group(uuid);
drop function if exists public.leave_group(uuid);
drop function if exists public.invite_user(uuid, text);
drop function if exists public.my_groups();
drop function if exists public.update_group_avatar(uuid, text);
drop function if exists public.my_pending_invitations();
drop function if exists public.respond_invitation(uuid, boolean);
drop function if exists public.group_members_directory(uuid);
drop function if exists public.group_members_detail(uuid);
drop function if exists public.remove_group_member(uuid, uuid);
drop function if exists public.publish_group_keys(uuid, integer, jsonb);
drop function if exists public.group_members_missing_key(uuid, integer);
drop function if exists public.mark_group_hike_ready(uuid);
drop function if exists public.unmark_group_hike_ready(uuid);
drop function if exists public.start_group_hike_prep(uuid, text, text);
drop function if exists public.cancel_group_hike_prep(uuid, text);
drop function if exists public.soft_delete_group_message(uuid, uuid);
drop function if exists public.cleanup_expired_group_voice();
drop function if exists public.trg_cleanup_group_voice_objects() cascade;
drop function if exists public.guard_group_messages_idempotency() cascade;
drop function if exists public.guard_group_messages_e2ee_upsert() cascade;
drop function if exists public.guard_member_locations_chronology() cascade;
drop function if exists public.dispatch_group_hike_prep_fcm() cascade;
drop function if exists public.store_group_vault_key(uuid, integer, text);
drop function if exists public.fetch_group_vault_keys(uuid);
drop function if exists public.fetch_my_group_vault_keys();
drop function if exists public._hiqeo_vault_secret();
drop function if exists public.is_group_member(uuid) cascade;
drop function if exists public.is_user_in_group(uuid, uuid) cascade;

do $$
begin
  drop function if exists public.try_parse_uuid(text);
exception when dependent_objects_still_exist then
  null;
end;
$$;

-- 5. Drop all 10 legacy Group Chat, Party, & Vault tables
drop table if exists public.group_key_vault cascade;
drop table if exists public.hiqeo_vault_master_keys cascade;
drop table if exists public.group_key_blobs cascade;
drop table if exists public.group_hike_prep cascade;
drop table if exists public.group_messages cascade;
drop table if exists public.member_locations cascade;
drop table if exists public.last_known_locations cascade;
drop table if exists public.invitations cascade;
drop table if exists public.group_members cascade;
drop table if exists public.groups cascade;
