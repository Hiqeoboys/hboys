import 'dart:math' as math;

import 'package:geo_utils/geo_utils.dart' show LatLng;

import '../../map/domain/indonesia_region_resolver.dart';
import '../../trails/domain/track_route.dart';
import 'hike_analytics.dart';
import 'plus_format.dart';

/// Satu baris garis waktu D3.
class ItineraryPoint {
  const ItineraryPoint({
    required this.label,
    required this.timeLocal,
    required this.detail,
    this.warning = false,
  });

  final String label;
  final DateTime timeLocal;
  final String detail;
  final bool warning;
}

/// Kecepatan tim untuk kalkulator estimasi pendakian lokal.
enum HikingPace {
  santai('Santai', 0.78),
  normal('Normal', 1.00),
  cepat('Cepat', 1.25);

  const HikingPace(this.label, this.speedFactor);

  final String label;
  final double speedFactor;
}

/// Beban carrier yang memengaruhi laju jalan, kebutuhan air, dan kalori.
enum CarrierLoad {
  ringan('Ringan', 1.00, 1.00, 1.00),
  sedang('Sedang', 0.88, 1.08, 1.18),
  berat('Berat', 0.76, 1.16, 1.38);

  const CarrierLoad(
    this.label,
    this.speedMultiplier,
    this.waterMultiplier,
    this.calorieMultiplier,
  );

  final String label;
  final double speedMultiplier;
  final double waterMultiplier;
  final double calorieMultiplier;
}

/// Titik estimasi waktu tiba per pos pada jalur pendakian.
class PostEtaItem {
  const PostEtaItem({
    required this.name,
    required this.distanceFromStartM,
    required this.etaLocal,
    this.elevationM,
    this.isSummit = false,
    this.isReturn = false,
    this.shortRest = Duration.zero,
    this.campRest = Duration.zero,
    this.departLocal,
    this.isCampPoint = false,
    this.note,
  });

  final String name;
  final double distanceFromStartM;
  final double? elevationM;
  final DateTime etaLocal;
  final bool isSummit;
  final bool isReturn;
  final Duration shortRest;
  final Duration campRest;
  final DateTime? departLocal;
  final bool isCampPoint;
  final String? note;
}

class _RouteNode {
  const _RouteNode({
    required this.name,
    required this.distanceM,
    required this.elevationM,
    required this.isIntermediatePost,
    required this.isSummit,
    required this.isCampCandidate,
  });

  final String name;
  final double distanceM;
  final double elevationM;
  final bool isIntermediatePost;
  final bool isSummit;
  final bool isCampCandidate;
}

/// Hasil kalkulator estimasi waktu & logistik pendakian adaptif berbasis
/// model segmen Naismith/Tobler, kelelahan elevasi (mdpl), jeda 20 mnt tiap pos,
/// dan deteksi cerdas pendakian Tektok vs Camp / berburu sunrise (~05:30).
class HikingPlanEstimate {
  const HikingPlanEstimate({
    required this.routeName,
    required this.trailName,
    required this.distanceM,
    required this.elevationGainM,
    required this.basecampElevationM,
    required this.summitElevationM,
    required this.pace,
    required this.load,
    required this.startLocal,
    required this.ascentMoving,
    required this.ascentBreaks,
    required this.ascentTotal,
    required this.summitRest,
    required this.descent,
    required this.totalRoundTrip,
    required this.summitArrivalLocal,
    required this.returnBasecampLocal,
    required this.sunsetLocal,
    required this.turnAroundLocal,
    required this.fitsBeforeSunset,
    required this.waterLiters,
    required this.caloriesKcal,
    required this.postEtas,
    required this.gear,
    this.isCampMountain = false,
    this.campRest = Duration.zero,
    this.summitAttackDepartLocal,
    this.sunriseLocal,
    this.timeZoneLabel = 'WIB',
    this.descentMoving = Duration.zero,
    this.descentBreaks = Duration.zero,
    this.intermediatePostCount = 0,
  });

