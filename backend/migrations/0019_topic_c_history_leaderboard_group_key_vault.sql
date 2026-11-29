-- ============================================================================
-- Topic C Migration:
-- 1. Account History & Outbox Persistence (`hike_sessions`, `cloud_session_backups`)
-- 2. Leaderboard & Plus Plan Eligibility Alignment (`has_full_plus_social`, `leaderboard_rankings`)
-- 3. Instant E2EE Group Key Recovery Vault (`group_key_vault` + `hiqeo_vault_master_keys` + RPCs)
-- 4. Preserve historical `groups.key_version` on reinstall (`register_profile`)
-- ============================================================================

create extension if not exists pgcrypto with schema extensions;

-- ----------------------------------------------------------------------------
-- 1. Hike Sessions & Cloud Session Backups Schema + RLS Hardening
-- ----------------------------------------------------------------------------
alter table if exists public.hike_sessions
  add column if not exists activity_type text not null default 'hiking',
  add column if not exists local_uuid text,
  add column if not exists mountain_id text,
  add column if not exists trail_id text,
  add column if not exists max_elevation_m double precision,
  add column if not exists route_polyline_b64 text;

update public.hike_sessions
set activity_type = 'hiking'
where activity_type is null
   or activity_type not in ('hiking', 'jogging');

update public.hike_sessions
set local_uuid = id
where local_uuid is null
  and id is not null;

create index if not exists idx_hike_sessions_user_started
  on public.hike_sessions (user_id, started_at desc);

create unique index if not exists idx_hike_sessions_user_local_uuid
  on public.hike_sessions (user_id, local_uuid)
  where local_uuid is not null;

create index if not exists idx_hike_sessions_leaderboard_ended
  on public.hike_sessions (coalesce(ended_at, started_at) desc, user_id)
  where activity_type = 'hiking';

alter table if exists public.hike_sessions enable row level security;

drop policy if exists hike_sessions_owner_all on public.hike_sessions;
create policy hike_sessions_owner_all on public.hike_sessions
  for all
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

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

alter table public.cloud_session_backups enable row level security;

drop policy if exists cloud_backups_owner_all on public.cloud_session_backups;
create policy cloud_backups_owner_all on public.cloud_session_backups
  for all
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- ----------------------------------------------------------------------------
-- 2. Plus Social Eligibility & Leaderboard Rankings (Captures Offline Hikes)
-- ----------------------------------------------------------------------------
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
      and (
        nullif(lower(btrim(coalesce(p.plus_plan_id, ''))), '') is null
        or lower(btrim(p.plus_plan_id)) in (
          'student_annual',
          'mahasiswa',
          'student',
          'plus_student',
          'annual',
          'tahunan',
          'yearly',
          'plus_annual',
          'lifetime',
          'founding',
          'ultima'
        )
      )
      and (p.plus_expires_at is null or p.plus_expires_at > now())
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

  if v_period = 'yearly' then
    v_since := date_trunc('year', now());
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

-- ----------------------------------------------------------------------------
-- 3. Server-Side Encrypted Group Key Vault (Instant Multi-Version Recovery)
-- ----------------------------------------------------------------------------
create table if not exists public.hiqeo_vault_master_keys (
  id            smallint primary key check (id = 1),
  master_secret text not null,
  created_at    timestamptz not null default now()
);

alter table public.hiqeo_vault_master_keys enable row level security;
revoke all on table public.hiqeo_vault_master_keys from public, anon, authenticated;

insert into public.hiqeo_vault_master_keys (id, master_secret)
values (1, encode(extensions.gen_random_bytes(32), 'hex'))
on conflict (id) do nothing;

create or replace function public._hiqeo_vault_secret()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    nullif(btrim(current_setting('app.group_key_vault_secret', true)), ''),
    (select mk.master_secret from public.hiqeo_vault_master_keys mk where mk.id = 1)
  );
$$;

revoke all on function public._hiqeo_vault_secret() from public, anon, authenticated;

create table if not exists public.group_key_vault (
  group_id          uuid not null references public.groups (id) on delete cascade,
  key_version       integer not null check (key_version >= 1),
  encrypted_key_b64 text not null,
  created_by        uuid references public.profiles (id) on delete set null,
  created_at        timestamptz not null default now(),
  primary key (group_id, key_version)
);

