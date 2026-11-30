import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/map/presentation/widgets/directions_panel.dart';
import 'package:nama_app/features/map/presentation/widgets/trail_maplibre_3d_view.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/trails/application/recovery_guidance_service.dart';
import 'package:nama_app/features/trails/domain/guidance_state.dart';
import 'package:nama_app/features/trails/domain/heading_provider.dart';
import 'package:nama_app/features/trails/domain/straight_line_guidance_texts.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';

class _FakeGuidanceService implements RecoveryGuidanceService {
  _FakeGuidanceService(this._state);

  final StreamController<GuidanceState> _ctrl =
      StreamController<GuidanceState>.broadcast();
  final GuidanceState _state;

  @override
  HeadingProvider? get headingProvider => null;

  @override
  GuidanceState get currentState => _state;

  @override
  Stream<GuidanceState> get states => _ctrl.stream;

  @override
  TrackRoute? get activeRoute => null;

  @override
  Future<void> dispose() async {
    await _ctrl.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

double _rotationRadFromTransform(WidgetTester tester, Key key) {
  final transform = tester.widget<Transform>(find.byKey(key));
  final m = transform.transform.storage;
  return math.atan2(m[1], m[0]);
}

void main() {
  group('Polish 8 — Navigation Arrow Relative Rotation & Symmetry', () {
    test('0° (Lurus) points straight up (0 rad) with exact <12° tolerance', () {
      final exact = computeRelativeDirectionGuidance(
        targetBearingDeg: 120.0,
        currentHeadingDeg: 120.0,
      );
      expect(exact.title, 'Lurus');
      expect(exact.arrowAngleRad, 0.0);

      final wrapAhead = computeRelativeDirectionGuidance(
        targetBearingDeg: 5.0,
        currentHeadingDeg: 358.0,
      );
      expect(wrapAhead.relativeDeg, closeTo(7.0, 1e-6));
      expect(wrapAhead.title, 'Lurus');
      expect(wrapAhead.arrowAngleRad, 0.0);
    });

    test('-34° (Belok kiri 34°) rotates counter-clockwise (-34°)', () {
      final left = computeRelativeDirectionGuidance(
        targetBearingDeg: 326.0,
        currentHeadingDeg: 0.0,
      );
      expect(left.title, 'Belok kiri 34°');
      expect(left.arrowAngleRad, closeTo(-34.0 * math.pi / 180.0, 1e-6));

      final shifted = computeRelativeDirectionGuidance(
        targetBearingDeg: 56.0,
        currentHeadingDeg: 90.0,
      );
      expect(shifted.title, 'Belok kiri 34°');
      expect(shifted.arrowAngleRad, closeTo(-34.0 * math.pi / 180.0, 1e-6));
    });

    test('+45° (Belok kanan 45°) rotates clockwise (+45°)', () {
      final right = computeRelativeDirectionGuidance(
        targetBearingDeg: 45.0,
        currentHeadingDeg: 0.0,
      );
      expect(right.title, 'Belok kanan 45°');
      expect(right.arrowAngleRad, closeTo(45.0 * math.pi / 180.0, 1e-6));

      final wrappedRight = computeRelativeDirectionGuidance(
        targetBearingDeg: 25.0,
        currentHeadingDeg: 340.0,
      );
      expect(wrappedRight.title, 'Belok kanan 45°');
      expect(
        wrappedRight.arrowAngleRad,
        closeTo(45.0 * math.pi / 180.0, 1e-6),
      );
    });

    test('±180° (Putar balik) points straight down (|angle| == pi)', () {
      final turnPos = computeRelativeDirectionGuidance(
        targetBearingDeg: 180.0,
        currentHeadingDeg: 0.0,
      );
      expect(turnPos.title, 'Putar balik');
      expect(turnPos.arrowAngleRad.abs(), closeTo(math.pi, 1e-6));

      final turnShifted = computeRelativeDirectionGuidance(
        targetBearingDeg: 270.0,
        currentHeadingDeg: 90.0,
      );
      expect(turnShifted.title, 'Putar balik');
      expect(turnShifted.arrowAngleRad.abs(), closeTo(math.pi, 1e-6));
    });

    test('handles north wrap-around and non-finite inputs safely', () {
      final nanSafe = computeRelativeDirectionGuidance(
        targetBearingDeg: double.nan,
        currentHeadingDeg: 45.0,
      );
      expect(nanSafe.title, 'Lurus');
      expect(nanSafe.arrowAngleRad, 0.0);

      final wrapNeg = computeRelativeDirectionGuidance(
        targetBearingDeg: 350.0,
        currentHeadingDeg: 10.0,
      );
      expect(wrapNeg.title, 'Belok kiri 20°');
      expect(wrapNeg.arrowAngleRad, closeTo(-20.0 * math.pi / 180.0, 1e-6));
    });

    testWidgets(
      'DirectionsPanel renders vertical LucideIcons.navigation2 and matches 0°/-34°/+45°/±180° rotation',
      (tester) async {
        const target = LatLng(-7.5740, 111.1745);
        final scenarios = <({
          double targetBearing,
          double heading,
          String expectedText,
          double expectedAbsRad,
          int expectedSign,
        })>[
          (
            targetBearing: 90.0,
            heading: 90.0,
            expectedText: 'Lurus',
            expectedAbsRad: 0.0,
            expectedSign: 0,
          ),
          (
            targetBearing: 326.0,
            heading: 0.0,
            expectedText: 'Belok kiri 34°',
            expectedAbsRad: 34.0 * math.pi / 180.0,
            expectedSign: -1,
          ),
          (
            targetBearing: 45.0,
            heading: 0.0,
            expectedText: 'Belok kanan 45°',
            expectedAbsRad: 45.0 * math.pi / 180.0,
            expectedSign: 1,
          ),
          (
            targetBearing: 180.0,
            heading: 0.0,
            expectedText: 'Putar balik',
            expectedAbsRad: math.pi,
            expectedSign: 0,
          ),
        ];

        for (final s in scenarios) {
          final service = _FakeGuidanceService(
            GuidanceStraightLine(
              bearingDeg: s.targetBearing,
              distToRouteM: 120.0,
              progress: 0.35,
              targetPoint: target,
            ),
          );
          addTearDown(service.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: hiqeoDarkTheme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(390, 844),
                  disableAnimations: true,
                ),
                child: Scaffold(
                  body: Center(
                    child: DirectionsPanel(
                      key: ValueKey<String>(s.expectedText),
                      guidanceService: service,
                      straightLineAcknowledged: true,
                      phoneHeading: s.heading,
                      onClose: () {},
                      onSos: () {},
                      onAcknowledge: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(find.text(StraightLineGuidanceTexts.modeLabel), findsOneWidget);
          expect(find.text(s.expectedText), findsOneWidget);
          expect(find.byIcon(LucideIcons.navigation2), findsOneWidget);
          expect(find.byIcon(LucideIcons.navigation), findsNothing);

          final angleRad = _rotationRadFromTransform(
            tester,
            const ValueKey<String>('directions-orb-arrow'),
          );
          expect(angleRad.abs(), closeTo(s.expectedAbsRad, 1e-4));
          if (s.expectedSign < 0) {
            expect(angleRad, lessThan(0.0));
          } else if (s.expectedSign > 0) {
            expect(angleRad, greaterThan(0.0));
          }
        }
      },
    );
  });

  group('Polish 8 — 3D Payload Serialization, Queue & HTML Lifecycle Sync', () {
    test(
      'TrailMapLibre3DView builds init/trail payloads with deduplicated posts & custom endpoint names',
      () {
        final route = TrackRoute.fromPoints(
          id: 'lawu-cetho',
          name: 'Via Candi Cetho',
          points: const <TrackRoutePoint>[
            TrackRoutePoint(lat: -7.5800, lon: 111.1700, ele: 1850),
            TrackRoutePoint(lat: -7.5740, lon: 111.1745, ele: 2270),
            TrackRoutePoint(lat: -7.5680, lon: 111.1790, ele: 2700),
            TrackRoutePoint(lat: -7.5600, lon: 111.1850, ele: 3265),
          ],
          waypoints: const <TrackWaypoint>[
            TrackWaypoint(
              name: 'Basecamp Cetho',
              lat: -7.5800,
              lon: 111.1700,
              elevationM: 1850,
            ),
            TrackWaypoint(
              name: 'Pos 1',
              lat: -7.5740,
              lon: 111.1745,
              elevationM: 2270,
            ),
            TrackWaypoint(
              name: 'Pos 2',
              lat: -7.5680,
              lon: 111.1790,
              elevationM: 2700,
            ),
            TrackWaypoint(
              name: 'Puncak Hargo Dumilah',
              lat: -7.5600,
              lon: 111.1850,
              elevationM: 3265,
            ),
          ],
        );

        final initCfg = TrailMapLibre3DView.buildInitConfigPayload(
          isDark: true,
          isSatellite: false,
          initialBearingDeg: -15.0,
          initialCenterLat: -7.57,
          initialCenterLon: 111.176,
          initialZoom: 13.6,
          route: route,
        );
        expect(initCfg['isSatellite'], isFalse);
        expect(initCfg['initialCenter'], <double>[111.176, -7.57]);
        expect(initCfg['initialZoom'], 13.6);
        expect(initCfg['basecampName'], 'Basecamp Cetho');
        expect(initCfg['summitName'], 'Puncak Hargo Dumilah');
        final wps = initCfg['waypoints']! as List<Map<String, Object?>>;
        expect(wps.map((w) => w['name']).toList(), <String>['Pos 1', 'Pos 2']);

        final updateCfg = TrailMapLibre3DView.buildTrailUpdatePayload(
          route,
          fitBounds: true,
        );
        expect(updateCfg['fitBounds'], isTrue);
        expect(updateCfg['basecamp'], <double>[111.1700, -7.5800]);
        expect(updateCfg['summit'], <double>[111.1850, -7.5600]);
      },
    );

    test(
      'Trail3DCommandQueue queues pre-ready updates, coalesces stale duplicates, and drains in order',
      () {
        final queue = Trail3DCommandQueue();
        expect(queue.isEmpty, isTrue);

        final now = DateTime.utc(2026, 12, 1, 0, 15);
        queue.enqueueCameraAction('fitTrail');
        queue.enqueueGuidance(<String, Object?>{
          'guidePath': const <List<double>>[],
          'straightPath': const <List<double>>[],
          'target': null,
        });
        queue.enqueueUserLocation(
          TrackPoint(
            lat: -7.5740,
            lon: 111.1745,
            accuracyM: 5.0,
            timestampUtc: now,
            receivedAtUtc: now,
          ),
        );
        queue.enqueueRecordedTrack(const <List<double>>[
          <double>[111.17, -7.58],
          <double>[111.1745, -7.574],
        ]);
        queue.enqueueTrail(<String, Object?>{'waypoints': const <Object>[]});
        queue.enqueueTrail(<String, Object?>{
          'waypoints': <Map<String, Object?>>[
            <String, Object?>{'name': 'Pos 1', 'lat': -7.574, 'lon': 111.1745},
          ],
          'fitBounds': true,
        });
        queue.enqueueStyle(true);
        queue.enqueueStyle(false);

        expect(queue.isEmpty, isFalse);

        final scripts = queue.drainScripts();
        expect(queue.isEmpty, isTrue);
        expect(scripts.length, 6);
        expect(scripts[0], contains("setTrailStyle('default')"));
        expect(scripts[1], contains('updateTrailData'));
        expect(scripts[1], contains('Pos 1'));
        expect(scripts[2], contains('updateRecordedTrack'));
        expect(scripts[3], contains('updateUserLocation(-7.574, 111.1745)'));
        expect(scripts[4], contains('updateGuidanceOverlay'));
        expect(scripts[5], contains('fitTrail()'));
      },
    );

    test(
      'assets/maplibre/trail_3d_map.html maintains __hiqeoState and wires syncTrailAndWaypoints across style/load/update',
      () {
        final html = File('assets/maplibre/trail_3d_map.html').readAsStringSync();
        expect(html, contains('window.__hiqeoState'));
        expect(html, contains('function syncTrailAndWaypoints()'));
        expect(html, contains("map.on('style.load', handleStyleReady)"));
        expect(html, contains("map.on('load', handleStyleReady)"));
        expect(html, contains('ResizeObserver'));
        expect(html, contains("exaggeration: 1.6"));
        expect(html, contains("postToFlutter({ type: 'ready' })"));
      },
    );
  });
}