  final String routeName;
  final String? trailName;
  final double distanceM;
  final double elevationGainM;
  final double basecampElevationM;
  final double summitElevationM;
  final HikingPace pace;
  final CarrierLoad load;
  final DateTime startLocal;
  final Duration ascentMoving;
  final Duration ascentBreaks;
  final Duration ascentTotal;
  final Duration summitRest;
  final Duration descent;
  final Duration totalRoundTrip;
  final DateTime summitArrivalLocal;
  final DateTime returnBasecampLocal;
  final DateTime? sunsetLocal;
  final DateTime? turnAroundLocal;
  final bool? fitsBeforeSunset;
  final double waterLiters;
  final int caloriesKcal;
  final List<PostEtaItem> postEtas;
  final List<String> gear;
  final bool isCampMountain;
  final Duration campRest;
  final DateTime? summitAttackDepartLocal;
  final DateTime? sunriseLocal;
  final String timeZoneLabel;
  final Duration descentMoving;
  final Duration descentBreaks;
  final int intermediatePostCount;

  static const Duration _postShortRest = Duration(minutes: 20);

  static bool _looksLikeBasecamp(String name) {
    final lower = name.toLowerCase();
    return lower.contains('basecamp') ||
        lower.contains('base camp') ||
        lower.contains('registrasi') ||
        lower.contains('loket') ||
        lower.contains('gerbang') ||
        lower.contains('pintu masuk') ||
        lower.contains('start');
  }

  static bool _looksLikeSummit(String name, String? symbol) {
    final lower = name.toLowerCase();
    final sym = symbol?.toLowerCase() ?? '';
    return lower.contains('puncak') ||
        lower.contains('summit') ||
        lower.contains('top') ||
        lower.contains('kawah') ||
        sym.contains('summit');
  }

  static bool _looksLikeCampCandidate(String name) {
    final lower = name.toLowerCase();
    return lower.contains('camp') ||
        lower.contains('kemah') ||
        lower.contains('tenda') ||
        lower.contains('shelter') ||
        lower.contains('sabana') ||
        lower.contains('plawangan') ||
        lower.contains('pelawangan') ||
        lower.contains('alun') ||
        lower.contains('kali mati') ||
        lower.contains('kalimati') ||
        lower.contains('rakum') ||
        lower.contains('ranukumbolo') ||
        lower.contains('pos terakhir');
  }

  static double _altitudeFatigueMultiplier(double midElevM) {
    if (midElevM <= 2200) return 1.0;
    if (midElevM <= 3000) {
      return 1.0 + ((midElevM - 2200.0) / 800.0) * 0.16;
    }
    return 1.16 + (((midElevM - 3000.0) / 1000.0) * 0.24).clamp(0.0, 0.36);
  }

  static Duration _segmentAscentDuration(
    _RouteNode a,
    _RouteNode b, {
    required double speedFactor,
  }) {
    final segDistM = math.max(50.0, b.distanceM - a.distanceM);
    final segDistKm = segDistM / 1000.0;
    final deltaEle = b.elevationM - a.elevationM;
    final gainM = math.max(0.0, deltaEle);
    final lossM = math.max(0.0, -deltaEle);
    final grade = (deltaEle / segDistM).clamp(-0.6, 0.6);

    final naismithHours =
        (segDistKm / 4.2) + (gainM / 480.0) + (lossM / 1200.0);
    final toblerSpeedKmh =
        (5.2 * math.exp(-3.5 * (grade + 0.05).abs())).clamp(0.45, 5.5);
    final toblerHours = segDistKm / toblerSpeedKmh;
    final baseHours = (naismithHours * 0.55) + (toblerHours * 0.45);

    final steepMultiplier = grade > 0.22
        ? 1.0 + ((grade - 0.22) * 1.15).clamp(0.0, 0.45)
        : 1.0;
    final midElevM = (a.elevationM + b.elevationM) * 0.5;
    final altMultiplier = _altitudeFatigueMultiplier(midElevM);

    final seconds = (baseHours * steepMultiplier * altMultiplier / speedFactor * 3600)
        .round()
        .clamp(180, 43200);
    return Duration(seconds: seconds);
  }

