import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:nama_app/core/ui/prism/hiqeo_prism_theme.dart';
import 'package:nama_app/core/ui/prism/hiqeo_user_avatar.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/map/domain/track_geojson.dart';
import 'package:nama_app/features/map/presentation/widgets/map_liquid_glass.dart';
import 'package:nama_app/features/social/data/chat_mute_service.dart';
import 'package:nama_app/features/social/data/community_service.dart';
import 'package:nama_app/features/social/presentation/community_chat_page.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/cache/public_profile_cache_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _relativeLuminance(Color c) {
  double linear(double channel) => channel <= 0.03928
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linear(c.r) +
      0.7152 * linear(c.g) +
      0.0722 * linear(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PublicProfileCacheService.instance.clearMemory();
  });

  tearDown(() {
    PublicProfileCacheService.instance.clearMemory();
  });

  group('Polish 7 — 2D Waypoints, GeoJSON Simplification & Tap Hit-Test', () {
    final routePoints = <TrackRoutePoint>[
      for (var i = 0; i <= 10; i++)
        TrackRoutePoint(
          lat: -7.5800 + i * 0.0020,
          lon: 111.1700 + i * 0.0015,
          ele: 1850.0 + i * 140.0,
        ),
    ];
    final route = TrackRoute.fromPoints(
      id: 'lawu-cetho',
      name: 'Lawu via Candi Cetho',
      points: routePoints,
      waypoints: const <TrackWaypoint>[
        TrackWaypoint(
          name: 'Basecamp Cetho',
          lat: -7.5800,
          lon: 111.1700,
          elevationM: 1850.0,
          distanceFromStartM: 0.0,
          description: 'Gerbang pendakian Candi Cetho',
        ),
        TrackWaypoint(
          name: 'Pos 1 Cemara',
          lat: -7.5740,
          lon: 111.1745,
          elevationM: 2270.0,
          distanceFromStartM: 830.0,
          description: 'Area teduh untuk istirahat singkat',
        ),
        TrackWaypoint(
          name: 'Pos 3 Penggik',
          lat: -7.5680,
          lon: 111.1790,
          elevationM: 2700.0,
          distanceFromStartM: 1750.0,
        ),
        TrackWaypoint(
          name: 'Puncak Hargo Dumilah',
          lat: -7.5600,
          lon: 111.1850,
          elevationM: 3265.0,
          distanceFromStartM: 2800.0,
        ),
      ],
    );

    test(
        'builds ordered Basecamp/Pos/Summit items, valid GeoJSON, and preserves reversed waypoints',
        () {
      final items = buildRouteWaypointItems(route);
      expect(items.length, 4);
      expect(items.first.kind, Map2dWaypointKind.basecamp);
      expect(items.first.name, 'Basecamp Cetho');
      expect(items.first.description, 'Gerbang pendakian Candi Cetho');
      expect(items[1].kind, Map2dWaypointKind.pos);
      expect(items[1].name, 'Pos 1 Cemara');
      expect(items[1].description, 'Area teduh untuk istirahat singkat');
      expect(items[2].kind, Map2dWaypointKind.pos);
      expect(items.last.kind, Map2dWaypointKind.summit);
      expect(items.last.name, 'Puncak Hargo Dumilah');

      final wpJson =
          jsonDecode(trackRouteWaypointsToGeoJson(items)) as Map<String, Object?>;
      final features = wpJson['features'] as List<Object?>;
      expect(features.length, 2);
      final firstProps =
          (features.first as Map<String, Object?>)['properties']
              as Map<String, Object?>;
      expect(firstProps['name'], 'Pos 1 Cemara');
      expect(firstProps['kind'], 'pos');

      final reversed = route.reversed();
      expect(reversed.waypoints.length, route.waypoints.length);
      expect(reversed.waypoints.first.name, 'Puncak Hargo Dumilah');
      expect(
        reversed.waypoints.last.description,
        'Gerbang pendakian Candi Cetho',
      );
    });

    test('findTappedWaypoint matches nearest waypoint within zoom hit radius', () {
      final items = buildRouteWaypointItems(route);
      final hit = findTappedWaypoint(
        tapPoint: const LatLng(-7.5741, 111.1746),
        waypoints: items,
        zoom: 14.0,
      );
      expect(hit, isNotNull);
      expect(hit!.name, 'Pos 1 Cemara');

      final miss = findTappedWaypoint(
        tapPoint: const LatLng(-7.7500, 111.3500),
        waypoints: items,
        zoom: 14.0,
      );
      expect(miss, isNull);
    });

    test('simplifies recorded track (>300 pts) and caps route line (>900 pts)',
        () {
      final t0 = DateTime.utc(2026, 11, 20, 6);
      final denseTrack = List<TrackPoint>.generate(
        820,
        (i) => TrackPoint(
          lat: -7.58 + i * 0.00012,
          lon: 111.17 + math.sin(i * 0.08) * 0.0004,
          altitudeM: 1800.0 + i * 0.8,
          accuracyM: 6.0,
          timestampUtc: t0.add(Duration(seconds: i * 5)),
        ),
      );
      final trackGeo =
          jsonDecode(trackPointsToGeoJson(denseTrack)) as Map<String, Object?>;
      final trackFeature =
          (trackGeo['features'] as List<Object?>).single as Map<String, Object?>;
      final coords =
          ((trackFeature['geometry'] as Map<String, Object?>)['coordinates']
              as List<Object?>);
      expect(coords.length, lessThanOrEqualTo(500));

      final denseRoutePoints = List<TrackRoutePoint>.generate(
        1800,
        (i) => TrackRoutePoint(
          lat: -7.58 + i * 0.00008,
          lon: 111.17 + (i % 17) * 0.000015 + i * 0.00006,
          ele: 1800.0 + i,
        ),
      );
      final denseRoute = TrackRoute.fromPoints(
        id: 'dense-route',
        name: 'Dense Trail',
        points: denseRoutePoints,
      );
      final routeGeo = jsonDecode(trackRouteLineToGeoJson(denseRoute))
          as Map<String, Object?>;
      final routeFeature =
          (routeGeo['features'] as List<Object?>).single as Map<String, Object?>;
      final routeCoords =
          ((routeFeature['geometry'] as Map<String, Object?>)['coordinates']
              as List<Object?>);
      expect(routeCoords.length, lessThanOrEqualTo(900));
    });
  });

  group('Polish 7 — MapLiquidGlass & Avatar/Chat Performance', () {
    testWidgets('MapLiquidGlass renders matte-translucent surface with zero BackdropFilter',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: const Scaffold(
            body: Center(
              child: MapLiquidGlass(
                borderRadius: 18,
                padding: EdgeInsets.all(12),
                child: Text('Pos 2'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Pos 2'), findsOneWidget);
    });

    testWidgets(
        'Compact HiqeoUserAvatar disables 60fps ticker and updates only the mutated user',
        (tester) async {
      const uid1 = '11111111-1111-4111-8111-111111111111';
      const uid2 = '22222222-2222-4222-8222-222222222222';
      await PublicProfileCacheService.instance.putAll(
        const <PublicProfile>[
          PublicProfile(
            userId: uid1,
            username: 'climber_one',
            fullName: 'Climber One',
            hasPlusRim: true,
            plusPlanId: 'ultima',
          ),
          PublicProfile(
            userId: uid2,
            username: 'climber_two',
            fullName: 'Climber Two',
            hasPlusRim: true,
            plusPlanId: 'annual',
          ),
        ],
        persistToDisk: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: const Scaffold(
            body: Row(
              children: <Widget>[
                HiqeoUserAvatar(
                  key: ValueKey<String>('avatar-1'),
                  userId: uid1,
                  displayName: 'Climber One',
                  size: 32,
                  enableAnimation: false,
                ),
                HiqeoUserAvatar(
                  key: ValueKey<String>('avatar-2'),
                  userId: uid2,
                  displayName: 'Climber Two',
                  size: 32,
                  enableAnimation: false,
                ),
              ],
            ),
          ),
        ),
      );

      // Should settle immediately (no infinite 60fps clock tick attached).
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('avatar-1')),
          matching: find.byKey(const ValueKey<String>('hiqeo-border-frame-ultima')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('avatar-2')),
          matching: find.byKey(const ValueKey<String>('hiqeo-border-frame-annual')),
        ),
        findsOneWidget,
      );

      // Mutate only uid1 -> uid1 changes to student border; uid2 stays annual.
      await PublicProfileCacheService.instance.putAll(
        const <PublicProfile>[
          PublicProfile(
            userId: uid1,
            hasPlusRim: true,
            plusPlanId: 'student_annual',
          ),
        ],
        persistToDisk: false,
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('avatar-1')),
          matching:
              find.byKey(const ValueKey<String>('hiqeo-border-frame-student')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('avatar-2')),
          matching: find.byKey(const ValueKey<String>('hiqeo-border-frame-annual')),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'CommunityChatPage preserves composer keys and isolates typing inside composer',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? sentText;
      final t0 = DateTime.utc(2026, 11, 20, 8);
      final community = CommunitySummary(
        id: 'comm-p7',
        name: 'Pendaki Lawu',
        description: 'Info kondisi jalur',
        ownerId: 'u-owner',
        createdBy: 'u-owner',
        memberCount: 25,
        isJoined: true,
        createdAt: DateTime.utc(2026, 11, 1),
      );
      final messages = <CommunityMessage>[
        CommunityMessage(
          id: 'm1',
          communityId: 'comm-p7',
          senderId: 'u-owner',
          senderName: 'Raka',
          messageType: CommunityMessageType.text,
          content: 'Pos 2 cerah pagi ini.',
          createdAt: t0,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: CommunityChatPage(
            community: community,
            initialMessages: messages,
            hasFullSocialOverride: true,
            currentUserIdOverride: 'u-me',
            muteService: ChatMuteService(),
            onSendText: (txt) async {
              sentText = txt;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('community-glass-composer')), findsOneWidget);
      expect(find.byKey(const ValueKey('community-input')), findsOneWidget);
      expect(find.byKey(const ValueKey('community-camera-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('community-send-button')), findsOneWidget);

      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(
        listView.scrollCacheExtent,
        const ScrollCacheExtent.pixels(600.0),
      );

      await tester.enterText(
        find.byKey(const ValueKey('community-input')),
        'Siap naik Pos 3',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('community-send-button')));
      await tester.pumpAndSettle();

      expect(sentText, 'Siap naik Pos 3');
    });
  });

  group('Polish 7 — Multi-Hue Stat Gradients & Obsidian Splash Unification', () {
    test('all 6 upgraded profile stat presets satisfy WCAG AA (>= 4.5:1) and multi-hue depth',
        () {
      const presets = <HiqeoGradientPreset>[
        HiqeoGradientPreset.icefjordBright,
        HiqeoGradientPreset.sunlitApricotSand,
        HiqeoGradientPreset.celadonMistBright,
        HiqeoGradientPreset.abyssalFjordDark,
        HiqeoGradientPreset.roastedBronzeObsidian,
        HiqeoGradientPreset.midnightSpruceDark,
      ];

      for (final preset in presets) {
        final spec = HiqeoGradientSpec.of(preset);
        expect(spec.colors.length, 4);
        expect(spec.stops?.length, 4);
        expect(spec.meshBlooms.length, 2);
        expect(spec.colors.toSet().length, 4);
        for (final stopColor in spec.colors) {
          expect(
            _contrastRatio(stopColor, spec.foregroundColor),
            greaterThanOrEqualTo(4.5),
            reason: '${preset.name} failed AA against $stopColor',
          );
        }
      }
    });

    test('native Android & iOS splash configs use Obsidian #080B12 with zero #313851 stubs',
        () {
      final colorsXml =
          File('android/app/src/main/res/values/colors.xml').readAsStringSync();
      expect(colorsXml.toUpperCase(), contains('#080B12'));
      expect(colorsXml.toUpperCase(), isNot(contains('#313851')));

      final stylesV31 =
          File('android/app/src/main/res/values-v31/styles.xml')
              .readAsStringSync();
      expect(stylesV31, isNot(contains('313851')));

      final storyboard = File('ios/Runner/Base.lproj/LaunchScreen.storyboard')
          .readAsStringSync();
      expect(storyboard, contains('0.031372549'));
      expect(storyboard, contains('LaunchImage'));
      expect(storyboard, isNot(contains('0.19215686')));

      for (final name in <String>[
        'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png',
        'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@2x.png',
        'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@3x.png',
      ]) {
        final bytes = File(name).readAsBytesSync();
        expect(bytes.length, greaterThan(1000), reason: '$name must not be a 1x1 stub');
        final data = ByteData.sublistView(Uint8List.fromList(bytes));
        final width = data.getUint32(16);
        final height = data.getUint32(20);
        expect(width, greaterThanOrEqualTo(188));
        expect(height, greaterThanOrEqualTo(188));
      }
    });
  });
}
