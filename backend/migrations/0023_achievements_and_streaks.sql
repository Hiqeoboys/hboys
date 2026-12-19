-- Hiqeo Migration 0023 (PostgreSQL 16 Self-Hosted AWS EC2, Idempotent)
-- Dual-Layer Streak Summaries & 25 Achievement Badges (offline-first sync)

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
