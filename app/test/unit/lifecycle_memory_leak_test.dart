import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/background/app_background.dart';
import 'package:nama_app/design/motion/visual_effect_policy.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart';
import 'package:nama_app/features/trails/domain/heading_provider.dart';
import 'package:nama_app/infrastructure/api/hiqeo_api_client.dart';
import 'package:nama_app/infrastructure/api/hiqeo_ws_client.dart';
import 'package:nama_app/infrastructure/crypto/crypto_interfaces.dart';
import 'package:nama_app/infrastructure/location/pedometer_step_counter.dart';
import 'package:nama_app/infrastructure/power/power_profile_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DelayedBatteryReader implements BatteryReader {
  final Completer<int> levelCompleter = Completer<int>();

  @override
  Future<bool> isCharging() async => false;

  @override
  Future<int> levelPercent() => levelCompleter.future;
}

class _FakeOsPowerSaveSource implements OsPowerSaveSource {
  final StreamController<bool> controller = StreamController<bool>.broadcast();
  bool mode = false;

  @override
  Stream<bool> changes() => controller.stream;

  @override
  Future<bool> isPowerSaveMode() async => mode;

  Future<void> dispose() async => controller.close();
}

class _MemStore implements SecretValueStore {
  @override
  Future<void> delete(String key) async {}

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Kebocoran Memori & Keamanan Pasca-Dispose', () {
    test('PowerProfileController aman saat event tiba setelah dispose()',
        () async {
      final reader = _DelayedBatteryReader();
      final osSource = _FakeOsPowerSaveSource();
      final controller = PowerProfileController(
        reader: reader,
        osPowerSaveSource: osSource,
      );

      final pendingRefresh = controller.refresh();
      controller.dispose();

      reader.levelCompleter.complete(75);
      osSource.controller.add(true);
      await pendingRefresh;
      await osSource.dispose();
    });

    test(
        'PedometerStepCounter membatalkan listener & aman saat event/error tiba setelah dispose()',
        () async {
      final streamCtrl = StreamController<int>.broadcast();
      final pedometer = PedometerStepCounter(
        stepStreamOverride: streamCtrl.stream,
        persistBaseline: false,
      );

      pedometer.syncSession(
        sessionId: 'sess-1',
        activityPermissionGranted: true,
      );
      pedometer.dispose();

      streamCtrl.add(100);
      streamCtrl.addError(StateError('sensor dropped'));
      await Future<void>.delayed(Duration.zero);
      await streamCtrl.close();
    });

    test('HiqeoWsClient dispose menutup timer dan stream dengan bersih',
        () async {
      final api = HiqeoApiClient(
        secureStore: _MemStore(),
        baseUrlProvider: () => '',
      );
      final ws = HiqeoWsClient(api);
      ws.dispose();
      await ws.connect();
      await ws.disconnect();
    });

    test(
        'HeadingProvider menangani error sensor kompas, pause/resume, dan dispose',
        () async {
      final compassCtrl = StreamController<CompassEvent>.broadcast();
      final uncaught = <Object>[];

      await runZonedGuarded(() async {
        final provider = HeadingProvider(compassStream: compassCtrl.stream);
        compassCtrl.addError(StateError('magnetometer failure'));
        await Future<void>.delayed(Duration.zero);

        provider.pause();
        provider.resume();
        provider.updateCompassRaw(45.0, accuracyDeg: 10.0);
        expect(provider.currentReading, isNotNull);
        expect(provider.currentReading!.headingDeg, closeTo(45.0, 0.1));

        provider.dispose();
        await compassCtrl.close();
      }, (error, _) {
        uncaught.add(error);
      });

      expect(uncaught, isEmpty);
    });

    testWidgets(
        'AppBackground tidak membocorkan CurvedAnimation/Ticker saat berpindah halaman cepat lalu unmount',
        (tester) async {
      Widget buildFrame(AppBackgroundPage page, {required bool showAura}) {
        return MaterialApp(
          theme: hiqeoDarkTheme,
          home: VisualEffectPolicyScope(
            policy: VisualEffectPolicy.full,
            child: AppBackground(
              page: page,
              showAura: showAura,
              child: const SizedBox.expand(),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildFrame(AppBackgroundPage.beranda, showAura: true));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.pumpWidget(buildFrame(AppBackgroundPage.track, showAura: false));
      await tester.pump(const Duration(milliseconds: 40));

      await tester.pumpWidget(buildFrame(AppBackgroundPage.profil, showAura: true));
      await tester.pump(const Duration(milliseconds: 40));

      // Unmount langsung saat animasi intensitas/reset masih berjalan
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    });
  });
}
