-- ============================================================================
-- HIQEO 2.1: MOUNTAIN TRAIL GUIDES (AUTO-SYNC GPX + ADMIN-CURATED INFO)
-- ============================================================================
-- Idempotent schema separating:
--   1. Auto-synced GPX metrics & ordered waypoints (updated by CLI/service sync)
--   2. Admin-curated trail status, permits/tickets, facilities, & safety notes
-- Normal users have SELECT-only access; writes require service_role or admin.
-- ============================================================================

-- 1. Ensure shared admin helper functions exist idempotently.
alter table if exists public.profiles
  add column if not exists role text not null default 'user';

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

-- 2. Table: public.mountain_trail_guides
create table if not exists public.mountain_trail_guides (
  trail_id                  text primary key check (trail_id ~ '^[a-z0-9]+(?:_[a-z0-9]+)*$'),

  -- Kolom Otomatis dari GPX (diperbarui oleh skrip auto-sync)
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

  -- Kolom Kurasi Admin (TIDAK BOLEH ditimpa oleh skrip auto-sync GPX)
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

-- Keep column additions idempotent if the table pre-existed in an earlier draft.
alter table public.mountain_trail_guides
  add column if not exists mountain_name             text,
  add column if not exists route_name                text,
  add column if not exists gpx_filename              text,
  add column if not exists distance_km               double precision,
  add column if not exists max_elevation_m           integer,
  add column if not exists elevation_gain_m          integer,
  add column if not exists estimated_ascent_minutes  integer,
  add column if not exists estimated_descent_minutes integer,
  add column if not exists waypoint_names            jsonb not null default '[]'::jsonb,
  add column if not exists gpx_synced_at             timestamptz not null default now(),
  add column if not exists trail_status              text not null default 'open',
  add column if not exists trail_status_note         text,
  add column if not exists difficulty_level          text,
  add column if not exists beginner_friendly         boolean,
  add column if not exists htm_estimate              text,
  add column if not exists htm_note                  text,
  add column if not exists booking_type              text,
  add column if not exists booking_url               text,
  add column if not exists booking_label             text,
  add column if not exists guide_policy              text,
  add column if not exists requirements              jsonb not null default '[]'::jsonb,
  add column if not exists water_source_info         text,
  add column if not exists facilities_info           text,
  add column if not exists safety_notes              text,
  add column if not exists verified_at               timestamptz,
  add column if not exists updated_at                timestamptz not null default now();

-- 3. Indexes & updated_at trigger
create index if not exists idx_mountain_trail_guides_mountain_name
  on public.mountain_trail_guides (mountain_name);

create index if not exists idx_mountain_trail_guides_non_open_status
  on public.mountain_trail_guides (trail_status)
  where trail_status <> 'open';

drop trigger if exists trg_mountain_trail_guides_touch_updated on public.mountain_trail_guides;
create trigger trg_mountain_trail_guides_touch_updated
  before update on public.mountain_trail_guides
  for each row
  execute function public.hiqeo_touch_updated_at();

-- 4. Strict Row-Level Security & Least-Privilege Grants
alter table public.mountain_trail_guides enable row level security;

revoke all on table public.mountain_trail_guides from public, anon, authenticated;
grant select on table public.mountain_trail_guides to anon, authenticated;
grant insert, update, delete on table public.mountain_trail_guides to authenticated;
grant all on table public.mountain_trail_guides to service_role;

drop policy if exists mountain_trail_guides_public_select on public.mountain_trail_guides;
create policy mountain_trail_guides_public_select
  on public.mountain_trail_guides
  for select
  to anon, authenticated
  using (true);

drop policy if exists mountain_trail_guides_admin_insert on public.mountain_trail_guides;
create policy mountain_trail_guides_admin_insert
  on public.mountain_trail_guides
  for insert
  to authenticated
  with check ((select public.is_hiqeo_admin()));

drop policy if exists mountain_trail_guides_admin_update on public.mountain_trail_guides;
create policy mountain_trail_guides_admin_update
  on public.mountain_trail_guides
  for update
  to authenticated
  using ((select public.is_hiqeo_admin()))
  with check ((select public.is_hiqeo_admin()));

drop policy if exists mountain_trail_guides_admin_delete on public.mountain_trail_guides;
create policy mountain_trail_guides_admin_delete
  on public.mountain_trail_guides
  for delete
  to authenticated
  using ((select public.is_hiqeo_admin()));

notify pgrst, 'reload schema';
