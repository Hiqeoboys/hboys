import 'dart:math' as math;

import 'package:geo_utils/geo_utils.dart';

import '../../profile/domain/profile_summary.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_session.dart';

/// Rentang analitik sesuai tab D4.
///
/// "Terakhir" berarti lima sesi selesai terbaru, bukan rentang hari,
/// karena pengguna tidak selalu beraktivitas setiap bulan.
enum PlusAnalyticsRange { recent, year, all }

extension PlusAnalyticsRangeLabel on PlusAnalyticsRange {
  String get label => switch (this) {
        PlusAnalyticsRange.recent => 'Terakhir',
        PlusAnalyticsRange.year => 'Tahun ini',
        PlusAnalyticsRange.all => 'Semua',
      };

  /// Penjelasan singkat di bawah tab agar "Terakhir" tidak ambigu.
  String get description => switch (this) {
        PlusAnalyticsRange.recent => 'Lima sesi selesai terbaru',
        PlusAnalyticsRange.year => 'Sesi selesai tahun ini',
        PlusAnalyticsRange.all => 'Seluruh riwayat di HP ini',
      };
}

/// Filter jenis aktivitas pada Analitik Lanjutan.
enum PlusAnalyticsActivityFilter { all, hiking, jogging }

extension PlusAnalyticsActivityFilterLabel on PlusAnalyticsActivityFilter {
  String get label => switch (this) {
        PlusAnalyticsActivityFilter.all => 'Semua',
        PlusAnalyticsActivityFilter.hiking => 'Pendakian',
        PlusAnalyticsActivityFilter.jogging => 'Jogging',
      };
}

/// Distribusi zona pace latihan jogging (tanpa peringkat kecepatan).
class JoggingPaceZone {
  const JoggingPaceZone({
    required this.label,
    required this.rangeHint,
    required this.seconds,
    required this.distanceM,
  });

  final String label;
  final String rangeHint;
  final int seconds;
  final double distanceM;
}

/// Metrik khusus sesi jogging: langkah, kadens (spm), dan zona pace.
class JoggingAnalyticsSummary {
  const JoggingAnalyticsSummary({
    required this.totalSteps,
    required this.averageStepsPerSession,
    required this.cadenceSpm,
    required this.averagePaceSecPerKm,
    required this.usedStepEstimate,
    required this.paceZones,
  });

  const JoggingAnalyticsSummary.empty()
      : totalSteps = 0,
        averageStepsPerSession = 0,
        cadenceSpm = null,
        averagePaceSecPerKm = null,
        usedStepEstimate = false,
        paceZones = const <JoggingPaceZone>[];

  final int totalSteps;
  final int averageStepsPerSession;
  final double? cadenceSpm;
  final double? averagePaceSecPerKm;
  final bool usedStepEstimate;
  final List<JoggingPaceZone> paceZones;

  int get totalZoneSeconds =>
      paceZones.fold<int>(0, (sum, z) => sum + z.seconds);

  bool get hasPaceZones => totalZoneSeconds > 0;
}

enum SlopeKind { uphill, flat, downhill }

extension SlopeKindLabel on SlopeKind {
  String get label => switch (this) {
        SlopeKind.uphill => 'Menanjak',
        SlopeKind.flat => 'Datar',
        SlopeKind.downhill => 'Menurun',
      };

  String get gradeHint => switch (this) {
        SlopeKind.uphill => 'kemiringan di atas 3%',
        SlopeKind.flat => 'kemiringan −3% sampai 3%',
        SlopeKind.downhill => 'kemiringan di bawah −3%',
      };
}

/// Satu sesi selesai dengan titiknya.
class HikeSample {
  const HikeSample({required this.session, required this.points});

  final TrackingSession session;
  final List<TrackPoint> points;
}

/// Pace pada satu kelas kemiringan.
///
/// Hanya dihitung dari segmen yang punya altitude dan jeda antar-titik paling
/// lama 60 detik, sehingga istirahat panjang tidak dianggap berjalan lambat.
class SlopePace {
  const SlopePace({
    required this.kind,
    required this.distanceM,
    required this.movingSeconds,
  });

  final SlopeKind kind;
  final double distanceM;
  final int movingSeconds;

  /// Minimal 100 m agar satu segmen aneh tidak menjadi "pace".
  bool get hasData => distanceM >= 100 && movingSeconds > 0;

