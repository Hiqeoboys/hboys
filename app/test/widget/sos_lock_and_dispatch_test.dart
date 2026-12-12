import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/platform/phone_dialer.dart';
import 'package:nama_app/core/ui/prism/swipe_to_start_slider.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/safety/application/sos_action_service.dart';
import 'package:nama_app/features/safety/application/sos_location.dart';
import 'package:nama_app/features/safety/application/sos_offline_queue_service.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:nama_app/features/safety/domain/safety_repository.dart';
import 'package:nama_app/features/safety/domain/sos_category.dart';
import 'package:nama_app/features/safety/domain/sos_event.dart';
import 'package:nama_app/features/safety/presentation/sos_page.dart';
import 'package:nama_app/features/tracking/application/active_hike_session_store.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/infrastructure/auth/active_account_scope.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemSafetyRepo implements SafetyRepository {
  final Map<String, SosEvent> events = <String, SosEvent>{};

  @override
  Future<void> saveSosEvent(SosEvent event) async => events[event.id] = event;

  @override
  Future<SosEvent?> findSosEvent(String id) async => events[id];

  @override
  Future<List<SosEvent>> activeSosEvents() async =>
      events.values.where((e) => e.status == SosEventStatus.active).toList();

  @override
  Stream<List<SosEvent>> watchSosEvents() =>
      const Stream<List<SosEvent>>.empty();

  @override
  Future<bool> cancelSosEvent(String id, DateTime nowUtc) async => true;

  @override
  Future<void> saveContact(EmergencyContact contact) async {}

  @override
  Future<List<EmergencyContact>> contactsOf(String userId) async =>
      const <EmergencyContact>[];

  @override
  Stream<List<EmergencyContact>> watchContacts(String userId) =>
      const Stream<List<EmergencyContact>>.empty();

  @override
  Future<void> deleteContact(String id) async {}
}

class _FixedSosLocation implements SosLocationProvider {
  const _FixedSosLocation(this.fix);
  final SosFix? fix;

  @override
  Future<SosFix?> locate() async => fix;
}

class _NoopDialer implements PhoneDialer {
  @override
  Future<bool> dial(String number) async => true;
}

class _SpySosRunner implements SosActionRunner {
  final List<String?> deactivatedRemoteIds = <String?>[];
  int activateCalls = 0;

  @override
  Future<SosDispatchOutcome> activate({
    required String sosUuid,
    required SosFix? fix,
    required SosCategory category,
    required DateTime triggeredAtUtc,
    SafetyRepository? safetyRepository,
  }) async {
    activateCalls++;
    return const SosDispatchOutcome(
      flashlightActive: true,
      sirenActive: true,
      savedRemoteUpsert: true,
      remoteSosId: 'remote-sos-live-1',
    );
  }

  @override
  Future<void> deactivate({String? remoteSosId}) async {
    deactivatedRemoteIds.add(remoteSosId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ActiveAccountScope.setActiveUserId('user-a');
    TrackingController.instance.setRecordingForTesting(recording: false);
    await ActiveHikeSessionStore.instance.clear();
  });

  tearDown(() async {
    TrackingController.instance.setRecordingForTesting(recording: false);
    await ActiveHikeSessionStore.instance.clear();
    ActiveAccountScope.setActiveUserId(null);
  });

