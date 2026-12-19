import 'dart:math' as math;
import 'dart:ui';

import '../../kartu/domain/kartu_data.dart';
import '../../profile/domain/profile_summary.dart';
import '../../tracking/domain/calorie_estimator.dart';
import '../../tracking/domain/tracking_session.dart';
import 'hike_analytics.dart';

/// Arketipe aktivitas tahunan yang dihitung murni dari kebiasaan sesi di perangkat.
class AnnualRecapArchetype {
  const AnnualRecapArchetype({
    required this.title,
    required this.tagline,
    required this.evidences,
  });

  final String title;
  final String tagline;
  final List<String> evidences;
}

/// Ringkasan satu destinasi / gunung unik pada tahun rekap.
class AnnualDestinationEntry {
  const AnnualDestinationEntry({
    required this.name,
    required this.visits,
    this.maxElevationM,
    this.reachedSummit = false,
  });

  final String name;
  final int visits;
  final double? maxElevationM;
  final bool reachedSummit;
}

/// Perbandingan vertikal total elevasi naik terhadap gunung ikonik.
class VerticalPerspectiveStat {
  const VerticalPerspectiveStat({
    required this.landmarkName,
    required this.landmarkHeightM,
    required this.ratio,
    required this.summaryLabel,
  });

  final String landmarkName;
  final double landmarkHeightM;
  final double ratio;
  final String summaryLabel;
}

/// Ringkasan satu tahun dari sesi yang benar-benar tersimpan di perangkat.
class AnnualRecap {
  const AnnualRecap({
    required this.year,
    required this.comparisonEndLocal,
    required this.sessionCount,
    required this.distanceM,
    required this.movingSeconds,
    required this.elevationGainM,
    required this.previousSessionCount,
    required this.previousDistanceM,
    this.highestAltitudeM,
    this.highestAltitudeAtUtc,
    this.highestDestinationName,
    this.hardestAtUtc,
    this.hardestDistanceM = 0,
    this.hardestElevationGainM = 0,
    this.hardestTitle,
    this.hardestRouteGeoPoints = const <KartuGeoPoint>[],
    this.longestDistanceM = 0,
    this.longestAtUtc,
    this.summitCount = 0,
    this.totalSteps = 0,
    this.totalCaloriesKcal = 0,
    this.bestMonthStreak = 0,
    this.activeMonthCount = 0,
    this.favoriteDayName,
    this.favoriteDayCount = 0,
    this.statusBadgeLabel = 'Aktif di jalur',
    this.archetype = const AnnualRecapArchetype(
      title: 'Perintis Jejak',
      tagline: 'Langkah awal membangun ritme pendakian tahun ini.',
      evidences: <String>[],
    ),
    this.verticalPerspective = const VerticalPerspectiveStat(
      landmarkName: 'Semeru',
      landmarkHeightM: 3676,
      ratio: 0,
      summaryLabel: '0% tinggi Semeru',
    ),
    this.destinations = const <AnnualDestinationEntry>[],
    this.route,
    this.monthlySessionCounts = const <int>[
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    ],
    this.monthlyDistanceM = const <double>[
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    ],
  });

  final int year;

  /// Akhir periode pembanding tahun lalu, mis. 31 Oktober 2025 23.59.
  final DateTime comparisonEndLocal;

  final int sessionCount;
  final double distanceM;
  final int movingSeconds;
  final double elevationGainM;

  final int previousSessionCount;
  final double previousDistanceM;

  final double? highestAltitudeM;
  final DateTime? highestAltitudeAtUtc;
  final String? highestDestinationName;

  final DateTime? hardestAtUtc;
  final double hardestDistanceM;
  final double hardestElevationGainM;
  final String? hardestTitle;
  final List<KartuGeoPoint> hardestRouteGeoPoints;

  final double longestDistanceM;
  final DateTime? longestAtUtc;
  final int summitCount;
  final int totalSteps;
  final int totalCaloriesKcal;

  final int bestMonthStreak;
  final int activeMonthCount;
  final String? favoriteDayName;
  final int favoriteDayCount;

