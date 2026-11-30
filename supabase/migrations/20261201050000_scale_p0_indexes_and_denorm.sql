-- ============================================================================
-- HIQEO P0.1: PRODUCTION SCALE INDEXES, COMMUNITIES DENORMALIZATION & O(1) RPCS
-- ============================================================================
-- Target: 1k -> 100k users & high-concurrency login/chat spikes.
-- Rules:
--   1. 100% idempotent (IF NOT EXISTS / CREATE OR REPLACE / guarded DDL).
--   2. No CREATE INDEX CONCURRENTLY (compatible with SQL Editor & supabase db push).
--   3. Preserves all Convo A security & privacy hardening invariants.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Missing B-Tree / Partial Indexes (zero Seq Scan at 100k+ rows)
-- ----------------------------------------------------------------------------
do $$
begin
  if to_regclass('public.community_messages') is not null then
    create index if not exists idx_community_messages_comm_created
      on public.community_messages (community_id, created_at desc);
  end if;

  if to_regclass('public.community_members') is not null then
    create index if not exists idx_community_members_user_comm
      on public.community_members (user_id, community_id);

    create index if not exists idx_community_members_comm_role_joined
      on public.community_members (community_id, role, joined_at);
  end if;

  if to_regclass('public.profiles') is not null then
    create index if not exists idx_profiles_username_lower_prefix
      on public.profiles (lower(username) text_pattern_ops)
      where username is not null;

    if exists (
      select 1
      from information_schema.columns
      where table_schema = 'public'
        and table_name = 'profiles'
        and column_name = 'is_plus'
    ) then
      create index if not exists idx_profiles_plus_active
        on public.profiles (id)
        where is_plus = true;
    end if;
  end if;

  if to_regclass('public.emergency_contacts') is not null then
    create index if not exists idx_emergency_contacts_user_id
      on public.emergency_contacts (user_id);

    if exists (
      select 1
      from information_schema.columns
      where table_schema = 'public'
        and table_name = 'emergency_contacts'
        and column_name = 'contact_kind'
    ) and exists (
      select 1
      from information_schema.columns
      where table_schema = 'public'
        and table_name = 'emergency_contacts'
        and column_name = 'contact_user_id'
    ) then
      create index if not exists idx_emergency_contacts_hiqeo_target
        on public.emergency_contacts (contact_user_id, user_id)
        where contact_kind = 'hiqeo_account';
    end if;
  end if;

  if to_regclass('public.sos_events') is not null then
    create index if not exists idx_sos_events_received_at_desc
      on public.sos_events (received_at desc);

    create index if not exists idx_sos_events_author_received
      on public.sos_events (author_id, received_at desc);
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 2. Denormalize `public.communities` (member_count + last_message_*)
-- ----------------------------------------------------------------------------
alter table if exists public.communities
  add column if not exists member_count integer not null default 0,
  add column if not exists last_message_at timestamptz,
  add column if not exists last_message_id uuid,
  add column if not exists last_message_sender_id uuid,
  add column if not exists last_message_sender_name text,
  add column if not exists last_message_type text,
  add column if not exists last_message_preview text,
  add column if not exists last_message_is_deleted boolean not null default false;

do $$
begin
  if to_regclass('public.communities') is not null then
    create index if not exists idx_communities_last_msg_created
      on public.communities (last_message_at desc nulls last, created_at desc);
  end if;
end;
$$;

