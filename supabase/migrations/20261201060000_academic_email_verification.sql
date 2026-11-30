-- ============================================================================
-- HIQEO: AUTOMATIC INDONESIAN ACADEMIC EMAIL VERIFICATION (OTP + MANUAL KTM)
-- ============================================================================
-- 100% idempotent migration (SQL Editor & `supabase db push` compatible).
-- Sets up:
-- 1. `public.academic_email_otps` (server-only RLS, salted SHA-256 OTP hashes).
-- 2. Unique `verified_academic_email_hash` & student verification metadata on
--    `public.profiles`, protected by `guard_profile_sensitive_columns()`.
-- 3. `verification_method`, `academic_email_domain`, and `verified_academic_email_hash`
--    columns + indexes + hardened RLS on `public.student_verifications`, plus
--    authenticated owner insert policy on `storage.objects` (`student-verifications`).
-- 4. Atomic `service_role`-only RPCs (`increment_academic_otp_attempt`,
--    `complete_academic_email_verification`) and profile sync trigger.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. `public.academic_email_otps` (Server-only OTP state)
-- ----------------------------------------------------------------------------
create table if not exists public.academic_email_otps (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid not null references public.profiles (id) on delete cascade,
  academic_email_hash   text not null,
  academic_email_domain text not null,
  otp_salt              text not null,
  otp_hash              text not null,
  attempts              smallint not null default 0,
  expires_at            timestamptz not null,
  consumed_at           timestamptz,
  created_at            timestamptz not null default now()
);

alter table public.academic_email_otps
  add column if not exists user_id uuid references public.profiles (id) on delete cascade,
  add column if not exists academic_email_hash text,
  add column if not exists academic_email_domain text,
  add column if not exists otp_salt text,
  add column if not exists otp_hash text,
  add column if not exists attempts smallint not null default 0,
  add column if not exists expires_at timestamptz,
  add column if not exists consumed_at timestamptz,
  add column if not exists created_at timestamptz not null default now();

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'academic_email_otps_email_hash_chk'
      and conrelid = 'public.academic_email_otps'::regclass
  ) then
    alter table public.academic_email_otps
      add constraint academic_email_otps_email_hash_chk
      check (academic_email_hash ~ '^[0-9a-f]{64}$');
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'academic_email_otps_domain_chk'
      and conrelid = 'public.academic_email_otps'::regclass
  ) then
    alter table public.academic_email_otps
      add constraint academic_email_otps_domain_chk
      check (char_length(btrim(academic_email_domain)) between 3 and 253);
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'academic_email_otps_salt_chk'
      and conrelid = 'public.academic_email_otps'::regclass
  ) then
    alter table public.academic_email_otps
      add constraint academic_email_otps_salt_chk
      check (char_length(otp_salt) between 16 and 128);
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'academic_email_otps_hash_chk'
      and conrelid = 'public.academic_email_otps'::regclass
  ) then
    alter table public.academic_email_otps
      add constraint academic_email_otps_hash_chk
      check (otp_hash ~ '^[0-9a-f]{64}$');
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'academic_email_otps_attempts_chk'
      and conrelid = 'public.academic_email_otps'::regclass
  ) then
    alter table public.academic_email_otps
      add constraint academic_email_otps_attempts_chk
      check (attempts between 0 and 5);
  end if;
end;
$$;

create index if not exists idx_academic_email_otps_user_created
  on public.academic_email_otps (user_id, created_at desc);

create index if not exists idx_academic_email_otps_active_lookup
  on public.academic_email_otps (user_id, academic_email_hash, created_at desc)
  where consumed_at is null;

create index if not exists idx_academic_email_otps_expires_unconsumed
  on public.academic_email_otps (expires_at)
  where consumed_at is null;

alter table public.academic_email_otps enable row level security;
revoke all on table public.academic_email_otps from public, anon, authenticated;
grant all on table public.academic_email_otps to service_role;

-- ----------------------------------------------------------------------------
-- 2. `public.profiles`: unique academic email hash & verification metadata
-- ----------------------------------------------------------------------------
alter table if exists public.profiles
  add column if not exists verified_academic_email_hash text,
  add column if not exists student_verified_at timestamptz,
  add column if not exists student_verification_method text,
  add column if not exists student_institution_domain text;

do $$
begin
  if to_regclass('public.profiles') is not null then
    if not exists (
      select 1 from pg_constraint
      where conname = 'profiles_verified_academic_email_hash_unique'
        and conrelid = 'public.profiles'::regclass
    ) then
      alter table public.profiles
        add constraint profiles_verified_academic_email_hash_unique
        unique (verified_academic_email_hash);
    end if;

    if not exists (
      select 1 from pg_constraint
      where conname = 'profiles_verified_academic_email_hash_chk'
        and conrelid = 'public.profiles'::regclass
    ) then
      alter table public.profiles
        add constraint profiles_verified_academic_email_hash_chk
        check (
          verified_academic_email_hash is null
          or verified_academic_email_hash ~ '^[0-9a-f]{64}$'
        );
    end if;

    if not exists (
      select 1 from pg_constraint
      where conname = 'profiles_student_verification_method_chk'
        and conrelid = 'public.profiles'::regclass
    ) then
      alter table public.profiles
        add constraint profiles_student_verification_method_chk
        check (
          student_verification_method is null
          or student_verification_method in ('academic_email', 'manual_ktm')
        );
    end if;
  end if;
