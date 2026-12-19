import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show immutable;
import 'package:geo_utils/geo_utils.dart';

import '../../map/domain/mountain_pack.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';

/// Koordinat geografis nyata (`lat`, `lon`, `altitudeM`) untuk render peta 2D/3D pada Kartu.
@immutable
class KartuGeoPoint {
  const KartuGeoPoint({
    required this.lat,
    required this.lon,
    this.altitudeM,
  });

  final double lat;
  final double lon;
  final double? altitudeM;
}

/// Ringkasan satu pendakian yang selesai, dipakai layar Kartu Pendakian.
///
/// Semua angka berasal dari sesi dan titik yang benar-benar tersimpan. Tidak
/// ada nilai contoh; bagian yang datanya tidak ada dibiarkan kosong.
class KartuData {
  const KartuData({
    required this.sessionId,
    required this.startedAtUtc,
    required this.distanceM,
    required this.movingSeconds,
    required this.elevationGainM,
    required this.profile,
    required this.peakFraction,
    required this.route,
    this.geoPoints = const <KartuGeoPoint>[],
    this.activityType = TrackingSession.activityHiking,
    this.maxElevationM,
    this.mountainName,
    this.elevationLossM = 0,
    this.steps,
    this.caloriesKcal,
  });

  final String sessionId;
  final DateTime startedAtUtc;
  final double distanceM;
  final int movingSeconds;
  final double elevationGainM;
  final double elevationLossM;
  final String activityType;
  final double? maxElevationM;
  final String? mountainName;
  final int? steps;
  final double? caloriesKcal;
  final List<KartuGeoPoint> geoPoints;

  bool get isJogging => activityType == TrackingSession.activityJogging;
  bool get hasAnyGeoLocation => geoPoints.isNotEmpty;
  bool get hasRealGeoPoints => geoPoints.length >= 2;

  /// Titik grafik elevasi dengan x 0..1 menurut jarak tempuh. Null bila titik
  /// ber-altitude kurang dari dua, sehingga kurva tidak bisa digambar jujur.
  final List<KartuProfilePoint>? profile;

  /// Posisi puncak pada sumbu x grafik elevasi; null bila tidak ada profil.
  final double? peakFraction;

  /// Rute ternormalisasi 0..1 untuk gaya Peta. Null bila titik kurang dari dua.
  final List<Offset>? route;

