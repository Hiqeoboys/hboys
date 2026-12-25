-- ============================================================================
-- Migration 0027: visibilitas Jejak per akun, sembunyikan komentar, dan blokir pengguna
-- Pasang SEBELUM kode backend yang memakainya: GET /v1/profiles/me membaca jejak_visibility.
-- Aman dijalankan ulang, dan kode backend lama tetap berjalan sesudahnya.
-- ============================================================================

-- 1. Visibilitas Jejak per akun, terpisah dari stats_visibility
alter table public.profiles
  add column if not exists jejak_visibility text not null default 'everyone'
  check (jejak_visibility in ('everyone', 'friends', 'none'));

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'hiqeo_admin_panel') then
    grant select (jejak_visibility) on public.profiles to hiqeo_admin_panel;
  end if;
end
$$;

-- 2. Pemilik Jejak bisa menyembunyikan komentar. comments_count hanya menghitung yang tampil.
alter table public.jejak_post_comments
  add column if not exists hidden_at timestamptz;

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

-- 3. Blokir pengguna
create table if not exists public.user_blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint user_blocks_no_self check (blocker_id <> blocked_id)
);

create index if not exists idx_user_blocks_blocked
  on public.user_blocks (blocked_id, blocker_id);
