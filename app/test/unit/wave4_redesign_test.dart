import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:nama_app/app/app.dart';
import 'package:nama_app/bootstrap.dart';
import 'package:nama_app/core/ui/prism/prism.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/theme_mode_controller.dart';
import 'package:nama_app/features/analytics/presentation/widgets/sport_science_charts.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/auth/domain/auth_service.dart';
import 'package:nama_app/features/auth/domain/profile_repository.dart';
import 'package:nama_app/features/auth/presentation/account_page.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/plus/application/plus_navigation.dart';
import 'package:nama_app/features/plus/domain/annual_recap.dart';
import 'package:nama_app/features/plus/domain/hike_analytics.dart';
import 'package:nama_app/features/plus/infrastructure/plus_local_caches.dart';
import 'package:nama_app/features/plus/presentation/advanced_analytics_page.dart';
import 'package:nama_app/features/plus/presentation/annual_recap_page.dart';
import 'package:nama_app/features/plus/presentation/route_estimate_page.dart';
import 'package:nama_app/features/plus/presentation/route_weather_page.dart';
import 'package:nama_app/features/profile/domain/profile_summary.dart';
import 'package:nama_app/features/profile/presentation/other_user_profile_page.dart';
import 'package:nama_app/features/profile/presentation/profil_page.dart';
import 'package:nama_app/features/profile/presentation/settings_page.dart';
import 'package:nama_app/features/social/data/community_service.dart';
import 'package:nama_app/features/social/presentation/community_chat_page.dart';
import 'package:nama_app/features/social/presentation/social_leaderboard_tab.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/account_fakes.dart';
import '../support/plus_fixtures.dart';
import '../support/plus_widget_harness.dart';
import '../support/real_font.dart';

class _MemoryThemeStore implements ThemeModeStore {
  ThemeMode saved = ThemeMode.light;

  @override
  Future<ThemeMode> readMode() async => saved;

  @override
  Future<void> writeMode(ThemeMode mode) async => saved = mode;
}

class _FixedChatAccount extends AccountController {
  _FixedChatAccount({
    UserProfile? fixedProfile,
  })  : _fixedProfile = fixedProfile,
        super(
          authService: FakeAuthService(
            currentUser: const AuthUser(
              id: 'u-me',
              email: 'me@example.com',
              displayName: 'Bima',
              provider: AuthProviderKind.google,
            ),
          ),
          profileRepository: FakeProfileRepository()..current = fixedProfile,
          keyDirectory: FakeKeyDirectory(),
          identity: FakeIdentity(Uint8List.fromList(List<int>.filled(32, 7))),
          clock: FakeClock(DateTime.utc(2026, 11, 22)),
        );

  final UserProfile? _fixedProfile;

  @override
  void initialize() {}

  @override
  AuthUser? get user => const AuthUser(
        id: 'u-me',
        email: 'me@example.com',
        displayName: 'Bima',
        provider: AuthProviderKind.google,
      );

  @override
  UserProfile? get profile => _fixedProfile;

