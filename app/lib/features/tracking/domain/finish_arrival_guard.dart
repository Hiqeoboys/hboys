import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geo_utils/geo_utils.dart';

import 'leaderboard_eligibility.dart';
import 'track_point.dart';

enum FinishArrivalRejectionReason {
  missingInput,
  alreadyCompleted,
  paused,
  mocked,
  invalidCoordinate,
  poorAccuracy,
  staleFix,
  outsideRadius,
  insufficientTravel,
  intervalTooShort,
  awaitingConfirmation,
}

@immutable
class FinishArrivalDecision {
  const FinishArrivalDecision({
    required this.shouldComplete,
    this.reason,
    this.distanceToTargetM,
    this.consecutiveHits = 0,
  });

  final bool shouldComplete;
  final FinishArrivalRejectionReason? reason;
  final double? distanceToTargetM;
  final int consecutiveHits;
}

/// Penjaga anti-false-trigger untuk auto-complete pendakian & mode turun pada
/// ambang [kHikeFinishAutoCompleteRadiusM] (10 m).
class FinishArrivalGuard {
  FinishArrivalGuard({
    this.radiusM = kHikeFinishAutoCompleteRadiusM,
    this.maxAccuracyM = 20.0,
    this.maxFixAge = const Duration(seconds: 15),
    this.exitRadiusM = 25.0,
    this.minTraveledDistanceM = 20.0,
    this.requiredConsecutiveFixes = 2,
    this.minSpacing = const Duration(seconds: 1),
  })  : assert(radiusM > 0),
        assert(maxAccuracyM > 0),
        assert(exitRadiusM >= radiusM),
        assert(minTraveledDistanceM >= 0),
        assert(requiredConsecutiveFixes >= 1);

  final double radiusM;
  final double maxAccuracyM;
  final Duration maxFixAge;
  final double exitRadiusM;
  final double minTraveledDistanceM;
  final int requiredConsecutiveFixes;
  final Duration minSpacing;

  bool _completed = false;
  bool _hasExitedTargetZone = false;
  int _consecutiveHits = 0;
  DateTime? _lastHitAtUtc;
  LatLng? _lastValidPosition;
  double _internalTraveledM = 0.0;

  bool get isCompleted => _completed;
  int get consecutiveHits => _consecutiveHits;

  void reset() {
    _completed = false;
    _hasExitedTargetZone = false;
    _consecutiveHits = 0;
    _lastHitAtUtc = null;
    _lastValidPosition = null;
    _internalTraveledM = 0.0;
  }

  FinishArrivalDecision evaluate({
    required TrackPoint? fix,
    required LatLng? target,
    required DateTime nowUtc,
    bool isPaused = false,
    bool allowMocked = false,
    double? traveledDistanceM,
  }) {
    if (_completed) {
      return FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.alreadyCompleted,
        consecutiveHits: _consecutiveHits,
      );
    }
    if (fix == null || target == null) {
      return const FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.missingInput,
      );
    }
    if (isPaused) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return const FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.paused,
      );
    }
    if (fix.isMocked && !allowMocked) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return const FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.mocked,
      );
    }
    if (!_isValidCoordinate(fix.lat, fix.lon) ||
        !_isValidCoordinate(target.lat, target.lon)) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return const FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.invalidCoordinate,
      );
    }
    if (!fix.accuracyM.isFinite ||
        fix.accuracyM < 0 ||
        fix.accuracyM > maxAccuracyM) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return const FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.poorAccuracy,
      );
    }

    final now = nowUtc.toUtc();
    final fixTime = (fix.receivedAtUtc ?? fix.timestampUtc).toUtc();
    final age = now.difference(fixTime);
    if (age > maxFixAge || age < const Duration(seconds: -30)) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return const FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.staleFix,
      );
    }

    final prevValid = _lastValidPosition;
    if (prevValid != null) {
      _internalTraveledM += distanceMeters(prevValid, fix.position);
    }
    _lastValidPosition = fix.position;

    final distM = distanceMeters(fix.position, target);
    if (!distM.isFinite) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return const FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.invalidCoordinate,
      );
    }

    if (distM > exitRadiusM) {
      _hasExitedTargetZone = true;
    }

    if (distM > radiusM) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.outsideRadius,
        distanceToTargetM: distM,
      );
    }

    final sanitizedExternalTravel =
        (traveledDistanceM != null && traveledDistanceM.isFinite)
            ? math.max(0.0, traveledDistanceM)
            : null;
    final effectiveTravel = sanitizedExternalTravel ?? _internalTraveledM;
    final hasLeftStart = effectiveTravel >= minTraveledDistanceM ||
        (_hasExitedTargetZone && sanitizedExternalTravel == null);
    if (!hasLeftStart) {
      _consecutiveHits = 0;
      _lastHitAtUtc = null;
      return FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.insufficientTravel,
        distanceToTargetM: distM,
      );
    }

    final sampleTime = fix.timestampUtc.toUtc();
    final lastHitAt = _lastHitAtUtc;
    if (lastHitAt != null && sampleTime.difference(lastHitAt) < minSpacing) {
      return FinishArrivalDecision(
        shouldComplete: false,
        reason: FinishArrivalRejectionReason.intervalTooShort,
        distanceToTargetM: distM,
        consecutiveHits: _consecutiveHits,
      );
    }

    _consecutiveHits += 1;
    _lastHitAtUtc = sampleTime;
    if (_consecutiveHits >= requiredConsecutiveFixes) {
      _completed = true;
      return FinishArrivalDecision(
        shouldComplete: true,
        distanceToTargetM: distM,
        consecutiveHits: _consecutiveHits,
      );
    }

    return FinishArrivalDecision(
      shouldComplete: false,
      reason: FinishArrivalRejectionReason.awaitingConfirmation,
      distanceToTargetM: distM,
      consecutiveHits: _consecutiveHits,
    );
  }

  static bool _isValidCoordinate(double lat, double lon) {
    if (!lat.isFinite || !lon.isFinite) return false;
    if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) {
      return false;
    }
    if (lat == 0.0 && lon == 0.0) return false;
    return true;
  }
}
