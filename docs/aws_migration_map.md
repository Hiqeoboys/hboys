# Peta Migrasi Penuh Supabase -> AWS EC2 (`t4g.medium` ARM64)

Dokumen ini memetakan seluruh ketergantungan Supabase hasil audit kode `app/` (Flutter) dan `app/web/` (Next.js) ke arsitektur mandiri di atas satu instance AWS EC2 `t4g.medium` (ARM64, 4 GiB RAM) + Docker Compose + Cloudflare R2.

## 1. Ringkasan Inventaris Supabase Lama

### A. Flutter (`app/lib/`)
| File / Modul | Ketergantungan Supabase Saat Ini | Fitur Terkait |
|---|---|---|
| `core/config/supabase_config.dart` | `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_PUBLISHABLE_KEY`, `oauthRedirect` | Konfigurasi endpoint & OAuth |
| `infrastructure/supabase/supabase_services.dart`, `secure_supabase_storage.dart` | `Supabase.initialize`, PKCE/token storage di `FlutterSecureValueStore`, `_HiqeoSupabaseHttpClient` | Bootstrap klien & refresh token |
| `services/auth_service.dart`, `infrastructure/supabase/supabase_auth_service.dart` | `signInWithIdToken` (Google), `signInWithOAuth` (Apple), `linkIdentity`, `getUserIdentities`, `signOut`, `rpc('delete_my_account')` | Auth Google/Apple, linking, hapus akun |
| `infrastructure/supabase/supabase_identity_repository.dart` | `from('profiles')`, `rpc('check_username_available' / 'is_username_available' / 'register_profile' / 'set_username' / 'update_my_avatar' / 'update_my_full_name' / 'update_my_birth_date' / 'lookup_user')` | Profil, moderasi username, direktori X25519 |
| `infrastructure/supabase/app_presence_service.dart` | `rpc('touch_last_seen')`, `rpc('upsert_my_device_location')` | Heartbeat `last_seen_at` & lokasi pasif SOS 5 km |
| `features/profile/application/profile_privacy_service.dart` | `from('profiles').select/update('stats_visibility')` | Privasi statistik profil |
| `infrastructure/cache/public_profile_cache_service.dart` | `rpc('get_public_profiles')`, fallback `from('profiles')` | Cache profil publik & avatar rim Plus |
| `features/map/data/mountain_trail_guide_repository.dart` | `from('mountain_trail_guides').select()` (delta `updated_at`) | Katalog info gunung & status jalur |
| `features/plus/application/plus_controller.dart` | `rpc('my_subscription_history')` + sinkronisasi profil Plus | Status & riwayat Hiqeo Plus |
| `features/plus/infrastructure/student_verification_service.dart` | `from('student_verifications')`, `storage.from('student-verifications')`, `functions.invoke('verify-academic-email')` | Verifikasi email akademik OTP & upload KTM |
| `features/plus/infrastructure/supabase_cloud_backup_service.dart` | `from('cloud_session_backups')` select/upsert | Cadangan cloud sesi gzip Plus |
| `features/tracking/application/hike_sync_outbox_worker.dart` | `from('hike_sessions')` select/upsert | Sinkronisasi riwayat pendakian & jogging |
| `features/social/presentation/social_leaderboard_tab.dart` | `rpc('leaderboard_rankings')` | Leaderboard tahunan/bulanan (Mountains, Distance, Elevation) |
| `features/social/data/community_service.dart`, `community_chat_page.dart` | `rpc('list_communities_with_meta' / 'record_community_first_entry' / 'get_community_messages' / 'list_community_members' / 'soft_delete_community_message' / 'delete_community')`, `from('communities' / 'community_members' / 'community_messages')`, `channel('hiqeo_community_msg_*')` Realtime | Komunitas, chat, reply, `@mention`, soft-delete |
| `features/social/data/social_unread_store.dart` | `rpc('social_latest_messages')`, `rpc('mark_room_read')`, `from('community_room_visits')` | Preview pesan terakhir & kursor baca |
| `features/social/data/chat_mute_service.dart` | `rpc('my_chat_mutes')`, `rpc('set_room_mute')`, `from('chat_notification_mutes')` | Mute notifikasi komunitas |
| `features/social/data/friends_service.dart` | `from('friendships')`, `rpc('search_users_by_username' / 'get_climber_public_profile' / 'user_public_profile')`, `channel('hiqeo_friendships_*')` Realtime | Pertemanan, pencarian user, profil pendaki lain |
| `features/social/data/moderation_service.dart` | `from('moderation_reports').insert()` | Pelaporan pesan/komunitas/akun |
| `features/notifications/data/user_notifications_service.dart` | `from('user_notifications')`, `rpc('mark_all_notifications_read')`, `channel('hiqeo_user_notifications_*')` Realtime | Inbox notifikasi Beranda (tanpa `@mention`) |
| `features/safety/application/emergency_contact_sync_service.dart` | `from('emergency_contacts')`, `channel('hiqeo_emergency_contacts_*')` Realtime | Kontak darurat HP & persetujuan akun Hiqeo |
| `features/safety/application/sos_action_service.dart`, `sos_offline_queue_service.dart` | `from('sos_events').upsert/update`, `functions.invoke('send-push-notif')`, `functions.invoke('send-sos-whatsapp')` | SOS Hybrid 5 km, FCM darurat, & WhatsApp |
| `infrastructure/notifications/push_notification_service.dart` | `from('profiles').update({fcm_token})`, `from('user_fcm_tokens').upsert/delete` | Registrasi token FCM perangkat |
| `infrastructure/storage/r2_media_service.dart`, `r2_uploader.dart`, `infrastructure/cache/hiqeo_media_cache_service.dart` | `functions.invoke('r2-presign')` (`put`, `get-url`, `proxy`) | Upload/proxy media avatar & komunitas ke R2 |

