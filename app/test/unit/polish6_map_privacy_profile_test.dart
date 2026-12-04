import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/ui/prism/dot_matrix_text.dart';
import 'package:nama_app/core/ui/prism/hiqeo_prism_theme.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/theme_mode_controller.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/auth/domain/auth_service.dart';
import 'package:nama_app/features/auth/domain/profile_repository.dart';
import 'package:nama_app/features/history/presentation/widgets/history_route_tile_preview.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/presentation/map_page.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/plus/domain/cloud_backup_bundle.dart';
import 'package:nama_app/features/profile/application/profile_privacy_service.dart';
import 'package:nama_app/features/profile/presentation/other_user_profile_page.dart';
import 'package:nama_app/features/profile/presentation/settings_page.dart';
import 'package:nama_app/features/social/data/friends_service.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/account_fakes.dart';
import '../support/real_font.dart';

final Uint8List _testIdentityKey =
    Uint8List.fromList(List<int>.generate(32, (i) => i + 7));

class _InMemoryThemeStore implements ThemeModeStore {
  ThemeMode saved = ThemeMode.light;

  @override
  Future<ThemeMode> readMode() async => saved;

  @override
  Future<void> writeMode(ThemeMode mode) async => saved = mode;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Polish 6 — 3D to 2D Map Camera Restore (resolveReturn2dCamera)', () {
    const merbabuBounds = GeoBounds(
      south: -7.505,
      west: 110.385,
      north: -7.435,
      east: 110.480,
    );

    test(
      'rejects Dubai/out-of-bounds 3D camera and falls back to saved 2D camera near mountain',
      () {
        final resolved = resolveReturn2dCamera(
          threeDCamera: const MapCameraSnapshot(
            lat: 25.2048,
            lon: 55.2708,
            zoom: 12.0,
            bearing: 42.0,
          ),
          saved2dCamera: const MapCameraSnapshot(
            lat: -7.465,
            lon: 110.440,
            zoom: 14.2,
            bearing: 18.0,
          ),
          packageBounds: merbabuBounds,
        );

        expect(resolved.lat, closeTo(-7.465, 1e-4));
        expect(resolved.lon, closeTo(110.440, 1e-4));
        expect(resolved.zoom, closeTo(14.2, 1e-4));
        expect(resolved.bearing, closeTo(18.0, 1e-4));
      },
    );

    test(
      'preserves valid 3D camera inside active mountain radius',
      () {
        final resolved = resolveReturn2dCamera(
          threeDCamera: const MapCameraSnapshot(
            lat: -7.454,
            lon: 110.441,
            zoom: 15.1,
            bearing: 285.0,
          ),
          saved2dCamera: const MapCameraSnapshot(
            lat: -7.480,
            lon: 110.455,
            zoom: 13.4,
            bearing: 0.0,
          ),
          routeBounds: merbabuBounds,
        );

        expect(resolved.lat, closeTo(-7.454, 1e-4));
        expect(resolved.lon, closeTo(110.441, 1e-4));
        expect(resolved.zoom, closeTo(15.1, 1e-4));
        expect(resolved.bearing, closeTo(285.0, 1e-4));
      },
    );

