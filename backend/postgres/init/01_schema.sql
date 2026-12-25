SET check_function_bodies = off;

-- ============================================================================
-- Hiqeo AWS EC2 PostgreSQL 16 + PostGIS Complete Schema
-- Replaces Supabase Auth + Public Schema + Adds Social Feature "Jejak"
-- All Foreign Keys indexed, partial indexes for hot paths, keyset-ready.
-- ============================================================================

create extension if not exists pgcrypto;
create extension if not exists postgis;
create extension if not exists pg_stat_statements;

-- ----------------------------------------------------------------------------
-- 0. Shared Helper Functions
-- ----------------------------------------------------------------------------
create or replace function public.hiqeo_touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.normalize_username(p_raw text)
returns text
language plpgsql
immutable
as $$
declare
  v_clean text;
begin
  v_clean := lower(coalesce(p_raw, ''));
  v_clean := translate(v_clean, '01345789@$', 'oieastbgas');
  v_clean := regexp_replace(v_clean, '[^a-z0-9]+', '', 'g');
  v_clean := regexp_replace(v_clean, '(.)\1{2,}', '\1\1', 'g');
  return v_clean;
end;
$$;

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

create or replace function public.haversine_distance_m(
  p_lat1 double precision,
  p_lon1 double precision,
  p_lat2 double precision,
  p_lon2 double precision
)
returns double precision
language sql
immutable
strict
parallel safe
as $$
  select
    6371008.8 * 2.0 * asin(
      least(
        1.0,
        sqrt(
          power(sin(radians((p_lat2 - p_lat1) / 2.0)), 2) +
          cos(radians(p_lat1)) * cos(radians(p_lat2)) *
          power(sin(radians((p_lon2 - p_lon1) / 2.0)), 2)
        )
      )
    );
$$;

-- ----------------------------------------------------------------------------
-- 1. Self-Hosted Auth, Identities & User Profiles
-- ----------------------------------------------------------------------------
create table if not exists public.profiles (
  id                           uuid primary key default gen_random_uuid(),
  username                     text,
  public_key                   text,
  full_name                    text,
  avatar_url                   text,
  email                        text,
  birth_date                   date,
  role                         text not null default 'user' check (role in ('user', 'moderator', 'admin')),
  password_hash                text,
  is_plus                      boolean not null default false,
  plus_plan_id                 text not null default 'free',
  plus_started_at              timestamptz,
  plus_expires_at              timestamptz,
  is_official                  boolean not null default false,
  fcm_token                    text,
  last_seen_at                 timestamptz,
  username_changed_at          timestamptz,
  stats_visibility             text not null default 'everyone' check (stats_visibility in ('everyone', 'friends', 'none')),
  jejak_visibility             text not null default 'everyone' check (jejak_visibility in ('everyone', 'friends', 'none')),
  verified_academic_email_hash text unique,
  student_verified_at          timestamptz,
  student_verification_method  text,
  student_institution_domain   text,
  strava_import_count          integer not null default 0 check (strava_import_count >= 0),
  sessions_revoked_after       timestamptz,
  created_at                   timestamptz not null default now(),
  updated_at                   timestamptz not null default now()
);

create unique index if not exists idx_profiles_username_lower_unique
  on public.profiles (lower(username))
  where username is not null;

create index if not exists idx_profiles_username_lower_prefix
  on public.profiles (lower(username) text_pattern_ops)
  where username is not null;

create unique index if not exists idx_profiles_email_lower_unique
  on public.profiles (lower(email))
  where email is not null;

create index if not exists idx_profiles_plus_active
  on public.profiles (id, plus_plan_id, plus_expires_at)
  where is_plus = true;

create index if not exists idx_profiles_admin_role
  on public.profiles (role)
  where role in ('admin', 'moderator');

create index if not exists idx_profiles_last_seen_present
  on public.profiles (last_seen_at desc)
  where last_seen_at is not null;

drop trigger if exists trg_profiles_touch_updated on public.profiles;
create trigger trg_profiles_touch_updated
  before update on public.profiles
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.auth_identities (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references public.profiles (id) on delete cascade,
  provider         text not null check (provider in ('google', 'apple')),
  provider_subject text not null,
  email            text,
  created_at       timestamptz not null default now(),
  unique (provider, provider_subject),
  unique (user_id, provider)
);

create index if not exists idx_auth_identities_user_id
  on public.auth_identities (user_id);

create table if not exists public.auth_refresh_tokens (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  token_hash  text not null unique,
  device_info text,
  ip_address  inet,
  expires_at  timestamptz not null,
  revoked_at  timestamptz,
  created_at  timestamptz not null default now()
);

create index if not exists idx_auth_refresh_tokens_user_created
  on public.auth_refresh_tokens (user_id, created_at desc);

create index if not exists idx_auth_refresh_tokens_active_expires
  on public.auth_refresh_tokens (expires_at)
  where revoked_at is null;