  @override
  bool get isLoading => false;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AccountController.evictLocalAvatarFileCache();
  });

  group('Wave 4 Chat & Social', () {
    testWidgets(
      'Community chat renders 1 gray checkmark on sent messages',
      (tester) async {
        await loadPlusJakartaSans(tester);
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final community = CommunitySummary(
          id: 'comm-1',
          name: 'Pendaki Merbabu',
          description: 'Info jalur resmi',
          ownerId: 'owner-1',
          memberCount: 24,
          isJoined: true,
          createdAt: DateTime.utc(2026, 11, 1),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: CommunityChatPage(
              community: community,
              hasFullSocialOverride: true,
              currentUserIdOverride: 'u-me',
              initialMessages: <CommunityMessage>[
                CommunityMessage(
                  id: 'cm-1',
                  communityId: community.id,
                  senderId: 'u-me',
                  senderName: 'Bima',
                  messageType: CommunityMessageType.text,
                  content: 'Halo komunitas!',
                  createdAt: DateTime.utc(2026, 11, 20, 8),
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final commIconFinder =
            find.byKey(const ValueKey<String>('community-bubble-status-sent'));
        expect(commIconFinder, findsOneWidget);
        final commIcon = tester.widget<Icon>(commIconFinder);
        expect(commIcon.icon, LucideIcons.check);
        expect(commIcon.color, const Color(0xFF475569));
      },
    );

    testWidgets(
      'Leaderboard uses annual reset with 3 categories, hides @username and tersinkron wording, and applies Plus rim strictly',
      (tester) async {
        await loadPlusJakartaSans(tester);
        final requestedCategories = <LeaderboardCategory>[];
        final requestedPeriods = <LeaderboardPeriod>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: Scaffold(
              body: SocialLeaderboardTab(
                isOnlineChecker: () async => true,
                pendingHikingCountOverride: () async => 2,
                fetchRankingsOverride: (cat, period) async {
                  requestedCategories.add(cat);
                  requestedPeriods.add(period);
                  return const <LeaderboardRowEntry>[
                    LeaderboardRowEntry(
                      rank: 1,
                      userId: 'u-plus',
                      username: 'rani_puncak',
                      displayName: 'Rani',
                      mountainsCount: 7,
                      distanceM: 64200,
                      maxElevationM: 3676,
                      hasPlusRim: true,
                    ),
                    LeaderboardRowEntry(
                      rank: 2,
                      userId: 'u-starter',
                      username: 'adi_trail',
                      displayName: 'Adi',
                      mountainsCount: 5,
                      distanceM: 41000,
                      maxElevationM: 3145,
                      hasPlusRim: false,
                    ),
                  ];
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(requestedPeriods, <LeaderboardPeriod>[LeaderboardPeriod.yearly]);
        expect(find.text('Gunung Terbanyak'), findsOneWidget);
        expect(find.text('Jarak Terjauh'), findsOneWidget);
        expect(find.text('Elevasi Tertinggi'), findsOneWidget);
        expect(find.text('@rani_puncak'), findsNothing);
        expect(find.text('@adi_trail'), findsNothing);
        expect(find.textContaining('tersinkron'), findsNothing);
        expect(find.text('7 gunung'), findsOneWidget);

        final avatars =
            tester.widgetList<HiqeoUserAvatar>(find.byType(HiqeoUserAvatar));
        expect(avatars.first.hasPlusRimOverride, isTrue);
        expect(avatars.last.hasPlusRimOverride, isFalse);

        await tester.tap(
          find.byKey(const ValueKey<String>('lb-cat-elevation')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(requestedCategories.last, LeaderboardCategory.elevation);
        expect(find.text('3676 mdpl'), findsOneWidget);
      },
    );

    testWidgets(
      'OtherUserProfilePage follows Alpine Frost / Obsidian theme with DotMatrixText stats',
      (tester) async {
        await loadPlusJakartaSans(tester);
        for (final entry in <(ThemeData, Color)>[
          (hiqeoLightTheme, HiqeoPrismTheme.alpineFrost.canvasColor),
          (hiqeoDarkTheme, HiqeoPrismTheme.obsidian.canvasColor),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: entry.$1,
              home: const OtherUserProfilePage(
                userId: 'other-1',
                initialName: 'Sinta',
                initialUsername: 'sinta_mdpl',
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
          expect(scaffold.backgroundColor, entry.$2);
          expect(find.byType(DotMatrixText), findsNWidgets(3));
          expect(
            find.descendant(
              of: find.byType(Scrollable),
              matching: find.byType(BackdropFilter),
            ),
            findsNothing,
          );
        }
      },
    );
  });

  group('Wave 4 Profile, Account, Settings, & Theme Switching', () {
    test('ProfileSummary tracks maxElevationM and DotMatrix digit helpers', () {
      final summary = ProfileSummary.fromSessions(<TrackingSession>[
        TrackingSession(
          id: 's1',
          startedAtUtc: DateTime.utc(2026, 8, 1),
          endedAtUtc: DateTime.utc(2026, 8, 1, 5),
          distanceM: 8800,
          movingSeconds: 12000,
          elevationGainM: 1250,
          maxElevationM: 3145,
          status: TrackingSessionStatus.completed,
        ),
        TrackingSession(
          id: 's2',
          startedAtUtc: DateTime.utc(2026, 9, 1),
          endedAtUtc: DateTime.utc(2026, 9, 1, 6),
          distanceM: 18200,
          movingSeconds: 18000,
          elevationGainM: 1620,
          maxElevationM: 3676,
          status: TrackingSessionStatus.completed,
        ),
      ]);

      expect(summary.hikeCount, 2);
      expect(summary.maxElevationM, 3676);
      expect(summary.distanceKmDigits, '27');
      expect(summary.maxElevationDigits, '3676');
    });

    testWidgets(
      'ProfilPage renders top-right gear button, 3 gradient dot-matrix cards, 4 minimal menu rows, and zero BackdropFilter/Opacity',
      (tester) async {
        await loadPlusJakartaSans(tester);
        tester.view.physicalSize = const Size(420, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final keyBytes = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
        final profile = UserProfile(
          userId: 'user-1',
          username: 'rey_amadeus',
          fullName: 'Rey Amadeus',
          birthDate: DateTime(1999, 5, 14),
          isPlus: true,
          plusPlanId: 'annual',
          publicKeyBase64: base64Encode(keyBytes),
          isProfileComplete: true,
        );
        final account = AccountController(
          authService: FakeAuthService(
            currentUser: const AuthUser(
              id: 'user-1',
              displayName: 'Rey Amadeus',
              provider: AuthProviderKind.google,
            ),
          ),
          profileRepository: FakeProfileRepository()..current = profile,
          keyDirectory: FakeKeyDirectory(),
          identity: FakeIdentity(keyBytes),
        );
        final repo = FakeTrackingRepository(
          sessions: <TrackingSession>[
            TrackingSession(
              id: 'm1',
              startedAtUtc: DateTime.utc(2026, 10, 1),
              endedAtUtc: DateTime.utc(2026, 10, 1, 5),
              distanceM: 8800,
              movingSeconds: 12000,
              elevationGainM: 1100,
              maxElevationM: 3145,
              status: TrackingSessionStatus.completed,
            ),
          ],
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          account.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: Scaffold(
              body: ProfilPage(
                accountController: account,
                trackingRepository: repo,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const ValueKey<String>('profil-settings-button')),
          findsOneWidget,
        );
        expect(find.text('Hiqeo Plus Aktif'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('profil-row-pengaturan')),
          findsNothing,
        );

        expect(find.text('Pendakian'), findsOneWidget);
        expect(find.text('Km Jarak'), findsOneWidget);
        expect(find.text('Maks mdpl'), findsOneWidget);
        expect(find.byType(HiqeoGradientCard), findsNWidgets(3));
        expect(find.byType(FoldedPaperMenuRow), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('profil-menu-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('profil-row-plus')),
          findsOneWidget,
        );
        expect(find.text('Hiqeo Plus'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('profil-row-akun')),
          findsOneWidget,
        );
        expect(find.text('Informasi akun'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('profil-row-riwayat')),
          findsOneWidget,
        );
        expect(find.text('Catatan & detail'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('profil-row-teman')),
          findsOneWidget,
        );
        expect(find.text('Daftar Teman'), findsOneWidget);

        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(Opacity), findsNothing);
      },
    );

    testWidgets(
      'AccountPage shows saved birthDate and Plus status card with zero BackdropFilter',
      (tester) async {
        await loadPlusJakartaSans(tester);
        tester.view.physicalSize = const Size(420, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final keyBytes = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
        final account = AccountController(
          authService: FakeAuthService(
            currentUser: const AuthUser(
              id: 'user-1',
              email: 'rey@example.com',
              displayName: 'Rey Amadeus',
              provider: AuthProviderKind.google,
            ),
          ),
          profileRepository: FakeProfileRepository()
            ..current = UserProfile(
              userId: 'user-1',
              username: 'rey_amadeus',
              fullName: 'Rey Amadeus',
              birthDate: DateTime(2001, 8, 17),
              publicKeyBase64: base64Encode(keyBytes),
              isProfileComplete: true,
            ),
          keyDirectory: FakeKeyDirectory(),
          identity: FakeIdentity(keyBytes),
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          account.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: AccountPage(controller: account),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const ValueKey<String>('account-birth-date-card')),
          findsOneWidget,
        );
        expect(find.text('17 Agustus 2001'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('account-plus-status-card')),
          findsOneWidget,
        );
        expect(find.text('Status Hiqeo Plus'), findsOneWidget);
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
      'SettingsPage removes Batalkan Langganan, renders 3 dropdowns, and switches Alpine Frost <-> Obsidian with NamaApp animation',
      (tester) async {
        await loadPlusJakartaSans(tester);
        tester.view.physicalSize = const Size(420, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final themeCtrl = ThemeModeController(store: _MemoryThemeStore());
        await themeCtrl.load();
        final account = _FixedChatAccount();
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          account.dispose();
        });

        await tester.pumpWidget(
          ListenableBuilder(
            listenable: themeCtrl,
            builder: (context, _) => MaterialApp(
              theme: hiqeoLightTheme,
              darkTheme: hiqeoDarkTheme,
              themeMode: themeCtrl.mode,
              themeAnimationDuration: const Duration(milliseconds: 320),
              home: SettingsPage(
                accountController: account,
                themeController: themeCtrl,
                permissionLoader: () async => const PermissionReport(
                  notificationGranted: true,
                  locationWhileInUse: true,
                  locationAlways: false,
                  locationServiceEnabled: true,
                  preciseLocation: true,
                  ignoringBatteryOptimizations: true,
                  activityRecognitionGranted: true,
                ),
                cacheLoader: () async => const CacheUsageSummary(
                  mapCacheBytes: 0,
                  tempCacheBytes: 0,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Tema Aplikasi'), findsOneWidget);
        expect(find.text('Kebijakan privasi'), findsOneWidget);
        expect(find.text('Hapus cache'), findsOneWidget);
        expect(find.text('Batalkan langganan'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('settings-dropdown-subscription')),
          findsNothing,
        );
        expect(themeCtrl.mode, ThemeMode.light);

        await tester.tap(
          find.byKey(const ValueKey<String>('settings-dropdown-theme')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey<String>('settings-theme-toggle')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('settings-theme-dark')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(themeCtrl.mode, ThemeMode.dark);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.dark,
        );
        expect(
          find.descendant(
            of: find.byType(Scrollable),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        final appWidget = NamaApp(
          config: const AppConfig(flavor: Flavor.dev),
          themeController: themeCtrl,
        );
        expect(appWidget.themeController?.mode, ThemeMode.dark);
      },
    );
  });

  group('Wave 4 Hiqeo Plus 4 Exclusive Pages', () {
    testWidgets(
      'RouteWeatherPage renders Mist Slate hero DotMatrixText, ClockwiseRadialTicks, and RepaintBoundary',
      (tester) async {
        final now = DateTime.utc(2026, 10, 31, 8);
        await pumpPlusPage(
          tester,
          RouteWeatherPage(
            routeName: 'Gunung Cikuray',
            repository: FakeRouteWeatherRepository(
              forecast: weatherForecast(
                routeName: 'Gunung Cikuray',
                fetchedAtUtc: now,
              ),
            ),
            cache: InMemoryRouteWeatherCache(),
            nowUtc: now,
          ),
        );

        expect(
          find.byKey(const ValueKey<String>('weather-hero-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('weather-rain-radial-ticks')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('weather-3h-chart-boundary')),
          findsOneWidget,
        );
        expect(find.byType(DotMatrixText), findsOneWidget);
      },
    );

    testWidgets(
      'RouteEstimatePage calculator shows animated DotMatrixText hero, Kembali without BC, and plain Terbenam',
      (tester) async {
        await pumpPlusPage(
          tester,
          RouteEstimatePage(
            route: const PlusRouteContext(
              name: 'Gunung Gede · Via Putri',
              mountainId: 'gede',
              trailId: 'gede_putri',
              trailName: 'Via Putri',
              distanceM: 6400,
              elevationGainM: 1410,
              basecampElevationM: 1548,
              summitElevationM: 2958,
              points: <LatLng>[
                LatLng(-6.7556, 107.0100),
                LatLng(-6.7899, 106.9831),
              ],
            ),
            nowLocal: DateTime(2026, 11, 21, 6, 0),
          ),
        );

        expect(
          find.byKey(const ValueKey<String>('estimate-hero-card')),
          findsOneWidget,
        );
        expect(find.textContaining('Tiba puncak'), findsOneWidget);
        expect(find.textContaining('Kembali '), findsWidgets);
        expect(find.textContaining('BC'), findsNothing);
        expect(find.textContaining('Aman siang'), findsNothing);
        expect(find.textContaining('Kembali siang'), findsNothing);
        expect(find.byType(DotMatrixText), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('estimate-pace-cepat')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        expect(find.byType(DotMatrixText), findsOneWidget);
      },
    );

    testWidgets(
      'AdvancedAnalyticsPage uses Glacial Pine DotMatrixText hero + RepaintBoundary charts and zero BackdropFilter',
      (tester) async {
        await pumpPlusPage(
          tester,
          AdvancedAnalyticsPage(
            repository: FakeTrackingRepository(
              sessions: <TrackingSession>[
                TrackingSession(
                  id: 'a1',
                  startedAtUtc: DateTime.utc(2026, 9, 1, 2),
                  endedAtUtc: DateTime.utc(2026, 9, 1, 7),
                  distanceM: 12000,
                  movingSeconds: 18000,
                  elevationGainM: 1200,
                  status: TrackingSessionStatus.completed,
                ),
              ],
              pointsBySession: <String, List<TrackPoint>>{
                'a1': samplePoints(
                  count: 8,
                  startUtc: DateTime.utc(2026, 9, 1, 2),
                  startAltitudeM: 1500,
                  stepAltitudeM: 150,
                ),
              },
            ),
            nowLocal: DateTime(2026, 10, 31, 8),
          ),
        );

        expect(
          find.byKey(const ValueKey<String>('analytics-summary-hero')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('acwr-chart-boundary')),
          findsOneWidget,
        );
        expect(find.byType(DotMatrixText), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(Scrollable),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        expect(
          find.byType(SportScienceDisclaimerBanner),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AnnualRecap computes 12-month rhythm counts and AnnualRecapPage renders Alpenglow hero + monthly rhythm on Obsidian canvas',
      (tester) async {
        final samples = <HikeSample>[
          HikeSample(
            session: completedSession(
              id: 'r1',
              startedAtUtc: DateTime.utc(2026, 3, 10, 6),
              distanceM: 7200,
              movingSeconds: 10800,
              elevationGainM: 800,
            ),
            points: samplePoints(
              count: 4,
              startUtc: DateTime.utc(2026, 3, 10, 6),
              startAltitudeM: 1600,
              stepAltitudeM: 120,
            ),
          ),
          HikeSample(
            session: completedSession(
              id: 'r2',
              startedAtUtc: DateTime.utc(2026, 6, 14, 6),
              distanceM: 9600,
              movingSeconds: 14400,
              elevationGainM: 1100,
            ),
            points: samplePoints(
              count: 4,
              startUtc: DateTime.utc(2026, 6, 14, 6),
              startAltitudeM: 1800,
              stepAltitudeM: 140,
            ),
          ),
        ];

        final recap = AnnualRecap.build(
          samples: samples,
          nowLocal: DateTime(2026, 10, 31, 10),
        );
        expect(recap.monthlySessionCounts, hasLength(12));
        expect(recap.monthlySessionCounts[2], 1);
        expect(recap.monthlySessionCounts[5], 1);

        await pumpPlusPage(
          tester,
          AnnualRecapPage(
            repository: FakeTrackingRepository(
              sessions: samples.map((s) => s.session).toList(),
              pointsBySession: <String, List<TrackPoint>>{
                for (final s in samples) s.session.id: s.points,
              },
            ),
            nowLocal: DateTime(2026, 10, 31, 10),
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
        expect(scaffold.backgroundColor, HiqeoPrismTheme.obsidian.canvasColor);
        expect(
          find.byKey(const ValueKey<String>('recap-hero-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('recap-monthly-rhythm')),
          findsOneWidget,
        );
        expect(find.byType(DotMatrixText), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(Scrollable),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
      },
    );
  });
}