  double? get secondsPerKm =>
      hasData ? movingSeconds / (distanceM / 1000) : null;
}

class PersonalRecord {
  const PersonalRecord({
    required this.label,
    required this.value,
    required this.occurredAtUtc,
  });

  final String label;
  final String value;
  final DateTime occurredAtUtc;
}

/// Perbandingan pace paruh pertama dan kedua per sesi.
///
/// Lambat di paruh kedua adalah sinyal kelelahan; tidak ada kategori kecepatan
/// karena aplikasi tidak memeringkat kecepatan pendaki.
class FatigueAnalysis {
  const FatigueAnalysis({
    required this.firstHalfSecondsPerKm,
    required this.secondHalfSecondsPerKm,
    required this.sessionsUsed,
  });

  const FatigueAnalysis.empty()
      : firstHalfSecondsPerKm = null,
        secondHalfSecondsPerKm = null,
        sessionsUsed = 0;

  final double? firstHalfSecondsPerKm;
  final double? secondHalfSecondsPerKm;
  final int sessionsUsed;

  bool get hasData =>
      firstHalfSecondsPerKm != null && secondHalfSecondsPerKm != null;

  /// Positif berarti paruh kedua lebih lambat.
  double? get slowdownPercent {
    final first = firstHalfSecondsPerKm;
    final second = secondHalfSecondsPerKm;
    if (first == null || second == null || first <= 0) return null;
    return ((second - first) / first) * 100;
  }
}

/// Analitik lanjutan dari sesi yang benar-benar tersimpan di perangkat.
class HikeAnalytics {
  const HikeAnalytics({
    required this.sampleCount,
    required this.distanceM,
    required this.movingSeconds,
    required this.elevationGainM,
    required this.slopePaces,
    required this.verticalSpeedMPerHour,
    required this.records,
    required this.fatigue,
    this.jogging = const JoggingAnalyticsSummary.empty(),
  });

  const HikeAnalytics.empty()
      : sampleCount = 0,
        distanceM = 0,
        movingSeconds = 0,
        elevationGainM = 0,
        slopePaces = const <SlopePace>[],
        verticalSpeedMPerHour = null,
        records = const <PersonalRecord>[],
        fatigue = const FatigueAnalysis.empty(),
        jogging = const JoggingAnalyticsSummary.empty();

  final int sampleCount;
  final double distanceM;
  final int movingSeconds;
  final double elevationGainM;
  final List<SlopePace> slopePaces;
  final double? verticalSpeedMPerHour;
  final List<PersonalRecord> records;
  final FatigueAnalysis fatigue;
  final JoggingAnalyticsSummary jogging;

  bool get isEmpty => sampleCount == 0;

  static int estimateStepsForSession(
    TrackingSession session, {
    double heightCm = 170.0,
  }) {
    final recorded = session.steps;
    if (recorded != null && recorded > 0) return recorded;
    if (!session.distanceM.isFinite || session.distanceM <= 0) return 0;
    final heightM = (heightCm > 50 ? heightCm : 170.0) / 100.0;
    final avgGrade =
        (canonicalSessionElevationGain(session) / math.max(session.distanceM, 1.0))
            .clamp(0.0, 0.35);
    final strideFactor = session.isJogging ? 0.50 : 0.415;
    final strideM = (strideFactor * heightM) / (1.0 + 0.65 * avgGrade);
    return strideM > 0 ? (session.distanceM / strideM).round() : 0;
  }

