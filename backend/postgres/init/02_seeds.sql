-- Auto-combined Hiqeo Seed Data (Blocked Terms + 36 GPX Trails + Tourism Spots)

-- ============================================================================
-- Migrasi 002: Seed Awal Tabel `public.blocked_terms`
-- Proyek: Hiqeo (Supabase Postgres)
--
-- Jalankan SETELAH `001_username_moderation.sql`.
-- Seluruh entri dinormalisasi otomatis lewat `public.normalize_username(...)`
-- sehingga konsisten dengan pengecekan leetspeak, pemisah, dan huruf ganda.
--
-- Mode pencocokan:
-- - 'exact'     : mencegah salah blokir nama wajar untuk kata pendek/cadangan.
-- - 'substring' : memblokir kata kasar/SARA/pornografi/kekerasan yang disisipkan
--                 di dalam username (mis. `a.n.j.1.n.g`, `user_b0k3p`).
-- ============================================================================

insert into public.blocked_terms (term, category, match_mode)
select public.normalize_username(v.raw_term), v.category, v.match_mode
from (
  values
    -- 1. Kata cadangan sistem & instansi resmi (exact)
    ('admin', 'reserved', 'exact'),
    ('administrator', 'reserved', 'exact'),
    ('hiqeo', 'reserved', 'substring'),
    ('timhiqeo', 'reserved', 'substring'),
    ('support', 'reserved', 'exact'),
    ('bantuan', 'reserved', 'exact'),
    ('layanan', 'reserved', 'exact'),
    ('moderator', 'reserved', 'exact'),
    ('mod', 'reserved', 'exact'),
    ('official', 'reserved', 'exact'),
    ('resmi', 'reserved', 'exact'),
    ('staff', 'reserved', 'exact'),
    ('system', 'reserved', 'exact'),
    ('sistem', 'reserved', 'exact'),
    ('root', 'reserved', 'exact'),
    ('help', 'reserved', 'exact'),
    ('security', 'reserved', 'exact'),
    ('keamanan', 'reserved', 'exact'),
    ('info', 'reserved', 'exact'),
    ('api', 'reserved', 'exact'),
    ('bot', 'reserved', 'exact'),
    ('owner', 'reserved', 'exact'),
    ('founder', 'reserved', 'exact'),
    ('null', 'reserved', 'exact'),
    ('undefined', 'reserved', 'exact'),
    ('test', 'reserved', 'exact'),
    ('basarnas', 'reserved', 'exact'),
    ('sar', 'reserved', 'exact'),
    ('polisi', 'reserved', 'exact'),
    ('darurat', 'reserved', 'exact'),
    ('sos', 'reserved', 'exact'),

    -- 2. Kata kasar Bahasa Indonesia
    ('anjing', 'profanity_id', 'substring'),
    ('anjir', 'profanity_id', 'exact'),
    ('bangsat', 'profanity_id', 'substring'),
    ('bajingan', 'profanity_id', 'substring'),
    ('brengsek', 'profanity_id', 'substring'),
    ('kontol', 'profanity_id', 'substring'),
    ('memek', 'profanity_id', 'substring'),
    ('pepek', 'profanity_id', 'substring'),
    ('ngentot', 'profanity_id', 'substring'),
    ('entot', 'profanity_id', 'substring'),
    ('jembut', 'profanity_id', 'substring'),
    ('perek', 'profanity_id', 'exact'),
    ('lonte', 'profanity_id', 'substring'),
    ('pelacur', 'profanity_id', 'substring'),
    ('jablay', 'profanity_id', 'substring'),
    ('pecun', 'profanity_id', 'substring'),
    ('bencong', 'profanity_id', 'substring'),
    ('banci', 'profanity_id', 'exact'),
    ('goblok', 'profanity_id', 'substring'),
    ('tolol', 'profanity_id', 'substring'),
    ('bego', 'profanity_id', 'exact'),
    ('idiot', 'profanity_id', 'substring'),
    ('keparat', 'profanity_id', 'substring'),
    ('biadab', 'profanity_id', 'substring'),
    ('laknat', 'profanity_id', 'substring'),
    ('pantek', 'profanity_id', 'substring'),
    ('puki', 'profanity_id', 'substring'),
    ('pukimak', 'profanity_id', 'substring'),
    ('kimak', 'profanity_id', 'substring'),
    ('tai', 'profanity_id', 'exact'),
    ('taik', 'profanity_id', 'exact'),
    ('berak', 'profanity_id', 'exact'),
    ('sialan', 'profanity_id', 'substring'),
    ('setan', 'profanity_id', 'exact'),
    ('iblis', 'profanity_id', 'exact'),

    -- 3. Kata kasar bahasa daerah Indonesia (Jawa, Sunda, Batak, Makassar, dll.)
    ('jancok', 'profanity_regional', 'substring'),
    ('jancuk', 'profanity_regional', 'substring'),
    ('dancok', 'profanity_regional', 'substring'),
    ('dancuk', 'profanity_regional', 'substring'),
    ('cukimai', 'profanity_regional', 'substring'),
    ('asu', 'profanity_regional', 'exact'),
    ('matamu', 'profanity_regional', 'substring'),
    ('ndasmu', 'profanity_regional', 'substring'),
    ('gathel', 'profanity_regional', 'substring'),
    ('gatel', 'profanity_regional', 'exact'),
    ('tempik', 'profanity_regional', 'substring'),
    ('itil', 'profanity_regional', 'exact'),
    ('turuk', 'profanity_regional', 'substring'),
    ('peju', 'profanity_regional', 'substring'),
    ('silit', 'profanity_regional', 'substring'),
    ('anying', 'profanity_regional', 'substring'),
    ('goblog', 'profanity_regional', 'substring'),
    ('bagong', 'profanity_regional', 'exact'),
    ('jurig', 'profanity_regional', 'exact'),
    ('kehed', 'profanity_regional', 'substring'),
    ('belegug', 'profanity_regional', 'substring'),
    ('sundala', 'profanity_regional', 'substring'),
    ('telaso', 'profanity_regional', 'substring'),
    ('laso', 'profanity_regional', 'exact'),
    ('bujanginam', 'profanity_regional', 'substring'),
    ('cibai', 'profanity_regional', 'substring'),
    ('lanjiao', 'profanity_regional', 'substring'),
    ('kanina', 'profanity_regional', 'substring'),

    -- 4. Kata kasar Bahasa Inggris
    ('fuck', 'profanity_en', 'substring'),
    ('fucker', 'profanity_en', 'substring'),
    ('motherfucker', 'profanity_en', 'substring'),
    ('shit', 'profanity_en', 'substring'),
    ('bullshit', 'profanity_en', 'substring'),
    ('bitch', 'profanity_en', 'substring'),
    ('bastard', 'profanity_en', 'substring'),
    ('asshole', 'profanity_en', 'substring'),
    ('dumbass', 'profanity_en', 'substring'),
    ('dick', 'profanity_en', 'exact'),
    ('dickhead', 'profanity_en', 'substring'),
    ('cock', 'profanity_en', 'exact'),
    ('cunt', 'profanity_en', 'substring'),
    ('pussy', 'profanity_en', 'substring'),
    ('whore', 'profanity_en', 'substring'),
    ('slut', 'profanity_en', 'substring'),
    ('wanker', 'profanity_en', 'substring'),
    ('prick', 'profanity_en', 'exact'),
    ('twat', 'profanity_en', 'substring'),
    ('retard', 'profanity_en', 'substring'),

    -- 5. Pornografi & konten seksual eksplisit
    ('bokep', 'pornography', 'substring'),
    ('porno', 'pornography', 'substring'),
    ('porn', 'pornography', 'substring'),
    ('jav', 'pornography', 'exact'),
    ('hentai', 'pornography', 'substring'),
    ('colmek', 'pornography', 'substring'),
    ('coli', 'pornography', 'exact'),
    ('onani', 'pornography', 'substring'),
    ('masturbasi', 'pornography', 'substring'),
    ('mesum', 'pornography', 'substring'),
    ('cabul', 'pornography', 'substring'),
    ('sange', 'pornography', 'substring'),
    ('horny', 'pornography', 'substring'),
    ('bugil', 'pornography', 'substring'),
    ('telanjang', 'pornography', 'substring'),
    ('tetek', 'pornography', 'substring'),
    ('toket', 'pornography', 'substring'),
    ('pentil', 'pornography', 'substring'),
    ('seks', 'pornography', 'exact'),
    ('sex', 'pornography', 'exact'),
    ('xxx', 'pornography', 'exact'),
    ('nsfw', 'pornography', 'exact'),
    ('blowjob', 'pornography', 'substring'),
    ('handjob', 'pornography', 'substring'),
    ('milf', 'pornography', 'exact'),
    ('bdsm', 'pornography', 'exact'),
    ('pedofil', 'pornography', 'substring'),
    ('pedophile', 'pornography', 'substring'),
    ('incest', 'pornography', 'substring'),

    -- 6. Ujaran kebencian, SARA, & hinaan (Indonesia, Inggris, transliterasi Arab umum)
    ('nigger', 'sara_hate', 'substring'),
    ('nigga', 'sara_hate', 'substring'),
    ('faggot', 'sara_hate', 'substring'),
    ('chink', 'sara_hate', 'substring'),
    ('kike', 'sara_hate', 'substring'),
    ('nazi', 'sara_hate', 'substring'),
    ('hitler', 'sara_hate', 'substring'),
    ('kkk', 'sara_hate', 'exact'),
    ('kafir', 'sara_hate', 'exact'),
    ('murtad', 'sara_hate', 'exact'),
    ('kadrun', 'sara_hate', 'substring'),
    ('cebong', 'sara_hate', 'exact'),
    ('kampret', 'sara_hate', 'exact'),
    ('pribumi', 'sara_hate', 'exact'),
    ('aseng', 'sara_hate', 'exact'),
    ('cina', 'sara_hate', 'exact'),
    ('yahudi', 'sara_hate', 'exact'),
    ('sharmouta', 'sara_hate', 'substring'),
    ('sharmuta', 'sara_hate', 'substring'),
    ('khara', 'sara_hate', 'exact'),
    ('kussomak', 'sara_hate', 'substring'),
    ('kosomak', 'sara_hate', 'substring'),
    ('kalb', 'sara_hate', 'exact'),
    ('ibnalkalb', 'sara_hate', 'substring'),
    ('himar', 'sara_hate', 'exact'),
    ('manyak', 'sara_hate', 'substring'),

    -- 7. Kekerasan ekstrem, terorisme, & bunuh diri
    ('teroris', 'violence', 'substring'),
    ('terrorist', 'violence', 'substring'),
    ('isis', 'violence', 'exact'),
    ('jihadis', 'violence', 'substring'),
    ('bunuhdiri', 'violence', 'substring'),
    ('suicide', 'violence', 'substring'),
    ('pembunuh', 'violence', 'substring'),
    ('perkosa', 'violence', 'substring'),
    ('rapist', 'violence', 'substring'),
    ('genocide', 'violence', 'substring'),
    ('genosida', 'violence', 'substring'),
    ('bom', 'violence', 'exact')
) as v(raw_term, category, match_mode)
on conflict (term) do nothing;

