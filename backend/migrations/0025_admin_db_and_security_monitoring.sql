-- ============================================================================
-- Migration 0025: Admin Database Explorer (Audit & Role Isolation)
--                 + Error Logging, Security Events & IP Blocklist
-- ============================================================================

-- 1. Support immediate session revocation for compromised accounts
alter table public.profiles
  add column if not exists sessions_revoked_after timestamptz;

-- 2. Upgrade admin_audit_logs with structured immutable snapshots & actor context
alter table public.admin_audit_logs
  add column if not exists target_table text,
  add column if not exists before_snapshot jsonb,
  add column if not exists after_snapshot jsonb,
  add column if not exists ip_address inet,
  add column if not exists user_agent text;

update public.admin_audit_logs
set target_table = target_type
where target_table is null;

create index if not exists idx_admin_audit_logs_created_id
  on public.admin_audit_logs (created_at desc, id desc);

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

-- 3. Structured Application Error Logs (Backend, Flutter, Web)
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

-- 4. Real-Time Security Events & Anomaly Detection Log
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

-- 5. Temporary IP Blocklist (enforced in Redis + persisted in PostgreSQL)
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

-- 6. Least-Privilege Non-Superuser Role for Admin Database Panel
--    No DROP TABLE, TRUNCATE, ALTER ROLE, CREATE, or access to password_hash / raw tokens.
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

  alter role hiqeo_admin_panel set statement_timeout = '10s';
  alter role hiqeo_admin_panel set lock_timeout = '3s';
  alter role hiqeo_admin_panel set idle_in_transaction_session_timeout = '15s';
  alter role hiqeo_admin_panel set search_path = public;

  revoke all on schema public from hiqeo_admin_panel;
  revoke all on all tables in schema public from hiqeo_admin_panel;
  revoke all on all sequences in schema public from hiqeo_admin_panel;

  grant usage on schema public to hiqeo_admin_panel;

  -- profiles: strictly excludes password_hash, public_key, fcm_token, verified_academic_email_hash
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

  -- allowlisted operational tables (no TRUNCATE, no DDL)
  grant select, insert, update, delete on public.mountain_trail_guides to hiqeo_admin_panel;
  grant select, insert, update on public.tourism_spots to hiqeo_admin_panel;
  grant select, insert, update on public.subscription_history to hiqeo_admin_panel;
  grant select, update on public.user_reports to hiqeo_admin_panel;
  grant select, update on public.jejak_posts to hiqeo_admin_panel;
  grant select, update, delete on public.communities to hiqeo_admin_panel;
  grant select, insert, update, delete on public.blocked_terms to hiqeo_admin_panel;
  grant usage, select on sequence public.blocked_terms_id_seq to hiqeo_admin_panel;
  grant select, update, delete on public.hike_sessions to hiqeo_admin_panel;

  -- append-only audit log: SELECT & INSERT only (never UPDATE/DELETE/TRUNCATE)
  grant select, insert on public.admin_audit_logs to hiqeo_admin_panel;
exception
  when insufficient_privilege then
    raise notice 'Skipping hiqeo_admin_panel role DDL (run backend/postgres/init/03_admin_panel_role.sql as DB owner/superuser).';
end
$$;