-- Backfill denormalized counts & latest message metadata idempotently.
do $$
begin
  if to_regclass('public.communities') is not null
     and to_regclass('public.community_members') is not null then
    update public.communities c
       set member_count = coalesce(cnt.cnt, 0)
      from (
        select cm.community_id, count(*)::integer as cnt
          from public.community_members cm
         group by cm.community_id
      ) cnt
     where c.id = cnt.community_id
       and c.member_count is distinct from cnt.cnt;

    update public.communities c
       set member_count = 0
     where c.member_count <> 0
       and not exists (
         select 1
           from public.community_members cm
          where cm.community_id = c.id
       );
  end if;

  if to_regclass('public.communities') is not null
     and to_regclass('public.community_messages') is not null then
    update public.communities c
       set last_message_at = lm.created_at,
           last_message_id = lm.id,
           last_message_sender_id = lm.sender_id,
           last_message_sender_name = coalesce(nullif(btrim(lm.sender_name), ''), 'Pendaki'),
           last_message_type = lm.message_type,
           last_message_preview = case
             when coalesce(lm.is_deleted, false) then null
             else left(coalesce(lm.content, ''), 200)
           end,
           last_message_is_deleted = coalesce(lm.is_deleted, false)
      from (
        select distinct on (m.community_id)
          m.community_id,
          m.id,
          m.created_at,
          m.sender_id,
          m.sender_name,
          m.message_type,
          m.content,
          m.is_deleted
          from public.community_messages m
         order by m.community_id, m.created_at desc
      ) lm
     where c.id = lm.community_id
       and (
         c.last_message_id is distinct from lm.id
         or c.last_message_at is distinct from lm.created_at
         or c.last_message_is_deleted is distinct from coalesce(lm.is_deleted, false)
       );
  end if;
end;
$$;

-- Triggers to keep denormalized columns synchronized.
create or replace function public.sync_community_member_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    update public.communities
       set member_count = greatest(member_count + 1, 0)
     where id = new.community_id;
    return new;
  elsif tg_op = 'DELETE' then
    update public.communities
       set member_count = greatest(member_count - 1, 0)
     where id = old.community_id;
    return old;
  elsif tg_op = 'UPDATE' and new.community_id is distinct from old.community_id then
    update public.communities
       set member_count = greatest(member_count - 1, 0)
     where id = old.community_id;
    update public.communities
       set member_count = greatest(member_count + 1, 0)
     where id = new.community_id;
    return new;
  end if;
  return coalesce(new, old);
end;
$$;

revoke all on function public.sync_community_member_count() from public, anon;

create or replace function public.sync_community_last_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_latest record;
begin
  if tg_op = 'INSERT' then
    update public.communities c
       set last_message_at = new.created_at,
           last_message_id = new.id,
           last_message_sender_id = new.sender_id,
           last_message_sender_name = coalesce(nullif(btrim(new.sender_name), ''), 'Pendaki'),
           last_message_type = new.message_type,
           last_message_preview = case
             when coalesce(new.is_deleted, false) then null
             else left(coalesce(new.content, ''), 200)
           end,
           last_message_is_deleted = coalesce(new.is_deleted, false)
     where c.id = new.community_id
       and (c.last_message_at is null or new.created_at >= c.last_message_at);
    return new;
  elsif tg_op = 'UPDATE' then
    update public.communities c
       set last_message_preview = case
             when coalesce(new.is_deleted, false) then null
             else left(coalesce(new.content, ''), 200)
           end,
           last_message_is_deleted = coalesce(new.is_deleted, false)
     where c.id = new.community_id
       and c.last_message_id = new.id;
    return new;
  elsif tg_op = 'DELETE' then
    if exists (
      select 1
        from public.communities c
       where c.id = old.community_id
         and c.last_message_id = old.id
    ) then
      select m.id,
             m.created_at,
             m.sender_id,
             m.sender_name,
             m.message_type,
             m.content,
             m.is_deleted
        into v_latest
        from public.community_messages m
       where m.community_id = old.community_id
       order by m.created_at desc
       limit 1;

      if found then
        update public.communities
           set last_message_at = v_latest.created_at,
               last_message_id = v_latest.id,
               last_message_sender_id = v_latest.sender_id,
               last_message_sender_name = coalesce(nullif(btrim(v_latest.sender_name), ''), 'Pendaki'),
               last_message_type = v_latest.message_type,
               last_message_preview = case
                 when coalesce(v_latest.is_deleted, false) then null
                 else left(coalesce(v_latest.content, ''), 200)
               end,
               last_message_is_deleted = coalesce(v_latest.is_deleted, false)
         where id = old.community_id;
      else
        update public.communities
           set last_message_at = null,
               last_message_id = null,
               last_message_sender_id = null,
               last_message_sender_name = null,
               last_message_type = null,
               last_message_preview = null,
               last_message_is_deleted = false
         where id = old.community_id;
      end if;
    end if;
    return old;
  end if;
  return coalesce(new, old);