### B. Web (`app/web/src/`)
| File / Modul | Ketergantungan Supabase Saat Ini | Fitur Terkait |
|---|---|---|
| `middleware.ts`, `lib/supabase/client.ts`, `server.ts` | `@supabase/ssr` cookie session & `auth.getUser()` | Sesi cookie web & guard `/admin/*` |
| `components/AuthProvider.tsx`, `AuthModal.tsx`, `app/auth/callback/route.ts` | `signInWithOAuth`, `exchangeCodeForSession`, `from('profiles')` | Login Google/Apple web & status Hiqeo Plus |
| `lib/mountains-public.ts` | `from('mountain_trail_guides')` | Katalog gunung & rute offline publik (`/`, `/peta-offline`) |
| `lib/admin/auth.ts`, `components/admin/AdminLoginForm.tsx` | `signInWithPassword`, `signInWithOAuth`, `from('profiles')` cek `role`, `from('admin_audit_logs')` | Autentikasi Admin/Moderator & log audit |
| `app/admin/(dashboard)/page.tsx` | `user_reports`, `student_verifications`, `sos_events`, `sos_alerts`, `profiles` | KPI operasional & 5 event terbaru |
| `app/admin/(dashboard)/reports/page.tsx`, `actions.ts` | `user_reports`, `moderation_reports`, `admin_audit_logs` | Moderasi laporan user |
| `app/admin/(dashboard)/verifications/page.tsx`, `api/admin/verifications/[id]/document/route.ts`, `actions.ts` | `student_verifications`, `storage.from('student-verifications').createSignedUrl/remove` | Review KTM & purge dokumen |
| `app/admin/(dashboard)/mountains/page.tsx`, `actions.ts` | `mountain_trail_guides`, `admin_audit_logs` | Kurasi status jalur, HTM, & perizinan |
| `app/admin/(dashboard)/sos/page.tsx` | `sos_alerts` view | Audit log aktivasi SOS |
| `app/admin/(dashboard)/audit/page.tsx` | `admin_audit_logs` | Riwayat tindakan admin |
| `app/api/admin/webhooks/supabase/route.ts` | Webhook HMAC `sos_events` / `user_reports` | Dipindah ke worker/API internal langsung |

---

## 2. Pemetaan Endpoint Backend Fastify (`backend/src/`)

Semua endpoint berada di bawah prefix `/v1` (kecuali `/health`). Otorisasi menggunakan JWT HS256 milik Hiqeo (`Authorization: Bearer <accessToken>`), menggantikan RLS Supabase dengan middleware `requireAuth`, `requireHiqeoPlus`, dan `requireAdmin`.

