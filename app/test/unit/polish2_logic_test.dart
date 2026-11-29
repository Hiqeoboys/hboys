import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/ui/prism/mountain_terrain_3d_view.dart';
import 'package:nama_app/features/kartu/domain/crop_viewport_math.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/social/presentation/social_leaderboard_tab.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/tracking/presentation/tracking_view_data.dart';

void main() {
  group('CropViewportMath cover-fit & 1:1 sourceRect', () {
    test('landscape photo pada frame 4:5 menjepit zoom out dan pan agar tepi penuh', () {
      const imageSize = Size(2000, 1000);
      const frameSize = Size(400, 500);

      final minScale = CropViewportMath.minCoverScale(
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(minScale, closeTo(0.5, 1e-6));

      final initial = CropViewportMath.centeredInitial(
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(initial.scale, closeTo(0.5, 1e-6));
      expect(initial.offset, const Offset(-300, 0));

      // Zoom out lebih kecil dari minScale dan pan melewati batas kiri harus dijepit ketat.
      final clampedZoomOut = CropViewportMath.clamp(
        scale: 0.1,
        offset: const Offset(150, 80),
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(clampedZoomOut.scale, closeTo(0.5, 1e-6));
      expect(clampedZoomOut.offset, Offset.zero);

      // Pan terlalu ke kiri (melewati tepi kanan gambar) dijepit ke -600, 0.
      final clampedRightEdge = CropViewportMath.clamp(
        scale: 0.5,
        offset: const Offset(-900, -120),
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(clampedRightEdge.offset, const Offset(-600, 0));

      final src = CropViewportMath.sourceRect(
        transform: clampedRightEdge,
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(src.left, closeTo(1200, 1e-3));
      expect(src.top, closeTo(0, 1e-3));
      expect(src.width, closeTo(800, 1e-3));
      expect(src.height, closeTo(1000, 1e-3));
      expect(src.right, lessThanOrEqualTo(imageSize.width + 1e-3));
      expect(src.bottom, lessThanOrEqualTo(imageSize.height + 1e-3));
    });

    test('portrait photo lebih tinggi dari 4:5 tidak keluar tepi saat zoom', () {
      const imageSize = Size(1000, 2000);
      const frameSize = Size(400, 500);

      final initial = CropViewportMath.centeredInitial(
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(initial.scale, closeTo(0.4, 1e-6));
      expect(initial.offset.dx, closeTo(0, 1e-6));
      expect(initial.offset.dy, closeTo(-150, 1e-6));

      final zoomed = CropViewportMath.applyFocalZoomAndPan(
        startTransform: initial,
        startFocal: const Offset(200, 250),
        currentFocal: const Offset(200, 250),
        gestureScale: 2.0,
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(zoomed.scale, closeTo(0.8, 1e-6));
      final src = CropViewportMath.sourceRect(
        transform: zoomed,
        imageSize: imageSize,
        frameSize: frameSize,
      );
      expect(src.left, greaterThanOrEqualTo(0));
      expect(src.top, greaterThanOrEqualTo(0));
      expect(src.right, lessThanOrEqualTo(imageSize.width + 1e-3));
      expect(src.bottom, lessThanOrEqualTo(imageSize.height + 1e-3));
    });
  });

  group('Dynamic Gauge Bounds', () {
    test('Jogging Pace Rhythm shifts dynamically in 5-minute steps', () {
      final idle = computeJoggingPaceGaugeScale(null, active: false);
      expect(idle.leftLabel, '10:00');
      expect(idle.rightLabel, '05:00');
      expect(idle.normalizedValue, 0.0);

      final pace910 = computeJoggingPaceGaugeScale(550, active: true);
      expect(pace910.leftLabel, '10:00');
      expect(pace910.rightLabel, '05:00');
      expect(pace910.normalizedValue, closeTo(50 / 300, 1e-4));

      final pace430 = computeJoggingPaceGaugeScale(270, active: true);
      expect(pace430.leftLabel, '05:00');
      expect(pace430.rightLabel, '01:00');
      expect(pace430.normalizedValue, closeTo(30 / 240, 1e-4));

      final pace500 = computeJoggingPaceGaugeScale(300, active: true);
      expect(pace500.leftLabel, '05:00');
      expect(pace500.rightLabel, '01:00');
      expect(pace500.normalizedValue, closeTo(0.0, 1e-4));

      final pace1230 = computeJoggingPaceGaugeScale(750, active: true);
      expect(pace1230.leftLabel, '15:00');
      expect(pace1230.rightLabel, '10:00');
      expect(pace1230.normalizedValue, closeTo(0.5, 1e-4));
    });

    test('Hiking Vertical Speed shifts across ascent and descent bands', () {
      final idle = computeHikingVerticalGaugeScale(null, active: false);
      expect(idle.leftLabel, '0 m/jam');
      expect(idle.rightLabel, '300 m/jam');
      expect(idle.normalizedValue, 0.0);

      final climb150 = computeHikingVerticalGaugeScale(150, active: true);
      expect(climb150.leftLabel, '0 m/jam');
      expect(climb150.rightLabel, '300 m/jam');
      expect(climb150.normalizedValue, closeTo(0.5, 1e-4));

      final climb450 = computeHikingVerticalGaugeScale(450, active: true);
      expect(climb450.leftLabel, '300 m/jam');
      expect(climb450.rightLabel, '600 m/jam');
      expect(climb450.normalizedValue, closeTo(0.5, 1e-4));

      final climb800 = computeHikingVerticalGaugeScale(800, active: true);
      expect(climb800.leftLabel, '600 m/jam');
      expect(climb800.rightLabel, '1.000 m/jam');
      expect(climb800.normalizedValue, closeTo(0.5, 1e-4));

      final desc450 = computeHikingVerticalGaugeScale(-450, active: true);
      expect(desc450.leftLabel, '-300 m/jam');
      expect(desc450.rightLabel, '-600 m/jam');
      expect(desc450.normalizedValue, closeTo(0.5, 1e-4));
    });
  });

  group('LeaderboardRowEntry JSON & numeric string coercion', () {
    test('parses bigint/double strings cleanly and preserves toJson round-trip', () {
      final entry = LeaderboardRowEntry.fromJson(
        const <String, Object?>{
          'rank_pos': '2',
          'user_id': 'u-99',
          'username': 'raka',
          'display_name': 'Raka Pratama',
          'mountains_count': '7',
          'total_distance_m': '48250.5',
          'max_elevation_m': '3676',
          'is_official': true,
          'has_plus_rim': true,
        },
        fallbackCategory: LeaderboardCategory.elevation,
      );
      expect(entry, isNotNull);
      expect(entry!.rank, 2);
      expect(entry.mountainsCount, 7);
      expect(entry.distanceM, closeTo(48250.5, 1e-3));
      expect(entry.maxElevationM, closeTo(3676.0, 1e-3));
      expect(entry.isOfficial, isTrue);
      expect(entry.hasPlusRim, isTrue);

      final roundTrip = LeaderboardRowEntry.fromJson(entry.toJson());
      expect(roundTrip?.rank, 2);
      expect(roundTrip?.maxElevationM, closeTo(3676.0, 1e-3));
      expect(roundTrip?.hasPlusRim, isTrue);
    });
  });

  group('Real Geo Terrain & KartuData geoPoints', () {
    test('KartuData preserves real geoPoints and terrain heightmap peaks follow data', () {
      final t0 = DateTime.utc(2026, 11, 20, 4);
      final session = TrackingSession(
        id: 'merbabu-geo',
        startedAtUtc: t0,
        endedAtUtc: t0.add(const Duration(hours: 5)),
        distanceM: 7200,
        movingSeconds: 14400,
        elevationGainM: 1200,
        maxElevationM: 3145,
        mountainName: 'Gunung Merbabu',
        status: TrackingSessionStatus.completed,
      );
      final pts = <TrackPoint>[
        TrackPoint(lat: -7.470, lon: 110.420, timestampUtc: t0, accuracyM: 5, altitudeM: 1900),
        TrackPoint(
          lat: -7.462,
          lon: 110.432,
          timestampUtc: t0.add(const Duration(hours: 2)),
          accuracyM: 5,
          altitudeM: 2500,
        ),
        TrackPoint(
          lat: -7.454,
          lon: 110.440,
          timestampUtc: t0.add(const Duration(hours: 4)),
          accuracyM: 5,
          altitudeM: 3145,
        ),
      ];

      final kartu = KartuData.fromSession(session, pts);
      expect(kartu, isNotNull);
      expect(kartu!.hasRealGeoPoints, isTrue);
      expect(kartu.geoPoints.length, 3);
      expect(kartu.geoPoints.last.altitudeM, closeTo(3145, 1e-3));

      final terrainPts = TerrainRoutePoint.fromGeoCoordinates(
        kartu.geoPoints
            .map((p) => (lat: p.lat, lng: p.lon, eleMeters: p.altitudeM))
            .toList(growable: false),
      );
      final grid = MountainTerrain3DView.buildHeightmapFromRoute(terrainPts);
      expect(grid, isNotNull);
      expect(grid!.length, MountainTerrain3DView.vertexCount);
      // Titik awal (barat daya: baris bawah, kolom kiri) harus lebih rendah dari titik puncak (timur laut: baris atas, kolom kanan).
      final startCorner = grid[14 * 16 + 1];
      final summitCorner = grid[1 * 16 + 14];
      expect(summitCorner, greaterThan(startCorner));
    });
  });
}