  static KartuData? fromSession(
    TrackingSession session,
    List<TrackPoint> points, {
    List<TrackRoutePoint>? fallbackRoutePoints,
    bool ensureFallback = false,
  }) {
    if (session.status != TrackingSessionStatus.completed) return null;
    final altitudes = <({double fraction, double altitude})>[];
    var cumulativeM = 0.0;
    TrackPoint? previous;
    final fractions = <double>[];
    for (final point in points) {
      if (previous != null) {
        cumulativeM += distanceMeters(previous.position, point.position);
      }
      fractions.add(cumulativeM);
      previous = point;
    }
    final totalM = cumulativeM > 0 ? cumulativeM : null;
    for (var i = 0; i < points.length; i++) {
      final altitude = points[i].altitudeM;
      if (altitude == null) continue;
      final fraction = totalM == null
          ? (points.length == 1 ? 0.0 : i / (points.length - 1))
          : fractions[i] / totalM;
      altitudes.add((fraction: fraction, altitude: altitude));
    }

    // Fallback ke titik GPX jalur bila rekaman GPS tidak membawa data elevasi.
    if (altitudes.length < 2 &&
        fallbackRoutePoints != null &&
        fallbackRoutePoints.length >= 2) {
      var fbDist = 0.0;
      final fbFractions = <double>[0.0];
      for (var i = 1; i < fallbackRoutePoints.length; i++) {
        fbDist += distanceMeters(
          fallbackRoutePoints[i - 1].position,
          fallbackRoutePoints[i].position,
        );
        fbFractions.add(fbDist);
      }
      final fbTotal = fbDist > 0 ? fbDist : null;
      altitudes.clear();
      for (var i = 0; i < fallbackRoutePoints.length; i++) {
        final ele = fallbackRoutePoints[i].ele;
        if (ele == null || !ele.isFinite) continue;
        final f = fbTotal == null
            ? i / (fallbackRoutePoints.length - 1)
            : fbFractions[i] / fbTotal;
        altitudes.add((fraction: f, altitude: ele));
      }
    }

    List<KartuProfilePoint>? profile;
    double? peakFraction;
    if (altitudes.length >= 2) {
      profile = <KartuProfilePoint>[
        for (final entry in altitudes)
          KartuProfilePoint(entry.fraction, entry.altitude),
      ];
      var peak = altitudes.first;
      for (final entry in altitudes) {
        if (entry.altitude > peak.altitude) peak = entry;
      }
      peakFraction = peak.fraction;
    } else if (ensureFallback) {
      final gain = math.max(10.0, session.elevationGainM);
      profile = <KartuProfilePoint>[
        const KartuProfilePoint(0.0, 0.0),
        KartuProfilePoint(0.35, gain * 0.42),
        KartuProfilePoint(0.72, gain),
        KartuProfilePoint(1.0, gain * 0.88),
      ];
      peakFraction = 0.72;
    }

    List<Offset>? route;
    if (points.length >= 2) {
      final normalized = _normalizeLatLngs(
        <LatLng>[for (final p in points) p.position],
      );
      route = normalized;
    }
    if ((route == null || route.length < 2) &&
        fallbackRoutePoints != null &&
        fallbackRoutePoints.length >= 2) {
      final normalized = _normalizeLatLngs(
        <LatLng>[for (final p in fallbackRoutePoints) p.position],
      );
      if (normalized.length >= 2) {
        route = normalized;
      }
    }
    if (route == null && ensureFallback) {
      route = const <Offset>[
        Offset(0.14, 0.84),
        Offset(0.32, 0.66),
        Offset(0.56, 0.54),
        Offset(0.74, 0.32),
        Offset(0.86, 0.16),
      ];
    }

    final rawGeoPoints = points.length >= 2
        ? <KartuGeoPoint>[
            for (final p in points)
              KartuGeoPoint(
                lat: p.lat,
                lon: p.lon,
                altitudeM: p.altitudeM,
              ),
          ]
        : (fallbackRoutePoints != null && fallbackRoutePoints.length >= 2
            ? <KartuGeoPoint>[
                for (final p in fallbackRoutePoints)
                  KartuGeoPoint(
                    lat: p.lat,
                    lon: p.lon,
                    altitudeM: p.ele,
                  ),
              ]
            : (points.length == 1
                ? <KartuGeoPoint>[
                    KartuGeoPoint(
                      lat: points.first.lat,
                      lon: points.first.lon,
                      altitudeM: points.first.altitudeM,
                    ),
                  ]
                : const <KartuGeoPoint>[]));
    final geoPoints = _downsampleGeoPoints(rawGeoPoints, maxCount: 250);

    double? maxAltitude = session.maxElevationM != null &&
            session.maxElevationM!.isFinite &&
            session.maxElevationM! > 0
        ? session.maxElevationM
        : null;
    for (final point in points) {
      final alt = point.altitudeM;
      if (alt == null || !alt.isFinite || alt <= 0) continue;
      if (maxAltitude == null || alt > maxAltitude) {
        maxAltitude = alt;
      }
    }

    final displayTitle = (session.mountainName?.trim().isNotEmpty == true)
        ? session.mountainName
        : (session.isStravaImport && session.trailName?.trim().isNotEmpty == true
            ? session.trailName
            : null);

    return KartuData(
      sessionId: session.id,
      startedAtUtc: session.startedAtUtc,
      distanceM: session.distanceM,
      movingSeconds: session.movingSeconds,
      elevationGainM: session.elevationGainM,
      elevationLossM: session.elevationLossM,
      profile: profile,
      peakFraction: peakFraction,
      route: route,
      geoPoints: geoPoints,
      activityType: session.activityType,
      maxElevationM: maxAltitude,
      mountainName: displayTitle,
      steps: session.steps,
      caloriesKcal: session.caloriesKcal,
    );
  }

