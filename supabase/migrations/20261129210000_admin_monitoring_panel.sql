-- ============================================================================
-- HIQEO WEB: ROLE-BASED OPERATIONAL ADMIN PANEL & MONITORING SCHEMA
-- ============================================================================
-- Idempotent migration setting up:
-- 1. `profiles.role` (`user` | `moderator` | `admin`), column guard, and `is_hiqeo_admin()`.
-- 2. `public.user_reports` (+ trigger/backfill bridge from `public.moderation_reports`).
-- 3. `public.student_verifications` + private storage bucket `student-verifications`.
-- 4. Admin read RLS on `sos_events` / `sos_dispatch_log` + `public.sos_alerts` view.
-- 5. `public.admin_audit_logs` append-only audit trail.
-- ============================================================================

-- 1. Profiles role column & privilege-escalation protection
alter table if exists public.profiles
  add column if not exists role text not null default 'user';

do $$
begin
  if to_regclass('public.profiles') is not null then
    alter table public.profiles drop constraint if exists profiles_role_check;
    update public.profiles
    set role = 'user'
    where role is null or role not in ('user', 'moderator', 'admin');

    alter table public.profiles
      add constraint profiles_role_check
      check (role in ('user', 'moderator', 'admin'));
  end if;
end;
$$;

create index if not exists idx_profiles_admin_role
  on public.profiles (role)
  where role in ('admin', 'moderator');

-- Preserve all existing protections while locking down `role` against self-elevation.
create or replace function public.guard_profile_sensitive_columns()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if current_user not in ('postgres', 'service_role', 'supabase_admin')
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

  if current_user not in ('postgres', 'service_role', 'supabase_admin') then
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

drop trigger if exists trg_guard_profile_sensitive_columns on public.profiles;
create trigger trg_guard_profile_sensitive_columns
  before insert or update on public.profiles
  for each row
  execute function public.guard_profile_sensitive_columns();

revoke all on function public.guard_profile_sensitive_columns() from public, anon;

create or replace function public.is_hiqeo_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = (select auth.uid())
      and p.role in ('admin', 'moderator')
  );
$$;

revoke all on function public.is_hiqeo_admin() from public, anon;
grant execute on function public.is_hiqeo_admin() to authenticated, service_role;

do $$
begin
  if to_regclass('public.profiles') is not null then
    drop policy if exists profiles_admin_read on public.profiles;
    create policy profiles_admin_read
      on public.profiles
      for select
      to authenticated
      using ((select public.is_hiqeo_admin()));
  end if;
end;
$$;