  final String statusBadgeLabel;
  final AnnualRecapArchetype archetype;
  final VerticalPerspectiveStat verticalPerspective;
  final List<AnnualDestinationEntry> destinations;

  /// Rute sesi terberat yang dinormalkan ke 0..1 untuk pratinjau anonim.
  final List<Offset>? route;

  /// Jumlah sesi per bulan (Jan..Des, panjang 12) pada [year].
  final List<int> monthlySessionCounts;

  /// Total jarak per bulan dalam meter (Jan..Des, panjang 12) pada [year].
  final List<double> monthlyDistanceM;

  bool get isEmpty => sessionCount == 0;
  int get previousYear => year - 1;
  int get sessionDelta => sessionCount - previousSessionCount;

  /// Null bila jarak tahun lalu nol; dibiarkan null agar UI tidak membagi nol.
  double? get distanceChangePercent {
    if (previousDistanceM <= 0) return null;
    return ((distanceM - previousDistanceM) / previousDistanceM) * 100;
  }

  Offset? get routeStart =>
      route == null || route!.isEmpty ? null : route!.first;
  Offset? get routeEnd => route == null || route!.isEmpty ? null : route!.last;

  /// Bobot usaha relatif: jarak (km), tanjakan (100 m = 1 km), dan durasi
  /// gerak (1 jam = 0,5 km).
  static double effortScore(TrackingSession session) =>
      session.distanceM / 1000 +
      canonicalSessionElevationGain(session) / 100 +
      (session.movingSeconds / 3600) * 0.5;

