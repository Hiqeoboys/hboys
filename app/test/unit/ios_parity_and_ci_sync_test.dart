import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/config/hiqeo_api_config.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/features/social/data/chat_mute_service.dart';
import 'package:nama_app/features/tracking/application/tracking_backend.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/infrastructure/location/location_source.dart';
import 'package:nama_app/infrastructure/location/shared_location_service.dart';
import 'package:nama_app/infrastructure/notifications/device_notification_group_store.dart';
import 'package:nama_app/infrastructure/notifications/push_notification_service.dart';
import 'package:nama_app/infrastructure/power/power_profile_controller.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:nama_app/infrastructure/tracking/ios_local_tracking_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestTrackingRepo implements TrackingRepository {
  final Map<String, TrackingSession> _sessions = <String, TrackingSession>{};
  final Map<String, List<TrackPoint>> _points = <String, List<TrackPoint>>{};
  final StreamController<List<TrackingSession>> _watch =
      StreamController<List<TrackingSession>>.broadcast();

  @override
  Future<void> saveSession(TrackingSession session) async {
    _sessions[session.id] = session;
    if (!_watch.isClosed) _watch.add(_sessions.values.toList());
  }

  @override
  Future<TrackingSession?> findSession(String id) async => _sessions[id];

  @override
  Future<TrackingSession?> findActiveSession() async {
    for (final s in _sessions.values) {
      if (s.status == TrackingSessionStatus.active) return s;
    }
    return null;
  }

  @override
  Stream<List<TrackingSession>> watchSessions() => _watch.stream;

  @override
  Future<void> deleteSession(String id) async {
    _sessions.remove(id);
    _points.remove(id);
  }

  @override
  Future<void> addPoint(String sessionId, TrackPoint point) async {
    _points.putIfAbsent(sessionId, () => <TrackPoint>[]).add(point);
  }

  @override
  Future<void> clearPoints(String sessionId) async {
    _points.remove(sessionId);
  }

  @override
  Future<List<TrackPoint>> points(String sessionId) async =>
      List<TrackPoint>.unmodifiable(_points[sessionId] ?? const <TrackPoint>[]);

  @override
  Future<TrackPoint?> latestPoint(String sessionId) async {
    final list = _points[sessionId];
    return (list == null || list.isEmpty) ? null : list.last;
  }

  Future<void> close() => _watch.close();
}

class _TestLocationSource implements LocationSource {
  final StreamController<TrackPoint> _ctrl =
      StreamController<TrackPoint>.broadcast();

  void emit(TrackPoint point) {
    if (!_ctrl.isClosed) _ctrl.add(point);
  }

  @override
  Future<TrackingAccess> checkAccess() async => TrackingAccess.granted;

  @override
  Stream<TrackPoint> positions(PowerProfileConfig config) => _ctrl.stream;

  Future<void> close() => _ctrl.close();
}

class _TestBatteryReader implements BatteryReader {
  @override
  Future<int> levelPercent() async => 85;

  @override
  Future<bool> isCharging() async => false;
}

class _TestForegroundBackend implements ForegroundLocationBackend {
  int streamsOpened = 0;
  int activeStreams = 0;

  @override
  Future<TrackingAccess> checkAccess() async => TrackingAccess.granted;

  @override
  Future<TrackingAccess> requestAccess() async => TrackingAccess.granted;

  @override
  Stream<TrackPoint> positions() {
    late StreamController<TrackPoint> controller;
    controller = StreamController<TrackPoint>(
      onListen: () {
        streamsOpened++;
        activeStreams++;
      },
      onCancel: () {
        activeStreams--;
      },
    );
    return controller.stream;
  }

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Future<bool> openAppSettings() async => true;
}

class _TestPowerSaveSource implements OsPowerSaveSource {
  _TestPowerSaveSource({required this.initialMode});

  bool initialMode;
  final StreamController<bool> _ctrl = StreamController<bool>.broadcast();

  @override
  Future<bool> isPowerSaveMode() async => initialMode;