  group('SOS Lock, Payload & Lifecycle Safety', () {
    testWidgets(
        'slider SOS terkunci saat idle/jogging/preparing/sesi akun lain, dan terbuka saat pendakian/turun aktif',
        (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final spyRunner = _SpySosRunner();
      final repo = _MemSafetyRepo();
      final queue = SosOfflineQueueService.forTesting();

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: SosPage(
            repository: repo,
            locationProvider: const _FixedSosLocation(
              SosFix(lat: -7.454, lon: 110.440, accuracyM: 6, altitudeM: 3100),
            ),
            dialer: _NoopDialer(),
            actionRunner: spyRunner,
            offlineQueue: queue,
            clock: FakeClock(DateTime.utc(2026, 12, 6, 9)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      SwipeToStartSlider sliderWidget() => tester.widget<SwipeToStartSlider>(
            find.byKey(const ValueKey('sos-swipe-slider')),
          );

      // 1. Idle -> terkunci
      expect(sliderWidget().enabled, isFalse);

      // 2. Mode Jogging aktif -> tetap terkunci
      TrackingController.instance.setRecordingForTesting(
        recording: true,
        status: TrackingStatus(
          sessionId: 'jog-1',
          sessionStatus: TrackingSessionStatus.active,
          startedAtUtc: DateTime.utc(2026, 12, 6, 9),
          distanceM: 500,
          movingSeconds: 120,
          elapsedSeconds: 120,
          elevationGainM: 5,
          elevationLossM: 0,
          isMoving: true,
          pointCount: 10,
          profile: PowerProfile.normal,
          activityType: TrackingSession.activityJogging,
        ),
      );
      await tester.pump();
      expect(sliderWidget().enabled, isFalse);

      // 3. Phase preparing -> tetap terkunci
      TrackingController.instance.setRecordingForTesting(recording: false);
      TrackingController.instance.setErrorForTesting(
        null,
        phase: TrackingPhase.preparing,
      );
      await tester.pump();
      expect(sliderWidget().enabled, isFalse);
      TrackingController.instance.setErrorForTesting(
        null,
        phase: TrackingPhase.idle,
      );

      // 4. Sesi milik user lain -> tetap terkunci
      await ActiveHikeSessionStore.instance.save(
        ActiveHikeSession(
          isActiveHike: true,
          mountainId: 'merbabu',
          mountainName: 'Gunung Merbabu',
          mode: ActiveHikeMode.ascent,
          startedAtUtc: DateTime.utc(2026, 12, 6, 8),
          isRecording: true,
          ownerUserId: 'user-other',
        ),
      );
      await tester.pump();
      expect(sliderWidget().enabled, isFalse);

      // 5. Sesi turun aktif milik user saat ini -> slider terbuka
      await ActiveHikeSessionStore.instance.save(
        ActiveHikeSession(
          isActiveHike: true,
          mountainId: 'merbabu',
          mountainName: 'Gunung Merbabu',
          mode: ActiveHikeMode.descent,
          startedAtUtc: DateTime.utc(2026, 12, 6, 8),
          isRecording: false,
          ownerUserId: 'user-a',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(sliderWidget().enabled, isTrue);

      // Picu SOS lewat gesture geser kanan & verifikasi meninggalkan halaman (dispose)
      // TIDAK mengirim remoteSosId cancel ke server!
      final sliderFinder = find.byKey(const ValueKey('sos-swipe-slider'));
      await tester.ensureVisible(sliderFinder);
      final sliderWidth = tester.getSize(sliderFinder).width;
      final gesture = await tester.startGesture(tester.getCenter(sliderFinder));
      await tester.pump();
      await gesture.moveBy(Offset(sliderWidth, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(spyRunner.activateCalls, 1);

      // Pindah/dispose layar -> deactivate(remoteSosId: null)
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump();
      expect(spyRunner.deactivatedRemoteIds, contains(null));
      expect(
        spyRunner.deactivatedRemoteIds.where((id) => id != null),
        isEmpty,
      );
    });

    test(
        'DeviceSosLocationProvider menolak (0,0) & >1500m, SosActionRunner kirim category.code & battery 0..100, serta queue offline-cancel aman',
        () async {
      expect(DeviceSosLocationProvider.isValidCoordinate(0.0, 0.0), isFalse);
      expect(
        DeviceSosLocationProvider.isValidCoordinate(double.nan, 110.4),
        isFalse,
      );
      expect(
        DeviceSosLocationProvider.isValidCoordinate(-7.45, 110.44, accuracyM: 1600),
        isFalse,
      );
      expect(
        DeviceSosLocationProvider.isValidCoordinate(-7.45, 110.44, accuracyM: 12),
        isTrue,
      );

      Map<String, dynamic>? sentPayload;
      final queue = SosOfflineQueueService.forTesting();
      final runner = DeviceSosActionRunner(
        offlineQueue: queue,
        enableDeviceHardware: false,
        onlineChecker: () async => true,
        batteryLevelReader: () async => 135,
        ownerIdResolver: () => 'user-a',
        senderNameResolver: () => 'Raka',
        mountainNameResolver: () => 'Gunung Gede',
        modeResolver: () => SosDispatchMode.soloHike,
        remoteSosUpserter: (payload) async {
          sentPayload = payload;
          return true;
        },
      );

      final outcome = await runner.activate(
        sosUuid: '550e8400-e29b-41d4-a716-446655440000',
        fix: const SosFix(lat: -6.78, lon: 106.98, accuracyM: 8),
        category: SosCategory.medical,
        triggeredAtUtc: DateTime.utc(2026, 12, 6, 10),
      );
      expect(sentPayload, isNotNull);
      expect(sentPayload!['category'], SosCategory.medical.code);
      expect(sentPayload!['battery_pct'], 100);
      expect(sentPayload!['sos_mode'], 'solo_hike');
      expect(outcome.notifiedEmergencyContacts, isFalse);

      // Antrean offline yang dibatalkan sebelum sempat sync -> dihapus total, tidak pernah diunggah
      final offlineId = 'sos-offline-cancel-1';
      await queue.enqueue(
        PendingSosSyncItem(
          sosUuid: offlineId,
          authorId: 'user-a',
          categoryIndex: SosCategory.injury.code,
          lat: -6.78,
          lon: 106.98,
          message: 'Tolong',
          createdAtUtc: DateTime.utc(2026, 12, 6, 10),
          queuedAtUtc: DateTime.utc(2026, 12, 6, 10),
          dbSynced: false,
        ),
      );
      await queue.markCancelled(offlineId, DateTime.utc(2026, 12, 6, 10, 1));
      var uploadedCount = 0;
      await queue.flushPending(
        connectivityCheckOverride: () async => true,
        uploaderOverride: (_) async {
          uploadedCount++;
          return true;
        },
      );
      expect(uploadedCount, 0);
      await queue.disposeListener();
    });
  });
}
