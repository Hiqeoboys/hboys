import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/tracking/presentation/tracking_view_data.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:nama_app/infrastructure/tracking/android_foreground_tracking_backend.dart';

void main() {
  group('Jogging Single Source of Truth (Tracking UI & Notifikasi)', () {
    test('formatJoggingDistanceKm memakai 2 angka di belakang koma (0,05 km untuk 50 m)', () {
      expect(formatJoggingDistanceKm(0), '0,00');
      expect(formatJoggingDistanceKm(50), '0,05');
      expect(formatJoggingDistanceKm(54), '0,05');
      expect(formatJoggingDistanceKm(1250), '1,25');
    });

    test('JoggingDisplayMetrics dan buildTrackingNotificationContent membaca metrik yang 100% identik', () {
      final now = DateTime.utc(2026, 12, 12, 8, 5, 0);
      final status = TrackingStatus(
        sessionId: 'jog-sync-1',
        sessionStatus: TrackingSessionStatus.active,
        startedAtUtc: DateTime.utc(2026, 12, 12, 8, 0, 0),
        distanceM: 50.0, // Sebelumnya 0.1 di UI vs 0,05 km di notifikasi
        movingSeconds: 45,
        elapsedSeconds: 48,
        elevationGainM: 2,
        elevationLossM: 0,
        isMoving: true,
        pointCount: 6,
        profile: PowerProfile.normal,
        paceSecPerKm: 5 * 60 + 20,
        lastValidFixAtUtc: now.subtract(const Duration(seconds: 2)),
        activityType: TrackingSession.activityJogging,
      );

      final metrics = JoggingDisplayMetrics.fromStatus(status, nowUtc: now);
      final notif = buildTrackingNotificationContent(
        activityType: TrackingSession.activityJogging,
        status: status,
        nowUtc: now,
      );

      expect(metrics.distanceKmText, '0,05');
      expect(metrics.distanceWithUnit, '0,05 km');
      expect(metrics.timerText, '00:00:45');
      expect(metrics.paceText, '5:20');
      expect(notif.title, 'Merekam jogging');
      expect(notif.text, 'Waktu 00:00:45 · 0,05 km · Pace 5:20/km');
      expect(notif.text, contains(metrics.timerText));
      expect(notif.text, contains(metrics.distanceWithUnit));
      expect(notif.text, contains('Pace ${metrics.paceText}/km'));
    });

    test('fixStale (>10 dtk) atau berhenti mengunci pace menjadi --:-- di keduanya', () {
      final now = DateTime.utc(2026, 12, 12, 8, 5, 30);
      final staleStatus = TrackingStatus(
        sessionId: 'jog-stale-1',
        sessionStatus: TrackingSessionStatus.active,
        startedAtUtc: DateTime.utc(2026, 12, 12, 8, 0, 0),
        distanceM: 50.0,
        movingSeconds: 90,
        elapsedSeconds: 120,
        elevationGainM: 0,
        elevationLossM: 0,
        isMoving: true,
        pointCount: 8,
        profile: PowerProfile.normal,
        paceSecPerKm: 360,
        lastValidFixAtUtc: now.subtract(const Duration(seconds: 15)),
        activityType: TrackingSession.activityJogging,
      );

      final metrics = JoggingDisplayMetrics.fromStatus(staleStatus, nowUtc: now);
      final notif = buildTrackingNotificationContent(
        activityType: TrackingSession.activityJogging,
        status: staleStatus,
        nowUtc: now,
      );

      expect(metrics.paceText, '--:--');
      expect(notif.text, 'Waktu 00:01:30 · 0,05 km · Pace --:--/km');
    });
  });
}
