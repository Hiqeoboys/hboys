import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/safety/domain/sos_radius_guard.dart';
import 'package:nama_app/features/safety/presentation/widgets/nearby_sos_modal_overlay.dart';
import 'package:nama_app/infrastructure/notifications/push_notification_service.dart';

void main() {
  group('Strict 5 km SOS Radius Guard', () {
    const double lat0 = -7.454000;
    const double lon0 = 110.440000;
    // 1 derajat lintang ~ 111.195 m
    const double degPerMeter = 1.0 / 111195.0;

    test('mengizinkan jarak 4,9 km (4.900 m) dan tepat 5,0 km', () {
      final near49 = evaluateSosNearbyRadius(
        payloadDistanceM: 4900,
        senderLat: lat0,
        senderLon: lon0,
        deviceLat: lat0 + 4900 * degPerMeter,
        deviceLon: lon0,
      );
      expect(near49.isAllowed, isTrue);
      expect(near49.verdict, SosNearbyRadiusVerdict.allowed);

      final exact5 = evaluateSosNearbyRadius(
        payloadDistanceM: 4999,
        senderLat: lat0,
        senderLon: lon0,
        deviceLat: lat0 + 4990 * degPerMeter,
        deviceLon: lon0,
      );
      expect(exact5.isAllowed, isTrue);
    });

    test('menolak keras jarak 5,1 km dan 17,0 km', () {
      final out51 = evaluateSosNearbyRadius(
        payloadDistanceM: 5100,
        senderLat: lat0,
        senderLon: lon0,
        deviceLat: lat0 + 5100 * degPerMeter,
        deviceLon: lon0,
      );
      expect(out51.isAllowed, isFalse);
      expect(out51.verdict, SosNearbyRadiusVerdict.rejectedPayloadTooFar);

      // Kasus nyata: server memakai lokasi lama (800 m), tapi HP sebenarnya 17,0 km jauhnya.
      final stale17km = evaluateSosNearbyRadius(
        payloadDistanceM: 800,
        senderLat: lat0,
        senderLon: lon0,
        deviceLat: lat0 + 17000 * degPerMeter,
        deviceLon: lon0,
      );
      expect(stale17km.isAllowed, isFalse);
      expect(stale17km.verdict, SosNearbyRadiusVerdict.rejectedDeviceTooFar);
      expect(stale17km.computedDistanceM, greaterThan(16900));
    });

    test('PushNotificationService menyaring sos_nearby > 5 km tetapi meloloskan kontak darurat (type=sos)', () async {
      final svc = PushNotificationService.instance;
      svc.deviceLocationOverrideForTesting = () async => (
            lat: lat0 + 17000 * degPerMeter,
            lon: lon0,
          );
      addTearDown(() => svc.deviceLocationOverrideForTesting = null);

      final nearby17km = InAppPushNotification.fromRemoteData(
        title: 'DARURAT SOS TERDEKAT',
        body: 'Seseorang butuh bantuan',
        data: <String, dynamic>{
          'type': 'sos_nearby',
          'lat': '$lat0',
          'lon': '$lon0',
          'distance_m': '850',
        },
      );
      expect(await svc.shouldDeliverNearbySos(nearby17km), isFalse);

      // Jarak 4,9 km lolos.
      svc.deviceLocationOverrideForTesting = () async => (
            lat: lat0 + 4900 * degPerMeter,
            lon: lon0,
          );
      expect(await svc.shouldDeliverNearbySos(nearby17km), isTrue);

      // Kontak darurat pribadi (type=sos) tetap diterima walau 17 km, dan bukan sos_nearby.
      svc.deviceLocationOverrideForTesting = () async => (
            lat: lat0 + 17000 * degPerMeter,
            lon: lon0,
          );
      final personalContactSos = InAppPushNotification.fromRemoteData(
        title: 'DARURAT SOS HIQEO',
        body: 'Teman butuh bantuan',
        data: <String, dynamic>{
          'type': 'sos',
          'sos_mode': 'nearby',
          'sender_name': 'Budi',
          'lat': '$lat0',
          'lon': '$lon0',
        },
      );
      expect(await svc.shouldDeliverNearbySos(personalContactSos), isTrue);
    });

    testWidgets('modal kontak darurat (type=sos) tidak salah berlabel radius 5 km', (tester) async {
      final personalContactSos = InAppPushNotification.fromRemoteData(
        title: 'DARURAT SOS HIQEO',
        body: 'Teman butuh bantuan',
        data: <String, dynamic>{
          'type': 'sos',
          'sos_mode': 'nearby',
          'sender_name': 'Budi',
          'lat': '$lat0',
          'lon': '$lon0',
          'distance_label': '17,0 km',
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showNearbySosModalOverlay(context, personalContactSos),
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Sinyal SOS Kontak Darurat'), findsOneWidget);
      expect(find.text('Budi'), findsOneWidget);
      expect(find.text('Sinyal SOS Terdekat'), findsNothing);
      expect(find.text('Peringatan radius 5 km'), findsNothing);
    });
  });
}
