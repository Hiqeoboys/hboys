-- ============================================================================
-- HIQEO 2.1: UNIFIED PUBLIC AVATAR TIER IN COMMUNITY MESSAGES & MEMBERS RPC
-- ============================================================================
-- 1. Ensures `active_plus_avatar_plan(uuid)` and `has_plus_avatar_rim(uuid)` use
--    the exact unified tier rules across Community Chat, Leaderboard, Friends,
--    and Profile screens.
-- 2. Appends `sender_is_official`, `sender_has_plus_rim`, and
--    `sender_plus_plan_id` to `get_community_messages(...)`.
-- 3. Appends `has_plus_rim` and `plus_plan_id` to `list_community_members(uuid)`.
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
    end
  from public.profiles p
  where p.id = p_uid
  limit 1;
$$;

revoke all on function public.active_plus_avatar_plan(uuid) from public;
grant execute on function public.active_plus_avatar_plan(uuid) to authenticated, service_role;

create or replace function public.has_plus_avatar_rim(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.active_plus_avatar_plan(p_uid) is not null, false);
$$;

revoke all on function public.has_plus_avatar_rim(uuid) from public;
grant execute on function public.has_plus_avatar_rim(uuid) to authenticated, service_role;

drop function if exists public.get_community_messages(uuid, integer, timestamptz, timestamptz);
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
    )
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
      public.has_plus_avatar_rim(p.id) as sender_has_plus_rim,
      public.active_plus_avatar_plan(p.id) as sender_plus_plan_id
    from recent m
    left join public.profiles p on p.id = m.sender_id
    left join public.community_messages rm on rm.id = m.reply_to_message_id
    left join public.profiles rp on rp.id = rm.sender_id
    order by m.created_at asc;
end;
$$;

revoke all on function public.get_community_messages(uuid, integer, timestamptz, timestamptz) from public, anon;
grant execute on function public.get_community_messages(uuid, integer, timestamptz, timestamptz) to authenticated, service_role;

drop function if exists public.list_community_members(uuid);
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
    select
      cm.user_id,
      coalesce(p.username::text, '') as username,
      coalesce(nullif(btrim(p.full_name), ''), p.username::text, 'Pendaki') as full_name,
      p.avatar_url,
      cm.role,
      cm.joined_at,
      p.last_seen_at,
      coalesce(p.is_official, false) as is_official,
      public.has_plus_avatar_rim(p.id) as has_plus_rim,
      public.active_plus_avatar_plan(p.id) as plus_plan_id
    from public.community_members cm
    join public.profiles p on p.id = cm.user_id
    where cm.community_id = p_community_id
    order by
      case when cm.role = 'owner' then 0 else 1 end asc,
      cm.joined_at asc
    limit 500;
end;
$$;

revoke all on function public.list_community_members(uuid) from public, anon;
grant execute on function public.list_community_members(uuid) to authenticated, service_role;

notify pgrst, 'reload schema';