-- ----------------------------------------------------------------------------
-- 2. Username Moderation
-- ----------------------------------------------------------------------------
create table if not exists public.blocked_terms (
  id         bigserial primary key,
  term       text not null unique,
  category   text not null,
  match_mode text not null check (match_mode in ('exact', 'substring')),
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 3. Catalog: Mountain Trail Guides & Tourism Spots
-- ----------------------------------------------------------------------------
create table if not exists public.mountain_trail_guides (
  trail_id                  text primary key check (trail_id ~ '^[a-z0-9]+(?:_[a-z0-9]+)*$'),
  mountain_name             text not null check (char_length(btrim(mountain_name)) between 1 and 160),
  route_name                text not null check (char_length(btrim(route_name)) between 1 and 160),
  gpx_filename              text not null check (char_length(btrim(gpx_filename)) between 1 and 260),
  distance_km               double precision check (distance_km is null or distance_km >= 0),
  max_elevation_m           integer check (max_elevation_m is null or max_elevation_m >= 0),
  elevation_gain_m          integer check (elevation_gain_m is null or elevation_gain_m >= 0),
  estimated_ascent_minutes  integer check (estimated_ascent_minutes is null or estimated_ascent_minutes > 0),
  estimated_descent_minutes integer check (estimated_descent_minutes is null or estimated_descent_minutes > 0),
  waypoint_names            jsonb not null default '[]'::jsonb check (jsonb_typeof(waypoint_names) = 'array'),
  gpx_synced_at             timestamptz not null default now(),
  trail_status              text not null default 'open' check (trail_status in ('open', 'closed', 'restricted')),
  trail_status_note         text,
  difficulty_level          text check (difficulty_level is null or difficulty_level in ('pemula', 'menengah', 'mahir')),
  beginner_friendly         boolean,
  htm_estimate              text,
  htm_note                  text,
  booking_type              text check (booking_type is null or booking_type in ('online', 'onsite', 'both')),
  booking_url               text check (booking_url is null or booking_url ~* '^https://'),
  booking_label             text,
  guide_policy              text check (guide_policy is null or guide_policy in ('optional', 'recommended', 'mandatory')),
  requirements              jsonb not null default '[]'::jsonb check (jsonb_typeof(requirements) = 'array'),
  water_source_info         text,
  facilities_info           text,
  safety_notes              text,
  verified_at               timestamptz,
  updated_at                timestamptz not null default now()
);

create index if not exists idx_mountain_trail_guides_updated_at
  on public.mountain_trail_guides (updated_at desc);

create index if not exists idx_mountain_trail_guides_mountain_name
  on public.mountain_trail_guides (mountain_name);

drop trigger if exists trg_mountain_trail_guides_touch_updated on public.mountain_trail_guides;
create trigger trg_mountain_trail_guides_touch_updated
  before update on public.mountain_trail_guides
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.tourism_spots (
  id           text primary key,
  name         text not null,
  region       text not null,
  province     text,
  category     text not null,
  lat          double precision,
  lon          double precision,
  elevation_m  integer,
  htm_estimate text,
  open_status  text not null default 'open' check (open_status in ('open', 'closed', 'restricted')),
  summary      text,
  facilities   jsonb not null default '[]'::jsonb,
  is_active    boolean not null default true,
  updated_at   timestamptz not null default now()
);

create index if not exists idx_tourism_spots_active_region
  on public.tourism_spots (region, category)
  where is_active = true;

-- ----------------------------------------------------------------------------
-- 4. Subscriptions, Student Verification & Cloud Backups
-- ----------------------------------------------------------------------------
create table if not exists public.subscription_history (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  plan_id    text not null,
  plan_title text,
  status     text not null default 'active',
  started_at timestamptz not null default now(),
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_subscription_history_user_started
  on public.subscription_history (user_id, started_at desc);

create table if not exists public.student_verifications (
  id                           uuid primary key default gen_random_uuid(),
  user_id                      uuid not null references public.profiles (id) on delete cascade,
  full_name                    text,
  institution_name             text not null check (char_length(btrim(institution_name)) between 2 and 160),
  student_id_number            text,
  verification_method          text not null default 'manual_ktm' check (verification_method in ('manual_ktm', 'academic_email_otp')),
  academic_email_domain        text,
  verified_academic_email_hash text,
  document_bucket              text not null default 'r2-private',
  document_path                text not null check (char_length(btrim(document_path)) >= 1),
  status                       text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  rejection_reason             text,
  admin_notes                  text,
  reviewed_by                  uuid references public.profiles (id) on delete set null,
  reviewed_at                  timestamptz,
  created_at                   timestamptz not null default now(),
  updated_at                   timestamptz not null default now()
);

create index if not exists idx_student_verifications_status_created
  on public.student_verifications (status, created_at desc);

create index if not exists idx_student_verifications_user_created
  on public.student_verifications (user_id, created_at desc);

drop trigger if exists trg_student_verifications_touch_updated on public.student_verifications;
create trigger trg_student_verifications_touch_updated
  before update on public.student_verifications
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.academic_email_otps (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid not null references public.profiles (id) on delete cascade,
  academic_email_hash   text not null check (academic_email_hash ~ '^[0-9a-f]{64}$'),
  academic_email_domain text not null check (char_length(btrim(academic_email_domain)) between 3 and 253),
  otp_salt              text not null check (char_length(otp_salt) between 16 and 128),
  otp_hash              text not null check (otp_hash ~ '^[0-9a-f]{64}$'),
  attempts              smallint not null default 0 check (attempts between 0 and 5),
  expires_at            timestamptz not null,
  consumed_at           timestamptz,
  created_at            timestamptz not null default now()
);

create index if not exists idx_academic_email_otps_user_created
  on public.academic_email_otps (user_id, created_at desc);

create index if not exists idx_academic_email_otps_active_lookup
  on public.academic_email_otps (user_id, academic_email_hash, created_at desc)
  where consumed_at is null;

create table if not exists public.cloud_session_backups (
  user_id         uuid not null references public.profiles (id) on delete cascade,
  session_id      text not null,
  activity_type   text not null default 'hiking' check (activity_type in ('hiking', 'jogging')),
  started_at      timestamptz not null,
  ended_at        timestamptz,
  bundle_gzip_b64 text not null,
  bundle_bytes    integer not null check (bundle_bytes > 0 and bundle_bytes <= 65536),
  device_name     text,
  updated_at      timestamptz not null default now(),
  primary key (user_id, session_id)
);

create index if not exists idx_cloud_session_backups_user_started
  on public.cloud_session_backups (user_id, started_at desc);

-- ----------------------------------------------------------------------------
-- 5. Hike Sessions & Strict Dynamic Start-to-Summit Leaderboard Validation
-- ----------------------------------------------------------------------------
create table if not exists public.hike_sessions (
  id                   text primary key,
  user_id              uuid not null references public.profiles (id) on delete cascade,
  mountain_name        text,
  trail_name           text,
  mountain_id          text,
  trail_id             text,
  activity_type        text not null default 'hiking' check (activity_type in ('hiking', 'jogging')),
  source               text not null default 'hiqeo' check (source in ('hiqeo', 'strava')),
  local_uuid           text,
  distance_m           double precision not null default 0 check (distance_m >= 0),
  moving_seconds       integer not null default 0 check (moving_seconds >= 0),
  elevation_gain_m     double precision not null default 0 check (elevation_gain_m >= 0),
  elevation_loss_m     double precision not null default 0 check (elevation_loss_m >= 0),
  max_elevation_m      double precision default 0,
  calories             double precision,
  steps                integer,
  avg_pace_sec_per_km  double precision,
  reached_summit       boolean not null default false,
  trail_distance_m     double precision,
  start_distance_m     double precision,
  summit_distance_m    double precision,
  start_tolerance_m    double precision,
  summit_tolerance_m   double precision,
  leaderboard_eligible boolean not null default false,
  route_points         jsonb not null default '[]'::jsonb,
  route_polyline_b64   text,
  started_at           timestamptz not null,
  ended_at             timestamptz not null,
  created_at           timestamptz not null default now(),
  constraint chk_hike_sessions_min_distance check (
    (coalesce(activity_type, 'hiking') = 'jogging' and distance_m >= 500.0::double precision)
    or (coalesce(activity_type, 'hiking') <> 'jogging' and distance_m > 1000.0::double precision)
  )
);

create index if not exists idx_hike_sessions_user_started
  on public.hike_sessions (user_id, started_at desc);

create index if not exists idx_hike_sessions_user_created
  on public.hike_sessions (user_id, created_at desc);

create unique index if not exists idx_hike_sessions_user_local_uuid
  on public.hike_sessions (user_id, local_uuid)
  where local_uuid is not null;

create index if not exists idx_hike_sessions_leaderboard_eligible_period
  on public.hike_sessions (ended_at desc, user_id)
  where source = 'hiqeo'
    and activity_type = 'hiking'
    and distance_m > 1000
    and reached_summit = true
    and leaderboard_eligible = true;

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
      and coalesce(new.distance_m, 0) > 1000.0::double precision
      and coalesce(new.distance_m, 0) >= greatest(250.0::double precision, new.trail_distance_m * 0.40)
    );
  else
    new.leaderboard_eligible := false;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_guard_hike_sessions_integrity on public.hike_sessions;
create trigger trg_guard_hike_sessions_integrity
  before insert or update on public.hike_sessions
  for each row
  execute function public.guard_hike_sessions_integrity();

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

-- ----------------------------------------------------------------------------
-- 6. Communities, Chat, Unread Tracking, Mutes & Friendships
-- ----------------------------------------------------------------------------
create table if not exists public.communities (
  id                       uuid primary key default gen_random_uuid(),
  name                     text not null check (char_length(btrim(name)) between 1 and 80),
  description              text,
  avatar_url               text,
  owner_id                 uuid not null references public.profiles (id) on delete cascade,
  member_count             integer not null default 0,
  last_message_at          timestamptz,
  last_message_id          uuid,
  last_message_sender_id   uuid,
  last_message_sender_name text,
  last_message_type        text,
  last_message_preview     text,
  last_message_is_deleted  boolean not null default false,
  created_at               timestamptz not null default now(),
  updated_at               timestamptz not null default now()
);

create index if not exists idx_communities_last_msg_created
  on public.communities (last_message_at desc nulls last, created_at desc);

create index if not exists idx_communities_owner_id
  on public.communities (owner_id);

drop trigger if exists trg_communities_touch_updated on public.communities;
create trigger trg_communities_touch_updated
  before update on public.communities
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.community_members (
  community_id         uuid not null references public.communities (id) on delete cascade,
  user_id              uuid not null references public.profiles (id) on delete cascade,
  role                 text not null default 'member' check (role in ('owner', 'member')),
  joined_at            timestamptz not null default now(),
  first_entered_at     timestamptz not null default now(),
  last_read_at         timestamptz,
  last_read_message_id text,
  is_muted             boolean not null default false,
  muted_until          timestamptz,
  primary key (community_id, user_id)
);

create index if not exists idx_community_members_user_comm
  on public.community_members (user_id, community_id);

create index if not exists idx_community_members_comm_role_joined
  on public.community_members (community_id, role, joined_at);

create table if not exists public.community_messages (
  id                  uuid primary key default gen_random_uuid(),
  community_id        uuid not null references public.communities (id) on delete cascade,
  sender_id           uuid not null references public.profiles (id) on delete cascade,
  sender_name         text not null,
  sender_avatar       text,
  message_type        text not null default 'text' check (message_type in ('text', 'image', 'video')),
  content             text,
  media_url           text,
  media_thumbnail_url text,
  media_mime          text,
  media_duration_sec  integer check (media_duration_sec is null or media_duration_sec between 1 and 60),
  is_deleted          boolean not null default false,
  deleted_at          timestamptz,
  reply_to_message_id uuid,
  mentioned_user_ids  uuid[] not null default '{}',
  created_at          timestamptz not null default now()
);

create index if not exists idx_community_messages_comm_created_id
  on public.community_messages (community_id, created_at desc, id desc);

create index if not exists idx_community_messages_reply_to
  on public.community_messages (reply_to_message_id)
  where reply_to_message_id is not null;

create index if not exists idx_community_messages_mentions_gin
  on public.community_messages using gin (mentioned_user_ids)
  where cardinality(mentioned_user_ids) > 0;

create or replace function public.sync_community_member_count()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    update public.communities
    set member_count = member_count + 1
    where id = new.community_id;
  elsif tg_op = 'DELETE' then
    update public.communities
    set member_count = greatest(0, member_count - 1)
    where id = old.community_id;
  end if;
  return null;
end;
$$;

drop trigger if exists trg_sync_community_member_count on public.community_members;
create trigger trg_sync_community_member_count
  after insert or delete on public.community_members
  for each row
  execute function public.sync_community_member_count();

create or replace function public.sync_community_last_message()
returns trigger
language plpgsql
as $$
declare
  v_preview text;
begin
  v_preview := case
    when new.is_deleted then 'Pesan dihapus'
    when new.message_type = 'image' then 'Mengirim foto'
    when new.message_type = 'video' then 'Mengirim video'
    else left(coalesce(new.content, ''), 120)
  end;

  update public.communities c
  set
    last_message_id = new.id,
    last_message_at = new.created_at,
    last_message_sender_id = new.sender_id,
    last_message_sender_name = new.sender_name,
    last_message_type = new.message_type,
    last_message_preview = v_preview,
    last_message_is_deleted = new.is_deleted
  where c.id = new.community_id
    and (c.last_message_at is null or new.created_at >= c.last_message_at or c.last_message_id = new.id);

  return null;
end;
$$;

drop trigger if exists trg_sync_community_last_message on public.community_messages;
create trigger trg_sync_community_last_message
  after insert or update of is_deleted, content on public.community_messages
  for each row
  execute function public.sync_community_last_message();

create table if not exists public.community_room_visits (
  user_id              uuid not null references public.profiles (id) on delete cascade,
  community_id         uuid not null references public.communities (id) on delete cascade,
  first_entered_at     timestamptz not null default now(),
  last_read_at         timestamptz,
  last_read_message_id text,
  primary key (user_id, community_id)
);

create index if not exists idx_community_room_visits_comm_user
  on public.community_room_visits (community_id, user_id);

create table if not exists public.chat_notification_mutes (
  user_id     uuid not null references public.profiles (id) on delete cascade,
  room_type   text not null check (room_type in ('group', 'community')),
  room_id     uuid not null,
  is_muted    boolean not null default false,
  muted_until timestamptz,
  updated_at  timestamptz not null default now(),
  primary key (user_id, room_type, room_id)
);

create index if not exists idx_chat_notification_mutes_room_active
  on public.chat_notification_mutes (room_type, room_id, user_id)
  where is_muted = true;

create table if not exists public.friendships (
  id           uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles (id) on delete cascade,
  addressee_id uuid not null references public.profiles (id) on delete cascade,
  status       text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint friendships_no_self check (requester_id <> addressee_id)
);

create unique index if not exists idx_friendships_pair
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));

