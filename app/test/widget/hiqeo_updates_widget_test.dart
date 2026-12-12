import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/platform/phone_dialer.dart';
import 'package:nama_app/core/ui/prism/hiqeo_prism_theme.dart';
import 'package:nama_app/core/ui/prism/swipe_to_start_slider.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/safety/application/sos_action_service.dart';
import 'package:nama_app/features/safety/application/sos_location.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:nama_app/features/safety/domain/safety_repository.dart';
import 'package:nama_app/features/safety/domain/sos_category.dart';
import 'package:nama_app/features/safety/domain/sos_event.dart';
import 'package:nama_app/features/safety/presentation/sos_page.dart';
import 'package:nama_app/features/social/presentation/social_leaderboard_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSafetyRepo implements SafetyRepository {
  final Map<String, SosEvent> events = <String, SosEvent>{};

  @override
  Future<List<SosEvent>> activeSosEvents() async => events.values
      .where((e) => e.status == SosEventStatus.active)
      .toList(growable: false);

  @override
  Future<bool> cancelSosEvent(String id, DateTime nowUtc) async => true;

  @override
  Future<List<EmergencyContact>> contactsOf(String userId) async =>
      const <EmergencyContact>[];

  @override
  Future<void> deleteContact(String id) async {}

  @override
  Future<SosEvent?> findSosEvent(String id) async => events[id];

  @override
  Future<void> saveContact(EmergencyContact contact) async {}

  @override
  Future<void> saveSosEvent(SosEvent event) async {
    events[event.id] = event;
  }

  @override
  Stream<List<EmergencyContact>> watchContacts(String userId) =>
      const Stream<List<EmergencyContact>>.empty();

  @override
  Stream<List<SosEvent>> watchSosEvents() =>
      const Stream<List<SosEvent>>.empty();
}

class _FakeSosLoc implements SosLocationProvider {
  @override
  Future<SosFix?> locate() async => const SosFix(
        lat: -7.45,
        lon: 110.44,
        accuracyM: 6,
        altitudeM: 2800,
      );
}

class _FakeDialer implements PhoneDialer {
  @override
  Future<bool> dial(String number) async => true;
}

class _FakeActionRunner implements SosActionRunner {
  int activateCount = 0;

  @override
  Future<SosDispatchOutcome> activate({
    required String sosUuid,
    required SosFix? fix,
    required SosCategory category,
    required DateTime triggeredAtUtc,
    SafetyRepository? safetyRepository,
  }) async {
    activateCount++;
    return const SosDispatchOutcome(
      flashlightActive: true,
      sirenActive: true,
      savedRemoteUpsert: true,
      notifiedEmergencyContacts: true,
      remoteSosId: 'sos-remote-1',
    );
  }

  @override
  Future<void> deactivate({String? remoteSosId}) async {}
}