  static HikeAnalytics build(
    List<HikeSample> samples, {
    double heightCm = 170.0,
  }) {
    if (samples.isEmpty) return const HikeAnalytics.empty();

    var distanceM = 0.0;
    var movingSeconds = 0;
    var elevationGainM = 0.0;
    var totalSteps = 0;
    var usedStepEstimate = false;
    var easySec = 0;
    var easyDist = 0.0;
    var tempoSec = 0;
    var tempoDist = 0.0;
    var briskSec = 0;
    var briskDist = 0.0;
    final slopeDistance = <SlopeKind, double>{
      for (final kind in SlopeKind.values) kind: 0,
    };
    final slopeSeconds = <SlopeKind, int>{
      for (final kind in SlopeKind.values) kind: 0,
    };

    var firstDistance = 0.0;
    var firstSeconds = 0;
    var secondDistance = 0.0;
    var secondSeconds = 0;
    var fatigueSessions = 0;

    for (final sample in samples) {
      final session = sample.session;
      distanceM += session.distanceM;
      movingSeconds += session.movingSeconds;
      elevationGainM += canonicalSessionElevationGain(session);

      if (session.steps == null || session.steps! <= 0) {
        usedStepEstimate = true;
      }
      totalSteps += estimateStepsForSession(session, heightCm: heightCm);

      var segmentZoneFound = false;
      for (var i = 1; i < sample.points.length; i++) {
        final previous = sample.points[i - 1];
        final current = sample.points[i];
        final seconds = current.timestampUtc
                .difference(previous.timestampUtc)
                .inMilliseconds /
            1000;
        if (seconds <= 0 || seconds > 60) continue;
        final segmentM = distanceMeters(previous.position, current.position);
        if (segmentM < 0.5) continue;

        final segPaceSecPerKm = seconds / (segmentM / 1000.0);
        if (segPaceSecPerKm.isFinite &&
            segPaceSecPerKm >= 150 &&
            segPaceSecPerKm <= 1800) {
          segmentZoneFound = true;
          if (segPaceSecPerKm < 330) {
            briskSec += seconds.round();
            briskDist += segmentM;
          } else if (segPaceSecPerKm <= 420) {
            tempoSec += seconds.round();
            tempoDist += segmentM;
          } else {
            easySec += seconds.round();
            easyDist += segmentM;
          }
        }

        final altitudeA = previous.altitudeM;
        final altitudeB = current.altitudeM;
        if (altitudeA == null || altitudeB == null) continue;
        final grade = (altitudeB - altitudeA) / segmentM;
        final kind = grade > 0.03
            ? SlopeKind.uphill
            : (grade < -0.03 ? SlopeKind.downhill : SlopeKind.flat);
        slopeDistance[kind] = slopeDistance[kind]! + segmentM;
        slopeSeconds[kind] = slopeSeconds[kind]! + seconds.round();
      }

      if (!segmentZoneFound &&
          session.distanceM >= 100 &&
          session.movingSeconds > 0) {
        final avgPace = session.movingSeconds / (session.distanceM / 1000.0);
        if (avgPace < 330) {
          briskSec += session.movingSeconds;
          briskDist += session.distanceM;
        } else if (avgPace <= 420) {
          tempoSec += session.movingSeconds;
          tempoDist += session.distanceM;
        } else {
          easySec += session.movingSeconds;
          easyDist += session.distanceM;
        }
      }

      final halves = _halves(sample);
      if (halves != null) {
        fatigueSessions++;
        firstDistance += halves.first.distanceM;
        firstSeconds += halves.first.seconds;
        secondDistance += halves.second.distanceM;
        secondSeconds += halves.second.seconds;
      }
    }

    final records = _records(samples);
    final verticalSpeed = movingSeconds > 0 && elevationGainM > 0
        ? elevationGainM / (movingSeconds / 3600)
        : null;

    final hasFatigue = fatigueSessions > 0 &&
        firstDistance >= 500 &&
        secondDistance >= 500 &&
        firstSeconds > 0 &&
        secondSeconds > 0;

    final cadenceSpm = (movingSeconds >= 30 && totalSteps > 0)
        ? totalSteps / (movingSeconds / 60.0)
        : null;
    final avgPaceSecPerKm = (distanceM >= 100 && movingSeconds > 0)
        ? movingSeconds / (distanceM / 1000.0)
        : null;

    final joggingSummary = JoggingAnalyticsSummary(
      totalSteps: totalSteps,
      averageStepsPerSession: (totalSteps / samples.length).round(),
      cadenceSpm: cadenceSpm,
      averagePaceSecPerKm: avgPaceSecPerKm,
      usedStepEstimate: usedStepEstimate,
      paceZones: <JoggingPaceZone>[
        JoggingPaceZone(
          label: 'Santai',
          rangeHint: '>7:00 /km',
          seconds: easySec,
          distanceM: easyDist,
        ),
        JoggingPaceZone(
          label: 'Sedang',
          rangeHint: '5:30-7:00',
          seconds: tempoSec,
          distanceM: tempoDist,
        ),
        JoggingPaceZone(
          label: 'Cepat',
          rangeHint: '<5:30 /km',
          seconds: briskSec,
          distanceM: briskDist,
        ),
      ],
    );

    return HikeAnalytics(
      sampleCount: samples.length,
      distanceM: distanceM,
      movingSeconds: movingSeconds,
      elevationGainM: elevationGainM,
      slopePaces: <SlopePace>[
        for (final kind in SlopeKind.values)
          SlopePace(
            kind: kind,
            distanceM: slopeDistance[kind]!,
            movingSeconds: slopeSeconds[kind]!,
          ),
      ],
      verticalSpeedMPerHour: verticalSpeed,
      records: records,
      fatigue: hasFatigue
          ? FatigueAnalysis(
              firstHalfSecondsPerKm: firstSeconds / (firstDistance / 1000),
              secondHalfSecondsPerKm: secondSeconds / (secondDistance / 1000),
              sessionsUsed: fatigueSessions,
            )
          : const FatigueAnalysis.empty(),
      jogging: joggingSummary,
    );
  }