  @override
  Stream<bool> changes() => _ctrl.stream;

  void emit(bool active) => _ctrl.add(active);

  Future<void> close() => _ctrl.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('iOS Push & Notification Parity', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      DeviceNotificationGroupStore.instance.setPrefsLoaderForTesting(null);
      await DeviceNotificationGroupStore.instance.clearAll();
      await ChatMuteService.instance.clearLocal();
      PushNotificationService.instance.isIosOverrideForTesting = true;
      PushNotificationService.instance.showNotificationForTesting = null;
      PushNotificationService.instance.cancelNotificationForTesting = null;
      PushNotificationService.instance.anonymousRegisterOverrideForTesting =
          null;
      PushNotificationService.instance.tokenProviderOverrideForTesting = null;
      PushNotificationService.instance.activeRoomType = null;
      PushNotificationService.instance.activeRoomId = null;
    });

    tearDown(() {
      PushNotificationService.instance.isIosOverrideForTesting = null;
      PushNotificationService.instance.showNotificationForTesting = null;
      PushNotificationService.instance.anonymousRegisterOverrideForTesting =
          null;
      PushNotificationService.instance.tokenProviderOverrideForTesting = null;
    });

    test(
      'Background notification block di iOS tidak memunculkan duplikat lokal, kecuali silent delete',
      () async {
        final delivered = <({int id, NotificationDetails details})>[];
        PushNotificationService.instance.showNotificationForTesting = ({
          required int id,
          required String title,
          required String body,
          required NotificationDetails details,
          required String payload,
        }) async {
          delivered.add((id: id, details: details));
        };

        await PushNotificationService.instance.handleBackgroundRemoteMessage(
          const RemoteMessage(
            messageId: 'ios-alert-1',
            notification: RemoteNotification(
              title: 'Komunitas Merbabu',
              body: 'Raka: Halo!',
            ),
            data: <String, dynamic>{
              'type': 'community_chat',
              'community_id': 'comm-merbabu',
              'message_id': 'msg-ios-1',
              'sender_id': 'u-other',
              'sender_name': 'Raka',
              'message_text': 'Halo!',
            },
          ),
        );
        expect(delivered, isEmpty);

        // Antrekan 1 pesan dulu lalu pastikan silent delete tetap diproses di iOS
        await PushNotificationService.instance.handleBackgroundRemoteMessage(
          const RemoteMessage(
            messageId: 'ios-data-1',
            data: <String, dynamic>{
              'type': 'community_chat',
              'community_id': 'comm-merbabu',
              'room_name': 'Komunitas Merbabu',
              'message_id': 'msg-ios-2',
              'sender_id': 'u-other',
              'sender_name': 'Raka',
              'message_text': 'Cek jalur',
            },
          ),
        );
        expect(delivered, hasLength(1));
        expect(
          delivered.first.details.iOS?.threadIdentifier,
          'community:comm-merbabu',
        );
        expect(delivered.first.details.iOS?.presentBanner, isTrue);
        expect(delivered.first.details.iOS?.presentList, isTrue);

        await PushNotificationService.instance.handleBackgroundRemoteMessage(
          const RemoteMessage(
            messageId: 'ios-del-1',
            notification: RemoteNotification(title: 'Update', body: 'Hapus'),
            data: <String, dynamic>{
              'type': 'community_message_deleted',
              'community_id': 'comm-merbabu',
              'message_id': 'msg-ios-2',
            },
          ),
        );
        expect(delivered, hasLength(2));
      },
    );

    test(
      'SOS lokal di iOS memakai interruptionLevel timeSensitive dan registrasi anonim mengirim platform ios',
      () async {
        final delivered = <NotificationDetails>[];
        final payloads = <Map<String, dynamic>>[];
        PushNotificationService.instance.showNotificationForTesting = ({
          required int id,
          required String title,
          required String body,
          required NotificationDetails details,
          required String payload,
        }) async {
          delivered.add(details);
        };
        PushNotificationService.instance.tokenProviderOverrideForTesting =
            () async => 'fcm-ios-anon-123';
        PushNotificationService.instance.anonymousRegisterOverrideForTesting =
            (p) async => payloads.add(p);

        await PushNotificationService.instance.registerAnonymousDeviceIfPermitted(
          lat: -7.454,
          lon: 110.440,
        );
        expect(payloads, hasLength(1));
        expect(payloads.first['platform'], 'ios');

        await PushNotificationService.instance.showLocalNotification(
          InAppPushNotification.fromRemoteData(
            id: 'sos-ios-1',
            data: const <String, dynamic>{
              'type': 'sos_nearby',
              'sos_id': 'sos-99',
              'title': 'SOS Pendaki Sekitar',
              'body': 'Butuh bantuan',
            },
          ),
        );
        expect(delivered, hasLength(1));
        expect(
          delivered.first.iOS?.interruptionLevel,
          InterruptionLevel.timeSensitive,
        );
        expect(delivered.first.iOS?.threadIdentifier, 'hiqeo_sos');
      },
    );
  });

  group('iOS Tracking, Background Descent & Power Parity', () {
    test(
      'IosLocalTrackingBackend memancarkan started pada update awal, menjaga pause/resume, dan aman setelah dispose',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final repo = _TestTrackingRepo();
        final loc = _TestLocationSource();
        final clock = FakeClock(DateTime.utc(2026, 12, 12, 10, 0, 0));
        final backend = IosLocalTrackingBackend(
          repository: repo,
          clock: clock,
          locationSource: loc,
          batteryReader: _TestBatteryReader(),
        );

        final events = <TrackingEvent>[];
        final sub = backend.events.listen(events.add);

        await backend.start(activityType: TrackingSession.activityHiking);
        expect(await backend.isRunning(), isTrue);

        loc.emit(
          TrackPoint(
            lat: -7.450,
            lon: 110.430,
            timestampUtc: clock.nowUtc(),
            accuracyM: 6,
            altitudeM: 1800,
            receivedAtUtc: clock.nowUtc(),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final progressEvents = events.whereType<TrackingProgressEvent>().toList();
        expect(progressEvents, isNotEmpty);
        expect(progressEvents.first.started, isTrue);

        await backend.pause();
        clock.advance(const Duration(minutes: 5));
        await backend.resume();
        await backend.stop();
        await backend.dispose();

        // Memanggil requestStatus/dispose ulang setelah ditutup tidak melempar StateError.
        await backend.requestStatus();
        await sub.cancel();
        await loc.close();
        await repo.close();
      },
    );

    test(
      'SharedLocationService.setBackgroundMode mengalihkan stream tanpa kebocoran lease',
      () async {
        final backend = _TestForegroundBackend();
        final service = SharedLocationService(backend: backend);

        final lease = service.acquire();
        await Future<void>.delayed(Duration.zero);
        expect(backend.streamsOpened, 1);
        expect(backend.activeStreams, 1);
        expect(service.backgroundMode, isFalse);

        await service.setBackgroundMode(true);
        expect(service.backgroundMode, isTrue);
        expect(backend.streamsOpened, 2);
        expect(backend.activeStreams, 1);

        await service.setBackgroundMode(false);
        expect(service.backgroundMode, isFalse);
        expect(backend.streamsOpened, 3);
        expect(backend.activeStreams, 1);

        lease.release();
        await Future<void>.delayed(Duration.zero);
        expect(backend.activeStreams, 0);
        service.dispose();
      },
    );

    test(
      'PowerProfileController membaca Low Power Mode via OsPowerSaveSource secara lintas platform',
      () async {
        final source = _TestPowerSaveSource(initialMode: true);
        final ctrl = PowerProfileController(
          reader: _TestBatteryReader(),
          manager: PowerProfileManager(),
          osPowerSaveSource: source,
        );

        await ctrl.refresh();
        expect(ctrl.isOsPowerSaveMode, isTrue);

        source.emit(false);
        await Future<void>.delayed(Duration.zero);
        expect(ctrl.isOsPowerSaveMode, isFalse);

        ctrl.dispose();
        await source.close();
      },
    );
  });

  group('Repo Single Source of Truth & iOS Native Parity Config', () {
    test('codemagic.yaml hanya ada di root dan sinkron iOS + Android', () {
      expect(File('codemagic.yaml').existsSync(), isFalse);
      final rootCodemagic = File('../codemagic.yaml');
      expect(rootCodemagic.existsSync(), isTrue);

      final yaml = rootCodemagic.readAsStringSync();
      expect(yaml, contains('release-ios-testflight:'));
      expect(yaml, contains('release-android:'));
      expect(yaml, contains('ios-unsigned-sideload:'));
      expect(yaml, contains('--obfuscate'));
      expect(yaml, contains('--split-debug-info=build/symbols-ios'));
      expect(yaml, contains('--split-debug-info=build/symbols-android'));
      expect(yaml, contains('HIQEO_API_BASE_URL'));
      expect(yaml, contains('ENABLE_APPLE_SIGN_IN'));
      expect(yaml, contains('PLUS_PUBLIC_KEY'));
      expect(yaml, contains('PRIVACY_POLICY_URL'));
      expect(yaml.contains('SUPABASE_'), isFalse);
      expect(yaml.contains('RESEND_'), isFalse);

      final ps1 = File('tool/build_release.ps1').readAsStringSync();
      expect(ps1, contains('HIQEO_API_BASE_URL'));
      expect(ps1.contains('SUPABASE_'), isFalse);
      expect(ps1.contains('RESEND_'), isFalse);
    });

    test('Konfigurasi native app/ios lengkap untuk Push, Apple Sign-In, Strava, GPS & versi', () {
      final prodEnt =
          File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(prodEnt, contains('aps-environment'));
      expect(prodEnt, contains('<string>production</string>'));
      expect(prodEnt, contains('com.apple.developer.applesignin'));

      final debugEnt =
          File('ios/Runner/RunnerDebug.entitlements').readAsStringSync();
      expect(debugEnt, contains('<string>development</string>'));
      expect(debugEnt, contains('com.apple.developer.applesignin'));

      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(infoPlist, contains(r'$(FLUTTER_BUILD_NAME)'));
      expect(infoPlist, contains(r'$(FLUTTER_BUILD_NUMBER)'));
      expect(infoPlist, contains('ITSAppUsesNonExemptEncryption'));
      expect(infoPlist, contains('UIBackgroundModes'));
      expect(infoPlist, contains('<string>location</string>'));
      expect(infoPlist, contains('<string>fetch</string>'));
      expect(infoPlist, contains('<string>remote-notification</string>'));
      expect(infoPlist, contains('NSMotionUsageDescription'));
      expect(infoPlist, contains('com.topografix.gpx'));
      expect(infoPlist, contains('com.garmin.tcx'));
      expect(infoPlist, contains('com.garmin.fit'));
      expect(infoPlist, contains('<string>hiqeo</string>'));

      final podfile = File('ios/Podfile').readAsStringSync();
      expect(podfile, contains("platform :ios, '15.0'"));
      expect(podfile.contains('PERMISSION_BLUETOOTH=1'), isFalse);

      final appFwPlist =
          File('ios/Flutter/AppFrameworkInfo.plist').readAsStringSync();
      expect(appFwPlist, contains('MinimumOSVersion'));
      expect(appFwPlist, contains('15.0'));

      final pbxproj =
          File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(pbxproj, contains('MARKETING_VERSION = "\$(FLUTTER_BUILD_NAME)"'));
      expect(pbxproj, contains('CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements'));
      expect(
        pbxproj,
        contains('CODE_SIGN_ENTITLEMENTS = Runner/RunnerDebug.entitlements'),
      );

      expect(
        HiqeoApiConfig.isOAuthCallback(
          Uri.parse('id.nama.namaapp://login-callback?code=abc'),
        ),
        isTrue,
      );
    });
  });
}