-- ============================================================================
-- AUTO-GENERATED BY `dart run tool/sync_gpx_trails.dart --sql`
-- Non-destructive upsert: HANYA memperbarui kolom otomatis dari GPX.
-- Kolom kurasi admin (status, HTM, syarat, fasilitas, dll.) TIDAK tersentuh.
-- Total jalur GPX: 36
-- ============================================================================

begin;

insert into public.mountain_trail_guides (
  trail_id,
  mountain_name,
  route_name,
  gpx_filename,
  distance_km,
  max_elevation_m,
  elevation_gain_m,
  estimated_ascent_minutes,
  estimated_descent_minutes,
  waypoint_names,
  gpx_synced_at
)
values
  ('agung_besakih', 'Gunung Agung', 'Via Besakih', 'AGUNG VIA BESAKIH.gpx', 6.12, 3142, 1866, 260, 169, '["Pos 1","Pos 2","Pos 3","Pos 4","Puncak Bayangan","Puncak Sejati"]'::jsonb, now()),
  ('argopuro_baderan_bermi', 'Gunung Argopuro', 'Via Baderan - Bermi', 'ARGOPURO VIA BADERAN - BERMI.gpx', 41.45, 3088, 2809, 778, 506, '["Pos 1","Pos 2","Sabana Kecil","Sabana Besar","Camp Cikasur","Camp Cisentor","Rawa Embik","Puncak Rengganis","Sabana Lonceng","Puncak Argopuro","Danau Taman Hidup","Pos Tugu"]'::jsonb, now()),
  ('arjuno_sumber_brantas', 'Gunung Arjuno', 'Via Sumber Brantas', 'ARJUNO VIA SUMBER BRANTAS.gpx', 7.52, 3339, 1460, 236, 153, '["Pos 1","Pos 2","Pos 3","Lembah Lengkean","Lapangan Kotak","Puncak Arjuno"]'::jsonb, now()),
  ('batur_toya_bungkah', 'Gunung Batur', 'Via Toya Bungkah', 'BATUR VIA TOYA BUNGKAH.gpx', 2.93, 1682, 515, 87, 57, '["Puncak Batur"]'::jsonb, now()),
  ('binaiya_piliana', 'Gunung Binaiya', 'Via Piliana', 'BINAIYA VIA PILIANA.gpx', 18.05, 3030, 3281, 545, 354, '["Pos 1","Pos 2","Pos 3","Pos 4","Puncak Bintang","Pos 5","Pos 6","Puncak Binaiya","Puncak Siale"]'::jsonb, now()),
  ('bukit_raya_rantau_malam', 'Gunung Bukit Raya', 'Via Rantau Malam', 'BUKIT RAYA VIA RANTAU MALAM.gpx', 31.89, 2301, 2462, 629, 409, '["Korong HP","Sungai Menyanoi","Sungai Mangan","Hulu Rabang","Hulu Jelundung","Linang","Puncak Kakam"]'::jsonb, now()),
  ('bukittunggul_pasir_angling', 'Gunung Bukittunggul', 'Via Pasir Angling', 'BUKITTUNGGUL VIA PASIR ANGLING.gpx', 2.87, 2209, 775, 112, 73, '["Puncak Bukittunggul"]'::jsonb, now()),
  ('burangrang_legok_haji', 'Gunung Burangrang', 'Via Legok Haji', 'BURANGRANG VIA LEGOK HAJI.gpx', 2.22, 2064, 795, 106, 69, '["Pos 1","Pos 2","Pos 3","Pos 4","Puncak Burangrang"]'::jsonb, now()),
  ('cikuray_pamancar', 'Gunung Cikuray', 'Via Pamancar', 'CIKURAY VIA PAMANCAR.gpx', 3.61, 2821, 1304, 174, 113, '["Pos 2","Pos 3","Pos 4","Pos 5","Pos 6","Pos 7","Puncak Cikuray"]'::jsonb, now()),
  ('ciremai_apuy', 'Gunung Ciremai', 'Via Apuy', 'CIREMAI VIA APUY.gpx', 5.58, 3078, 1592, 226, 147, '["Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Pos 6","Puncak Ciremai"]'::jsonb, now()),
  ('gede_putri', 'Gunung Gede', 'Via Putri', 'GEDE VIA PUTRI.gpx', 7.05, 2958, 1447, 229, 149, '["Pos 1","Pos 2","Pos 3","Pos Bayangan","Pos 4","Puncak Gede"]'::jsonb, now()),
  ('kerinci_kersik_tuo', 'Gunung Kerinci', 'Via Kersik Tuo', 'KERINCI VIA KERSIK TUO.gpx', 7.17, 3805, 2060, 292, 190, '["Pos 1","Pos 2","Pos 3","Shelter 1","Shelter 2","Shelter 3","Puncak Kerinci"]'::jsonb, now()),
  ('latimojong_karangan', 'Gunung Latimojong', 'Via Karangan', 'LATIMOJONG VIA KARANGAN.gpx', 7.95, 3476, 2111, 306, 199, '["Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Pos 6","Pos 7","Puncak Buntu Rante Mario"]'::jsonb, now()),
  ('lawu_candi_cetho', 'Gunung Lawu', 'Via Candi Cetho', 'LAWU VIA CANDI CETHO.gpx', 8.42, 3265, 1800, 281, 183, '["Ojek","Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Gupakan Menjangan","Pasar Dieng","Argo Dalem","Puncak Lawu"]'::jsonb, now()),
  ('lawu_cemoro_sewu', 'Gunung Lawu', 'Via Cemoro Sewu', 'LAWU VIA CEMORO SEWU.gpx', 5.29, 3265, 1341, 198, 129, '["Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Puncak Lawu"]'::jsonb, now()),
  ('leuser_kedah', 'Gunung Leuser', 'Via Kedah', 'LEUSER VIA KEDAH.gpx', 40.97, 3466, 3435, 835, 543, '["Pos Pantau Pendakian Gunung Leuser","Simpang Air","Bivak 1 Panorama","Camp Pemandian Burung","Gunung Puncak Angkasan","Kakuyung","Bur Pangwa","Camp Sungai ALas","Camp Tronton","Camp Empat Sekawan","Camp Koba","Camp Telaga Khansa","Bivak Kaleng","Bivak Batu","Simpang Tanpa Nama","Puncak Bayangan Tanpa Nama","Puncak Tanpa Nama"]'::jsonb, now()),
  ('liman_pulosari', 'Gunung Liman', 'Via Pulosari', 'LIMAN VIA PULOSARI.gpx', 8.60, 2552, 1304, 234, 152, '["Pos 1","Pos 2","Pos 3","Pos 4","Puncak Batas","Puncak Ngliman","Puncak Trogati"]'::jsonb, now()),
  ('manglayang_baru_beureum', 'Gunung Manglayang', 'Via Baru Beureum', 'MANGLAYANG VIA BARU BEUREUM.gpx', 1.87, 1827, 659, 88, 57, '["Pos 1","Pos 2","Pos 3","Pos 4","Puncak Bayangan","Puncak Manglayang"]'::jsonb, now()),
  ('manglayang_batu_kuda', 'Gunung Manglayang', 'Via Batu Kuda', 'MANGLAYANG VIA BATU KUDA.gpx', 2.08, 1827, 717, 97, 63, '["Puncak Manglayang"]'::jsonb, now()),
  ('merbabu_selo', 'Gunung Merbabu', 'Via Selo', 'MERBABU VIA SELO.gpx', 5.28, 3142, 1295, 193, 125, '["Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Puncak Kenteng Songo"]'::jsonb, now()),
  ('merbabu_suwanting', 'Gunung Merbabu', 'Via Suwanting', 'MERBABU VIA SUWANTING.gpx', 5.04, 3142, 1644, 225, 146, '["Pos 1","Pos 2","Pos Mata Air","Pos 3","Puncak Triangulasi"]'::jsonb, now()),
  ('merbabu_thekelan', 'Gunung Merbabu', 'Via Thekelan', 'MERBABU VIA THEKELAN.gpx', 6.35, 3142, 1533, 229, 149, '["Pos 1","Pos 2","Pos 3","Pos 4","Puncak Pemancar","Puncak Syarif","Puncak Kenteng Songo"]'::jsonb, now()),
  ('pangrango_cibodas', 'Gunung Pangrango', 'Via Cibodas', 'PANGRANGO VIA CIBODAS.gpx', 9.06, 3020, 1688, 278, 181, '["Telaga Biru","Rawa Gayonggong","Panyangcangan","Rawa Denok","Rawa Denok 2","Batu Kukus","Batu Kukus 2","Batu Kukus 3","Air Panas","Kandang Batu","Kandang Badak","Puncak Pangrango"]'::jsonb, now()),
  ('prau_patak_banteng', 'Gunung Prau', 'Via Patak Banteng', 'PRAU VIA PATAK BANTENG.gpx', 3.41, 2600, 601, 101, 66, '["Pos 1","Pos 2","Pos 3","Puncak Prau"]'::jsonb, now()),
  ('puntang_sangar', 'Gunung Puntang', 'Via Sangar', 'PUNTANG VIA SANGAR.gpx', 4.59, 2222, 984, 153, 99, '["Pos 1","Pos 2","Pos 3","Puncak Sangar","Batu Susun","Puncak Pasirkuda","Puncak Reregan","Puncak Pedang","Puncak Mega"]'::jsonb, now()),
  ('raung_kalibaru', 'Gunung Raung', 'Via Kalibaru', 'RAUNG VIA KALIBARU.gpx', 10.87, 3344, 2391, 370, 241, '["Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Pos 6","Pos 7","Pos 8","Pos 9","Puncak Bendera","Puncak Sejati"]'::jsonb, now()),
  ('rinjani_sembalun', 'Gunung Rinjani', 'Via Sembalun', 'RINJANI VIA SEMBALUN.gpx', 12.78, 3726, 2645, 418, 272, '["Pos 1","Pos 2","Pos 3","Pos 4","Pelawangan Sembalun","Puncak Rinjani"]'::jsonb, now()),
  ('salak_cidahu', 'Gunung Salak', 'Via Cidahu', 'SALAK VIA CIDAHU.gpx', 7.61, 2211, 1270, 218, 142, '["Bajuri","Puncak Salak 1"]'::jsonb, now()),
  ('salak_cimelati', 'Gunung Salak', 'Via Cimelati', 'SALAK VIA CIMELATI.gpx', 4.71, 2211, 1414, 198, 129, '["Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Pos 6","Puncak Salak 1"]'::jsonb, now()),
  ('semeru_ranu_pani', 'Gunung Semeru', 'Via Ranu Pani', 'SEMERU VIA RANU PANI.gpx', 16.09, 3676, 1905, 384, 250, '["Pos 1","Pos 2","Pos 3","Pos 4","Ranu Kumbolo","Oro Oro Ombo","Cemoro Kandang","Jambangan","Sumber Mata Air","Kalimati","Cemoro Tunggal","Puncak Mahameru"]'::jsonb, now()),
  ('sindoro_kledung', 'Gunung Sindoro', 'Via Kledung', 'SINDORO VIA KLEDUNG.gpx', 6.58, 3153, 1742, 253, 164, '["Pos 1","Ojek","Pos 2","Pos 3","Pos 4","Puncak Sindoro"]'::jsonb, now()),
  ('slamet_bambangan', 'Gunung Slamet', 'Via Bambangan', 'SLAMET VIA BAMBANGAN.gpx', 5.98, 3428, 1945, 266, 173, '["Pos 1","Pos 2","Pos 3","Pos 4","Pos 5","Pos 6","Pos 7","Pos 8","Pos 9","Puncak Slamet"]'::jsonb, now()),
  ('sumbing_gajah_mungkur', 'Gunung Sumbing', 'Via Gajah Mungkur', 'SUMBING VIA GAJAH MUNGKUR.gpx', 4.82, 3371, 1612, 219, 142, '["Pos 1","Pos 2","Pos 3","Camp Kandang Kidang","Pos 4","Puncak Rajawali"]'::jsonb, now()),
  ('sumbing_garung', 'Gunung Sumbing', 'Via Garung', 'SUMBING VIA GARUNG.gpx', 6.96, 3371, 1875, 271, 176, '["Pos 1","Pos 2","Pos 3","Pos 4","Puncak Rajawali"]'::jsonb, now()),
  ('talang_air_batumbuk', 'Gunung Talang', 'Via Air Batumbuk', 'TALANG VIA AIR BATUMBUK.gpx', 6.70, 2597, 1127, 193, 125, '["Pesanggrahan","Campsite","PUNCAK TALANG"]'::jsonb, now()),
  ('welirang_sumber_brantas', 'Gunung Welirang', 'Via Sumber Brantas', 'WELIRANG VIA SUMBER BRANTAS.gpx', 5.56, 3245, 1135, 180, 117, '["Pos 1","Pos 2","Pos 3","PUNCAK WELIRANG"]'::jsonb, now())