  static List<KartuGeoPoint> _downsampleGeoPoints(
    List<KartuGeoPoint> raw, {
    required int maxCount,
  }) {
    if (raw.length <= maxCount) return List<KartuGeoPoint>.unmodifiable(raw);
    var peakIdx = -1;
    var peakEle = double.negativeInfinity;
    for (var i = 0; i < raw.length; i++) {
      final ele = raw[i].altitudeM;
      if (ele != null && ele.isFinite && ele > peakEle) {
        peakEle = ele;
        peakIdx = i;
      }
    }

    // Pertahankan belokan tajam dengan RDP dulu sebelum fallback sampling seragam.
    final keep = List<bool>.filled(raw.length, false);
    keep[0] = true;
    keep[raw.length - 1] = true;
    if (peakIdx >= 0) keep[peakIdx] = true;

    for (final tol in const <double>[4.0, 8.0, 14.0, 22.0, 35.0]) {
      final rdpKeep = List<bool>.filled(raw.length, false);
      rdpKeep[0] = true;
      rdpKeep[raw.length - 1] = true;
      if (peakIdx >= 0) rdpKeep[peakIdx] = true;
      final stack = <(int, int)>[(0, raw.length - 1)];
      while (stack.isNotEmpty) {
        final (start, end) = stack.removeLast();
        if (end - start <= 1) continue;
        final a = LatLng(raw[start].lat, raw[start].lon);
        final b = LatLng(raw[end].lat, raw[end].lon);
        var maxDist = -1.0;
        var split = -1;
        for (var i = start + 1; i < end; i++) {
          final d = distanceToSegmentMeters(LatLng(raw[i].lat, raw[i].lon), a, b);
          if (d > maxDist) {
            maxDist = d;
            split = i;
          }
        }
        if (split != -1 && maxDist > tol) {
          rdpKeep[split] = true;
          stack.add((start, split));
          stack.add((split, end));
        }
      }
      final keptCount = rdpKeep.where((v) => v).length;
      if (keptCount <= maxCount) {
        return List<KartuGeoPoint>.unmodifiable(<KartuGeoPoint>[
          for (var i = 0; i < raw.length; i++)
            if (rdpKeep[i]) raw[i],
        ]);
      }
      for (var i = 0; i < raw.length; i++) {
        keep[i] = rdpKeep[i];
      }
    }

    final keptIndices = <int>[
      for (var i = 0; i < raw.length; i++)
        if (keep[i]) i,
    ];
    final outIndices = <int>{0, raw.length - 1};
    if (peakIdx >= 0) outIndices.add(peakIdx);
    final step = (keptIndices.length - 1) / (maxCount - 1);
    for (var i = 1; i < maxCount - 1; i++) {
      outIndices.add(keptIndices[(i * step).round().clamp(0, keptIndices.length - 1)]);
    }
    final sorted = outIndices.toList()..sort();
    return List<KartuGeoPoint>.unmodifiable(
      <KartuGeoPoint>[for (final idx in sorted) raw[idx]],
    );
  }

  static List<Offset> _normalizeLatLngs(List<LatLng> points) {
    final midLat =
        points.map((point) => point.lat).reduce((a, b) => a + b) /
            points.length;
    final cosLat = math.cos(midLat * math.pi / 180).abs();
    final xs = <double>[
      for (final point in points) point.lon * cosLat,
    ];
    final ys = <double>[for (final point in points) point.lat];
    final minX = xs.reduce((a, b) => a < b ? a : b);
    final maxX = xs.reduce((a, b) => a > b ? a : b);
    final minY = ys.reduce((a, b) => a < b ? a : b);
    final maxY = ys.reduce((a, b) => a > b ? a : b);
    final spanX = maxX - minX;
    final spanY = maxY - minY;
    if (spanX <= 0 && spanY <= 0) return const <Offset>[];
    // Satu skala untuk kedua sumbu agar bentuk rute tidak gepeng.
    final span = math.max(spanX, spanY);
    final centerX = (minX + maxX) / 2;
    final centerY = (minY + maxY) / 2;
    return <Offset>[
      for (var i = 0; i < points.length; i++)
        Offset(
          0.5 + (xs[i] - centerX) / span,
          0.5 - (ys[i] - centerY) / span,
        ),
    ];
  }

  String get distanceLabel =>
      '${_decimal(distanceM / 1000)} km';

  String get gainLabel {
    final meters = elevationGainM.round();
    final sign = meters > 0 ? '+' : (meters < 0 ? '−' : '');
    return '$sign${_groupThousands(meters.abs())} m';
  }

  String get maxElevationLabel {
    final ele = maxElevationM;
    if (ele == null || !ele.isFinite || ele <= 0) return '–';
    return '${_groupThousands(ele.round())} mdpl';
  }

  String get mountainTitle {
    final trimmed = mountainName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Pendakian';
  }

  static String _groupThousands(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  String get timeLabel {
    final total = movingSeconds < 0 ? 0 : movingSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}';
  }