| Domain | Endpoint / Kanal Baru | Pengganti Supabase | Cache / Worker / Aturan |
|---|---|---|---|
| **Health** | `GET /health` | — | Cek koneksi PostgreSQL (`SELECT 1`) + Redis (`PING`) |
| **Auth** | `POST /v1/auth/google`, `POST /v1/auth/apple`, `POST /v1/auth/oauth/exchange`, `POST /v1/auth/password` (admin web), `POST /v1/auth/refresh`, `POST /v1/auth/logout`, `GET /v1/auth/identities`, `POST /v1/auth/link`, `DELETE /v1/auth/account` | Supabase GoTrue OAuth, `signInWithIdToken`, `refreshSession`, `delete_my_account` | Verifikasi ID Token Google (`google-auth-library`) & Apple (`jose` JWKS); Access Token 15m + Refresh Token 30d rotasi di `auth_refresh_tokens` |
| **Profil & Username** | `GET /v1/profiles/me`, `PATCH /v1/profiles/me`, `GET /v1/profiles/username-availability`, `POST /v1/profiles/register`, `POST /v1/profiles/username`, `POST /v1/profiles/lookup`, `POST /v1/profiles/batch`, `GET /v1/profiles/search`, `GET /v1/profiles/:userId` | `profiles`, `blocked_terms`, `register_profile`, `set_username`, `check_username_available`, `lookup_user`, `get_public_profiles`, `search_users_by_username`, `get_climber_public_profile` | Moderasi `blocked_terms` + jeda 7 hari di DB/API; privasi `stats_visibility` (`everyone`/`friends`/`none`) |
| **Presence & FCM** | `POST /v1/presence/heartbeat`, `PUT /v1/presence/device-location`, `POST /v1/notifications/fcm-token`, `DELETE /v1/notifications/fcm-token` | `touch_last_seen`, `upsert_my_device_location`, `user_fcm_tokens` | Menyimpan `PostGIS` point `ST_SetSRID(ST_MakePoint(lon, lat), 4326)::geography` |
| **Katalog & Cuaca** | `GET /v1/catalog/mountains`, `GET /v1/catalog/mountains/:trailId`, `GET /v1/catalog/tourism`, `GET /v1/weather/route` | `mountain_trail_guides` + Open-Meteo proxy/cache | Cache Redis TTL 60–300 detik (<5 ms untuk 1.000 user serentak) |
| **Hiqeo Plus & Verifikasi** | `GET /v1/plus/config`, `GET /v1/plus/subscription-history`, `GET /v1/plus/student-verification`, `POST /v1/plus/student-verification/otp/request`, `POST /v1/plus/student-verification/otp/confirm`, `POST /v1/plus/student-verification/ktm-upload-url`, `POST /v1/plus/student-verification/manual` | `my_subscription_history`, `verify-academic-email`, `student_verifications` + bucket `student-verifications` | Tier: `free`, `starter`, `student`, `student_alam`, `alam_monthly`, `annual`, `ultima`; dokumen KTM disimpan di prefix privat R2 & dihapus setelah review |
| **Cloud Backup** | `GET /v1/backups/sessions`, `PUT /v1/backups/sessions/:sessionId` | `cloud_session_backups` | Khusus Plus aktif; bundel gzip max 64 KB |
| **Pendakian & Leaderboard** | `GET /v1/hikes`, `POST /v1/hikes/sync`, `GET /v1/leaderboard` | `hike_sessions`, `guard_hike_sessions_integrity`, `leaderboard_rankings` | Semua pendakian disimpan; masuk Leaderboard hanya jika status Plus aktif (`student`/`student_alam`/`annual`/`ultima`) DAN lolos `clamp(trailDistance * 0.12, 150, 1000)` start + `clamp(trailDistance * 0.08, 100, 350)` summit + 40% jarak rute; leaderboard di-cache Redis 60 detik |
| **Komunitas & Chat** | `GET /v1/communities`, `POST /v1/communities`, `PATCH /v1/communities/:id`, `DELETE /v1/communities/:id`, `POST /v1/communities/:id/join`, `POST /v1/communities/:id/leave`, `GET /v1/communities/:id/members`, `POST /v1/communities/:id/first-entry`, `GET /v1/communities/:id/messages`, `POST /v1/communities/:id/messages`, `DELETE /v1/communities/messages/:messageId`, `GET /v1/communities/latest-unread`, `POST /v1/communities/:id/read`, `GET /v1/mutes`, `PUT /v1/mutes` | `communities`, `community_members`, `community_messages`, `community_room_visits`, `chat_notification_mutes`, `social_latest_messages` | Kirim pesan & buat komunitas cek tier sosial Plus; `@mention` memicu FCM push via Redis queue TANPA masuk ke `user_notifications`; WebSocket `/v1/ws` menyiarkan event realtime room komunitas |
| **Pertemanan & Moderasi** | `GET /v1/friends`, `POST /v1/friends/request`, `POST /v1/friends/:id/respond`, `DELETE /v1/friends/:id`, `POST /v1/reports` | `friendships`, `moderation_reports`, `user_reports` | Permintaan pertemanan butuh Plus & kirim notifikasi inbox + FCM via Redis queue; WebSocket `/v1/ws` push event user |
| **Notifikasi In-App** | `GET /v1/notifications`, `POST /v1/notifications/:id/read`, `POST /v1/notifications/read-all` | `user_notifications`, `mark_all_notifications_read` | Tidak pernah menyimpan `community_mention` / `community_chat` di inbox |
| **Kontak Darurat & SOS 5 km** | `GET /v1/safety/contacts`, `POST /v1/safety/contacts`, `POST /v1/safety/contacts/:id/respond`, `DELETE /v1/safety/contacts/:id`, `POST /v1/sos/activate`, `POST /v1/sos/:id/cancel` | `emergency_contacts`, `sos_events`, `find_nearby_sos_recipients`, `send-push-notif`, `send-sos-whatsapp` | Validasi PostGIS `ST_DWithin(geog, ..., 5000.0)` ketat maks **5 km** (akurasi <=1500m, umur lokasi <=2 jam), antrekan dispatch FCM & WhatsApp ke Redis worker (`worker`) |
| **Media Cloudflare R2** | `POST /v1/media/presign`, `POST /v1/media/get-url`, `POST /v1/media/proxy` | Edge Function `r2-presign` | `@aws-sdk/client-s3` + `r2_upload_events` kuota 30/jam & 150MB/hari |
| **Sosial "Jejak"** | `POST /v1/jejak/upload-url`, `POST /v1/jejak/posts`, `GET /v1/jejak/feed`, `POST /v1/jejak/posts/:id/like`, `DELETE /v1/jejak/posts/:id/like`, `GET /v1/jejak/posts/:id/comments`, `POST /v1/jejak/posts/:id/comments`, `POST /v1/jejak/posts/:id/report`, `DELETE /v1/jejak/posts/:id` | Fitur Baru (menggantikan konsep upload media sosial terpusat) | Upload hanya Plus aktif; caption <=300 kata; ranking pintar (time decay + engagement velocity + afinitas teman/komunitas + diversitas author + filter laporan user) + cursor pagination + cache Redis |
| **Admin Web** | `GET /v1/admin/overview`, `GET /v1/admin/reports`, `PATCH /v1/admin/reports/:id`, `GET /v1/admin/verifications`, `GET /v1/admin/verifications/:id/document`, `POST /v1/admin/verifications/:id/review`, `GET /v1/admin/mountains`, `PATCH /v1/admin/mountains/:trailId`, `GET /v1/admin/sos`, `GET /v1/admin/audit` | Query langsung Next.js -> Supabase + Storage bucket | Role `admin` / `moderator` wajib; `admin_audit_logs` tercatat setiap mutasi |
| **Realtime WebSocket** | `WS /v1/ws?token=...` (atau header `Authorization`) | Supabase Realtime `postgres_changes` | Pub/sub Redis ringan untuk room komunitas (`community:<id>`) dan user inbox/friends/contacts (`user:<id>`) |