create index if not exists idx_friendships_addressee_status
  on public.friendships (addressee_id, status, updated_at desc);

create index if not exists idx_friendships_requester_status
  on public.friendships (requester_id, status, updated_at desc);

drop trigger if exists trg_friendships_touch_updated on public.friendships;
create trigger trg_friendships_touch_updated
  before update on public.friendships
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.user_blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint user_blocks_no_self check (blocker_id <> blocked_id)
);

create index if not exists idx_user_blocks_blocked
  on public.user_blocks (blocked_id, blocker_id);

-- ----------------------------------------------------------------------------
-- 7. Emergency Contacts, PostGIS 5km Device Locations, SOS & Push/Inbox
-- ----------------------------------------------------------------------------
create table if not exists public.emergency_contacts (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references public.profiles (id) on delete cascade,
  name             text not null,
  phone_e164       text,
  channel          text not null default 'whatsapp' check (channel in ('sms', 'whatsapp')),
  contact_kind     text not null default 'phone' check (contact_kind in ('phone', 'hiqeo_account')),
  contact_user_id  uuid references public.profiles (id) on delete cascade,
  contact_username text,
  consent_status   text not null default 'pending' check (consent_status in ('pending', 'granted', 'revoked')),
  consent_at       timestamptz,
  created_at       timestamptz not null default now(),
  constraint emergency_contacts_target_check check (
    (contact_kind = 'phone' and phone_e164 is not null and phone_e164 ~ '^\+[0-9]{8,15}$')
    or (contact_kind = 'hiqeo_account' and contact_user_id is not null and contact_user_id <> user_id)
  )
);

