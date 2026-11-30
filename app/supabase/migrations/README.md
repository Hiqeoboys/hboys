# Migrasi Supabase Dipindahkan ke Root Monorepo

Folder `app/supabase/migrations/` ini **tidak lagi aktif**.

Seluruh migrasi database dan Edge Functions menggunakan **satu sumber kebenaran tunggal (Single Source of Truth)** di root repositori:

- Migrasi SQL: [`../../supabase/migrations/`](../../../supabase/migrations/)
- Seed data: [`../../supabase/seeds/`](../../../supabase/seeds/)
- Edge Functions: [`../../supabase/functions/`](../../../supabase/functions/)
- Skrip utilitas dev: [`../../scripts/dev/`](../../../scripts/dev/)

> **Peringatan:** Jangan menambahkan file `.sql` baru di folder ini agar tidak terjadi *migration split-brain* dengan `npx supabase db push` dari root repo.
