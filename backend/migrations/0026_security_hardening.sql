-- ============================================================================
-- Migration 0026: Zero-Trust Admin Sessions, MFA Factors, Auto-Block IP,
--                 Immutable Audit Log Hardening & Least-Privilege Admin Role
-- Target: PostgreSQL 16/17/18 on Ubuntu 26.04 LTS arm64
-- ============================================================================

-- 1. Zero-Trust Admin Sessions (tokens stored strictly as SHA-256 hex digest)
create table if not exists public.admin_sessions (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references public.profiles (id) on delete cascade,
  token_hash      text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  mfa_verified_at timestamptz,
  mfa_method      text check (mfa_method is null or mfa_method in ('totp', 'passkey')),
  ip_address      inet,
  user_agent      text check (user_agent is null or char_length(user_agent) <= 512),
  expires_at      timestamptz not null,
  revoked_at      timestamptz,
  created_at      timestamptz not null default now()
);

create index if not exists idx_admin_sessions_user_active
  on public.admin_sessions (user_id, expires_at desc)
  where revoked_at is null;

create index if not exists idx_admin_sessions_active_hash
  on public.admin_sessions (token_hash)
  where revoked_at is null;

-- 2. Admin MFA Factors (TOTP AES-256-GCM encrypted at rest + Passkey credential)
--    Kept strictly separate from public.profiles and inaccessible to hiqeo_admin_panel.
create table if not exists public.admin_mfa_factors (
  user_id               uuid primary key references public.profiles (id) on delete cascade,
  totp_secret_enc       text,
  totp_enabled          boolean not null default false,
  passkey_credential_id text check (passkey_credential_id is null or char_length(passkey_credential_id) <= 256),
  passkey_public_key    text,
  last_used_totp_step   bigint,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

-- 3. Allow automated honeypot/IPS temporary IP blocks (nullable blocked_by + auto_blocked flag)
alter table public.blocked_ips
  alter column blocked_by drop not null;

alter table public.blocked_ips
  add column if not exists auto_blocked boolean not null default false;

-- 4. Expand security_events.event_type check constraint for BFF HMAC & MFA brute-force telemetry
do $$
declare
  c_name text;
begin
  select conname
  into c_name
  from pg_constraint
  where conrelid = 'public.security_events'::regclass
    and contype = 'c'
    and pg_get_constraintdef(oid) like '%event_type%'
  limit 1;

  if c_name is not null then
    execute format('alter table public.security_events drop constraint %I', c_name);
  end if;

  alter table public.security_events
    add constraint security_events_event_type_check check (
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
        'ir_state_change',
        'bff_signature_invalid',
        'mfa_bruteforce'
      )
    );
end
$$;

-- 5. Permanent Append-Only Guard on public.admin_audit_logs
--    Hard-blocks UPDATE, DELETE, and TRUNCATE even if application DB credentials are compromised.
create or replace function public.prevent_admin_audit_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  raise exception 'admin_audit_logs bersifat append-only permanen; operasi % ditolak keras.', tg_op
    using errcode = '42501';
end;
$$;

drop trigger if exists trg_admin_audit_logs_immutable on public.admin_audit_logs;
create trigger trg_admin_audit_logs_immutable
  before update or delete on public.admin_audit_logs
  for each row
  execute function public.prevent_admin_audit_mutation();

drop trigger if exists trg_admin_audit_logs_no_truncate on public.admin_audit_logs;
create trigger trg_admin_audit_logs_no_truncate
  before truncate on public.admin_audit_logs
  for each statement
  execute function public.prevent_admin_audit_mutation();