create index if not exists idx_emergency_contacts_user_id
  on public.emergency_contacts (user_id);

create index if not exists idx_emergency_contacts_hiqeo_target
  on public.emergency_contacts (contact_user_id, user_id)
  where contact_kind = 'hiqeo_account';

create unique index if not exists idx_emergency_contacts_hiqeo_pair
  on public.emergency_contacts (user_id, contact_user_id)
  where contact_kind = 'hiqeo_account';

create table if not exists public.user_device_locations (
  user_id    uuid primary key references public.profiles (id) on delete cascade,
  lat        double precision not null check (lat between -90 and 90),
  lon        double precision not null check (lon between -180 and 180),
  location   geography(Point, 4326),
  accuracy_m double precision,
  updated_at timestamptz not null default now()
);

create index if not exists idx_user_device_locations_geog
  on public.user_device_locations using gist (location);

create index if not exists idx_user_device_locations_updated_at
  on public.user_device_locations (updated_at desc);

create or replace function public.sync_geog_point()
returns trigger
language plpgsql
as $$
begin
  if new.lat is not null and new.lon is not null
     and not (abs(new.lat) < 0.0001 and abs(new.lon) < 0.0001) then
    new.location := ST_SetSRID(ST_MakePoint(new.lon, new.lat), 4326)::geography;
  else
    new.location := null;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_user_device_locations_geog on public.user_device_locations;