---

## 3. Strategi Penggantian Realtime & Worker pada Mesin Tunggal (4 GiB RAM)

1. **Realtime Tanpa Supabase Realtime Server:** Fastify WebSocket (`@fastify/websocket`) dengan `ioredis` pub/sub ringan per `room` komunitas aktif dan per `userId`, jauh lebih hemat memori daripada Elixir/Phoenix Realtime.
2. **Background Worker Terpisah (`worker`, limit 400 MB):** Mengonsumsi Redis Queue (`BRPOP` / `RPOP` batch):
   - Dispatch FCM HTTP v1 (SOS 5 km, SOS emergency contacts, `@mention` komunitas, topic chat komunitas, friend request, emergency contact request).
   - Dispatch WhatsApp SOS Cloud API (idempoten).
   - Notifikasi Discord/Telegram moderasi laporan & SOS kritis.
   - Pemrosesan metadata/verifikasi GPX & cleanup cron (OTP expired, refresh tokens expired, data retention).
3. **Zero-Downtime Cutover:** Skrip `backend/scripts/migrate_from_supabase.sh` melakukan `pg_dump` dari Postgres Supabase (termasuk memigrasikan `auth.users` & `auth.identities` ke `public.profiles` + `public.auth_identities`) dan verifikasi baris per tabel sebelum DNS API diarahkan ke EC2.
