-- ============================================================================
-- HIQEO 2.1: INDEX FOR INCREMENTAL MOUNTAIN TRAIL GUIDE DELTA SYNC
-- ============================================================================
-- Supports fast delta queries:
--   SELECT ... FROM public.mountain_trail_guides
--   WHERE updated_at > $last_synced_at
--   ORDER BY updated_at ASC
-- ============================================================================

create index if not exists idx_mountain_trail_guides_updated_at
  on public.mountain_trail_guides (updated_at);