  static Duration _segmentDescentDuration(
    _RouteNode upper,
    _RouteNode lower, {
    required HikingPace pace,
    required CarrierLoad load,
  }) {
    final segDistM = math.max(50.0, (upper.distanceM - lower.distanceM).abs());
    final segDistKm = segDistM / 1000.0;
    final dropM = math.max(0.0, upper.elevationM - lower.elevationM);
    final reclimbM = math.max(0.0, lower.elevationM - upper.elevationM);
    final downhillGrade = -(dropM / segDistM).clamp(0.0, 0.6);

    // Laju turun lebih cepat daripada naik namun ditahan saat gradien sangat curam (>25%).
    final toblerDownKmh =
        (5.6 * math.exp(-3.5 * (downhillGrade + 0.05).abs())).clamp(0.75, 5.8);
    final baseDownHours =
        (segDistKm / toblerDownKmh) * 0.65 + (dropM / 1100.0) * 0.35 + (reclimbM / 500.0);
    final absGrade = (dropM / segDistM).clamp(0.0, 0.6);
    final steepBraking = absGrade > 0.25
        ? 1.0 + ((absGrade - 0.25) * 1.40).clamp(0.0, 0.55)
        : 1.0;
    final descentSpeedFactor =
        pace.speedFactor * load.speedMultiplier.clamp(0.78, 1.0);
    final seconds = (baseDownHours * steepBraking / descentSpeedFactor * 3600)
        .round()
        .clamp(120, 28800);
    return Duration(seconds: seconds);
  }

  static List<_RouteNode> _buildAscentNodes({
    required double safeDistM,
    required double basecampElevationM,
    required double summitElevationM,
    required List<TrackWaypoint> waypoints,
  }) {
    final nodes = <_RouteNode>[
      _RouteNode(
        name: 'Basecamp',
        distanceM: 0,
        elevationM: basecampElevationM,
        isIntermediatePost: false,
        isSummit: false,
        isCampCandidate: false,
      ),
    ];

    final sortedWps = List<TrackWaypoint>.from(waypoints)
      ..sort((a, b) => a.distanceFromStartM.compareTo(b.distanceFromStartM));

    var prevDist = 0.0;
    var prevEle = basecampElevationM;
    final intermediate = <_RouteNode>[];
    String summitName = 'Puncak';

    for (var i = 0; i < sortedWps.length; i++) {
      final wp = sortedWps[i];
      final rawDist = wp.distanceFromStartM.clamp(0.0, safeDistM);
      if (_looksLikeBasecamp(wp.name) && rawDist < math.min(250.0, safeDistM * 0.08)) {
        continue;
      }
      final isSummit = _looksLikeSummit(wp.name, wp.symbol) &&
          (i == sortedWps.length - 1 || rawDist >= safeDistM * 0.85);
      if (isSummit) {
        summitName = wp.name;
        continue;
      }
      if (rawDist >= safeDistM - 60.0) {
        continue;
      }
      final clampedDist = math.max(rawDist, prevDist + 60.0);
      if (clampedDist >= safeDistM - 40.0) continue;
      final interpEle = basecampElevationM +
          ((summitElevationM - basecampElevationM) * (clampedDist / safeDistM));
      final ele = wp.elevationM != null && wp.elevationM!.isFinite
          ? math.max(wp.elevationM!, prevEle - 120.0)
          : math.max(prevEle, interpEle);
      prevDist = clampedDist;
      prevEle = ele;
      intermediate.add(
        _RouteNode(
          name: wp.name,
          distanceM: clampedDist,
          elevationM: ele,
          isIntermediatePost: true,
          isSummit: false,
          isCampCandidate: _looksLikeCampCandidate(wp.name),
        ),
      );
    }

    if (intermediate.isEmpty) {
      final synthCount = safeDistM < 3500
          ? 1
          : safeDistM < 6500
              ? 2
              : safeDistM < 10000
                  ? 3
                  : 4;
      for (var i = 1; i <= synthCount; i++) {
        final frac = i / (synthCount + 1);
        final d = safeDistM * frac;
        final ele =
            basecampElevationM + (summitElevationM - basecampElevationM) * frac;
        intermediate.add(
          _RouteNode(
            name: 'Pos $i',
            distanceM: d,
            elevationM: ele,
            isIntermediatePost: true,
            isSummit: false,
            isCampCandidate: i == synthCount,
          ),
        );
      }
    }

    nodes.addAll(intermediate);
    nodes.add(
      _RouteNode(
        name: summitName,
        distanceM: safeDistM,
        elevationM: summitElevationM,
        isIntermediatePost: false,
        isSummit: true,
        isCampCandidate: false,
      ),
    );
    return nodes;
  }

