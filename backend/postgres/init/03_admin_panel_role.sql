-- ============================================================================
-- Provision Least-Privilege Role for Hiqeo Admin Database Panel
-- Set password via: ALTER ROLE hiqeo_admin_panel WITH PASSWORD '<strong_secret>';
-- Never use postgres/superuser for the Admin Database Explorer pool.
-- ============================================================================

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
end
$$;

alter role hiqeo_admin_panel set statement_timeout = '5000ms';
alter role hiqeo_admin_panel set lock_timeout = '3000ms';
alter role hiqeo_admin_panel set idle_in_transaction_session_timeout = '10000ms';
alter role hiqeo_admin_panel set search_path = public;

revoke create on schema public from public;
revoke all on schema public from hiqeo_admin_panel;
revoke all on all tables in schema public from hiqeo_admin_panel;
revoke all on all sequences in schema public from hiqeo_admin_panel;

grant usage on schema public to hiqeo_admin_panel;

-- Explicit column-level privileges on profiles (excludes password_hash, public_key, fcm_token, verified_academic_email_hash)
grant select (
  id, username, full_name, avatar_url, email, birth_date, role,
  is_plus, plus_plan_id, plus_started_at, plus_expires_at, is_official,
  last_seen_at, stats_visibility, jejak_visibility, student_verified_at,
  student_verification_method, student_institution_domain,
  strava_import_count, created_at, updated_at
) on public.profiles to hiqeo_admin_panel;

grant update (
  role, is_plus, plus_plan_id, plus_expires_at, is_official,
  stats_visibility, student_verified_at, student_verification_method,
  student_institution_domain, updated_at
) on public.profiles to hiqeo_admin_panel;

-- Allowlisted explorer tables: SELECT/INSERT/UPDATE only (no DROP/TRUNCATE/ALTER/raw credential access)
grant select, insert, update on public.mountain_trail_guides to hiqeo_admin_panel;
grant select, insert, update on public.tourism_spots to hiqeo_admin_panel;
grant select, insert, update on public.subscription_history to hiqeo_admin_panel;
grant select, update on public.user_reports to hiqeo_admin_panel;
grant select, update on public.jejak_posts to hiqeo_admin_panel;
grant select, update on public.communities to hiqeo_admin_panel;
grant select, insert, update on public.blocked_terms to hiqeo_admin_panel;
grant usage, select on sequence public.blocked_terms_id_seq to hiqeo_admin_panel;
grant select, update on public.hike_sessions to hiqeo_admin_panel;

-- Immutable audit trail: append-only (no UPDATE, DELETE, TRUNCATE)
revoke update, delete, truncate on public.admin_audit_logs from public;
grant select, insert on public.admin_audit_logs to hiqeo_admin_panel;

-- Single-row audited hard-delete RPC (if migration 0026 has already installed it)
do $$
begin
  if to_regprocedure('public.admin_delete_allowlisted_row(text,text,uuid,text,inet,text)') is not null then
    revoke all on function public.admin_delete_allowlisted_row(text, text, uuid, text, inet, text) from public;
    grant execute on function public.admin_delete_allowlisted_row(text, text, uuid, text, inet, text) to hiqeo_admin_panel;
  end if;
end
$$;