create trigger trg_user_device_locations_geog
  before insert or update of lat, lon on public.user_device_locations
  for each row
  execute function public.sync_geog_point();

create table if not exists public.sos_events (
  id                     uuid primary key,
  author_id              uuid not null references public.profiles (id) on delete cascade,
  group_id               uuid,
  category               smallint not null,
  lat                    double precision not null check (lat between -90 and 90),
  lon                    double precision not null check (lon between -180 and 180),
  location               geography(Point, 4326),
  accuracy_m             integer,
  altitude_m             double precision,
  battery_pct            smallint check (battery_pct is null or battery_pct between 0 and 100),
  sos_mode               text not null default 'group_hike' check (sos_mode in ('solo_hike', 'group_hike', 'nearby')),
  area_label             text,
  local_time_hhmm        text,
  mountain_name          text,
  message                text,
  push_dispatched_at     timestamptz,
  whatsapp_dispatched_at timestamptz,
  created_at             timestamptz not null,
  received_at            timestamptz not null default now(),
  signature              text,
  status                 text not null default 'active' check (status in ('active', 'cancelled', 'resolved')),
  cancelled_at           timestamptz
);

create index if not exists idx_sos_events_received_at_desc
  on public.sos_events (received_at desc);

create index if not exists idx_sos_events_author_received
  on public.sos_events (author_id, received_at desc);

create index if not exists idx_sos_events_active_mode
  on public.sos_events (sos_mode, received_at desc)
  where status = 'active';

create index if not exists idx_sos_events_geog
  on public.sos_events using gist (location);

drop trigger if exists trg_sos_events_geog on public.sos_events;
create trigger trg_sos_events_geog
  before insert or update of lat, lon on public.sos_events
  for each row
  execute function public.sync_geog_point();

create table if not exists public.sos_dispatch_log (
  id               bigserial primary key,
  sos_id           uuid not null references public.sos_events (id) on delete cascade,
  target_kind      text not null check (target_kind in ('emergency_contact', 'group_member', 'nearby_user', 'anonymous_nearby')),
  target_ref       uuid,
  target_device_id text,
  channel          text not null,
  status           text not null check (status in ('queued', 'sent', 'delivered', 'failed')),
  attempted_at     timestamptz not null default now(),
  detail           text
);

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

create index if not exists idx_sos_dispatch_log_sos_id
  on public.sos_dispatch_log (sos_id, attempted_at desc);

create or replace view public.sos_alerts as
select
  s.id,
  s.author_id as user_id,
  s.lat,
  s.lon as lng,
  s.accuracy_m,
  s.altitude_m,
  s.battery_pct,
  s.sos_mode,
  s.category,
  s.mountain_name,
  s.area_label,
  s.local_time_hhmm,
  s.message,
  s.status,
  s.push_dispatched_at,
  s.created_at,
  s.received_at,
  s.cancelled_at,
  coalesce(d.dispatch_count, 0) as dispatch_count,
  coalesce(
    d.log_status,
    case when s.push_dispatched_at is not null then 'dispatched' else 'pending' end
  ) as delivery_status
from public.sos_events s
left join lateral (
  select
    count(*)::integer as dispatch_count,
    case
      when count(*) filter (where dl.status = 'delivered') > 0 then 'delivered'
      when count(*) filter (where dl.status = 'sent') > 0 then 'sent'
      when count(*) filter (where dl.status = 'queued') > 0 then 'queued'
      when count(*) filter (where dl.status = 'failed') > 0 then 'failed'
      else null
    end as log_status
  from public.sos_dispatch_log dl
  where dl.sos_id = s.id
) d on true;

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

-- Home inbox strictly excludes 'community_mention' (sent via FCM push only).
create table if not exists public.user_notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  type       text not null check (
    type in (
      'friend_request',
      'emergency_contact_request',
      'sos',
      'sos_nearby'
    )
  ),
  title      text not null,
  body       text not null,
  actor_id   uuid references public.profiles (id) on delete set null,
  target_id  text,
  room_type  text check (room_type is null or room_type in ('group', 'community')),
  room_id    uuid,
  message_id text,
  data       jsonb not null default '{}'::jsonb,
  is_read    boolean not null default false,
  read_at    timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_user_notifications_user_created
  on public.user_notifications (user_id, created_at desc);

create index if not exists idx_user_notifications_user_unread
  on public.user_notifications (user_id, created_at desc)
  where is_read = false;