-- 6. Least-Privilege Non-Superuser Admin Panel Role (hiqeo_admin_panel)
--    Strictly SELECT/INSERT/UPDATE on allowlisted tables only.
--    Zero DROP, TRUNCATE, ALTER, CREATE, DELETE on audit logs, or access to raw credential/session tables.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'hiqeo_admin_panel') then
    create role hiqeo_admin_panel
      login
      nosuperuser
      nocreatedb
      nocreaterole
      noinherit
      noreplication
      nobypassrls;
  end if;

  alter role hiqeo_admin_panel set statement_timeout = '5000ms';
  alter role hiqeo_admin_panel set lock_timeout = '3000ms';
  alter role hiqeo_admin_panel set idle_in_transaction_session_timeout = '10000ms';
  alter role hiqeo_admin_panel set search_path = public;

  revoke create on schema public from public;
  revoke all on schema public from hiqeo_admin_panel;
  revoke all on all tables in schema public from hiqeo_admin_panel;
  revoke all on all sequences in schema public from hiqeo_admin_panel;
  revoke update, delete, truncate on public.admin_audit_logs from public;

  grant usage on schema public to hiqeo_admin_panel;

  -- profiles: explicit column allowlist only (excludes password_hash, public_key, fcm_token, verified_academic_email_hash)
  grant select (
    id, username, full_name, avatar_url, email, birth_date, role,
    is_plus, plus_plan_id, plus_started_at, plus_expires_at, is_official,
    last_seen_at, stats_visibility, student_verified_at,
    student_verification_method, student_institution_domain,
    strava_import_count, created_at, updated_at
  ) on public.profiles to hiqeo_admin_panel;

  grant update (
    role, is_plus, plus_plan_id, plus_expires_at, is_official,
    stats_visibility, student_verified_at, student_verification_method,
    student_institution_domain, updated_at
  ) on public.profiles to hiqeo_admin_panel;

  -- Allowlisted operational tables: SELECT/INSERT/UPDATE only (no TRUNCATE, no DDL, no DROP/ALTER)
  grant select, insert, update on public.mountain_trail_guides to hiqeo_admin_panel;
  grant select, insert, update on public.tourism_spots to hiqeo_admin_panel;
  grant select, insert, update on public.subscription_history to hiqeo_admin_panel;
  grant select, update on public.user_reports to hiqeo_admin_panel;
  grant select, update on public.jejak_posts to hiqeo_admin_panel;
  grant select, update on public.communities to hiqeo_admin_panel;
  grant select, insert, update on public.blocked_terms to hiqeo_admin_panel;
  grant usage, select on sequence public.blocked_terms_id_seq to hiqeo_admin_panel;
  grant select, update on public.hike_sessions to hiqeo_admin_panel;

  -- Append-only audit trail: SELECT & INSERT only
  grant select, insert on public.admin_audit_logs to hiqeo_admin_panel;

  -- Explicitly ensure zero privileges on raw credential, token, session, MFA, and private document tables
  revoke all on public.auth_refresh_tokens from hiqeo_admin_panel;
  revoke all on public.auth_identities from hiqeo_admin_panel;
  revoke all on public.academic_email_otps from hiqeo_admin_panel;
  revoke all on public.strava_oauth_tokens from hiqeo_admin_panel;
  revoke all on public.user_fcm_tokens from hiqeo_admin_panel;
  revoke all on public.cloud_session_backups from hiqeo_admin_panel;
  revoke all on public.student_verifications from hiqeo_admin_panel;
  revoke all on public.admin_sessions from hiqeo_admin_panel;
  revoke all on public.admin_mfa_factors from hiqeo_admin_panel;
exception
  when insufficient_privilege then
    raise notice 'Skipping hiqeo_admin_panel role DDL (run backend/postgres/init/03_admin_panel_role.sql as postgres/superuser).';
end
$$;

