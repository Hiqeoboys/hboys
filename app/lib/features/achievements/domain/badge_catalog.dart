import 'achievement_models.dart';

/// Katalog terpusat 25 lencana Hiqeo (5 pilar x 5 lencana).
///
/// Tidak memuat label referensi budaya pop apa pun.
const List<BadgeDefinition> kHiqeoBadgeCatalog = <BadgeDefinition>[
  // Eksplorasi (1-5)
  BadgeDefinition(
    id: 'hobbit_adventure',
    pillar: BadgePillar.eksplorasi,
    name: "I'm Going on an Adventure!",
    tier: BadgeTier.umum,
    requirementText:
        'Selesaikan 1 sesi pendakian minimal 1,0 km dengan tanjakan 50 m.',
    storyCardCaption: 'Tunggu aku! Gandalf.',
  ),
  BadgeDefinition(
    id: 'high_ground',
    pillar: BadgePillar.eksplorasi,
    name: 'I Have the High Ground',
    tier: BadgeTier.langka,
    requirementText:
        'Capai ketinggian minimal 3.000 mdpl pada sesi pendakian di katalog gunung.',
    storyCardCaption:
        'Berdiri di posisi tertinggi. Dari sini, Anakin terlihat kecil.',
  ),
  BadgeDefinition(
    id: 'limgrave_caelid',
    pillar: BadgePillar.eksplorasi,
    name: 'Dari Limgrave ke Caelid',
    tier: BadgeTier.epik,
    requirementText: 'Lakukan pendakian di minimal 3 provinsi berbeda.',
    storyCardCaption:
        'Bukan sekadar nongkrong di peta awal, benar-benar lintas bioma antarprovinsi.',
  ),
  BadgeDefinition(
    id: 'no_waypoint',
    pillar: BadgePillar.eksplorasi,
    name: 'Tanpa Teleport Waypoint',
    tier: BadgeTier.epik,
    requirementText:
        'Selesaikan 1 pendakian lintas jalur dengan jarak tempuh minimal 8,0 km dan jarak lurus awal ke akhir minimal 2,0 km.',
    storyCardCaption:
        'Orang lain klik peta untuk pindah sisi gunung, kamu menembusnya dengan kaki sendiri.',
  ),
  BadgeDefinition(
    id: 'climb_em_all',
    pillar: BadgePillar.eksplorasi,
    name: "Gotta Climb 'Em All",
    tier: BadgeTier.legendaris,
    requirementText:
        'Daki minimal 10 gunung berbeda yang terdaftar di katalog Hiqeo.',
    storyCardCaption:
        'Satu puncak tak pernah cukup. Sepuluh gunung berbeda resmi masuk koleksi.',
  ),

  // Vertikal (6-10)
  BadgeDefinition(
    id: 'lima_cm',
    pillar: BadgePillar.vertikal,
    name: '5 cm di Depan Kening',
    tier: BadgeTier.umum,
    requirementText:
        'Kumpulkan akumulasi tanjakan minimal 3.676 m dari seluruh sesi selesai.',
    storyCardCaption:
        'Gantungkan tekad tepat di depan mata hingga setara puncak Mahameru.',
  ),
  BadgeDefinition(
    id: 'erdtree_height',
    pillar: BadgePillar.vertikal,
    name: 'Setinggi Erdtree',
    tier: BadgeTier.epik,
    requirementText:
        'Kumpulkan akumulasi tanjakan minimal 8.848 m dari seluruh sesi selesai.',
    storyCardCaption:
        'Menanjak menembus awan hingga akumulasi vertikal menyamai pohon Erdtree.',
  ),
  BadgeDefinition(
    id: 'foolish_ambitions',
    pillar: BadgePillar.vertikal,
    name: 'Put These Foolish Ambitions to Rest',
    tier: BadgeTier.langka,
    requirementText:
        'Raih kenaikan elevasi minimal 1.500 m dalam 1 sesi pendakian tunggal.',
    storyCardCaption: 'The Fell Omen tidak bisa menghentikanmu.',
  ),
  BadgeDefinition(
    id: 'porter_bridges',
    pillar: BadgePillar.vertikal,
    name: 'Porter Bridges',
    tier: BadgeTier.langka,
    requirementText:
        'Kumpulkan total jarak minimal 100 km dari gabungan pendakian dan jogging.',
    storyCardCaption:
        'Seratus kilometer lintas medan, membawa beban sendiri sampai tujuan.',
  ),
  BadgeDefinition(
    id: 'walk_mordor',
    pillar: BadgePillar.vertikal,
    name: 'Satu Langkah ke Mordor',
    tier: BadgeTier.epik,
    requirementText:
        'Tempuh jarak minimal 20,0 km dalam 1 sesi pendakian tunggal.',
    storyCardCaption:
        'Tak ada yang berjalan santai sejauh ini, namun kakimu menuntaskannya.',
  ),

  // Keselamatan (11-15)
  BadgeDefinition(
    id: 'marauder_map',
    pillar: BadgePillar.keselamatan,
    name: 'Peta Marauder',
    tier: BadgeTier.umum,
    requirementText:
        'Selesaikan 1 pendakian dengan peta offline terunduh dan kondisi offline minimal 50% durasi sesi.',
    storyCardCaption:
        'Tetap paham setiap belokan Hogwarts meski sinyal benar-benar hilang.',
  ),
  BadgeDefinition(
    id: 'spawn_point',
    pillar: BadgePillar.keselamatan,
    name: 'Kembali ke Spawn Point',
    tier: BadgeTier.umum,
    requirementText:
        'Aktifkan mode Backtracking minimal 10 menit dan akhiri sesi dalam radius 150 m dari titik awal.',
    storyCardCaption:
        'Mengikuti jejak pulang dengan presisi hingga kembali tepat di titik awal.',
  ),
  BadgeDefinition(
    id: 'balanced_thanos',
    pillar: BadgePillar.keselamatan,
    name: 'Seimbang Seperti Thanos',
    tier: BadgeTier.langka,
    requirementText:
        'Selesaikan 1 pendakian minimal 5,0 km dengan selisih kelelahan GAP paruh awal dan akhir maksimal 15%.',
    storyCardCaption: 'Thanos pasti bangga padamu.',
  ),
  BadgeDefinition(
    id: 'vibranium_knees',
    pillar: BadgePillar.keselamatan,
    name: 'Lutut Vibranium',
    tier: BadgeTier.langka,
    requirementText:
        'Selesaikan penurunan elevasi minimal 1.000 m dalam 1 pendakian dengan beban turun di zona aman.',
    storyCardCaption:
        'Menaklukkan turunan panjang beribu meter tanpa memaksa lutut menyerah.',
  ),
  BadgeDefinition(
    id: 'bonfire_lit',
    pillar: BadgePillar.keselamatan,
    name: 'Bonfire Lit',
    tier: BadgeTier.langka,
    requirementText:
        'Jaga rasio ACWR di zona aman (0,8 sampai 1,3) atau gunakan Recovery Shield selama 4 minggu berturut-turut.',
    storyCardCaption: 'Pulihkan dirimu, wahai The Chosen Undead.',
  ),

  // Atmosfer (16-20)
  BadgeDefinition(
    id: 'bravo_six',
    pillar: BadgePillar.atmosfer,
    name: 'Bravo Six, Going Dark',
    tier: BadgeTier.umum,
    requirementText:
        'Mulai pendakian pukul 01.00 sampai 04.30 waktu lokal dengan waktu gerak minimal 90 menit dan tanjakan 300 m.',
    storyCardCaption: 'Captain Price, is that you?',
  ),
  BadgeDefinition(
    id: 'chihiro_lantern',
    pillar: BadgePillar.atmosfer,
    name: 'Lentera Chihiro',
    tier: BadgeTier.umum,
    requirementText:
        'Selesaikan pendakian melintasi senja yang berakhir pukul 18.30 sampai 22.00 waktu lokal dengan trek GPS utuh.',
    storyCardCaption:
        'Menyelesaikan perjalanan di bawah langit malam yang mulai menyala.',
  ),
  BadgeDefinition(
    id: 'yuru_camp',
    pillar: BadgePillar.atmosfer,
    name: 'Jiwa Yuru Camp',
    tier: BadgeTier.umum,
    requirementText:
        'Selesaikan pendakian total durasi minimal 3 jam, jarak 3,0 km, dan porsi istirahat 30% sampai 55%.',
    storyCardCaption:
        'Menikmati gunung tanpa terburu-buru: berhenti, bernapas, dan meresapi jalur.',
  ),
  BadgeDefinition(
    id: 'miller_planet',
    pillar: BadgePillar.atmosfer,
    name: '1 Jam di Sini, 7 Tahun di Bumi',
    tier: BadgeTier.langka,
    requirementText:
        'Catat 1 rekaman pendakian berdurasi total minimal 8 jam dengan waktu gerak minimal 300 menit.',
    storyCardCaption:
        "Ketika 'lima menit lagi puncak' berubah menjadi delapan jam penuh makna.",
  ),
  BadgeDefinition(
    id: 'carl_balloons',
    pillar: BadgePillar.atmosfer,
    name: 'Rumah Balon Carl',
    tier: BadgeTier.epik,
    requirementText:
        'Pertahankan Monthly Summit Streak minimal 1 pendakian sah per bulan selama 3 bulan berturut-turut.',
    storyCardCaption:
        'Terus terbang menuju ketinggian baru, bulan demi bulan tanpa jeda.',
  ),

  // Fisik (21-25)
  BadgeDefinition(
    id: 'run_forrest',
    pillar: BadgePillar.fisik,
    name: 'Run, Forrest, Run!',
    tier: BadgeTier.umum,
    requirementText:
        'Selesaikan 1 sesi jogging pertama minimal 3,0 km dan waktu gerak 15 menit.',
    storyCardCaption:
        'Lari sejauh 3 kilometer, lupakan Jenny sejenak, lalu lari lagi.',
  ),
  BadgeDefinition(
    id: 'saitama_steps',
    pillar: BadgePillar.fisik,
    name: 'Latihan Saitama',
    tier: BadgeTier.langka,
    requirementText:
        'Kumpulkan akumulasi minimal 100.000 langkah dari gabungan pendakian dan jogging.',
    storyCardCaption:
        'Disiplin seratus ribu langkah, sederhana dan konsisten, tanpa perlu botak.',
  ),
  BadgeDefinition(
    id: 'training_arc',
    pillar: BadgePillar.fisik,
    name: 'Training Arc',
    tier: BadgeTier.epik,
    requirementText:
        'Selesaikan minimal 3 sesi jogging (minimal 2,0 km per sesi) dalam 14 hari sebelum 1 pendakian bertanjakan 800 m.',
    storyCardCaption:
        'Menempa fisik lebih dulu sebelum mengikuti ujian pahlawan.',
  ),
  BadgeDefinition(
    id: 'cj_stamina',
    pillar: BadgePillar.fisik,
    name: 'Stamina Max Ala CJ',
    tier: BadgeTier.langka,
    requirementText:
        'Kumpulkan total jarak jogging minimal 42,2 km dalam rentang 30 hari kalender.',
    storyCardCaption:
        'Bar stamina penuh, melibas Los Santos hingga Las Venturas dalam sebulan.',
  ),
  BadgeDefinition(
    id: 'arrow_knee',
    pillar: BadgePillar.fisik,
    name: 'Panah di Lutut? Tidak Mempan',
    tier: BadgeTier.legendaris,
    requirementText:
        'Pertahankan Weekly Trail Rhythm (aktif atau dilindungi Shield) selama 12 minggu berturut-turut.',
    storyCardCaption: 'Petualanganmu memburu Alduin jelas belum akan pensiun.',
  ),
];

final Map<String, BadgeDefinition> kHiqeoBadgeById = <String, BadgeDefinition>{
  for (final badge in kHiqeoBadgeCatalog) badge.id: badge,
};