  static HikingPlanEstimate calculate({
    required String routeName,
    String? trailName,
    required double distanceM,
    required double elevationGainM,
    required double basecampElevationM,
    required double summitElevationM,
    required DateTime startLocal,
    required HikingPace pace,
    required CarrierLoad load,
    LatLng? centerCoord,
    List<TrackWaypoint> waypoints = const <TrackWaypoint>[],
    Duration summitRest = const Duration(minutes: 45),
  }) {
    final safeDistM = distanceM < 100 ? 100.0 : distanceM;
    final effectiveGainM = elevationGainM > 0
        ? elevationGainM
        : math.max(100.0, summitElevationM - basecampElevationM);
    final effectiveSummitM = math.max(
      summitElevationM,
      basecampElevationM + effectiveGainM,
    );

    final start = DateTime(
      startLocal.year,
      startLocal.month,
      startLocal.day,
      startLocal.hour,
      startLocal.minute,
    );

    final tz = centerCoord != null
        ? IndonesiaRegionResolver.resolveTimeZone(
            longitude: centerCoord.lon,
            latitude: centerCoord.lat,
          )
        : IndonesiaTimeZone.wib;

    final nodes = _buildAscentNodes(
      safeDistM: safeDistM,
      basecampElevationM: basecampElevationM,
      summitElevationM: effectiveSummitM,
      waypoints: waypoints,
    );

    final effectiveFactor = pace.speedFactor * load.speedMultiplier;
    final segmentAscentMoving = <Duration>[
      for (var i = 1; i < nodes.length; i++)
        _segmentAscentDuration(
          nodes[i - 1],
          nodes[i],
          speedFactor: effectiveFactor,
        ),
    ];
    final ascentMoving = Duration(
      seconds: segmentAscentMoving.fold<int>(0, (s, d) => s + d.inSeconds),
    );
    final intermediateCount = nodes.where((n) => n.isIntermediatePost).length;
    final baselineAscentWithShortBreaks = ascentMoving +
        Duration(minutes: _postShortRest.inMinutes * intermediateCount);

    // Bedakan gunung pendek/tektok vs gunung camp/tinggi secara cerdas.
    final isCampMountain =
        (effectiveSummitM >= 2700 && safeDistM >= 4500) ||
            (safeDistM >= 7000 && effectiveGainM >= 1000) ||
            baselineAscentWithShortBreaks >=
                const Duration(hours: 5, minutes: 30);

    // Simulasi jadwal awal naik tanpa camp panjang untuk mengevaluasi waktu tiba.
    final initialArrivals = <DateTime>[start];
    var cursor = start;
    for (var i = 1; i < nodes.length; i++) {
      cursor = cursor.add(segmentAscentMoving[i - 1]);
      initialArrivals.add(cursor);
      if (nodes[i].isIntermediatePost) {
        cursor = cursor.add(_postShortRest);
      }
    }

    int? campNodeIndex;
    Duration campRest = Duration.zero;
    DateTime? summitAttackDepart;
    DateTime? sunriseLocal;

    if (isCampMountain && intermediateCount >= 1) {
      var candidateIdx = nodes.length - 2; // Default: pos terakhir sebelum puncak
      for (var i = nodes.length - 2; i >= 1; i--) {
        if (nodes[i].isCampCandidate) {
          candidateIdx = i;
          break;
        }
      }

      final campArrival = initialArrivals[candidateIdx];
      final naiveSummitArrival = initialArrivals.last;

      // Hitung durasi summit attack dari camp ke puncak (termasuk rest pos antara jika ada).
      var attackSeconds = 0;
      for (var i = candidateIdx + 1; i < nodes.length; i++) {
        attackSeconds += segmentAscentMoving[i - 1].inSeconds;
        if (nodes[i].isIntermediatePost) {
          attackSeconds += _postShortRest.inSeconds;
        }
      }
      final attackDuration = Duration(seconds: attackSeconds);

      final campHitsEveningOrNight =
          (campArrival.hour >= 15 || campArrival.hour < 3) ||
              ((naiveSummitArrival.hour >= 20 || naiveSummitArrival.hour < 4) &&
                  campArrival.hour >= 13);

      if (campHitsEveningOrNight) {
        final morningDate = campArrival.hour >= 12
            ? DateTime(
                campArrival.year,
                campArrival.month,
                campArrival.day + 1,
              )
            : DateTime(campArrival.year, campArrival.month, campArrival.day);
        final computedSunrise = centerCoord == null
            ? null
            : estimatedSunrise(
                dateLocal: morningDate,
                latitude: centerCoord.lat,
                longitude: centerCoord.lon,
                utcOffsetHours: tz.offsetHours,
              );
        sunriseLocal = computedSunrise ??
            DateTime(morningDate.year, morningDate.month, morningDate.day, 5, 30);

        // Target tiba di puncak tepat menjelang sunrise (~05:30 waktu lokal).
        final targetSummitArrival = computedSunrise != null
            ? computedSunrise.subtract(const Duration(minutes: 5))
            : sunriseLocal;
        final plannedDepart = targetSummitArrival.subtract(attackDuration);
        final diffCamp = plannedDepart.difference(campArrival);

        if (diffCamp >= const Duration(minutes: 90) &&
            diffCamp <= const Duration(hours: 15)) {
          campNodeIndex = candidateIdx;
          campRest = diffCamp;
          summitAttackDepart = plannedDepart;
        }
      }
    }

    // Susun jadwal final per pos setelah menyisipkan istirahat 20 mnt tiap pos & camp (bila ada).
    final postEtas = <PostEtaItem>[];
    var finalCursor = start;
    var totalAscentShortBreakSeconds = 0;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (i > 0) {
        finalCursor = finalCursor.add(segmentAscentMoving[i - 1]);
      }
      final etaAtNode = finalCursor;
      var nodeShortRest = Duration.zero;
      var nodeCampRest = Duration.zero;
      DateTime? depart;
      String? note;

      if (i == campNodeIndex) {
        nodeCampRest = campRest;
        finalCursor = finalCursor.add(campRest);
        depart = finalCursor;
        note = 'Camp · Summit attack ${formatClock(depart)} ${tz.label}';
      } else if (node.isIntermediatePost) {
        nodeShortRest = _postShortRest;
        totalAscentShortBreakSeconds += _postShortRest.inSeconds;
        finalCursor = finalCursor.add(_postShortRest);
        depart = finalCursor;
        note = 'Istirahat ${_postShortRest.inMinutes} mnt';
      }

      postEtas.add(
        PostEtaItem(
          name: node.name,
          distanceFromStartM: node.distanceM,
          elevationM: node.elevationM,
          etaLocal: etaAtNode,
          isSummit: node.isSummit,
          shortRest: nodeShortRest,
          campRest: nodeCampRest,
          departLocal: depart,
          isCampPoint: i == campNodeIndex,
          note: note,
        ),
      );
    }