void _mockPlatform(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

Future<void> _dragSliderAcross(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final box = tester.getRect(finder);
  final start = Offset(box.left + 28, box.center.dy);
  final gesture = await tester.startGesture(start);
  await tester.pump();
  final stepDx = (box.width - 20) / 5;
  for (var i = 0; i < 6; i++) {
    await gesture.moveBy(Offset(stepDx, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
      'Poin 4: Slider SOS nonaktif di luar sesi mendaki/turun dan aktif saat sesi berjalan',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    _mockPlatform(tester);
    final repo = _FakeSafetyRepo();
    final runner = _FakeActionRunner();

    // 1. Tidak ada sesi mendaki/turun aktif -> slider terkunci & banner tampil.
    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoDarkTheme,
        home: SosPage(
          repository: repo,
          locationProvider: _FakeSosLoc(),
          dialer: _FakeDialer(),
          actionRunner: runner,
          clock: FakeClock(DateTime.utc(2026, 12, 1, 9)),
          isHikeSessionActiveOverride: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('sos-inactive-hike-notice')),
      findsOneWidget,
    );
    final disabledSlider = tester.widget<SwipeToStartSlider>(
      find.byKey(const ValueKey<String>('sos-swipe-slider')),
    );
    expect(disabledSlider.enabled, isFalse);

    await _dragSliderAcross(
      tester,
      find.byKey(const ValueKey<String>('sos-swipe-slider')),
    );
    expect(runner.activateCount, 0);
    expect(repo.events, isEmpty);

    // 2. Sesi mendaki/turun aktif -> slider aktif & mengaktifkan SOS saat digeser.
    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoDarkTheme,
        home: SosPage(
          repository: repo,
          locationProvider: _FakeSosLoc(),
          dialer: _FakeDialer(),
          actionRunner: runner,
          clock: FakeClock(DateTime.utc(2026, 12, 1, 9, 5)),
          isHikeSessionActiveOverride: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('sos-inactive-hike-notice')),
      findsNothing,
    );
    final enabledSlider = tester.widget<SwipeToStartSlider>(
      find.byKey(const ValueKey<String>('sos-swipe-slider')),
    );
    expect(enabledSlider.enabled, isTrue);

    await _dragSliderAcross(
      tester,
      find.byKey(const ValueKey<String>('sos-swipe-slider')),
    );
    expect(runner.activateCount, 1);
    expect(repo.events, hasLength(1));
  });

  testWidgets(
      'Poin 5: Slider SOS & Siapkan Pendakian tidak terpotong di lebar sempit 320dp + textScale 1.4',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoDarkTheme,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.4),
          ),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  SwipeToStartSlider(
                    label: 'Geser untuk kirim SOS',
                    onCompleted: () {},
                  ),
                  const SizedBox(height: 16),
                  SwipeToStartSlider(
                    label: 'Geser untuk mulai pendakian',
                    onCompleted: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Geser untuk kirim SOS'), findsOneWidget);
    expect(find.text('Geser untuk mulai pendakian'), findsOneWidget);
  });

  testWidgets(
      'Poin 11: Hanya Rank #1 yang memakai kartu gradiens unik pada semua kategori leaderboard (Obsidian & Alpine Frost)',
      (tester) async {
    const entries = <LeaderboardRowEntry>[
      LeaderboardRowEntry(
        rank: 1,
        userId: 'u-1',
        username: 'juara',
        displayName: 'Juara Satu',
        mountainsCount: 12,
        distanceM: 92400,
        maxElevationM: 3676,
      ),
      LeaderboardRowEntry(
        rank: 2,
        userId: 'u-2',
        username: 'runnerup',
        displayName: 'Peringkat Dua',
        mountainsCount: 8,
        distanceM: 64100,
        maxElevationM: 3145,
      ),
      LeaderboardRowEntry(
        rank: 3,
        userId: 'u-3',
        username: 'ketiga',
        displayName: 'Peringkat Tiga',
        mountainsCount: 5,
        distanceM: 41200,
        maxElevationM: 2956,
      ),
    ];

    for (final theme in <ThemeData>[hiqeoDarkTheme, hiqeoLightTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SocialLeaderboardTab(
              key: ValueKey<String>('lb-${theme.brightness.name}'),
              isOnlineChecker: () async => true,
              fetchRankingsOverride: (_, __) async => entries,
              pendingHikingCountOverride: () async => 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Hanya 1 kartu Rank #1 dengan palette leaderboardCrown
      final rank1CardFinder =
          find.byKey(const ValueKey<String>('leaderboard-rank-1-card'));
      expect(rank1CardFinder, findsOneWidget);
      final rank1Card = tester.widget<HiqeoGradientCard>(rank1CardFinder);
      expect(rank1Card.palette, HiqeoMeshPaletteId.leaderboardCrown);
      expect(find.byType(HiqeoGradientCard), findsOneWidget);

      // Pindah ke Jarak Terjauh & Elevasi Tertinggi -> tetap hanya Rank #1 bergradiens
      await tester.tap(find.byKey(const ValueKey<String>('lb-cat-distance')));
      await tester.pumpAndSettle();
      expect(rank1CardFinder, findsOneWidget);
      expect(find.byType(HiqeoGradientCard), findsOneWidget);
      expect(find.text('92.4 km'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('lb-cat-elevation')));
      await tester.pumpAndSettle();
      expect(rank1CardFinder, findsOneWidget);
      expect(find.byType(HiqeoGradientCard), findsOneWidget);
      expect(find.text('3676 mdpl'), findsOneWidget);
    }
  });
}