-- 7. Opsi A: SECURITY DEFINER Single-Row Hard-Delete RPC with Atomic Audit
--    Role hiqeo_admin_panel NEVER receives direct table GRANT DELETE.
--    All hard deletes from Admin Database Explorer MUST pass through this
--    allowlisted, single-row, PK-targeted, admin-verified, auto-audited RPC.
create or replace function public.admin_delete_allowlisted_row(
  p_table      text,
  p_id         text,
  p_admin_id   uuid,
  p_reason     text,
  p_ip_address inet default null,
  p_user_agent text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id     text;
  v_reason text;
  v_before jsonb;
begin
  if p_admin_id is null then
    raise exception 'admin_id wajib diisi.' using errcode = '42501';
  end if;

  if not exists (
    select 1
    from public.profiles
    where id = p_admin_id
      and role = 'admin'
  ) then
    raise exception 'Hanya akun role admin aktif yang boleh menjalankan hard-delete.'
      using errcode = '42501';
  end if;

  v_id := btrim(coalesce(p_id, ''));
  if char_length(v_id) < 1 or char_length(v_id) > 160 then
    raise exception 'Primary key tidak valid.' using errcode = '22023';
  end if;

  v_reason := btrim(coalesce(p_reason, ''));
  if char_length(v_reason) < 3 or char_length(v_reason) > 500 then
    raise exception 'Alasan penghapusan harus 3-500 karakter.' using errcode = '22023';
  end if;

  case p_table
    when 'mountain_trail_guides' then
      delete from public.mountain_trail_guides
      where trail_id = v_id
      returning jsonb_build_object(
        'trail_id', trail_id,
        'mountain_name', mountain_name,
        'route_name', route_name,
        'trail_status', trail_status,
        'updated_at', updated_at
      )
      into v_before;

    when 'communities' then
      if v_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
        raise exception 'ID communities harus UUID valid.' using errcode = '22023';
      end if;
      delete from public.communities
      where id = v_id::uuid
      returning jsonb_build_object(
        'id', id,
        'name', name,
        'owner_id', owner_id,
        'member_count', member_count,
        'created_at', created_at
      )
      into v_before;

    when 'blocked_terms' then
      if v_id !~ '^[0-9]{1,18}$' then
        raise exception 'ID blocked_terms harus bilangan bulat positif.' using errcode = '22023';
      end if;
      delete from public.blocked_terms
      where id = v_id::bigint
      returning jsonb_build_object(
        'id', id,
        'term', term,
        'category', category,
        'match_mode', match_mode,
        'created_at', created_at
      )
      into v_before;

    when 'hike_sessions' then
      delete from public.hike_sessions
      where id = v_id
      returning jsonb_build_object(
        'id', id,
        'user_id', user_id,
        'mountain_name', mountain_name,
        'trail_name', trail_name,
        'activity_type', activity_type,
        'source', source,
        'distance_m', distance_m,
        'moving_seconds', moving_seconds,
        'started_at', started_at
      )
      into v_before;

    else
      raise exception 'Tabel % tidak diizinkan untuk hard-delete admin.', coalesce(p_table, '<null>')
        using errcode = '42501';
  end case;

  if v_before is null then
    return null;
  end if;

  insert into public.admin_audit_logs (
    admin_id,
    action,
    target_type,
    target_table,
    target_id,
    before_snapshot,
    after_snapshot,
    ip_address,
    user_agent,
    metadata
  )
  values (
    p_admin_id,
    'db.row_deleted',
    p_table,
    p_table,
    left(v_id, 120),
    v_before,
    null,
    p_ip_address,
    left(p_user_agent, 512),
    jsonb_build_object(
      'mode', 'hard_delete_typed_confirm',
      'reason', v_reason,
      'via_rpc', 'admin_delete_allowlisted_row'
    )
  );

  return v_before;
end;
$$;

do $$
begin
  revoke all on function public.admin_delete_allowlisted_row(text, text, uuid, text, inet, text) from public;
  if exists (select 1 from pg_roles where rolname = 'hiqeo_admin_panel') then
    grant execute on function public.admin_delete_allowlisted_row(text, text, uuid, text, inet, text) to hiqeo_admin_panel;
  end if;
exception
  when insufficient_privilege then
    raise notice 'Skipping EXECUTE grant on admin_delete_allowlisted_row (run as function owner/superuser).';
end
$$;