    final ascentBreaks = Duration(seconds: totalAscentShortBreakSeconds);
    final summitArrival = finalCursor;
    final ascentTotal = ascentMoving + ascentBreaks + campRest;

    // Hitung waktu turun per segmen + istirahat proporsional di pos saat turun.
    var descentMovingSeconds = 0;
    for (var i = nodes.length - 1; i >= 1; i--) {
      descentMovingSeconds += _segmentDescentDuration(
        nodes[i],
        nodes[i - 1],
        pace: pace,
        load: load,
      ).inSeconds;
    }
    final descentMoving = Duration(seconds: descentMovingSeconds);
    final descentRestPerPostMin = intermediateCount == 0
        ? 0
        : (descentMovingSeconds / intermediateCount > 5400 ? 15 : 10);
    final descentBreaks = Duration(
      minutes: (descentRestPerPostMin * intermediateCount).clamp(0, 90),
    );
    final descent = descentMoving + descentBreaks;
    final totalRoundTrip = ascentTotal + summitRest + descent;
    final returnBasecamp = start.add(totalRoundTrip);

    if (sunriseLocal == null && centerCoord != null) {
      sunriseLocal = estimatedSunrise(
        dateLocal: summitArrival,
        latitude: centerCoord.lat,
        longitude: centerCoord.lon,
        utcOffsetHours: tz.offsetHours,
      );
    }

