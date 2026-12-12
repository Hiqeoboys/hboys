-- Hiqeo Migration 0021 (PostgreSQL 16 Self-Hosted AWS EC2, Idempotent)
-- 1. Indeks parsial leaderboard menyertakan source = 'hiqeo' agar predicate query cocok langsung
-- 2. Indeks komposit (user_id, created_at desc) untuk pembatasan sinkronisasi 24 jam
-- 3. Dukungan kategori elevasi pada fungsi leaderboard_rankings bila masih dipanggil

create index if not exists idx_hike_sessions_user_created
  on public.hike_sessions (user_id, created_at desc);

drop index if exists public.idx_hike_sessions_leaderboard_eligible_period;
create index if not exists idx_hike_sessions_leaderboard_eligible_period
  on public.hike_sessions (ended_at desc, user_id)
  where source = 'hiqeo'
    and activity_type = 'hiking'
    and reached_summit = true
    and leaderboard_eligible = true;