create index if not exists idx_group_key_vault_group_ver
  on public.group_key_vault (group_id, key_version asc);

alter table public.group_key_vault enable row level security;
revoke all on table public.group_key_vault from public, anon, authenticated;

create or replace function public.store_group_vault_key(
  p_group_id uuid,
  p_key_version integer,
  p_group_key_b64 text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_secret text;
  v_raw bytea;
  v_encrypted_b64 text;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if p_group_id is null or p_key_version is null or p_key_version < 1 then
    raise exception 'KEY_VERSION_INVALID' using errcode = '22023';
  end if;

  if not exists (
    select 1
    from public.group_members gm
    where gm.group_id = p_group_id
      and gm.user_id = v_uid
  ) then
    raise exception 'NOT_MEMBER' using errcode = '42501';
  end if;

  v_raw := decode(btrim(coalesce(p_group_key_b64, '')), 'base64');
  if octet_length(v_raw) <> 32 then
    raise exception 'GROUP_KEY_INVALID' using errcode = '22023';
  end if;

  v_secret := public._hiqeo_vault_secret();
  if v_secret is null or v_secret = '' then
    raise exception 'VAULT_SECRET_UNAVAILABLE' using errcode = '22023';
  end if;

  v_encrypted_b64 := encode(
    extensions.pgp_sym_encrypt_bytea(v_raw, v_secret, 'cipher-algo=aes256'),
    'base64'
  );

  insert into public.group_key_vault (group_id, key_version, encrypted_key_b64, created_by)
  values (p_group_id, p_key_version, v_encrypted_b64, v_uid)
  on conflict (group_id, key_version) do nothing;

  return true;
end;
$$;

revoke all on function public.store_group_vault_key(uuid, integer, text) from public, anon;
grant execute on function public.store_group_vault_key(uuid, integer, text) to authenticated, service_role;

create or replace function public.fetch_group_vault_keys(p_group_id uuid)
returns table (
  group_id uuid,
  key_version integer,
  group_key_b64 text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_secret text := public._hiqeo_vault_secret();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if not exists (
    select 1
    from public.group_members gm
    where gm.group_id = p_group_id
      and gm.user_id = v_uid
  ) then
    raise exception 'NOT_MEMBER' using errcode = '42501';
  end if;

  if v_secret is null or v_secret = '' then
    return;
  end if;

  return query
    select
      v.group_id,
      v.key_version,
      encode(
        extensions.pgp_sym_decrypt_bytea(decode(v.encrypted_key_b64, 'base64'), v_secret),
        'base64'
      ) as group_key_b64
    from public.group_key_vault v
    where v.group_id = p_group_id
    order by v.key_version asc;
end;
$$;

revoke all on function public.fetch_group_vault_keys(uuid) from public, anon;
grant execute on function public.fetch_group_vault_keys(uuid) to authenticated, service_role;

create or replace function public.fetch_my_group_vault_keys()
returns table (
  group_id uuid,
  key_version integer,
  group_key_b64 text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_secret text := public._hiqeo_vault_secret();
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if v_secret is null or v_secret = '' then
    return;
  end if;

  return query
    select
      v.group_id,
      v.key_version,
      encode(
        extensions.pgp_sym_decrypt_bytea(decode(v.encrypted_key_b64, 'base64'), v_secret),
        'base64'
      ) as group_key_b64
    from public.group_key_vault v
    join public.group_members gm
      on gm.group_id = v.group_id
     and gm.user_id = v_uid
    order by v.group_id asc, v.key_version asc;
end;
$$;

revoke all on function public.fetch_my_group_vault_keys() from public, anon;
grant execute on function public.fetch_my_group_vault_keys() to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Fix register_profile so device reinstall does NOT increment groups.key_version
-- ----------------------------------------------------------------------------
drop function if exists public.register_profile(text, text);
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
        if v_existing.public_key is distinct from p_public_key then
          delete from public.group_key_blobs b where b.user_id = v_uid;
        end if;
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