end;
$$;

-- Preserve all existing profile column protections and lock student verification columns.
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
      new.verified_academic_email_hash := null;
      new.student_verified_at := null;
      new.student_verification_method := null;
      new.student_institution_domain := null;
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

    if (
      new.verified_academic_email_hash is distinct from old.verified_academic_email_hash
      or new.student_verified_at is distinct from old.student_verified_at
      or new.student_verification_method is distinct from old.student_verification_method
      or new.student_institution_domain is distinct from old.student_institution_domain
    ) and coalesce(current_setting('app.allow_student_sync', true), '') <> 'on' then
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

revoke all on function public.guard_profile_sensitive_columns() from public, anon;

-- ----------------------------------------------------------------------------
-- 3. `public.student_verifications` method metadata, RLS & Storage upload policy
-- ----------------------------------------------------------------------------
alter table if exists public.student_verifications
  add column if not exists verification_method text not null default 'manual_ktm',
  add column if not exists academic_email_domain text,
  add column if not exists verified_academic_email_hash text;

do $$
begin
  if to_regclass('public.student_verifications') is not null then
    if not exists (
      select 1 from pg_constraint
      where conname = 'student_verifications_method_chk'
        and conrelid = 'public.student_verifications'::regclass
    ) then
      alter table public.student_verifications
        add constraint student_verifications_method_chk
        check (verification_method in ('manual_ktm', 'academic_email'));
    end if;

    if not exists (
      select 1 from pg_constraint
      where conname = 'student_verifications_email_domain_chk'
        and conrelid = 'public.student_verifications'::regclass
    ) then
      alter table public.student_verifications
        add constraint student_verifications_email_domain_chk
        check (
          academic_email_domain is null
          or char_length(btrim(academic_email_domain)) between 3 and 253
        );
    end if;

    if not exists (
      select 1 from pg_constraint
      where conname = 'student_verifications_email_hash_chk'
        and conrelid = 'public.student_verifications'::regclass
    ) then
      alter table public.student_verifications
        add constraint student_verifications_email_hash_chk
        check (
          verified_academic_email_hash is null
          or verified_academic_email_hash ~ '^[0-9a-f]{64}$'
        );
    end if;

    create index if not exists idx_student_verifications_method_status_created
      on public.student_verifications (verification_method, status, created_at desc);

    create index if not exists idx_student_verifications_manual_pending
      on public.student_verifications (created_at desc)
      where status = 'pending' and verification_method = 'manual_ktm';

    create index if not exists idx_student_verifications_email_hash
      on public.student_verifications (verified_academic_email_hash)
      where verified_academic_email_hash is not null;

    drop policy if exists student_verifications_insert_own on public.student_verifications;
    create policy student_verifications_insert_own
      on public.student_verifications
      for insert
      to authenticated
      with check (
        user_id = (select auth.uid())
        and status = 'pending'
        and verification_method = 'manual_ktm'
        and academic_email_domain is null
        and verified_academic_email_hash is null
        and document_bucket = 'student-verifications'
        and document_path is not null
        and document_path <> '__purged__'
        and reviewed_by is null
        and reviewed_at is null
        and admin_notes is null
        and rejection_reason is null
      );
  end if;

  if to_regclass('storage.objects') is not null then
    drop policy if exists student_verifications_storage_owner_insert on storage.objects;
    create policy student_verifications_storage_owner_insert
      on storage.objects
      for insert
      to authenticated
      with check (
        bucket_id = 'student-verifications'
        and name ~ '^[0-9a-fA-F-]{36}/[a-zA-Z0-9._-]+$'
        and lower(split_part(name, '/', 1)) = lower((select auth.uid())::text)
      );
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 4. Server-only Atomic OTP RPCs & Verification Status Sync Trigger
-- ----------------------------------------------------------------------------
create or replace function public.increment_academic_otp_attempt(
  p_otp_id uuid
)
returns smallint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_attempts smallint;
begin
  update public.academic_email_otps
     set attempts = least(attempts + 1, 5)::smallint,
         consumed_at = case
           when attempts + 1 >= 5 then now()
           else consumed_at
         end
   where id = p_otp_id
     and consumed_at is null
  returning attempts into v_attempts;

  return coalesce(v_attempts, 5::smallint);
end;
$$;

revoke all on function public.increment_academic_otp_attempt(uuid) from public, anon, authenticated;
grant execute on function public.increment_academic_otp_attempt(uuid) to service_role;