    test(
      'falls back to route/package anchor center when both 3D and saved 2D cameras are invalid',
      () {
        final resolved = resolveReturn2dCamera(
          threeDCamera: const MapCameraSnapshot(lat: 0.0, lon: 0.0, zoom: 10),
          saved2dCamera: const MapCameraSnapshot(
            lat: 25.2048,
            lon: 55.2708,
            zoom: 11.0,
          ),
          packageBounds: merbabuBounds,
        );

        expect(resolved.lat, closeTo(merbabuBounds.center.lat, 1e-4));
        expect(resolved.lon, closeTo(merbabuBounds.center.lon, 1e-4));
        expect(resolved.zoom, greaterThanOrEqualTo(12.0));
      },
    );
  });

  group('Polish 6 — ClimberActivityItem Telemetry & Route Parsing', () {
    test('parses route_points, calories, steps, avg_pace, and fallback polyline', () {
      final enriched = ClimberActivityItem.fromJson(<String, dynamic>{
        'id': 'hike-1',
        'activity_type': 'hiking',
        'mountain_name': 'Gunung Merbabu',
        'trail_name': 'Via Selo',
        'distance_m': 6400,
        'moving_seconds': 9000,
        'elevation_gain_m': 1180,
        'max_elevation_m': 3145,
        'calories': 1420.4,
        'steps': 9450,
        'route_points': const <List<double>>[
          <double>[-7.4836, 110.4594],
          <double>[-7.4680, 110.4500],
          <double>[-7.4537, 110.4406],
        ],
        'started_at': '2026-11-29T01:00:00Z',
      });

      expect(enriched, isNotNull);
      expect(enriched!.title, 'Gunung Merbabu');
      expect(enriched.trailName, 'Via Selo');
      expect(enriched.calories, closeTo(1420.4, 0.01));
      expect(enriched.steps, 9450);
      expect(enriched.routePoints, hasLength(3));

      final encoded = encodeSimplifiedRoutePolyline(<TrackPoint>[
        TrackPoint(
          lat: -7.56,
          lon: 110.44,
          accuracyM: 6.0,
          timestampUtc: DateTime.utc(2026, 11, 20, 1, 0),
        ),
        TrackPoint(
          lat: -7.54,
          lon: 110.45,
          accuracyM: 6.0,
          timestampUtc: DateTime.utc(2026, 11, 20, 1, 30),
        ),
      ])!;
      final legacyFromPoly = ClimberActivityItem.fromJson(<String, dynamic>{
        'id': 'jog-legacy',
        'activity_type': 'jogging',
        'distance_km': 5.2,
        'duration_seconds': 1800,
        'elevation_gain_m': 45,
        'route_polyline_b64': encoded.gzipBase64,
        'started_at': '2026-11-28T06:00:00Z',
      });

      expect(legacyFromPoly, isNotNull);
      expect(legacyFromPoly!.title, 'Catatan Jogging');
      expect(legacyFromPoly.distanceM, closeTo(5200, 0.1));
      expect(legacyFromPoly.movingSeconds, 1800);
      expect(legacyFromPoly.calories, isNull);
      expect(legacyFromPoly.steps, isNull);
      expect(legacyFromPoly.routePoints, hasLength(2));
    });
  });

  group('Polish 6 — Settings Privacy Visibility Dropdown', () {
    testWidgets(
      'starts collapsed, expands 3 options on tap, and persists selection cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(390, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = FakeAuthService(
          isConfigured: true,
          currentUser: const AuthUser(
            id: 'user-1',
            email: 'rani@example.com',
            displayName: 'Rani Puspita',
            provider: AuthProviderKind.google,
          ),
        );
        final profiles = FakeProfileRepository()
          ..current = UserProfile(
            userId: 'user-1',
            username: 'rani',
            publicKeyBase64: base64Encode(_testIdentityKey),
          );
        final account = AccountController(
          authService: auth,
          profileRepository: profiles,
          keyDirectory: FakeKeyDirectory(),
          identity: FakeIdentity(_testIdentityKey),
        );
        final theme = ThemeModeController(store: _InMemoryThemeStore());
        await theme.load();
        addTearDown(() async {
          account.dispose();
          await auth.close();
        });

        ProfileStatsVisibility? savedVisibility;

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: SettingsPage(
              accountController: account,
              themeController: theme,
              permissionLoader: () async => const PermissionReport(
                notificationGranted: true,
                locationWhileInUse: true,
                locationAlways: false,
                locationServiceEnabled: true,
                preciseLocation: true,
                ignoringBatteryOptimizations: false,
                activityRecognitionGranted: true,
              ),
              cacheLoader: () async => const CacheUsageSummary(
                mapCacheBytes: 0,
                tempCacheBytes: 0,
              ),
              onSaveStatsVisibility: (next) async {
                savedVisibility = next;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final trigger = find.byKey(
          const ValueKey<String>('settings-privacy-dropdown-trigger'),
        );
        expect(trigger, findsOneWidget);
        final triggerBox = tester.getSize(trigger);
        expect(triggerBox.height, greaterThanOrEqualTo(48));

        // Starts collapsed: option tiles are absent from widget tree.
        expect(
          find.byKey(const ValueKey<String>('settings-privacy-friends')),
          findsNothing,
        );

        await tester.tap(trigger);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('settings-privacy-everyone')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('settings-privacy-friends')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('settings-privacy-none')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('settings-privacy-friends')),
        );
        await tester.pumpAndSettle();

        expect(savedVisibility, ProfileStatsVisibility.friends);

        // Collapses automatically and shows the active choice label in trigger.
        expect(
          find.byKey(const ValueKey<String>('settings-privacy-none')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: trigger,
            matching: find.text(ProfileStatsVisibility.friends.label),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('Polish 6 — OtherUserProfilePage Badge, Gradients, & History Cards', () {
    OtherUserProfileData buildProfile({
      required bool isPlus,
      String? plusPlanId,
      bool isUltima = false,
      List<ClimberActivityItem> history = const <ClimberActivityItem>[],
    }) =>
        OtherUserProfileData(
          userId: 'climber-42',
          username: 'arya_merbabu',
          displayName: 'Arya Pratama',
          isOfficial: true,
          isPlus: isPlus,
          plusPlanId: plusPlanId,
          isUltima: isUltima,
          mountainsClimbed: 4,
          totalDistanceM: 42300,
          totalMovingSeconds: 19800,
          highestElevationM: 3145,
          statsVisibility: 'everyone',
          canViewStats: true,
          recentHistory: history,
        );

    final sampleHistory = <ClimberActivityItem>[
      ClimberActivityItem.fromJson(<String, dynamic>{
        'id': 'ses-merbabu',
        'activity_type': 'hiking',
        'mountain_name': 'Gunung Merbabu',
        'trail_name': 'Via Selo',
        'distance_m': 6800,
        'moving_seconds': 14400,
        'elevation_gain_m': 1290,
        'max_elevation_m': 3145,
        'calories': 1680,
        'steps': 11240,
        'route_points': const <List<double>>[
          <double>[-7.4836, 110.4594],
          <double>[-7.4680, 110.4500],
          <double>[-7.4537, 110.4406],
        ],
        'started_at': '2026-11-27T01:00:00Z',
      })!,
      ClimberActivityItem.fromJson(<String, dynamic>{
        'id': 'ses-legacy',
        'activity_type': 'hiking',
        'mountain_name': 'Gunung Prau',
        'distance_m': 4500,
        'moving_seconds': 7200,
        'elevation_gain_m': 0,
        'started_at': '2026-11-10T02:00:00Z',
      })!,
    ];

    testWidgets(
      'uses bright opposite gradient presets on Obsidian Dark and dark presets on Alpine Frost Light',
      (tester) async {
        await loadPlusJakartaSans(tester);
        final data = buildProfile(
          isPlus: true,
          plusPlanId: 'annual',
          history: sampleHistory,
        );

        Future<void> pumpTheme(ThemeData theme) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: OtherUserProfilePage(
                userId: data.userId,
                profileLoader: (_) async => data,
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }

        await pumpTheme(hiqeoDarkTheme);
        var cards = tester
            .widgetList<HiqeoGradientCard>(find.byType(HiqeoGradientCard))
            .toList();
        expect(cards, hasLength(3));
        expect(cards[0].palette, HiqeoMeshPaletteId.glacierSapphire);
        expect(cards[1].palette, HiqeoMeshPaletteId.coralBlossom);
        expect(cards[2].palette, HiqeoMeshPaletteId.emeraldBreeze);
        expect(
          tester.widget<DotMatrixText>(find.byType(DotMatrixText).first).color,
          const Color(0xFF0B1020),
        );

        await pumpTheme(hiqeoLightTheme);
        cards = tester
            .widgetList<HiqeoGradientCard>(find.byType(HiqeoGradientCard))
            .toList();
        expect(cards, hasLength(3));
        expect(cards[0].palette, HiqeoMeshPaletteId.glacierSapphire);
        expect(cards[1].palette, HiqeoMeshPaletteId.coralBlossom);
        expect(cards[2].palette, HiqeoMeshPaletteId.emeraldBreeze);
        expect(
          tester.widget<DotMatrixText>(find.byType(DotMatrixText).first).color,
          const Color(0xFFF8FAFC),
        );

        // Stat card slots include unit 'puncak', 'km', and duration unit cleanly.
        expect(find.byType(DotMatrixText), findsNWidgets(3));
        expect(find.text('puncak'), findsOneWidget);
        expect(find.text('km'), findsOneWidget);
        expect(find.text('jam'), findsOneWidget);

        // Enriched history renders mountain name, 2D route preview, metrics, '-' fallback, & 0 BackdropFilter.
        expect(find.text('Gunung Merbabu'), findsOneWidget);
        expect(find.text('Via Selo'), findsOneWidget);
        expect(find.byType(HistoryRouteTilePreview), findsOneWidget);
        expect(find.text('1.680 kkal'), findsOneWidget);
        expect(find.text('11.240'), findsOneWidget);
        expect(find.text('3.145 mdpl'), findsOneWidget);
        expect(find.text('-'), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(Scrollable),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'separates tier badge onto its own row below @username and hides it on Free',
      (tester) async {
        await loadPlusJakartaSans(tester);

        Future<void> pumpTier({
          required bool isPlus,
          String? plusPlanId,
          bool isUltima = false,
        }) async {
          final data = buildProfile(
            isPlus: isPlus,
            plusPlanId: plusPlanId,
            isUltima: isUltima,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: hiqeoLightTheme,
              home: OtherUserProfilePage(
                userId: data.userId,
                profileLoader: (_) async => data,
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
        }

        await pumpTier(isPlus: true, plusPlanId: 'annual');
        final usernameY = tester.getBottomLeft(find.text('@arya_merbabu')).dy;
        final badgeFinder = find.byKey(
          const ValueKey<String>('other-user-plus-badge'),
        );
        expect(badgeFinder, findsOneWidget);
        expect(find.text('Hiqeo Plus · Tahunan'), findsOneWidget);
        expect(tester.getTopLeft(badgeFinder).dy, greaterThan(usernameY));

        await pumpTier(isPlus: true, plusPlanId: 'student_annual');
        expect(find.text('Hiqeo Plus · Pelajar'), findsOneWidget);

        await pumpTier(isPlus: true, plusPlanId: 'trip_pass_3d');
        expect(find.text('Hiqeo Plus · Starter'), findsOneWidget);

        await pumpTier(isPlus: true, plusPlanId: 'ultima', isUltima: true);
        expect(
          find.byKey(const ValueKey<String>('other-user-ultima-badge')),
          findsOneWidget,
        );

        await pumpTier(isPlus: false, plusPlanId: 'free');
        expect(
          find.byKey(const ValueKey<String>('other-user-plus-badge')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('other-user-ultima-badge')),
          findsNothing,
        );
      },
    );
  });
}