    final sunset = centerCoord == null
        ? null
        : estimatedSunset(
            dateLocal: returnBasecamp,
            latitude: centerCoord.lat,
            longitude: centerCoord.lon,
            utcOffsetHours: tz.offsetHours,
          );
    final turnAround = campRest > Duration.zero
        ? null
        : sunset?.subtract(descent).subtract(const Duration(minutes: 45));
    final fits = sunset == null
        ? null
        : !returnBasecamp.isAfter(sunset.add(const Duration(minutes: 15)));

    postEtas.add(
      PostEtaItem(
        name: 'Kembali ke Basecamp',
        distanceFromStartM: safeDistM * 2,
        elevationM: basecampElevationM,
        etaLocal: returnBasecamp,
        isReturn: true,
        note: 'Total PP ${formatDuration(totalRoundTrip.inSeconds)}',
      ),
    );

    // Logistik air & kalori menyesuaikan total durasi bergerak + bermalam camp.
    final activeMovingHours =
        (ascentMoving.inMinutes + descentMoving.inMinutes) / 60.0;
    final campExtraWater = campRest > Duration.zero ? 1.5 : 0.0;
    final rawLiters = (activeMovingHours * 0.55 * load.waterMultiplier) +
        (effectiveGainM / 1000.0 * 0.30) +
        campExtraWater;
    final waterLiters = ((rawLiters * 2.0).ceil() / 2.0).clamp(1.5, 14.0);
    final campExtraKcal = campRest > Duration.zero ? 700.0 : 0.0;
    final rawKcal = (activeMovingHours * 340.0 + effectiveGainM * 0.42) *
            load.calorieMultiplier +
        campExtraKcal;
    final caloriesKcal = ((rawKcal / 50.0).round() * 50).clamp(300, 14000);

    final formattedWater = formatDecimal(waterLiters);
    final gear = <String>[
      'Air minum min. $formattedWater liter & elektrolit',
      'Bekal logistik ±${groupDigits(caloriesKcal)} kkal',
      'Headlamp + baterai cadangan',
      if (campRest > Duration.zero || isCampMountain) ...<String>[
        'Tenda gunung, sleeping bag & matras',
        'Kompor portable & logistik camp malam/sarapan',
        'Jaket tebal / insulasi untuk suhu dini hari puncak',
      ] else
        'Jaket insulasi & jas hujan',
      'P3K pribadi & peluit darurat',
      if (safeDistM >= 7000)
        'Trekking pole untuk kurangi beban lutut saat turun',
      if (fits == false) 'Senter cadangan (perkiraan turun mendekati gelap)',
    ];