  static List<PersonalRecord> _records(List<HikeSample> samples) {
    if (samples.isEmpty) return const <PersonalRecord>[];
    var longest = samples.first;
    var highestGain = samples.first;
    var longestTime = samples.first;
    for (final sample in samples) {
      if (sample.session.distanceM > longest.session.distanceM) {
        longest = sample;
      }
      if (sample.session.elevationGainM > highestGain.session.elevationGainM) {
        highestGain = sample;
      }
      if (sample.session.movingSeconds > longestTime.session.movingSeconds) {
        longestTime = sample;
      }
    }
    return <PersonalRecord>[
      PersonalRecord(
        label: 'Jarak terjauh',
        value: '${(longest.session.distanceM / 1000).toStringAsFixed(1)} km',
        occurredAtUtc: longest.session.startedAtUtc,
      ),
      PersonalRecord(
        label: 'Elevasi terbesar',
        value: '${highestGain.session.elevationGainM.round()} m',
        occurredAtUtc: highestGain.session.startedAtUtc,
      ),
      PersonalRecord(
        label: 'Durasi bergerak',
        value:
            '${(longestTime.session.movingSeconds / 3600).toStringAsFixed(1)} jam',
        occurredAtUtc: longestTime.session.startedAtUtc,
      ),
    ];
  }

  /// Membagi jarak sesi menjadi dua paruh dan menjumlahkan waktu berjalan.
  ///
  /// Sesi tanpa titik cukup atau tanpa pergerakan dilewati; jeda lebih dari
  /// 120 detik tidak dihitung supaya istirahat panjang tidak dianggap
  /// "melambat".
  static ({_Half first, _Half second})? _halves(HikeSample sample) {
    final points = sample.points;
    if (points.length < 10) return null;
    final cumulative = <double>[0];
    for (var i = 1; i < points.length; i++) {
      cumulative.add(
        cumulative.last +
            distanceMeters(points[i - 1].position, points[i].position),
      );
    }
    final total = cumulative.last;
    if (total < 500) return null;
    final middle = total / 2;
    var firstDistance = 0.0;
    var firstSeconds = 0;
    var secondDistance = 0.0;
    var secondSeconds = 0;
    for (var i = 1; i < points.length; i++) {
      final seconds = points[i]
              .timestampUtc
              .difference(points[i - 1].timestampUtc)
              .inMilliseconds /
          1000;
      if (seconds <= 0 || seconds > 120) continue;
      final segment = cumulative[i] - cumulative[i - 1];
      final midpoint = (cumulative[i] + cumulative[i - 1]) / 2;
      if (midpoint <= middle) {
        firstDistance += segment;
        firstSeconds += seconds.round();
      } else {
        secondDistance += segment;
        secondSeconds += seconds.round();
      }
    }
    if (firstDistance <= 0 || secondDistance <= 0) return null;
    return (
      first: _Half(firstDistance, firstSeconds),
      second: _Half(secondDistance, secondSeconds),
    );
  }
}

class _Half {
  const _Half(this.distanceM, this.seconds);

  final double distanceM;
  final int seconds;

  double get secondsPerKm => seconds / (distanceM / 1000);
}