-- 2. Shared updated_at trigger helper
create or replace function public.hiqeo_touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- 3. `public.user_reports` + bridge from `public.moderation_reports`
create table if not exists public.user_reports (
  id              uuid primary key default gen_random_uuid(),
  reporter_id     uuid not null references public.profiles (id) on delete cascade,
  target_user_id  uuid references public.profiles (id) on delete set null,
  reason          text not null check (char_length(btrim(reason)) between 1 and 500),
  details         text,
  category        text not null default 'account' check (category in ('account', 'chat', 'bug')),
  status          text not null default 'open' check (status in ('open', 'in_review', 'resolved', 'dismissed')),
  admin_notes     text,
  resolved_by     uuid references public.profiles (id) on delete set null,
  content_snippet text,
  target_ref      text,
  metadata        jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

alter table public.user_reports
  add column if not exists target_user_id uuid references public.profiles (id) on delete set null,
  add column if not exists details text,
  add column if not exists category text not null default 'account',
  add column if not exists status text not null default 'open',
  add column if not exists admin_notes text,
  add column if not exists resolved_by uuid references public.profiles (id) on delete set null,
  add column if not exists content_snippet text,
  add column if not exists target_ref text,
  add column if not exists metadata jsonb not null default '{}'::jsonb,
  add column if not exists updated_at timestamptz not null default now();

create index if not exists idx_user_reports_status_created
  on public.user_reports (status, created_at desc);

create index if not exists idx_user_reports_category_created
  on public.user_reports (category, created_at desc);

create index if not exists idx_user_reports_reporter
  on public.user_reports (reporter_id, created_at desc);

create index if not exists idx_user_reports_target_user
  on public.user_reports (target_user_id)
  where target_user_id is not null;

drop trigger if exists trg_user_reports_touch_updated on public.user_reports;
create trigger trg_user_reports_touch_updated
  before update on public.user_reports
  for each row
  execute function public.hiqeo_touch_updated_at();

alter table public.user_reports enable row level security;
revoke all on table public.user_reports from public, anon;
grant select, insert, update on table public.user_reports to authenticated;

drop policy if exists user_reports_insert_own on public.user_reports;
create policy user_reports_insert_own
  on public.user_reports
  for insert
  to authenticated
  with check (
    reporter_id = (select auth.uid())
    and status = 'open'
    and admin_notes is null
    and resolved_by is null
  );

drop policy if exists user_reports_admin_select on public.user_reports;
create policy user_reports_admin_select
  on public.user_reports
  for select
  to authenticated
  using ((select public.is_hiqeo_admin()));

drop policy if exists user_reports_admin_update on public.user_reports;
create policy user_reports_admin_update
  on public.user_reports
  for update
  to authenticated
  using ((select public.is_hiqeo_admin()))
  with check ((select public.is_hiqeo_admin()));

-- Bridge from Flutter's `moderation_reports` so mobile reports appear automatically in /admin/reports.
create or replace function public.sync_moderation_report_to_user_reports()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_category text;
  v_status text;
  v_raw_target_uid text;
  v_target_user_id uuid;
begin
  v_category := case new.report_type
    when 'user_account' then 'account'
    when 'community_message' then 'chat'
    when 'community' then 'chat'
    else 'bug'
  end;

  v_status := case new.status
    when 'reviewing' then 'in_review'
    when 'in_review' then 'in_review'
    when 'resolved' then 'resolved'
    when 'dismissed' then 'dismissed'
    else 'open'
  end;

  v_raw_target_uid := nullif(btrim(coalesce(new.metadata ->> 'reported_user_id', '')), '');
  if v_raw_target_uid is null and new.report_type = 'user_account' then
    v_raw_target_uid := nullif(btrim(coalesce(new.target_id, '')), '');
  end if;

  if v_raw_target_uid ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select p.id into v_target_user_id
    from public.profiles p
    where p.id = v_raw_target_uid::uuid
    limit 1;
  end if;

  insert into public.user_reports (
    id,
    reporter_id,
    target_user_id,
    reason,
    details,
    category,
    status,
    content_snippet,
    target_ref,
    metadata,
    created_at,
    updated_at
  )
  values (
    new.id,
    new.reporter_id,
    v_target_user_id,
    new.reason,
    nullif(btrim(coalesce(new.metadata ->> 'details', '')), ''),
    v_category,
    v_status,
    new.content_snippet,
    new.target_id,
    coalesce(new.metadata, '{}'::jsonb) || jsonb_build_object('source', 'moderation_reports', 'report_type', new.report_type),
    new.created_at,
    new.created_at
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

revoke all on function public.sync_moderation_report_to_user_reports() from public, anon;

do $$
begin
  if to_regclass('public.moderation_reports') is not null then
    drop policy if exists moderation_reports_admin_select on public.moderation_reports;
    create policy moderation_reports_admin_select
      on public.moderation_reports
      for select
      to authenticated
      using ((select public.is_hiqeo_admin()));

    drop policy if exists moderation_reports_admin_update on public.moderation_reports;
    create policy moderation_reports_admin_update
      on public.moderation_reports
      for update
      to authenticated
      using ((select public.is_hiqeo_admin()))
      with check ((select public.is_hiqeo_admin()));

    drop trigger if exists trg_sync_moderation_report_to_user_reports on public.moderation_reports;
    create trigger trg_sync_moderation_report_to_user_reports
      after insert on public.moderation_reports
      for each row
      execute function public.sync_moderation_report_to_user_reports();

    insert into public.user_reports (
      id,
      reporter_id,
      target_user_id,
      reason,
      details,
      category,
      status,
      content_snippet,
      target_ref,
      metadata,
      created_at,
      updated_at
    )
    select
      m.id,
      m.reporter_id,
      (
        select p.id
        from public.profiles p
        where p.id::text = coalesce(
          nullif(btrim(m.metadata ->> 'reported_user_id'), ''),
          case when m.report_type = 'user_account' then nullif(btrim(m.target_id), '') else null end
        )
        limit 1
      ),
      m.reason,
      nullif(btrim(coalesce(m.metadata ->> 'details', '')), ''),
      case m.report_type
        when 'user_account' then 'account'
        when 'community_message' then 'chat'
        when 'community' then 'chat'
        else 'bug'
      end,
      case m.status
        when 'reviewing' then 'in_review'
        when 'in_review' then 'in_review'
        when 'resolved' then 'resolved'
        when 'dismissed' then 'dismissed'
        else 'open'
      end,
      m.content_snippet,
      m.target_id,
      coalesce(m.metadata, '{}'::jsonb) || jsonb_build_object('source', 'moderation_reports', 'report_type', m.report_type),
      m.created_at,
      m.created_at
    from public.moderation_reports m
    where exists (select 1 from public.profiles rp where rp.id = m.reporter_id)
    on conflict (id) do nothing;
  end if;
end;
$$;

-- 4. `public.student_verifications` + private storage access for admins
create table if not exists public.student_verifications (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null references public.profiles (id) on delete cascade,
  full_name         text,
  institution_name  text not null check (char_length(btrim(institution_name)) between 2 and 160),
  student_id_number text,
  document_bucket   text not null default 'student-verifications',
  document_path     text not null check (char_length(btrim(document_path)) >= 1),
  status            text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  rejection_reason  text,
  admin_notes       text,
  reviewed_by       uuid references public.profiles (id) on delete set null,
  reviewed_at       timestamptz,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

alter table public.student_verifications
  add column if not exists full_name text,
  add column if not exists institution_name text,
  add column if not exists student_id_number text,
  add column if not exists document_bucket text not null default 'student-verifications',
  add column if not exists document_path text,
  add column if not exists status text not null default 'pending',
  add column if not exists rejection_reason text,
  add column if not exists admin_notes text,
  add column if not exists reviewed_by uuid references public.profiles (id) on delete set null,
  add column if not exists reviewed_at timestamptz,
  add column if not exists updated_at timestamptz not null default now();

create index if not exists idx_student_verifications_status_created
  on public.student_verifications (status, created_at desc);

create index if not exists idx_student_verifications_user_created
  on public.student_verifications (user_id, created_at desc);

drop trigger if exists trg_student_verifications_touch_updated on public.student_verifications;
create trigger trg_student_verifications_touch_updated
  before update on public.student_verifications
  for each row
  execute function public.hiqeo_touch_updated_at();

alter table public.student_verifications enable row level security;
revoke all on table public.student_verifications from public, anon;
grant select, insert, update on table public.student_verifications to authenticated;

drop policy if exists student_verifications_insert_own on public.student_verifications;
create policy student_verifications_insert_own
  on public.student_verifications
  for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and status = 'pending'
    and reviewed_by is null
    and reviewed_at is null
  );

drop policy if exists student_verifications_select_own_or_admin on public.student_verifications;
create policy student_verifications_select_own_or_admin
  on public.student_verifications
  for select
  to authenticated
  using (
    user_id = (select auth.uid())
    or (select public.is_hiqeo_admin())
  );

drop policy if exists student_verifications_admin_update on public.student_verifications;
create policy student_verifications_admin_update
  on public.student_verifications
  for update
  to authenticated
  using ((select public.is_hiqeo_admin()))
  with check ((select public.is_hiqeo_admin()));

do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public)
    values ('student-verifications', 'student-verifications', false)
    on conflict (id) do nothing;
  end if;

  if to_regclass('storage.objects') is not null then
    drop policy if exists student_verifications_storage_admin_read on storage.objects;
    create policy student_verifications_storage_admin_read
      on storage.objects
      for select
      to authenticated
      using (
        bucket_id = 'student-verifications'
        and (
          (select public.is_hiqeo_admin())
          or owner = (select auth.uid())
        )
      );
  end if;
end;
$$;

-- 5. Hybrid SOS audit access (`sos_events` + `sos_dispatch_log` + `sos_alerts` view)
create table if not exists public.sos_events (
  id                 uuid primary key,
  author_id          uuid not null references public.profiles (id) on delete cascade,
  category           smallint not null default 0,
  lat                double precision not null check (lat between -90 and 90),
  lon                double precision not null check (lon between -180 and 180),
  accuracy_m         integer,
  altitude_m         double precision,
  battery_pct        smallint check (battery_pct between 0 and 100),
  sos_mode           text not null default 'nearby',
  area_label         text,
  local_time_hhmm    text,
  mountain_name      text,
  message            text,
  push_dispatched_at timestamptz,
  created_at         timestamptz not null default now(),
  received_at        timestamptz not null default now(),
  signature          text,
  status             text not null default 'active' check (status in ('active', 'cancelled', 'resolved')),
  cancelled_at       timestamptz
);

create table if not exists public.sos_dispatch_log (
  id           bigserial primary key,
  sos_id       uuid not null references public.sos_events (id) on delete cascade,
  target_kind  text not null check (target_kind in ('emergency_contact', 'group_member')),
  target_ref   uuid not null,
  channel      text not null,
  status       text not null check (status in ('queued', 'sent', 'delivered', 'failed')),
  attempted_at timestamptz not null default now(),
  detail       text
);

create index if not exists idx_sos_dispatch_log_sos_id
  on public.sos_dispatch_log (sos_id, attempted_at desc);

alter table public.sos_events enable row level security;
alter table public.sos_dispatch_log enable row level security;

revoke all on table public.sos_dispatch_log from public, anon;
grant select on table public.sos_dispatch_log to authenticated;

drop policy if exists sos_events_admin_read on public.sos_events;
create policy sos_events_admin_read
  on public.sos_events
  for select
  to authenticated
  using ((select public.is_hiqeo_admin()));

drop policy if exists sos_dispatch_log_admin_read on public.sos_dispatch_log;
create policy sos_dispatch_log_admin_read
  on public.sos_dispatch_log
  for select
  to authenticated
  using ((select public.is_hiqeo_admin()));

drop view if exists public.sos_alerts;
create view public.sos_alerts
with (security_invoker = true)
as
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

revoke all on table public.sos_alerts from public, anon;
grant select on table public.sos_alerts to authenticated;

-- 6. `public.admin_audit_logs` append-only audit log
create table if not exists public.admin_audit_logs (
  id          uuid primary key default gen_random_uuid(),
  admin_id    uuid not null references public.profiles (id) on delete restrict,
  action      text not null check (char_length(btrim(action)) between 1 and 120),
  target_type text not null check (char_length(btrim(target_type)) between 1 and 80),
  target_id   text not null check (char_length(btrim(target_id)) between 1 and 120),
  metadata    jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now()
);

create index if not exists idx_admin_audit_logs_created
  on public.admin_audit_logs (created_at desc);

create index if not exists idx_admin_audit_logs_admin_created
  on public.admin_audit_logs (admin_id, created_at desc);

create index if not exists idx_admin_audit_logs_target
  on public.admin_audit_logs (target_type, target_id);

alter table public.admin_audit_logs enable row level security;
revoke all on table public.admin_audit_logs from public, anon;
grant select, insert on table public.admin_audit_logs to authenticated;

drop policy if exists admin_audit_logs_admin_select on public.admin_audit_logs;
create policy admin_audit_logs_admin_select
  on public.admin_audit_logs
  for select
  to authenticated
  using ((select public.is_hiqeo_admin()));

drop policy if exists admin_audit_logs_admin_insert on public.admin_audit_logs;
create policy admin_audit_logs_admin_insert
  on public.admin_audit_logs
  for insert
  to authenticated
  with check (
    (select public.is_hiqeo_admin())
    and admin_id = (select auth.uid())
  );

notify pgrst, 'reload schema';