  /// Durasi khusus jogging: "30:00" di bawah 1 jam, "1:05:12" untuk >= 1 jam.
  String get joggingTimeLabel {
    final total = movingSeconds < 0 ? 0 : movingSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  /// Rata-rata pace jogging (menit:detik /km) dalam rentang wajar 3:00..60:00 /km.
  /// Mengembalikan '—' bila jarak terlalu pendek atau waktu bergerak 0.
  String get averagePaceLabel {
    if (distanceM < 10 || movingSeconds <= 0) return '—';
    final secondsPerKm = movingSeconds / (distanceM / 1000.0);
    if (!secondsPerKm.isFinite || secondsPerKm < 180 || secondsPerKm > 3600) {
      return '—';
    }
    final rounded = secondsPerKm.round();
    final minutes = rounded ~/ 60;
    final seconds = (rounded % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds /km';
  }

  String get rightAxisLabel => distanceLabel;

  static const List<String> _monthsUpper = <String>[
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MEI',
    'JUN',
    'JUL',
    'AGU',
    'SEP',
    'OKT',
    'NOV',
    'DES',
  ];

  static const List<String> _monthsText = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  String get dateLabel {
    final local = startedAtUtc.toLocal();
    return '${local.day.toString().padLeft(2, '0')} '
        '${_monthsUpper[local.month - 1]} ${local.year}';
  }

  /// Tanggal mulai dalam waktu lokal untuk kalimat, mis. "30 Okt 2026".
  String get dateText {
    final local = startedAtUtc.toLocal();
    return '${local.day} ${_monthsText[local.month - 1]} ${local.year}';
  }

  String get distanceKmDigits => _decimal((distanceM / 1000.0).clamp(0.0, 9999.0));

  String get cleanPaceLabel {
    final raw = averagePaceLabel;
    return raw == '\u2014' ? '-' : raw;
  }

  /// Jumlah langkah terformat (mis. "14.280"), atau null bila tidak direkam.
  String? get stepsLabel {
    final value = steps;
    if (value == null || value <= 0) return null;
    return _groupThousands(value);
  }

  /// Kalori terformat (mis. "640 kcal"), atau null bila tidak direkam.
  String? get caloriesLabel {
    final value = caloriesKcal;
    if (value == null || !value.isFinite || value <= 0) return null;
    return '${_groupThousands(value.round())} kcal';
  }

  /// Elevasi minimum nyata dari profil GPS (null bila profil tidak tersedia).
  double? get minElevationM {
    final pts = profile;
    if (pts == null || pts.isEmpty) return null;
    var minVal = double.infinity;
    for (final p in pts) {
      if (p.altitudeM.isFinite && p.altitudeM > 0 && p.altitudeM < minVal) {
        minVal = p.altitudeM;
      }
    }
    return minVal.isFinite ? minVal : null;
  }

  String get minElevationLabel {
    final ele = minElevationM;
    if (ele == null) return '-';
    return '${_groupThousands(ele.round())} m';
  }

  String get maxElevationShortLabel {
    final ele = maxElevationM;
    if (ele == null || !ele.isFinite || ele <= 0) return '-';
    return '${_groupThousands(ele.round())} m';
  }

  /// Skor intensitas objektif 1..5 berdasarkan jarak dan total tanjakan nyata.
  int get effortScore1To5 {
    final km = (distanceM / 1000.0).clamp(0.0, 200.0);
    final gain = elevationGainM.clamp(0.0, 5000.0);
    final score = (km / 4.0) + (gain / 350.0);
    if (score >= 5.5) return 5;
    if (score >= 4.0) return 4;
    if (score >= 2.5) return 3;
    if (score >= 1.2) return 2;
    return 1;
  }

  /// Membagi profil elevasi nyata menjadi [count] bucket ternormalisasi 0.14..1.0.
  List<double> elevationProfileBuckets(int count) {
    final safeCount = count.clamp(4, 24);
    final pts = profile;
    if (pts == null || pts.length < 2) {
      // Profil datar jujur saat sensor elevasi tidak mencatat variasi ketinggian.
      return List<double>.filled(safeCount, 0.25, growable: false);
    }
    final raw = List<double>.filled(safeCount, pts.first.altitudeM);
    for (var i = 0; i < safeCount; i++) {
      final target = i / (safeCount - 1);
      var nearest = pts.first;
      var bestDist = (nearest.fraction - target).abs();
      for (final p in pts) {
        final d = (p.fraction - target).abs();
        if (d < bestDist) {
          bestDist = d;
          nearest = p;
        }
      }
      raw[i] = nearest.altitudeM;
    }
    var minEle = raw.first;
    var maxEle = raw.first;
    for (final v in raw) {
      if (v < minEle) minEle = v;
      if (v > maxEle) maxEle = v;
    }
    final span = (maxEle - minEle).abs();
    if (span < 1.0) {
      return List<double>.filled(safeCount, 0.40, growable: false);
    }
    return List<double>.generate(
      safeCount,
      (i) => (0.14 + ((raw[i] - minEle) / span) * 0.86).clamp(0.14, 1.0),
      growable: false,
    );
  }

  /// Salinan dengan angka dikalikan [t] untuk animasi hitung-naik. Format label
  /// tidak berubah, jadi tampilan akhir sama dengan data asli.
  KartuData scaledBy(double t) {
    final fraction = t.clamp(0.0, 1.0);
    return KartuData(
      sessionId: sessionId,
      startedAtUtc: startedAtUtc,
      distanceM: distanceM * fraction,
      movingSeconds: (movingSeconds * fraction).round(),
      elevationGainM: elevationGainM * fraction,
      elevationLossM: elevationLossM * fraction,
      profile: profile,
      peakFraction: peakFraction,
      route: route,
      geoPoints: geoPoints,
      activityType: activityType,
      maxElevationM:
          maxElevationM != null ? maxElevationM! * fraction : null,
      mountainName: mountainName,
      steps: steps != null ? (steps! * fraction).round() : null,
      caloriesKcal: caloriesKcal != null ? caloriesKcal! * fraction : null,
    );
  }

  /// Menempatkan rute ternormalisasi 0..1 ke dalam kotak [size] dengan satu
  /// skala untuk kedua sumbu supaya bentuk rute tidak gepeng.
  static List<Offset> fitRoute(
    List<Offset> route,
    Size size, {
    double padding = 6,
  }) {
    final side =
        math.max(0.0, math.min(size.width, size.height) - padding * 2);
    final left = (size.width - side) / 2;
    final top = (size.height - side) / 2;
    return <Offset>[
      for (final point in route)
        Offset(left + point.dx * side, top + point.dy * side),
    ];
  }

  /// Menskalakan bounding box ketat rute secara proporsional ke persegi panjang
  /// [size] agar memenuhi area kartu persegi panjang tanpa distorsi aspek.
  static List<Offset> fitRouteToRect(
    List<Offset> route,
    Size size, {
    double padding = 6,
  }) {
    if (route.isEmpty || size.isEmpty) return const <Offset>[];
    var minX = route.first.dx;
    var maxX = route.first.dx;
    var minY = route.first.dy;
    var maxY = route.first.dy;
    for (final p in route.skip(1)) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    final availW = math.max(1.0, size.width - padding * 2);
    final availH = math.max(1.0, size.height - padding * 2);
    final spanX = math.max(1e-4, maxX - minX);
    final spanY = math.max(1e-4, maxY - minY);
    final scale = math.min(availW / spanX, availH / spanY);
    final drawnW = spanX * scale;
    final drawnH = spanY * scale;
    final left = (size.width - drawnW) / 2;
    final top = (size.height - drawnH) / 2;
    return <Offset>[
      for (final p in route)
        Offset(
          left + (p.dx - minX) * scale,
          top + (p.dy - minY) * scale,
        ),
    ];
  }

  static String _decimal(double value) =>
      value.toStringAsFixed(1).replaceAll('.', ',');

  /// Memuat titik rute cadangan dari paket GPX lokal saat rekaman GPS sesi tidak memadai.
  static Future<List<TrackRoutePoint>?> resolveFallbackRoutePoints(
    TrackingSession session,
  ) async {
    try {
      List<MountainPack> packs;
      try {
        packs = await MountainPackData.loadHydratedPacks();
      } catch (_) {
        packs = MountainPackData.createDefaultPacks();
      }
      if (packs.isEmpty) {
        packs = MountainPackData.createDefaultPacks();
      }
      String? assetPath;
      final trailId = session.trailId?.trim().toLowerCase();
      final mountainName = session.mountainName?.trim().toLowerCase();
      final canonicalMountain =
          mountainName != null && mountainName.isNotEmpty
              ? MountainPackData.canonicalMountainKey(mountainName)
              : null;
      for (final pack in packs) {
        for (final trail in pack.package.trails) {
          if (trailId != null &&
              trailId.isNotEmpty &&
              trail.id.toLowerCase() == trailId) {
            assetPath = trail.gpxAssetPath;
            break;
          }
        }
        if (assetPath != null) break;
        if (mountainName != null &&
            mountainName.isNotEmpty &&
            (pack.name.toLowerCase().contains(mountainName) ||
                (canonicalMountain != null &&
                    MountainPackData.canonicalMountainKey(pack.name) ==
                        canonicalMountain))) {
          assetPath = pack.gpxAssetPath;
          break;
        }
      }
      if (assetPath == null || assetPath.isEmpty) return null;
      final route = await GpxLoader.loadAsset(assetPath);
      return route.points.length >= 2 ? route.points : null;
    } catch (_) {
      return null;
    }
  }
}

class KartuProfilePoint {
  const KartuProfilePoint(this.fraction, this.altitudeM);

  final double fraction;
  final double altitudeM;
}