/// Median pace jelajah pribadi dalam km/jam dari sesi selesai.
///
/// Median dipakai agar satu rekaman yang meloncat tidak menggeser estimasi.
/// Nilai di luar 1–8 km/jam diabaikan sebagai galat GPS.
double? personalPaceKmh(List<TrackingSession> sessions) {
  final paces = <double>[];
  for (final session in sessions) {
    if (session.status != TrackingSessionStatus.completed) continue;
    if (session.distanceM < 500 || session.movingSeconds < 300) continue;
    final pace = (session.distanceM / 1000) / (session.movingSeconds / 3600);
    if (pace < 1 || pace > 8) continue;
    paces.add(pace);
  }
  if (paces.isEmpty) return null;
  paces.sort();
  final middle = paces.length ~/ 2;
  if (paces.length.isOdd) return paces[middle];
  return (paces[middle - 1] + paces[middle]) / 2;
}

/// Jarak jalur dari titik rute.
double routeDistanceM(List<LatLng> points) {
  var total = 0.0;
  for (var i = 1; i < points.length; i++) {
    total += distanceMeters(points[i - 1], points[i]);
  }
  return total;
}

/// Titik tengah rute, dipakai menghitung matahari terbenam.
LatLng? routeCenter(List<LatLng> points) {
  if (points.isEmpty) return null;
  var lat = 0.0;
  var lon = 0.0;
  for (final point in points) {
    lat += point.lat;
    lon += point.lon;
  }
  return LatLng(lat / points.length, lon / points.length);
}

({DateTime? sunrise, DateTime? sunset}) _estimateSolarTimes({
  required DateTime dateLocal,
  required double latitude,
  required double longitude,
  int? utcOffsetHours,
}) {
  final date = DateTime(dateLocal.year, dateLocal.month, dateLocal.day);
  final dayOfYear = date.difference(DateTime(date.year)).inDays + 1;
  final declinationDeg =
      -23.44 * math.cos(2 * math.pi * (dayOfYear + 10) / 365);
  final latitudeRad = latitude * math.pi / 180;
  final declinationRad = declinationDeg * math.pi / 180;
  final cosHourAngle = (math.sin(-0.833 * math.pi / 180) -
          math.sin(latitudeRad) * math.sin(declinationRad)) /
      (math.cos(latitudeRad) * math.cos(declinationRad));
  if (cosHourAngle < -1 || cosHourAngle > 1) {
    return (sunrise: null, sunset: null);
  }
  final hourAngleDeg = math.acos(cosHourAngle) * 180 / math.pi;

  final b = 2 * math.pi * (dayOfYear - 81) / 364;
  final equationOfTimeMinutes =
      9.87 * math.sin(2 * b) - 7.53 * math.cos(b) - 1.5 * math.sin(b);
  final offsetHours =
      utcOffsetHours?.toDouble() ?? (dateLocal.timeZoneOffset.inMinutes / 60);
  final solarNoonHours =
      12 - equationOfTimeMinutes / 60 - (longitude - 15 * offsetHours) / 15;
  final sunriseHours = solarNoonHours - hourAngleDeg / 15;
  final sunsetHours = solarNoonHours + hourAngleDeg / 15;
  final baseDay = DateTime(date.year, date.month, date.day);
  return (
    sunrise: baseDay.add(Duration(minutes: (sunriseHours * 60).round())),
    sunset: baseDay.add(Duration(minutes: (sunsetHours * 60).round())),
  );
}

/// Perkiraan matahari terbit lokal (NOAA) sesuai koordinat & zona waktu gunung.
DateTime? estimatedSunrise({
  required DateTime dateLocal,
  required double latitude,
  required double longitude,
  int? utcOffsetHours,
}) =>
    _estimateSolarTimes(
      dateLocal: dateLocal,
      latitude: latitude,
      longitude: longitude,
      utcOffsetHours: utcOffsetHours,
    ).sunrise;

/// Perkiraan matahari terbenam lokal dengan rumus NOAA sederhana.
///
/// Akurasi beberapa menit; nilai selalu ditampilkan sebagai "perkiraan".
/// Null berarti matahari tidak terbenam pada tanggal itu (kutub).
DateTime? estimatedSunset({
  required DateTime dateLocal,
  required double latitude,
  required double longitude,
  int? utcOffsetHours,
}) =>
    _estimateSolarTimes(
      dateLocal: dateLocal,
      latitude: latitude,
      longitude: longitude,
      utcOffsetHours: utcOffsetHours,
    ).sunset;