    return HikingPlanEstimate(
      routeName: routeName,
      trailName: trailName,
      distanceM: safeDistM,
      elevationGainM: effectiveGainM,
      basecampElevationM: basecampElevationM,
      summitElevationM: effectiveSummitM,
      pace: pace,
      load: load,
      startLocal: start,
      ascentMoving: ascentMoving,
      ascentBreaks: ascentBreaks,
      ascentTotal: ascentTotal,
      summitRest: summitRest,
      descent: descent,
      totalRoundTrip: totalRoundTrip,
      summitArrivalLocal: summitArrival,
      returnBasecampLocal: returnBasecamp,
      sunsetLocal: sunset,
      turnAroundLocal: turnAround,
      fitsBeforeSunset: fits,
      waterLiters: waterLiters,
      caloriesKcal: caloriesKcal,
      postEtas: List<PostEtaItem>.unmodifiable(postEtas),
      gear: List<String>.unmodifiable(gear),
      isCampMountain: isCampMountain,
      campRest: campRest,
      summitAttackDepartLocal: summitAttackDepart,
      sunriseLocal: sunriseLocal,
      timeZoneLabel: tz.label,
      descentMoving: descentMoving,
      descentBreaks: descentBreaks,
      intermediatePostCount: intermediateCount,
    );
  }

  String get summaryText {
    final buffer = StringBuffer()
      ..writeln('Itinerary $routeName (Hiqeo)')
      ..writeln(
        'Jarak naik: ${formatKm(distanceM)} · Tanjakan: +${groupDigits(elevationGainM.round())} m',
      )
      ..writeln(
        'Mode: ${campRest > Duration.zero ? 'Camp / Sunrise' : (isCampMountain ? 'Tektok / Lintas Gunung' : 'Tektok')} · Zona: $timeZoneLabel',
      )
      ..writeln('Kecepatan: ${pace.label} · Beban: ${load.label}')
      ..writeln('Mulai: ${formatClock(startLocal)} $timeZoneLabel')
      ..writeln(
        'Naik total: ${formatDuration(ascentTotal.inSeconds)} (jalan ${formatDuration(ascentMoving.inSeconds)}, istirahat pos ${formatDuration(ascentBreaks.inSeconds)})',
      );
    if (campRest > Duration.zero && summitAttackDepartLocal != null) {
      buffer.writeln(
        'Istirahat camp/tidur: ${formatDuration(campRest.inSeconds)} (berangkat summit attack ${formatClock(summitAttackDepartLocal!)} $timeZoneLabel)',
      );
    }
    buffer
      ..writeln(
        'Tiba puncak: ${formatClock(summitArrivalLocal)} $timeZoneLabel · Istirahat puncak: ${formatDuration(summitRest.inSeconds)}',
      )
      ..writeln(
        'Turun: ${formatDuration(descent.inSeconds)} (jalan ${formatDuration(descentMoving.inSeconds)}, istirahat pos ${formatDuration(descentBreaks.inSeconds)})',
      )
      ..writeln(
        'Total pulang-pergi: ${formatDuration(totalRoundTrip.inSeconds)} (kembali ${formatClock(returnBasecampLocal)} $timeZoneLabel)',
      );
    if (postEtas.isNotEmpty) {
      buffer.writeln('\nEstimasi waktu per pos:');
      for (final item in postEtas) {
        final elev = item.elevationM != null
            ? ' (${groupDigits(item.elevationM!.round())} mdpl)'
            : '';
        final noteSuffix =
            item.note != null && item.note!.isNotEmpty ? ' · ${item.note}' : '';
        buffer.writeln(
          '- ${item.name}$elev: ${formatClock(item.etaLocal)} $timeZoneLabel$noteSuffix',
        );
      }
    }
    buffer
      ..writeln('\nKebutuhan air: ${formatDecimal(waterLiters)} liter')
      ..writeln('Kebutuhan kalori: ${groupDigits(caloriesKcal)} kkal');
    if (gear.isNotEmpty) {
      buffer.writeln('\nRekomendasi perlengkapan:');
      for (final item in gear) {
        buffer.writeln('- $item');
      }
    }
    if (sunsetLocal != null) {
      buffer.writeln(
        '\nPerkiraan matahari terbenam: ${formatClock(sunsetLocal!)} $timeZoneLabel',
      );
    }
    return buffer.toString().trimRight();
  }
}

/// Estimasi perjalanan yang dihitung di perangkat dari kecepatan pribadi (legacy).
class RouteEstimate {
  const RouteEstimate({
    required this.routeName,
    required this.distanceM,
    required this.paceKmh,
    required this.startLocal,
    required this.arrivalLocal,
    required this.turnAroundLocal,
    required this.sunsetLocal,
    required this.fitsBeforeSunset,
    required this.ascent,
    required this.breaks,
    required this.summitRest,
    required this.descent,
    required this.timeline,
    required this.gear,
  });

  final String routeName;
  final double distanceM;

  /// Kecepatan jelajah pribadi (median) dalam km/jam.
  final double paceKmh;

  final DateTime startLocal;
  final DateTime arrivalLocal;

  /// Batas aman berbalik arah: matahari terbenam dikurangi waktu turun dan
  /// cadangan 60 menit. Null bila posisi rute tidak diketahui.
  final DateTime? turnAroundLocal;
  final DateTime? sunsetLocal;

  /// Null bila [sunsetLocal] tidak dapat dihitung.
  final bool? fitsBeforeSunset;

  final Duration ascent;
  final Duration breaks;
  final Duration summitRest;
  final Duration descent;

  final List<ItineraryPoint> timeline;
  final List<String> gear;

  static const Duration safetyBuffer = Duration(minutes: 60);
  static const Duration summitRestDefault = Duration(minutes: 45);

