import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/preparation/application/packing_list_store.dart';
import 'package:nama_app/features/preparation/presentation/siap_naik_page.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:shared_preferences/shared_preferences.dart';

PermissionReport _permission({required bool ready}) => PermissionReport(
      notificationGranted: true,
      locationWhileInUse: true,
      locationAlways: ready,
      locationServiceEnabled: true,
      preciseLocation: true,
      ignoringBatteryOptimizations: true,
    );

EmergencyContact _grantedContact() => EmergencyContact(
      id: 'c1',
      userId: 'user-1',
      name: 'Ibu',
      phoneE164: '+628123456789',
      consentStatus: EmergencyContactConsentStatus.granted,
      consentAtUtc: DateTime.utc(2026, 10, 21),
      createdAtUtc: DateTime.utc(2026, 10, 20),
    );

GoRouter _router(Widget page) {
  Widget destination(String text) => Scaffold(body: Center(child: Text(text)));
  return GoRouter(
    initialLocation: '/siap-naik',
    routes: <RouteBase>[
      GoRoute(path: '/siap-naik', builder: (_, __) => page),
      GoRoute(path: '/peta', builder: (_, __) => destination('Tujuan Peta')),
      GoRoute(
          path: '/peta/jalur', builder: (_, __) => destination('Tujuan Jalur')),
      GoRoute(
          path: '/profil', builder: (_, __) => destination('Tujuan Profil')),
    ],
  );
}

void _setTallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pump(WidgetTester tester, Widget page) async {
  _setTallPhone(tester);
  await tester.pumpWidget(
    MaterialApp.router(
      theme: hiqeoLightTheme,
      routerConfig: _router(page),
    ),
  );
  await tester.pumpAndSettle();
}

SiapNaikPage _page({
  GroupHikePlanStore? store,
  bool permissionReady = true,
  bool mapReady = true,
  Future<List<EmergencyContact>> Function(String userId)? contactLoader,
  Future<bool> Function()? onStartHike,
  String? Function()? startFailureMessage,
  bool hikeActive = false,
}) =>
    SiapNaikPage(
      groupHikePlanStore: store,
      permissionCheck: () async => _permission(ready: permissionReady),
      offlineMapCheck: (mountain) async => mapReady,
      contactLoader: contactLoader ??
          (userId) async => <EmergencyContact>[_grantedContact()],
      onStartHike: onStartHike ?? () async => true,
      startFailureMessage: startFailureMessage,
      hikeActive: () => hikeActive,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackingListStore.setInstanceForTesting(PackingListStore());
    GroupHikePlanStore.setInstanceForTesting(GroupHikePlanStore());
  });

  testWidgets('menampilkan persiapan solo 2 langkah tanpa bagian Rombongan',
      (tester) async {
    await _pump(tester, _page());

    expect(find.text('Pilih gunung yang ingin didaki'), findsOneWidget);
    expect(find.text('Solo'), findsNothing);
    expect(find.text('Beregu (Grup)'), findsNothing);
    expect(find.text('Geser untuk mulai pendakian'), findsOneWidget);
  });

  testWidgets('mulai pendakian membuka layar pelacakan saat berhasil',
      (tester) async {
    final store = GroupHikePlanStore();
    await store.setSoloPlan(
      const SoloHikePlan(
        mountainId: 'prau',
        mountainName: 'Gunung Prau',
        trailId: 'prau_patak_banteng',
        trailName: 'Via Patak Banteng',
      ),
    );
    await _pump(tester, _page(store: store));

    final sliderFinder = find.byKey(const ValueKey<String>('siap-naik-mulai'));
    await tester.scrollUntilVisible(
      sliderFinder,
      250.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(sliderFinder);
    await tester.pumpAndSettle();
    await tester.drag(sliderFinder, const Offset(340, 0));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('siap-naik-packing-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Tujuan Peta'), findsOneWidget);
  });

  testWidgets('mulai pendakian gagal memberi pesan dan tetap di layar',
      (tester) async {
    final store = GroupHikePlanStore();
    await store.setSoloPlan(
      const SoloHikePlan(
        mountainId: 'prau',
        mountainName: 'Gunung Prau',
        trailId: 'prau_patak_banteng',
        trailName: 'Via Patak Banteng',
      ),
    );
    await _pump(
      tester,
      _page(
        store: store,
        onStartHike: () async => false,
        startFailureMessage: () => 'Izin lokasi belum lengkap.',
      ),
    );

    final sliderFinder = find.byKey(const ValueKey<String>('siap-naik-mulai'));
    await tester.scrollUntilVisible(
      sliderFinder,
      250.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(sliderFinder);
    await tester.pumpAndSettle();
    await tester.drag(sliderFinder, const Offset(340, 0));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('siap-naik-packing-continue')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Izin lokasi belum lengkap.'), findsOneWidget);
    expect(find.text('Gunung Prau'), findsOneWidget);
  });
}
