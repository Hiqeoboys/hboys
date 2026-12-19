import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geo_utils/geo_utils.dart';

import '../../trails/domain/track_route.dart';
import 'session_distance_validator.dart';
import 'track_point.dart';
import 'tracking_session.dart';

/// Radius jarak tunggal (meter) untuk memicu auto-complete pendakian saat tiba
/// di Puncak (mode naik) maupun saat tiba di Basecamp (mode turun).
const double kHikeFinishAutoCompleteRadiusM = 10.0;

/// Batas toleransi dinamis titik awal & puncak leaderboard berdasarkan panjang
/// jalur GPX gunung yang dipilih.
@immutable
class LeaderboardTolerance {
  const LeaderboardTolerance({
    required this.trailDistanceM,
    required this.startToleranceM,
    required this.summitToleranceM,
  });

  final double trailDistanceM;
  final double startToleranceM;
  final double summitToleranceM;
}

/// Hasil evaluasi kelayakan sesi pendakian untuk masuk papan Leaderboard.
@immutable
class LeaderboardEligibilityResult {
  const LeaderboardEligibilityResult({
    required this.isEligible,
    required this.startedNearTrailhead,
    required this.reachedFinalSummit,
    required this.minimumDistanceSatisfied,
    required this.trailDistanceM,
    required this.startToleranceM,
    required this.summitToleranceM,
    this.startDistanceM,
    this.summitDistanceM,
    required this.reason,
  });

  final bool isEligible;
  final bool startedNearTrailhead;
  final bool reachedFinalSummit;
  final bool minimumDistanceSatisfied;
  final double? trailDistanceM;
  final double? startToleranceM;
  final double? summitToleranceM;
  final double? startDistanceM;
  final double? summitDistanceM;
  final String reason;
}

/// Menghitung batas toleransi dinamis titik awal (`150..1000 m`) dan puncak
/// (`100..350 m`) secara proporsional terhadap [trailDistanceM].
LeaderboardTolerance computeLeaderboardTolerance(double trailDistanceM) {
  final safeDistanceM =
      (trailDistanceM.isFinite && trailDistanceM > 0) ? trailDistanceM : 0.0;
  final startToleranceM =
      (safeDistanceM * 0.12).clamp(150.0, 1000.0).toDouble();
  final summitToleranceM =
      (safeDistanceM * 0.08).clamp(100.0, 350.0).toDouble();
  return LeaderboardTolerance(
    trailDistanceM: safeDistanceM,
    startToleranceM: startToleranceM,
    summitToleranceM: summitToleranceM,
  );
}

/// Mengevaluasi apakah rekaman pendakian memenuhi syarat Start-to-Summit dengan
/// toleransi dinamis rute gunung agar berhak dihitung ke papan Leaderboard.
///
/// Sesi yang tidak memenuhi syarat tetap disimpan ke riwayat pribadi, hanya
/// ditandai `isEligible = false` pada Leaderboard.
LeaderboardEligibilityResult evaluateLeaderboardEligibility({
  required TrackRoute? route,
  required List<TrackPoint> recordedPoints,
  double? trackedDistanceM,
}) {
  if (route == null || route.isEmpty || route.totalDistanceM <= 0) {
    return const LeaderboardEligibilityResult(
      isEligible: false,
      startedNearTrailhead: false,
      reachedFinalSummit: false,
      minimumDistanceSatisfied: false,
      trailDistanceM: null,
      startToleranceM: null,
      summitToleranceM: null,
      startDistanceM: null,
      summitDistanceM: null,
      reason: 'Rute jalur GPX gunung tidak tersedia.',
    );
  }

  final trailDist = route.totalDistanceM;
  final tol = computeLeaderboardTolerance(trailDist);
  final startTarget = route.startPoint?.position;
  final summitTarget = (route.summitPoint ?? route.endPoint)?.position;
  if (startTarget == null || summitTarget == null || recordedPoints.length < 2) {
    return LeaderboardEligibilityResult(
      isEligible: false,
      startedNearTrailhead: false,
      reachedFinalSummit: false,
      minimumDistanceSatisfied: false,
      trailDistanceM: trailDist,
      startToleranceM: tol.startToleranceM,
      summitToleranceM: tol.summitToleranceM,
      startDistanceM: null,
      summitDistanceM: null,
      reason: 'Titik GPS terekam belum cukup untuk memverifikasi start-to-summit.',
    );
  }

  final startDistanceM = distanceMeters(
    recordedPoints.first.position,
    startTarget,
  );

  var bestSummitDist = double.infinity;
  var bestSummitIdx = -1;
  var computedPathM = 0.0;
  for (var i = 0; i < recordedPoints.length; i++) {
    final pt = recordedPoints[i];
    if (i > 0) {
      computedPathM += distanceMeters(
        recordedPoints[i - 1].position,
        pt.position,
      );
    }
    final distToSummit = distanceMeters(pt.position, summitTarget);
    if (distToSummit < bestSummitDist) {
      bestSummitDist = distToSummit;
      bestSummitIdx = i;
    }
  }

  final effectiveDistanceM = (trackedDistanceM != null &&
          trackedDistanceM.isFinite &&
          trackedDistanceM > 0)
      ? trackedDistanceM
      : computedPathM;
  final requiredMinDistanceM = math.max(250.0, trailDist * 0.40);
  final meetsGlobalMinDistance = isValidSessionDistance(
    activityType: TrackingSession.activityHiking,
    distanceM: effectiveDistanceM,
  );

  final startedNearTrailhead = startDistanceM <= tol.startToleranceM;
  final reachedFinalSummit =
      bestSummitDist <= tol.summitToleranceM && bestSummitIdx > 0;
  final minimumDistanceSatisfied =
      meetsGlobalMinDistance && effectiveDistanceM >= requiredMinDistanceM;

  final isEligible =
      startedNearTrailhead && reachedFinalSummit && minimumDistanceSatisfied;

  final String reason;
  if (!meetsGlobalMinDistance) {
    reason =
        'Jarak tempuh pendakian belum melebihi batas minimum 1 km (${effectiveDistanceM.round()} m).';
  } else if (!startedNearTrailhead) {
    reason =
        'Tracking dimulai ${startDistanceM.round()} m dari titik awal (batas ${tol.startToleranceM.round()} m).';
  } else if (!reachedFinalSummit) {
    reason =
        'Belum mencapai puncak akhir jalur (jarak terdekat ${bestSummitDist.round()} m, batas ${tol.summitToleranceM.round()} m).';
  } else if (!minimumDistanceSatisfied) {
    reason =
        'Jarak tempuh terlalu singkat dibanding panjang rute gunung (${effectiveDistanceM.round()} m < ${requiredMinDistanceM.round()} m).';
  } else {
    reason = 'Memenuhi syarat Start-to-Summit untuk papan Leaderboard.';
  }

  return LeaderboardEligibilityResult(
    isEligible: isEligible,
    startedNearTrailhead: startedNearTrailhead,
    reachedFinalSummit: reachedFinalSummit,
    minimumDistanceSatisfied: minimumDistanceSatisfied,
    trailDistanceM: trailDist,
    startToleranceM: tol.startToleranceM,
    summitToleranceM: tol.summitToleranceM,
    startDistanceM: startDistanceM,
    summitDistanceM: bestSummitDist.isFinite ? bestSummitDist : null,
    reason: reason,
  );
}
