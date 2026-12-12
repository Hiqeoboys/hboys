import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:nama_app/features/tracking/domain/finish_arrival_guard.dart';
import 'package:nama_app/features/tracking/domain/leaderboard_eligibility.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';

void main() {
  const summit = LatLng(-7.454, 110.440);
  // ~8.9 m north of summit (inside 10.0 m threshold)
  const inside9m = LatLng(-7.45392, 110.440);
  // ~10.0 m north (1 deg lat ~ 111195 m -> 10m / 111195 ~ 0.0000899)
  const boundary10m = LatLng(-7.4539101, 110.440);
  // ~11.1 m north (outside 10.0 m threshold)
  const outside11m = LatLng(-7.453900, 110.440);
  // ~15.5 m north (inside exitRadiusM 25m, outside radiusM 10m)
  const jitter15m = LatLng(-7.453860, 110.440);
  // ~35 m south (outside exitRadiusM 25m)
  const basecamp35m = LatLng(-7.454315, 110.440);

  final t0 = DateTime.utc(2026, 12, 1, 8, 0, 0);

  TrackPoint makeFix(
    LatLng pos,
    DateTime ts, {
    double accuracyM = 5.0,
    bool isMocked = false,
    DateTime? receivedAtUtc,
  }) =>
      TrackPoint(
        lat: pos.lat,
        lon: pos.lon,
        timestampUtc: ts,
        accuracyM: accuracyM,
        isMocked: isMocked,
        receivedAtUtc: receivedAtUtc ?? ts,
      );

  group('FinishArrivalGuard 10m auto-complete & anti-jitter', () {
    test('ambang batas 10 m butuh 2 fix konsekutif valid berjarak >= 1 detik',
        () {
      expect(kHikeFinishAutoCompleteRadiusM, 10.0);
      final guard = FinishArrivalGuard();

      // Fix 11.1m ditolak (outsideRadius)
      final outside = guard.evaluate(
        fix: makeFix(outside11m, t0),
        target: summit,
        nowUtc: t0,
        traveledDistanceM: 120,
      );
      expect(outside.shouldComplete, isFalse);
      expect(outside.reason, FinishArrivalRejectionReason.outsideRadius);

      // Fix pertama tepat <= 10.0m butuh konfirmasi kedua
      final firstHit = guard.evaluate(
        fix: makeFix(boundary10m, t0.add(const Duration(seconds: 2))),
        target: summit,
        nowUtc: t0.add(const Duration(seconds: 2)),
        traveledDistanceM: 130,
      );
      expect(firstHit.shouldComplete, isFalse);
      expect(
        firstHit.reason,
        FinishArrivalRejectionReason.awaitingConfirmation,
      );
      expect(firstHit.consecutiveHits, 1);

      // Terlalu cepat (< 1 detik) tidak menambah hit
      final tooFast = guard.evaluate(
        fix: makeFix(
          boundary10m,
          t0.add(const Duration(seconds: 2, milliseconds: 500)),
        ),
        target: summit,
        nowUtc: t0.add(const Duration(seconds: 2, milliseconds: 500)),
        traveledDistanceM: 130,
      );
      expect(tooFast.shouldComplete, isFalse);
      expect(tooFast.reason, FinishArrivalRejectionReason.intervalTooShort);
      expect(tooFast.consecutiveHits, 1);

      // Fix konsekutif kedua >= 1s tepat pada ambang <= 10m menyelesaikan sesi
      final confirmed = guard.evaluate(
        fix: makeFix(boundary10m, t0.add(const Duration(seconds: 4))),
        target: summit,
        nowUtc: t0.add(const Duration(seconds: 4)),
        traveledDistanceM: 131,
      );
      expect(confirmed.shouldComplete, isTrue);
      expect(confirmed.consecutiveHits, 2);
      expect(guard.isCompleted, isTrue);

      // Evaluasi ulang sebelum reset() tidak memicu dialog ganda
      final repeat = guard.evaluate(
        fix: makeFix(summit, t0.add(const Duration(seconds: 6))),
        target: summit,
        nowUtc: t0.add(const Duration(seconds: 6)),
        traveledDistanceM: 135,
      );
      expect(repeat.shouldComplete, isFalse);
      expect(repeat.reason, FinishArrivalRejectionReason.alreadyCompleted);

      guard.reset();
      expect(guard.isCompleted, isFalse);
      expect(guard.consecutiveHits, 0);
    });

    test('lonjakan GPS jitter tunggal lalu menjauh mereset hit konsekutif', () {
      final guard = FinishArrivalGuard();

      final hit1 = guard.evaluate(
        fix: makeFix(inside9m, t0),
        target: summit,
        nowUtc: t0,
        traveledDistanceM: 200,
      );
      expect(hit1.consecutiveHits, 1);

      final bouncedOut = guard.evaluate(
        fix: makeFix(jitter15m, t0.add(const Duration(seconds: 2))),
        target: summit,
        nowUtc: t0.add(const Duration(seconds: 2)),
        traveledDistanceM: 205,
      );
      expect(bouncedOut.shouldComplete, isFalse);
      expect(bouncedOut.reason, FinishArrivalRejectionReason.outsideRadius);
      expect(bouncedOut.consecutiveHits, 0);

      // Harus memulai dari 1 hit lagi
      final secondCycleHit1 = guard.evaluate(
        fix: makeFix(inside9m, t0.add(const Duration(seconds: 4))),
        target: summit,
        nowUtc: t0.add(const Duration(seconds: 4)),
        traveledDistanceM: 210,
      );
      expect(secondCycleHit1.shouldComplete, isFalse);
      expect(secondCycleHit1.consecutiveHits, 1);
    });

    test('menolak jeda, mock GPS, akurasi buruk, fix basi, dan koordinat 0,0',
        () {
      final guard = FinishArrivalGuard();

      expect(
        guard
            .evaluate(
              fix: makeFix(summit, t0),
              target: summit,
              nowUtc: t0,
              isPaused: true,
              traveledDistanceM: 100,
            )
            .reason,
        FinishArrivalRejectionReason.paused,
      );

      expect(
        guard
            .evaluate(
              fix: makeFix(summit, t0, isMocked: true),
              target: summit,
              nowUtc: t0,
              traveledDistanceM: 100,
            )
            .reason,
        FinishArrivalRejectionReason.mocked,
      );

      // Saat allowMocked: true (simulasi debug), mocked tetap diterima
      final mockAllowed = FinishArrivalGuard().evaluate(
        fix: makeFix(summit, t0, isMocked: true),
        target: summit,
        nowUtc: t0,
        allowMocked: true,
        traveledDistanceM: 100,
      );
      expect(mockAllowed.reason, FinishArrivalRejectionReason.awaitingConfirmation);

      expect(
        guard
            .evaluate(
              fix: makeFix(summit, t0, accuracyM: 25.0),
              target: summit,
              nowUtc: t0,
              traveledDistanceM: 100,
            )
            .reason,
        FinishArrivalRejectionReason.poorAccuracy,
      );

      expect(
        guard
            .evaluate(
              fix: makeFix(
                summit,
                t0,
                receivedAtUtc: t0,
              ),
              target: summit,
              nowUtc: t0.add(const Duration(seconds: 20)),
              traveledDistanceM: 100,
            )
            .reason,
        FinishArrivalRejectionReason.staleFix,
      );

      expect(
        guard
            .evaluate(
              fix: makeFix(const LatLng(0.0, 0.0), t0),
              target: summit,
              nowUtc: t0,
              traveledDistanceM: 100,
            )
            .reason,
        FinishArrivalRejectionReason.invalidCoordinate,
      );
    });

    test(
        'jalur loop atau mode turun mencegah false complete sebelum menempuh jarak keluar zona awal',
        () {
      final guard = FinishArrivalGuard();

      // Berdiri di titik awal basecamp == target (traveled 0 m) -> ditolak
      final atStart = guard.evaluate(
        fix: makeFix(summit, t0),
        target: summit,
        nowUtc: t0,
        traveledDistanceM: 0,
      );
      expect(atStart.shouldComplete, isFalse);
      expect(atStart.reason, FinishArrivalRejectionReason.insufficientTravel);

      // Mode turun tanpa traveledDistanceM: mulai 35m (di luar exitRadiusM 25m) lalu tiba <= 10m
      final descentGuard = FinishArrivalGuard();
      expect(
        descentGuard
            .evaluate(fix: makeFix(basecamp35m, t0), target: summit, nowUtc: t0)
            .reason,
        FinishArrivalRejectionReason.outsideRadius,
      );
      expect(
        descentGuard
            .evaluate(
              fix: makeFix(inside9m, t0.add(const Duration(seconds: 10))),
              target: summit,
              nowUtc: t0.add(const Duration(seconds: 10)),
            )
            .reason,
        FinishArrivalRejectionReason.awaitingConfirmation,
      );
      final descentDone = descentGuard.evaluate(
        fix: makeFix(summit, t0.add(const Duration(seconds: 12))),
        target: summit,
        nowUtc: t0.add(const Duration(seconds: 12)),
      );
      expect(descentDone.shouldComplete, isTrue);
    });
  });
}