create or replace function public.complete_academic_email_verification(
  p_otp_id uuid,
  p_user_id uuid,
  p_email_hash text,
  p_email_domain text,
  p_institution_name text default null
)
returns table (
  verification_id uuid,
  status text,
  verification_method text,
  academic_email_domain text,
  verified_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_otp public.academic_email_otps%rowtype;
  v_now timestamptz := now();
  v_full_name text;
  v_inst_name text;
  v_verif_id uuid;
begin
  if p_otp_id is null or p_user_id is null
     or p_email_hash is null or p_email_hash !~ '^[0-9a-f]{64}$'
     or p_email_domain is null or char_length(btrim(p_email_domain)) < 3 then
    raise exception 'OTP_INVALID_OR_EXPIRED' using errcode = 'P0001';
  end if;

  select *
    into v_otp
    from public.academic_email_otps o
   where o.id = p_otp_id
     and o.user_id = p_user_id
   for update;

  if not found
     or v_otp.consumed_at is not null
     or v_otp.expires_at <= v_now
     or v_otp.attempts >= 5
     or v_otp.academic_email_hash <> p_email_hash then
    raise exception 'OTP_INVALID_OR_EXPIRED' using errcode = 'P0001';
  end if;

  update public.academic_email_otps
     set consumed_at = v_now
   where id = p_otp_id;

  if exists (
    select 1
      from public.profiles p
     where p.verified_academic_email_hash = p_email_hash
       and p.id <> p_user_id
  ) then
    raise exception 'ACADEMIC_EMAIL_ALREADY_USED' using errcode = '23505';
  end if;

  select coalesce(nullif(btrim(p.full_name), ''), nullif(btrim(p.username::text), ''))
    into v_full_name
    from public.profiles p
   where p.id = p_user_id
   for update;

  if not found then
    raise exception 'PROFILE_NOT_FOUND' using errcode = 'P0002';
  end if;

  perform set_config('app.allow_student_sync', 'on', true);

  begin
    update public.profiles
       set verified_academic_email_hash = p_email_hash,
           student_verified_at = v_now,
           student_verification_method = 'academic_email',
           student_institution_domain = lower(btrim(p_email_domain)),
           updated_at = v_now
     where id = p_user_id;
  exception
    when unique_violation then
      raise exception 'ACADEMIC_EMAIL_ALREADY_USED' using errcode = '23505';
  end;

  v_inst_name := left(
    btrim(coalesce(nullif(p_institution_name, ''), lower(btrim(p_email_domain)))),
    160
  );

  insert into public.student_verifications (
    user_id,
    full_name,
    institution_name,
    document_bucket,
    document_path,
    status,
    verification_method,
    academic_email_domain,
    verified_academic_email_hash,
    reviewed_by,
    reviewed_at
  )
  values (
    p_user_id,
    v_full_name,
    v_inst_name,
    'student-verifications',
    null,
    'approved',
    'academic_email',
    lower(btrim(p_email_domain)),
    p_email_hash,
    null,
    v_now
  )
  returning id into v_verif_id;

  return query
    select
      v_verif_id,
      'approved'::text,
      'academic_email'::text,
      lower(btrim(p_email_domain)),
      v_now;
end;
$$;

revoke all on function public.complete_academic_email_verification(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.complete_academic_email_verification(uuid, uuid, text, text, text) to service_role;

create or replace function public.sync_student_verification_status_to_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_still_approved boolean := false;
begin
  if new.status = 'approved' and old.status is distinct from 'approved' then
    perform set_config('app.allow_student_sync', 'on', true);
    update public.profiles
       set student_verified_at = coalesce(new.reviewed_at, now()),
           student_verification_method = coalesce(new.verification_method, 'manual_ktm'),
           student_institution_domain = coalesce(new.academic_email_domain, student_institution_domain),
           updated_at = now()
     where id = new.user_id;
  elsif new.status = 'rejected' and old.status = 'approved' then
    select exists (
      select 1
        from public.student_verifications sv
       where sv.user_id = new.user_id
         and sv.id <> new.id
         and sv.status = 'approved'
    ) into v_still_approved;

    if not v_still_approved then
      perform set_config('app.allow_student_sync', 'on', true);
      update public.profiles
         set student_verified_at = null,
             student_verification_method = null,
             student_institution_domain = null,
             verified_academic_email_hash = null,
             updated_at = now()
       where id = new.user_id;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.sync_student_verification_status_to_profile() from public, anon;

do $$
begin
  if to_regclass('public.student_verifications') is not null then
    drop trigger if exists trg_sync_student_verification_status on public.student_verifications;
    create trigger trg_sync_student_verification_status
      after update of status on public.student_verifications
      for each row
      execute function public.sync_student_verification_status_to_profile();
  end if;
end;
$$;

notify pgrst, 'reload schema';