  /// Null bila rute kurang dari dua titik, atau [paceKmh] tidak tersedia.
  static RouteEstimate? build({
    required String routeName,
    required List<LatLng> points,
    required DateTime nowLocal,
    required double? paceKmh,
    Duration summitRest = summitRestDefault,
  }) {
    if (points.length < 2 || paceKmh == null || paceKmh <= 0) return null;
    final distanceM = routeDistanceM(points);
    if (distanceM < 100) return null;

    final ascent = Duration(
      seconds: (distanceM / 1000 / paceKmh * 3600).round(),
    );
    final breakMinutes = (ascent.inSeconds / 3600 * 10).round();
    final breaks = Duration(minutes: breakMinutes);
    final descent = Duration(seconds: (ascent.inSeconds * 0.75).round());
    final start = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
      nowLocal.hour,
      nowLocal.minute,
    );
    final arrival = start.add(ascent).add(breaks);
    final center = routeCenter(points);
    final sunset = center == null
        ? null
        : estimatedSunset(
            dateLocal: start,
            latitude: center.lat,
            longitude: center.lon,
          );
    final turnAround = sunset?.subtract(descent).subtract(safetyBuffer);
    final fits = turnAround == null ? null : !turnAround.isBefore(arrival);

    final timeline = <ItineraryPoint>[
      ItineraryPoint(
        label: 'Mulai naik',
        timeLocal: start,
        detail: 'Dari titik awal rute',
      ),
      ItineraryPoint(
        label: 'Perkiraan tiba di puncak',
        timeLocal: arrival,
        detail: 'Termasuk istirahat ${breaks.inMinutes} menit di jalan',
        warning: fits == false,
      ),
      if (turnAround != null)
        ItineraryPoint(
          label: 'Batas putar balik',
          timeLocal: turnAround,
          detail: 'Supaya turun sebelum gelap dengan cadangan 60 menit',
          warning: fits == false,
        ),
      if (sunset != null)
        ItineraryPoint(
          label: 'Matahari terbenam',
          timeLocal: sunset,
          detail: 'Perkiraan; cuaca dapat mempercepat gelap',
        ),
    ];

    final waterLitres = _waterLitres(
      ascent + breaks + summitRest + descent,
    );
    final gear = <String>[
      'Headlamp dan baterai cadangan',
      'Jaket hujan',
      'Air $waterLitres liter',
      'P3K dan peluit',
      'Makanan cadangan satu porsi',
      'Pakaian hangat lapis kedua',
      if (distanceM >= 8000) 'Trekking pole',
      if (fits == false) 'Lampu cadangan untuk turun gelap',
    ];

    return RouteEstimate(
      routeName: routeName,
      distanceM: distanceM,
      paceKmh: paceKmh,
      startLocal: start,
      arrivalLocal: arrival,
      turnAroundLocal: turnAround,
      sunsetLocal: sunset,
      fitsBeforeSunset: fits,
      ascent: ascent,
      breaks: breaks,
      summitRest: summitRest,
      descent: descent,
      timeline: timeline,
      gear: gear,
    );
  }

  static int _waterLitres(Duration total) {
    final litres = (total.inMinutes / 120).ceil();
    return litres < 1 ? 1 : litres;
  }

  String get summaryText {
    final buffer = StringBuffer()
      ..writeln('Estimasi $routeName (Hiqeo)')
      ..writeln('Jarak rute: ${(distanceM / 1000).toStringAsFixed(1)} km')
      ..writeln('Kecepatan jelajah pribadi: '
          '${paceKmh.toStringAsFixed(1)} km/jam')
      ..writeln('Mulai: ${formatClock(startLocal)}')
      ..writeln('Perkiraan tiba di puncak: ${formatClock(arrivalLocal)}');
    final turn = turnAroundLocal;
    if (turn != null) {
      buffer.writeln('Batas putar balik: ${formatClock(turn)}');
    }
    final sunset = sunsetLocal;
    if (sunset != null) {
      buffer.writeln(
        'Matahari terbenam (perkiraan): ${formatClock(sunset)}',
      );
    }
    buffer
      ..writeln()
      ..writeln('Estimasi dihitung di HP ini, bukan jadwal resmi.');
    return buffer.toString();
  }
}