on conflict (trail_id) do update set
  mountain_name             = excluded.mountain_name,
  route_name                = excluded.route_name,
  gpx_filename              = excluded.gpx_filename,
  distance_km               = excluded.distance_km,
  max_elevation_m           = excluded.max_elevation_m,
  elevation_gain_m          = excluded.elevation_gain_m,
  estimated_ascent_minutes  = excluded.estimated_ascent_minutes,
  estimated_descent_minutes = excluded.estimated_descent_minutes,
  waypoint_names            = excluded.waypoint_names,
  gpx_synced_at             = excluded.gpx_synced_at;

commit;

-- Initial Nature Tourism Catalog (Wisata Alam Nusantara)
insert into public.tourism_spots (id, name, region, province, category, lat, lon, elevation_m, htm_estimate, open_status, summary, facilities)
values
  ('kawah_ijen', 'Kawah Ijen', 'Jawa Timur', 'Banyuwangi / Bondowoso', 'Kawah & Kaldera', -8.058, 114.242, 2386, 'Rp100.000 - Rp150.000', 'open', 'Danau kawah asam dengan fenomena api biru.', '["Pos Paltuding","Toilet","Warung","Area Parkir"]'::jsonb),
  ('bromo_penanjakan', 'Penanjakan Bromo & Lautan Pasir', 'Jawa Timur', 'Probolinggo', 'Kaldera & Savana', -7.912, 112.953, 2770, 'Rp54.000 - Rp255.000', 'open', 'Titik pandang matahari terbit dan kawah Bromo.', '["Pos Pendopo","Musholla","Toilet","Penyewaan Jeep"]'::jsonb),
  ('ranukumbolo', 'Ranu Kumbolo', 'Jawa Timur', 'Lumajang', 'Danau Pegunungan', -8.046, 112.919, 2400, 'Termasuk SIMAKSI Semeru', 'restricted', 'Danau alami di jalur pendakian Gunung Semeru.', '["Shelter","Sumber Air","Area Kemah"]'::jsonb),
  ('kawah_putih_ciwidey', 'Kawah Putih Ciwidey', 'Jawa Barat', 'Bandung', 'Kawah Vulkanik', -7.166, 107.402, 2434, 'Rp30.000 - Rp85.000', 'open', 'Kawah vulkanik berwarna putih kehijauan di Bandung Selatan.', '["Shuttle Ontang-Anting","Toilet","Musholla","Pusat Informasi"]'::jsonb),
  ('dieng_sikunir', 'Bukit Sikunir Dieng', 'Jawa Tengah', 'Wonosobo', 'Bukit & Sunrise', -7.241, 109.921, 2263, 'Rp15.000 - Rp25.000', 'open', 'Bukit panorama matahari terbit di dataran tinggi Dieng.', '["Area Parkir","Toilet","Warung","Masjid"]'::jsonb)
on conflict (id) do update set
  name = excluded.name,
  region = excluded.region,
  open_status = excluded.open_status,
  summary = excluded.summary;