-- ----------------------------------------------------------------------------
-- 8. Moderation, Admin Audit & R2 Quota Tracking
-- ----------------------------------------------------------------------------
create table if not exists public.moderation_reports (
  id              uuid primary key default gen_random_uuid(),
  report_type     text not null check (report_type in ('community_message', 'community', 'user_account', 'jejak_post')),
  target_id       text not null,
  reporter_id     uuid not null references public.profiles (id) on delete cascade,
  reason          text not null check (char_length(btrim(reason)) between 1 and 500),
  content_snippet text,
  metadata        jsonb not null default '{}'::jsonb,
  status          text not null default 'open' check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  created_at      timestamptz not null default now()
);

create index if not exists idx_moderation_reports_status_created
  on public.moderation_reports (status, created_at desc);

create table if not exists public.user_reports (
  id              uuid primary key default gen_random_uuid(),
  reporter_id     uuid not null references public.profiles (id) on delete cascade,
  target_user_id  uuid references public.profiles (id) on delete set null,
  reason          text not null check (char_length(btrim(reason)) between 1 and 500),
  details         text,
  category        text not null default 'account' check (category in ('account', 'chat', 'bug', 'jejak')),
  status          text not null default 'open' check (status in ('open', 'in_review', 'resolved', 'dismissed')),
  admin_notes     text,
  resolved_by     uuid references public.profiles (id) on delete set null,
  content_snippet text,
  target_ref      text,
  metadata        jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists idx_user_reports_status_created
  on public.user_reports (status, created_at desc);

create index if not exists idx_user_reports_category_created
  on public.user_reports (category, created_at desc);

create index if not exists idx_user_reports_reporter
  on public.user_reports (reporter_id, created_at desc);

drop trigger if exists trg_user_reports_touch_updated on public.user_reports;
create trigger trg_user_reports_touch_updated
  before update on public.user_reports
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.admin_audit_logs (
  id              uuid primary key default gen_random_uuid(),
  admin_id        uuid not null references public.profiles (id) on delete restrict,
  action          text not null check (char_length(btrim(action)) between 1 and 120),
  target_type     text not null check (char_length(btrim(target_type)) between 1 and 80),
  target_table    text,
  target_id       text not null check (char_length(btrim(target_id)) between 1 and 120),
  before_snapshot jsonb,
  after_snapshot  jsonb,
  ip_address      inet,
  user_agent      text,
  metadata        jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now()
);

create index if not exists idx_admin_audit_logs_created
  on public.admin_audit_logs (created_at desc);

create index if not exists idx_admin_audit_logs_created_id
  on public.admin_audit_logs (created_at desc, id desc);

create index if not exists idx_admin_audit_logs_admin_created
  on public.admin_audit_logs (admin_id, created_at desc);

create index if not exists idx_admin_audit_logs_table_created
  on public.admin_audit_logs (target_table, created_at desc)
  where target_table is not null;

create index if not exists idx_admin_audit_logs_action_created
  on public.admin_audit_logs (action, created_at desc);

create or replace function public.prevent_admin_audit_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'admin_audit_logs bersifat append-only dan tidak dapat diubah atau dihapus.'
    using errcode = '42501';
end;
$$;

drop trigger if exists trg_admin_audit_logs_immutable on public.admin_audit_logs;
create trigger trg_admin_audit_logs_immutable
  before update or delete on public.admin_audit_logs
  for each row
  execute function public.prevent_admin_audit_mutation();

create table if not exists public.app_error_logs (
  id           uuid primary key default gen_random_uuid(),
  source       text not null check (source in ('backend', 'flutter', 'web')),
  level        text not null default 'error' check (level in ('warn', 'error', 'fatal')),
  error_code   text check (error_code is null or char_length(error_code) <= 120),
  message      text not null check (char_length(btrim(message)) between 1 and 2000),
  stack_trace  text check (stack_trace is null or char_length(stack_trace) <= 16000),
  fingerprint  text not null check (fingerprint ~ '^[0-9a-f]{64}$'),
  route        text check (route is null or char_length(route) <= 255),
  http_method  text check (http_method is null or char_length(http_method) <= 16),
  http_status  smallint check (http_status is null or http_status between 100 and 599),
  user_id      uuid references public.profiles (id) on delete set null,
  ip_hash      text check (ip_hash is null or ip_hash ~ '^[0-9a-f]{64}$'),
  app_version  text check (app_version is null or char_length(app_version) <= 64),
  platform     text check (platform is null or platform in ('android', 'ios', 'web', 'node')),
  request_id   text check (request_id is null or char_length(request_id) <= 128),
  metadata     jsonb not null default '{}'::jsonb,
  resolved_at  timestamptz,
  resolved_by  uuid references public.profiles (id) on delete set null,
  created_at   timestamptz not null default now()
);

create index if not exists idx_app_error_logs_created_id
  on public.app_error_logs (created_at desc, id desc);

create index if not exists idx_app_error_logs_source_level_created
  on public.app_error_logs (source, level, created_at desc);

create index if not exists idx_app_error_logs_fingerprint_created
  on public.app_error_logs (fingerprint, created_at desc);

create index if not exists idx_app_error_logs_user_created
  on public.app_error_logs (user_id, created_at desc)
  where user_id is not null;

create table if not exists public.security_events (
  id                uuid primary key default gen_random_uuid(),
  event_type        text not null check (
    event_type in (
      'auth_bruteforce',
      'rate_limit_spike',
      'injection_probe',
      'idor_enumeration',
      'honeypot_hit',
      'scraper_anomaly',
      'gps_speed_anomaly',
      'leaderboard_manipulation',
      'token_reuse_detected',
      'ir_state_change'
    )
  ),
  severity          text not null check (severity in ('low', 'medium', 'high', 'critical')),
  risk_score        smallint not null check (risk_score between 0 and 100),
  status            text not null default 'open' check (status in ('open', 'acknowledged', 'mitigated', 'false_positive')),
  ip_address        inet,
  ip_hash           text not null check (ip_hash ~ '^[0-9a-f]{64}$'),
  user_id           uuid references public.profiles (id) on delete set null,
  http_method       text check (http_method is null or char_length(http_method) <= 16),
  target_endpoint   text not null check (char_length(btrim(target_endpoint)) between 1 and 255),
  user_agent        text check (user_agent is null or char_length(user_agent) <= 512),
  evidence_summary  text not null check (char_length(btrim(evidence_summary)) between 1 and 1000),
  evidence_metadata jsonb not null default '{}'::jsonb,
  mitigated_action  text check (mitigated_action is null or char_length(mitigated_action) <= 120),
  handled_by        uuid references public.profiles (id) on delete set null,
  handled_at        timestamptz,
  handler_notes     text check (handler_notes is null or char_length(handler_notes) <= 2000),
  created_at        timestamptz not null default now()
);

create index if not exists idx_security_events_created_id
  on public.security_events (created_at desc, id desc);

create index if not exists idx_security_events_status_sev_created
  on public.security_events (status, severity, created_at desc);

create index if not exists idx_security_events_open_high_critical
  on public.security_events (created_at desc)
  where status = 'open' and severity in ('high', 'critical');

create index if not exists idx_security_events_ip_hash_created
  on public.security_events (ip_hash, created_at desc);

create index if not exists idx_security_events_user_created
  on public.security_events (user_id, created_at desc)
  where user_id is not null;

create table if not exists public.blocked_ips (
  id          uuid primary key default gen_random_uuid(),
  ip_address  inet not null,
  ip_hash     text not null check (ip_hash ~ '^[0-9a-f]{64}$'),
  reason      text not null check (char_length(btrim(reason)) between 3 and 500),
  blocked_by  uuid not null references public.profiles (id) on delete restrict,
  expires_at  timestamptz not null,
  revoked_at  timestamptz,
  revoked_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now()
);

create index if not exists idx_blocked_ips_active_ip
  on public.blocked_ips (ip_address, expires_at desc)
  where revoked_at is null;

create index if not exists idx_blocked_ips_active_expires
  on public.blocked_ips (expires_at desc)
  where revoked_at is null;

create table if not exists public.r2_upload_events (
  id         bigserial primary key,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  kind       text not null,
  bytes      bigint not null check (bytes > 0),
  created_at timestamptz not null default now()
);

create index if not exists idx_r2_upload_events_user_created
  on public.r2_upload_events (user_id, created_at desc);

-- ----------------------------------------------------------------------------
-- 9. Social Feature "Jejak" (Posts, Media, Likes, Comments, Reports)
-- ----------------------------------------------------------------------------
create table if not exists public.jejak_posts (
  id              uuid primary key default gen_random_uuid(),
  author_id       uuid not null references public.profiles (id) on delete cascade,
  caption         text not null check (char_length(btrim(caption)) between 1 and 4000),
  mountain_id     text,
  mountain_name   text,
  trail_name      text,
  hike_session_id text,
  visibility      text not null default 'public' check (visibility in ('public', 'friends')),
  likes_count     integer not null default 0 check (likes_count >= 0),
  comments_count  integer not null default 0 check (comments_count >= 0),
  reports_count   integer not null default 0 check (reports_count >= 0),
  is_hidden       boolean not null default false,
  deleted_at      timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists idx_jejak_posts_feed_visible
  on public.jejak_posts (created_at desc, id desc)
  where deleted_at is null and is_hidden = false;

create index if not exists idx_jejak_posts_author_created
  on public.jejak_posts (author_id, created_at desc)
  where deleted_at is null;

create index if not exists idx_jejak_posts_mountain_created
  on public.jejak_posts (mountain_id, created_at desc)
  where mountain_id is not null and deleted_at is null and is_hidden = false;

drop trigger if exists trg_jejak_posts_touch_updated on public.jejak_posts;
create trigger trg_jejak_posts_touch_updated
  before update on public.jejak_posts
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.jejak_post_media (
  id            uuid primary key default gen_random_uuid(),
  post_id       uuid not null references public.jejak_posts (id) on delete cascade,
  object_key    text not null,
  public_url    text not null,
  media_type    text not null check (media_type in ('image', 'video')),
  content_type  text not null,
  byte_size     bigint check (byte_size is null or byte_size > 0),
  width         integer,
  height        integer,
  duration_sec  integer,
  thumbnail_url text,
  sort_order    smallint not null default 0,
  created_at    timestamptz not null default now()
);

create index if not exists idx_jejak_post_media_post_order
  on public.jejak_post_media (post_id, sort_order asc);

create table if not exists public.jejak_post_likes (
  post_id    uuid not null references public.jejak_posts (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create index if not exists idx_jejak_post_likes_user_created
  on public.jejak_post_likes (user_id, created_at desc);

create or replace function public.sync_jejak_likes_count()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    update public.jejak_posts set likes_count = likes_count + 1 where id = new.post_id;
  elsif tg_op = 'DELETE' then
    update public.jejak_posts set likes_count = greatest(0, likes_count - 1) where id = old.post_id;
  end if;
  return null;
end;
$$;

drop trigger if exists trg_sync_jejak_likes_count on public.jejak_post_likes;
create trigger trg_sync_jejak_likes_count
  after insert or delete on public.jejak_post_likes
  for each row
  execute function public.sync_jejak_likes_count();

create table if not exists public.jejak_post_comments (
  id         uuid primary key default gen_random_uuid(),
  post_id    uuid not null references public.jejak_posts (id) on delete cascade,
  author_id  uuid not null references public.profiles (id) on delete cascade,
  content    text not null check (char_length(btrim(content)) between 1 and 500),
  deleted_at timestamptz,
  hidden_at  timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_jejak_post_comments_post_created
  on public.jejak_post_comments (post_id, created_at asc, id asc)
  where deleted_at is null;

create index if not exists idx_jejak_post_comments_author_id
  on public.jejak_post_comments (author_id);

create or replace function public.sync_jejak_comments_count()
returns trigger
language plpgsql
as $$
declare
  target uuid;
  delta  integer := 0;
begin
  if tg_op <> 'INSERT' then
    target := old.post_id;
    if old.deleted_at is null and old.hidden_at is null then
      delta := delta - 1;
    end if;
  end if;
  if tg_op <> 'DELETE' then
    target := new.post_id;
    if new.deleted_at is null and new.hidden_at is null then
      delta := delta + 1;
    end if;
  end if;
  if delta <> 0 then
    update public.jejak_posts
    set comments_count = greatest(0, comments_count + delta)
    where id = target;
  end if;
  return null;
end;
$$;

drop trigger if exists trg_sync_jejak_comments_count on public.jejak_post_comments;
create trigger trg_sync_jejak_comments_count
  after insert or update of deleted_at, hidden_at or delete on public.jejak_post_comments
  for each row
  execute function public.sync_jejak_comments_count();

create table if not exists public.jejak_post_reports (
  id          uuid primary key default gen_random_uuid(),
  post_id     uuid not null references public.jejak_posts (id) on delete cascade,
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  reason      text not null check (char_length(btrim(reason)) between 1 and 200),
  details     text,
  status      text not null default 'open' check (status in ('open', 'in_review', 'resolved', 'dismissed')),
  created_at  timestamptz not null default now(),
  unique (post_id, reporter_id)
);

create index if not exists idx_jejak_post_reports_reporter_post
  on public.jejak_post_reports (reporter_id, post_id);

create index if not exists idx_jejak_post_reports_status_created
  on public.jejak_post_reports (status, created_at desc);

create or replace function public.sync_jejak_reports_count()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    update public.jejak_posts
    set
      reports_count = reports_count + 1,
      is_hidden = case when reports_count + 1 >= 5 then true else is_hidden end
    where id = new.post_id;
  end if;
  return null;
end;
$$;

drop trigger if exists trg_sync_jejak_reports_count on public.jejak_post_reports;
create trigger trg_sync_jejak_reports_count
  after insert on public.jejak_post_reports
  for each row
  execute function public.sync_jejak_reports_count();

-- ----------------------------------------------------------------------------
-- Achievements & Dual-Layer Streak Summaries (Offline-First Sync)
-- ----------------------------------------------------------------------------
create table if not exists public.user_streak_summaries (
  user_id                  uuid primary key references public.profiles (id) on delete cascade,
  weekly_current           integer not null default 0 check (weekly_current >= 0),
  weekly_longest           integer not null default 0 check (weekly_longest >= 0),
  weekly_status            text not null default 'INACTIVE'
                           check (weekly_status in ('ACTIVE', 'AT_RISK', 'SHIELDED', 'INACTIVE', 'BROKEN')),
  has_recovery_shield      boolean not null default false,
  shield_earned_session_id text,
  monthly_current          integer not null default 0 check (monthly_current >= 0),
  monthly_longest          integer not null default 0 check (monthly_longest >= 0),
  monthly_status           text not null default 'INACTIVE'
                           check (monthly_status in ('ACTIVE', 'AT_RISK', 'INACTIVE', 'BROKEN')),
  computed_at              timestamptz not null default now(),
  updated_at               timestamptz not null default now()
);

drop trigger if exists trg_user_streak_summaries_touch_updated on public.user_streak_summaries;
create trigger trg_user_streak_summaries_touch_updated
  before update on public.user_streak_summaries
  for each row
  execute function public.hiqeo_touch_updated_at();

create table if not exists public.user_unlocked_badges (
  user_id       uuid not null references public.profiles (id) on delete cascade,
  badge_id      text not null check (char_length(btrim(badge_id)) between 2 and 64),
  unlocked_at   timestamptz not null default now(),
  session_id    text,
  mountain_name text,
  is_pinned     boolean not null default false,
  primary key (user_id, badge_id)
);

create index if not exists idx_user_unlocked_badges_user_unlocked
  on public.user_unlocked_badges (user_id, unlocked_at desc);

create index if not exists idx_user_unlocked_badges_user_pinned
  on public.user_unlocked_badges (user_id)
  where is_pinned = true;

create or replace function public.guard_max_pinned_badges()
returns trigger
language plpgsql
as $$
declare
  v_pinned_count integer;
begin
  if new.is_pinned then
    select count(*)::int into v_pinned_count
    from public.user_unlocked_badges
    where user_id = new.user_id
      and is_pinned = true
      and badge_id <> new.badge_id;

    if v_pinned_count >= 3 then
      raise exception 'Maksimal 3 lencana dapat disematkan ke profil.'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_max_pinned_badges on public.user_unlocked_badges;
create trigger trg_guard_max_pinned_badges
  before insert or update of is_pinned on public.user_unlocked_badges
  for each row
  execute function public.guard_max_pinned_badges();