  static const List<String> _dayNames = <String>[
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  static AnnualRecap build({
    required List<HikeSample> samples,
    required DateTime nowLocal,
    double weightKg = kDefaultWeightKg,
    double heightCm = 170.0,
  }) {
    final year = nowLocal.year;
    final previousYear = year - 1;
    final comparisonEndLocal =
        DateTime(previousYear, nowLocal.month, nowLocal.day, 23, 59, 59, 999);
    final comparisonEndUtc = comparisonEndLocal.toUtc();

    final current = <HikeSample>[];
    var previousSessionCount = 0;
    var previousDistanceM = 0.0;
    for (final sample in samples) {
      if (sample.session.status != TrackingSessionStatus.completed) continue;
      final startedLocal = sample.session.startedAtUtc.toLocal();
      if (startedLocal.year == year) {
        current.add(sample);
      } else if (startedLocal.year == previousYear &&
          !sample.session.startedAtUtc.isAfter(comparisonEndUtc)) {
        previousSessionCount++;
        previousDistanceM += sample.session.distanceM;
      }
    }

    var distanceM = 0.0;
    var movingSeconds = 0;
    var elevationGainM = 0.0;
    var totalSteps = 0;
    var totalCalories = 0.0;
    var summitCount = 0;
    var dawnStarts = 0;
    var weekendSessions = 0;
    var joggingCount = 0;
    double? highestAltitudeM;
    DateTime? highestAltitudeAtUtc;
    String? highestDestName;
    HikeSample? hardest;
    var hardestEffort = double.negativeInfinity;
    var longestDistanceM = 0.0;
    DateTime? longestAtUtc;

    final monthlyCounts = List<int>.filled(12, 0);
    final monthlyDist = List<double>.filled(12, 0.0);
    final dayCounts = List<int>.filled(7, 0);
    final destMap = <String, _DestAcc>{};

    for (final sample in current) {
      final session = sample.session;
      final localStart = session.startedAtUtc.toLocal();
      final monthIdx = (localStart.month - 1).clamp(0, 11);
      final dayIdx = (localStart.weekday - 1).clamp(0, 6);
      final gainM = canonicalSessionElevationGain(session);

      monthlyCounts[monthIdx]++;
      monthlyDist[monthIdx] += session.distanceM;
      dayCounts[dayIdx]++;

      if (localStart.hour < 7) dawnStarts++;
      if (localStart.weekday == DateTime.saturday ||
          localStart.weekday == DateTime.sunday) {
        weekendSessions++;
      }
      if (session.isJogging) joggingCount++;
      if (session.reachedSummit) summitCount++;

      distanceM += session.distanceM;
      movingSeconds += session.movingSeconds;
      elevationGainM += gainM;
      totalSteps += HikeAnalytics.estimateStepsForSession(
        session,
        heightCm: heightCm,
      );
      totalCalories += (session.caloriesKcal != null &&
              session.caloriesKcal!.isFinite &&
              session.caloriesKcal! > 0)
          ? session.caloriesKcal!
          : estimateKcal(
              weightKg: weightKg,
              movingTime: Duration(seconds: session.movingSeconds),
              avgGradePercent:
                  session.distanceM > 1 ? (gainM / session.distanceM) * 100 : 0,
              packKg: session.isJogging ? 0.0 : 5.0,
            );

      if (session.distanceM > longestDistanceM) {
        longestDistanceM = session.distanceM;
        longestAtUtc = session.startedAtUtc;
      }

      final effort = effortScore(session);
      if (effort > hardestEffort) {
        hardestEffort = effort;
        hardest = sample;
      }

      double? sessionMaxEle = session.maxElevationM != null &&
              session.maxElevationM!.isFinite &&
              session.maxElevationM! > 0
          ? session.maxElevationM
          : null;
      for (final point in sample.points) {
        final altitude = point.altitudeM;
        if (altitude == null || !altitude.isFinite) continue;
        if (sessionMaxEle == null || altitude > sessionMaxEle) {
          sessionMaxEle = altitude;
        }
        if (highestAltitudeM == null || altitude > highestAltitudeM) {
          highestAltitudeM = altitude;
          highestAltitudeAtUtc = point.timestampUtc;
          highestDestName = _destinationTitle(session);
        }
      }
      if (sessionMaxEle != null &&
          (highestAltitudeM == null || sessionMaxEle > highestAltitudeM)) {
        highestAltitudeM = sessionMaxEle;
        highestAltitudeAtUtc = session.startedAtUtc;
        highestDestName = _destinationTitle(session);
      }

      final destName = _destinationTitle(session);
      if (destName != null) {
        final acc = destMap.putIfAbsent(destName, () => _DestAcc(destName));
        acc.visits++;
        if (session.reachedSummit) acc.reachedSummit = true;
        if (sessionMaxEle != null &&
            (acc.maxElevationM == null || sessionMaxEle > acc.maxElevationM!)) {
          acc.maxElevationM = sessionMaxEle;
        }
      }
    }

    // Streak bulan aktif terpanjang & hari favorit
    var bestStreak = 0;
    var curStreak = 0;
    var activeMonths = 0;
    for (final c in monthlyCounts) {
      if (c > 0) {
        activeMonths++;
        curStreak++;
        if (curStreak > bestStreak) bestStreak = curStreak;
      } else {
        curStreak = 0;
      }
    }

    String? favDay;
    var favDayCount = 0;
    for (var i = 0; i < dayCounts.length; i++) {
      if (dayCounts[i] > favDayCount) {
        favDayCount = dayCounts[i];
        favDay = _dayNames[i];
      }
    }

    // Route & GeoPoints sesi terberat untuk peta Mapbox 2D/3D
    List<Offset>? route;
    final hardestGeo = <KartuGeoPoint>[];
    if (hardest != null && hardest.points.length >= 2) {
      route = KartuData.fromSession(hardest.session, hardest.points)?.route;
      for (final p in hardest.points) {
        if (!p.lat.isFinite || !p.lon.isFinite) continue;
        hardestGeo.add(
          KartuGeoPoint(lat: p.lat, lon: p.lon, altitudeM: p.altitudeM),
        );
      }
    }
    if (route != null && route.length < 2) route = null;

    final destinations = destMap.values
        .map(
          (d) => AnnualDestinationEntry(
            name: d.name,
            visits: d.visits,
            maxElevationM: d.maxElevationM,
            reachedSummit: d.reachedSummit,
          ),
        )
        .toList()
      ..sort((a, b) {
        final elevCmp =
            (b.maxElevationM ?? 0).compareTo(a.maxElevationM ?? 0);
        if (elevCmp != 0) return elevCmp;
        return b.visits.compareTo(a.visits);
      });

    final perspective = _buildVerticalPerspective(elevationGainM);
    final archetype = _buildArchetype(
      sessionCount: current.length,
      distanceM: distanceM,
      elevationGainM: elevationGainM,
      dawnStarts: dawnStarts,
      weekendSessions: weekendSessions,
      joggingCount: joggingCount,
      activeMonths: activeMonths,
      bestStreak: bestStreak,
      favoriteDay: favDay,
      favoriteDayCount: favDayCount,
    );
    final statusBadge = _buildStatusBadge(
      sessionCount: current.length,
      elevationGainM: elevationGainM,
      distanceM: distanceM,
      activeMonths: activeMonths,
    );

    return AnnualRecap(
      year: year,
      comparisonEndLocal: comparisonEndLocal,
      sessionCount: current.length,
      distanceM: distanceM,
      movingSeconds: movingSeconds,
      elevationGainM: elevationGainM,
      previousSessionCount: previousSessionCount,
      previousDistanceM: previousDistanceM,
      highestAltitudeM: highestAltitudeM,
      highestAltitudeAtUtc: highestAltitudeAtUtc,
      highestDestinationName: highestDestName,
      hardestAtUtc: hardest?.session.startedAtUtc,
      hardestDistanceM: hardest?.session.distanceM ?? 0,
      hardestElevationGainM: hardest == null
          ? 0
          : canonicalSessionElevationGain(hardest.session),
      hardestTitle: hardest == null ? null : _destinationTitle(hardest.session),
      hardestRouteGeoPoints: List<KartuGeoPoint>.unmodifiable(hardestGeo),
      longestDistanceM: longestDistanceM,
      longestAtUtc: longestAtUtc,
      summitCount: summitCount,
      totalSteps: totalSteps,
      totalCaloriesKcal: totalCalories.round(),
      bestMonthStreak: bestStreak,
      activeMonthCount: activeMonths,
      favoriteDayName: favDay,
      favoriteDayCount: favDayCount,
      statusBadgeLabel: statusBadge,
      archetype: archetype,
      verticalPerspective: perspective,
      destinations: List<AnnualDestinationEntry>.unmodifiable(destinations),
      route: route,
      monthlySessionCounts: List<int>.unmodifiable(monthlyCounts),
      monthlyDistanceM: List<double>.unmodifiable(monthlyDist),
    );
  }

  static String? _destinationTitle(TrackingSession s) {
    final mountain = s.mountainName?.trim() ?? '';
    if (mountain.isNotEmpty) return mountain;
    final trail = s.trailName?.trim() ?? '';
    if (trail.isNotEmpty) return trail;
    return s.isJogging ? 'Rute Jogging' : null;
  }

  static String _buildStatusBadge({
    required int sessionCount,
    required double elevationGainM,
    required double distanceM,
    required int activeMonths,
  }) {
    if (sessionCount >= 24 || elevationGainM >= 15000 || distanceM >= 200000) {
      return 'Puncak Konsistensi · $activeMonths bln aktif';
    }
    if (sessionCount >= 12 || elevationGainM >= 6000 || distanceM >= 80000) {
      return 'Penjelajah Tangguh · $activeMonths bln aktif';
    }
    if (sessionCount >= 5 || activeMonths >= 3) {
      return 'Ritme Terjaga · $activeMonths bln aktif';
    }
    return '$sessionCount sesi tercatat tahun ini';
  }

  static VerticalPerspectiveStat _buildVerticalPerspective(double gainM) {
    if (gainM >= 7500) {
      final ratio = gainM / 8849.0;
      return VerticalPerspectiveStat(
        landmarkName: 'Everest',
        landmarkHeightM: 8849,
        ratio: ratio,
        summaryLabel: '${ratio.toStringAsFixed(1).replaceAll('.', ',')}x tinggi Everest (8.849 m)',
      );
    }
    if (gainM >= 3676) {
      final ratio = gainM / 3726.0;
      return VerticalPerspectiveStat(
        landmarkName: 'Rinjani',
        landmarkHeightM: 3726,
        ratio: ratio,
        summaryLabel: '${ratio.toStringAsFixed(1).replaceAll('.', ',')}x tinggi Rinjani (3.726 m)',
      );
    }
    final ratio = gainM / 3676.0;
    final pct = (ratio * 100).round();
    return VerticalPerspectiveStat(
      landmarkName: 'Semeru',
      landmarkHeightM: 3676,
      ratio: ratio,
      summaryLabel: '$pct% tinggi Semeru (3.676 m)',
    );
  }

  static AnnualRecapArchetype _buildArchetype({
    required int sessionCount,
    required double distanceM,
    required double elevationGainM,
    required int dawnStarts,
    required int weekendSessions,
    required int joggingCount,
    required int activeMonths,
    required int bestStreak,
    required String? favoriteDay,
    required int favoriteDayCount,
  }) {
    if (sessionCount <= 0) {
      return const AnnualRecapArchetype(
        title: 'Perintis Jejak',
        tagline: 'Mulai sesi pertamamu tahun ini untuk membentuk profil kebiasaan.',
        evidences: <String>[],
      );
    }

    final avgGain = elevationGainM / sessionCount;
    final gainPerKm =
        distanceM > 100 ? elevationGainM / (distanceM / 1000.0) : 0.0;
    final dawnShare = dawnStarts / sessionCount;
    final weekendShare = weekendSessions / sessionCount;
    final joggingShare = joggingCount / sessionCount;

    final String title;
    final String tagline;
    if (joggingShare >= 0.65) {
      title = 'Penjaga Ritme Lintasan';
      tagline = 'Sebagian besar kilometermu tahun ini dibangun lewat sesi jogging teratur.';
    } else if (dawnShare >= 0.45 && dawnStarts >= 2) {
      title = 'Pemburu Fajar';
      tagline = 'Kamu terbiasa berangkat pagi sebelum suhu jalur menghangat.';
    } else if (avgGain >= 450 || gainPerKm >= 75) {
      title = 'Penakluk Tanjakan';
      tagline = 'Rute bergradien curam menjadi karakter utama aktivitasmu tahun ini.';
    } else if (activeMonths >= 4 || bestStreak >= 3) {
      title = 'Penjelajah Konsisten';
      tagline = 'Ritme langkahmu terjaga lintas bulan sepanjang tahun.';
    } else if (weekendShare >= 0.6) {
      title = 'Pengelana Akhir Pekan';
      tagline = 'Akhir pekan menjadi jadwal utamamu kembali ke alam terbuka.';
    } else {
      title = 'Perintis Jejak';
      tagline = 'Setiap sesi tahun ini membangun fondasi kebugaran jalurmu.';
    }

    final evidences = <String>[
      dawnStarts > 0
          ? '$dawnStarts dari $sessionCount sesi dimulai sebelum pukul 07.00'
          : 'Aktif di $activeMonths bulan dengan streak terbaik $bestStreak bulan',
      avgGain >= 50
          ? 'Rata-rata menanjak +${avgGain.round()} m per sesi'
          : 'Rata-rata jarak ${(distanceM / 1000 / sessionCount).toStringAsFixed(1).replaceAll('.', ',')} km per sesi',
      favoriteDay != null
          ? 'Hari paling rutin: $favoriteDay ($favoriteDayCount sesi)'
          : '$weekendSessions sesi tercatat pada akhir pekan',
    ];

    return AnnualRecapArchetype(
      title: title,
      tagline: tagline,
      evidences: evidences,
    );
  }

  /// Bagian terbesar dari dua nilai, minimal 1 agar bar tidak membagi nol.
  static double barFraction(double value, double other) {
    final maxValue = math.max(math.max(value, other), 1);
    return (value / maxValue).clamp(0.0, 1.0);
  }
}

class _DestAcc {
  _DestAcc(this.name);

  final String name;
  int visits = 0;
  double? maxElevationM;
  bool reachedSummit = false;
}