end;
$$;

revoke all on function public.sync_community_last_message() from public, anon;

do $$
begin
  if to_regclass('public.community_members') is not null then
    drop trigger if exists trg_sync_community_member_count on public.community_members;
    create trigger trg_sync_community_member_count
      after insert or delete or update of community_id on public.community_members
      for each row
      execute function public.sync_community_member_count();
  end if;

  if to_regclass('public.community_messages') is not null then
    drop trigger if exists trg_sync_community_last_message on public.community_messages;
    create trigger trg_sync_community_last_message
      after insert or delete or update of is_deleted, content on public.community_messages
      for each row
      execute function public.sync_community_last_message();
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 3. Optimized O(1) / Sargable RPCs (`SET search_path = ''`)
-- ----------------------------------------------------------------------------

-- 3a. `search_users_by_username`: sargable prefix LIKE matching `idx_profiles_username_lower_prefix`
create or replace function public.search_users_by_username(
  p_query text,
  p_limit integer default 15
)
returns table (
  id uuid,
  username text,
  full_name text,
  avatar_url text,
  is_official boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_clean text;
  v_escaped text;
  v_lim integer := least(greatest(coalesce(p_limit, 15), 1), 15);
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  v_clean := lower(btrim(regexp_replace(coalesce(p_query, ''), '^@+', '')));
  if v_clean = '' then
    return;
  end if;

  v_escaped := replace(replace(replace(v_clean, '\', '\\'), '%', '\%'), '_', '\_');

  return query
    select
      p.id,
      p.username::text,
      coalesce(nullif(btrim(p.full_name), ''), p.username::text) as full_name,
      p.avatar_url,
      p.is_official
    from public.profiles p
    where p.id <> v_uid
      and p.username is not null
      and lower(p.username) like (v_escaped || '%') escape '\'
    order by lower(p.username) asc
    limit v_lim;
end;
$$;

revoke all on function public.search_users_by_username(text, integer) from public, anon;
grant execute on function public.search_users_by_username(text, integer) to authenticated;

-- 3b. `list_communities_with_meta`: reads denormalized counts & timestamps, bounded by p_limit
drop function if exists public.list_communities_with_meta();
drop function if exists public.list_communities_with_meta(integer);
create or replace function public.list_communities_with_meta(
  p_limit integer default 50
)
returns table (
  id uuid,
  name text,
  description text,
  avatar_url text,
  owner_id uuid,
  created_by uuid,
  creator_name text,
  creator_username text,
  creator_avatar_url text,
  member_count integer,
  is_joined boolean,
  created_at timestamptz,
  last_message_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_lim integer := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  return query
    select
      c.id,
      c.name,
      c.description,
      c.avatar_url,
      c.owner_id,
      coalesce(c.created_by, c.owner_id) as created_by,
      coalesce(nullif(btrim(p.full_name), ''), nullif(btrim(p.username::text), ''), 'Pendaki') as creator_name,
      p.username::text as creator_username,
      p.avatar_url as creator_avatar_url,
      greatest(coalesce(c.member_count, 0), 0)::integer as member_count,
      (self_m.user_id is not null) as is_joined,
      c.created_at,
      c.last_message_at
    from public.communities c
    left join public.profiles p on p.id = coalesce(c.created_by, c.owner_id)
    left join public.community_members self_m
      on self_m.community_id = c.id
     and self_m.user_id = v_uid
    order by c.last_message_at desc nulls last, c.created_at desc
    limit v_lim;
end;
$$;

revoke all on function public.list_communities_with_meta(integer) from public, anon;
grant execute on function public.list_communities_with_meta(integer) to authenticated;

-- 3c. `social_latest_messages`: reads denormalized `communities.last_message_*` O(1)
drop function if exists public.social_latest_messages();
drop function if exists public.social_latest_messages(integer);
create or replace function public.social_latest_messages(
  p_limit integer default 50
)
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
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_lim integer := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  return query
    select
      'community'::text as room_kind,
      c.id as room_id,
      c.last_message_id::text as message_id,
      c.last_message_sender_id as sender_id,
      coalesce(
        nullif(btrim(p.full_name), ''),
        nullif(btrim(p.username::text), ''),
        nullif(btrim(c.last_message_sender_name), ''),
        'Pendaki'
      ) as sender_name,
      c.last_message_type as message_type,
      case when c.last_message_is_deleted then null else c.last_message_preview end as content,
      null::text as ciphertext,
      null::integer as key_version,
      coalesce(c.last_message_is_deleted, false) as is_deleted,
      false as is_cancelled,
      c.last_message_at as created_at,
      case
        when v.last_read_at is null then m.last_read_at
        when m.last_read_at is null then v.last_read_at
        else greatest(v.last_read_at, m.last_read_at)
      end as last_read_at,
      coalesce(v.last_read_message_id, m.last_read_message_id) as last_read_message_id
    from public.community_members m
    join public.communities c on c.id = m.community_id
    left join public.community_room_visits v
      on v.community_id = m.community_id and v.user_id = v_uid
    left join public.profiles p on p.id = c.last_message_sender_id
    where m.user_id = v_uid
      and c.last_message_id is not null
      and c.last_message_at is not null
      and c.last_message_at >= coalesce(v.first_entered_at, m.first_entered_at, m.joined_at)
    order by c.last_message_at desc
    limit v_lim;
end;
$$;

revoke all on function public.social_latest_messages(integer) from public, anon;
grant execute on function public.social_latest_messages(integer) to authenticated;

-- 3d. `get_community_messages`: inline Plus rim/plan computation (0 per-row SECURITY DEFINER)
create or replace function public.get_community_messages(
  p_community_id uuid,
  p_limit integer default 40,
  p_before timestamptz default null,
  p_since timestamptz default null
)
returns table (
  id uuid,
  community_id uuid,
  sender_id uuid,
  sender_name text,
  sender_username text,
  sender_avatar_url text,
  message_type text,
  content text,
  media_url text,
  media_thumbnail_url text,
  media_duration_sec integer,
  is_deleted boolean,
  deleted_at timestamptz,
  reply_to_message_id uuid,
  reply_to_sender_id uuid,
  reply_to_sender_name text,
  reply_to_content text,
  reply_to_message_type text,
  reply_to_is_deleted boolean,
  mentioned_user_ids uuid[],
  created_at timestamptz,
  sender_is_official boolean,
  sender_has_plus_rim boolean,
  sender_plus_plan_id text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_lim integer := least(greatest(coalesce(p_limit, 40), 1), 200);
  v_first_entered timestamptz;
  v_effective_since timestamptz;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  v_first_entered := public.record_community_first_entry(p_community_id);
  v_effective_since := greatest(v_first_entered, coalesce(p_since, v_first_entered));

  return query
    with recent as (
      select m.*
      from public.community_messages m
      where m.community_id = p_community_id
        and m.created_at >= v_effective_since
        and (p_before is null or m.created_at < p_before)
      order by m.created_at desc
      limit v_lim
    ),
    enriched as (
      select
        m.id,
        m.community_id,
        m.sender_id,
        coalesce(
          nullif(btrim(p.full_name), ''),
          nullif(btrim(p.username::text), ''),
          nullif(btrim(m.sender_name), ''),
          'Pendaki'
        ) as sender_name,
        p.username::text as sender_username,
        p.avatar_url as sender_avatar_url,
        m.message_type,
        case when m.is_deleted then null else m.content end as content,
        case when m.is_deleted then null else m.media_url end as media_url,
        case when m.is_deleted then null else m.media_thumbnail_url end as media_thumbnail_url,
        case when m.is_deleted then null else m.media_duration_sec end as media_duration_sec,
        m.is_deleted,
        m.deleted_at,
        m.reply_to_message_id,
        rm.sender_id as reply_to_sender_id,
        coalesce(
          nullif(btrim(rp.full_name), ''),
          nullif(btrim(rp.username::text), ''),
          nullif(btrim(rm.sender_name), ''),
          case when rm.id is not null then 'Pendaki' else null end
        ) as reply_to_sender_name,
        case when rm.is_deleted then null else rm.content end as reply_to_content,
        rm.message_type as reply_to_message_type,
        coalesce(rm.is_deleted, false) as reply_to_is_deleted,
        coalesce(m.mentioned_user_ids, '{}') as mentioned_user_ids,
        m.created_at,
        coalesce(p.is_official, false) as sender_is_official,
        case
          when p.id is null or coalesce(p.is_plus, false) = false then null::text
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
        end as calc_plan_id
      from recent m
      left join public.profiles p on p.id = m.sender_id
      left join public.community_messages rm on rm.id = m.reply_to_message_id
      left join public.profiles rp on rp.id = rm.sender_id
    )
    select
      e.id,
      e.community_id,
      e.sender_id,
      e.sender_name,
      e.sender_username,
      e.sender_avatar_url,
      e.message_type,
      e.content,
      e.media_url,
      e.media_thumbnail_url,
      e.media_duration_sec,
      e.is_deleted,
      e.deleted_at,
      e.reply_to_message_id,
      e.reply_to_sender_id,
      e.reply_to_sender_name,
      e.reply_to_content,
      e.reply_to_message_type,
      e.reply_to_is_deleted,
      e.mentioned_user_ids,
      e.created_at,
      e.sender_is_official,
      (e.calc_plan_id is not null) as sender_has_plus_rim,
      e.calc_plan_id as sender_plus_plan_id
    from enriched e
    order by e.created_at asc;
end;
$$;

revoke all on function public.get_community_messages(uuid, integer, timestamptz, timestamptz) from public, anon;
grant execute on function public.get_community_messages(uuid, integer, timestamptz, timestamptz) to authenticated, service_role;

-- 3e. `list_community_members`: inline Plus rim/plan computation
create or replace function public.list_community_members(p_community_id uuid)
returns table (
  user_id uuid,
  username text,
  full_name text,
  avatar_url text,
  role text,
  joined_at timestamptz,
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
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  return query
    with base as (
      select
        cm.user_id,
        coalesce(p.username::text, '') as username,
        coalesce(nullif(btrim(p.full_name), ''), p.username::text, 'Pendaki') as full_name,
        p.avatar_url,
        cm.role,
        cm.joined_at,
        p.last_seen_at,
        coalesce(p.is_official, false) as is_official,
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
        end as calc_plan_id
      from public.community_members cm
      join public.profiles p on p.id = cm.user_id
      where cm.community_id = p_community_id
      order by
        case when cm.role = 'owner' then 0 else 1 end asc,
        cm.joined_at asc
      limit 500
    )
    select
      b.user_id,
      b.username,
      b.full_name,
      b.avatar_url,
      b.role,
      b.joined_at,
      b.last_seen_at,
      b.is_official,
      (b.calc_plan_id is not null) as has_plus_rim,
      b.calc_plan_id as plus_plan_id
    from base b;
end;
$$;

revoke all on function public.list_community_members(uuid) from public, anon;
grant execute on function public.list_community_members(uuid) to authenticated, service_role;

-- 3f. `get_public_profiles`: keep 200-ID slice & inline Plus rim/plan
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
    with base as (
      select
        p.id,
        p.username::text as username,
        nullif(btrim(p.full_name), '') as full_name,
        p.avatar_url,
        p.last_seen_at,
        coalesce(p.is_official, false) as is_official,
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
        end as calc_plan_id
      from public.profiles p
      where p.id = any(v_ids)
      limit 200
    )
    select
      b.id,
      b.username,
      b.full_name,
      b.avatar_url,
      b.last_seen_at,
      b.is_official,
      (b.calc_plan_id is not null) as has_plus_rim,
      b.calc_plan_id as plus_plan_id
    from base b;
end;
$$;

revoke all on function public.get_public_profiles(uuid[]) from public, anon;
grant execute on function public.get_public_profiles(uuid[]) to authenticated, service_role;

-- 3g. `leaderboard_rankings`: sargable `hs.activity_type = 'hiking'` + inline Plus checks + `stats_visibility`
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
