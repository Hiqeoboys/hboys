import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/home/last_trip_summary_card.dart';
import 'package:nama_app/features/kartu/application/kartu_exporter.dart';
import 'package:nama_app/features/kartu/application/kartu_photo_picker.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/kartu/presentation/kartu_page.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/preparation/application/packing_list_store.dart';
import 'package:nama_app/features/preparation/presentation/siap_naik_page.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/trails/data/gpx_loader.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/account_fakes.dart';

class _MemoryTrackingRepo implements TrackingRepository {
  _MemoryTrackingRepo(this._sessions, this._points);

  final List<TrackingSession> _sessions;
  final Map<String, List<TrackPoint>> _points;

  @override
  Stream<List<TrackingSession>> watchSessions() =>
      Stream<List<TrackingSession>>.value(_sessions);

  @override
  Future<List<TrackPoint>> points(String sessionId) async =>
      _points[sessionId] ?? const <TrackPoint>[];

  @override
  Future<TrackingSession?> findSession(String id) async {
    for (final s in _sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<TrackingSession?> findActiveSession() async => null;

  @override
  Future<void> saveSession(TrackingSession session) async {}

  @override
  Future<void> deleteSession(String id) async {}

  @override
  Future<void> addPoint(String sessionId, TrackPoint point) async {}

  @override
  Future<void> clearPoints(String sessionId) async {}

  @override
  Future<TrackPoint?> latestPoint(String sessionId) async => null;
}

class _FakeExporter implements KartuExporter {
  @override
  Future<Uint8List?> capturePng(GlobalKey boundaryKey) async => null;

  @override
  Future<bool> savePng(Uint8List bytes, String fileName) async => true;

  @override
  Future<bool> sharePng(Uint8List bytes, String fileName) async => true;
}

class _FakePicker implements KartuPhotoPicker {
  @override
  Future<Uint8List?> pick() async => null;
}

class _BytesGpxAssetBundle extends CachingAssetBundle {
  _BytesGpxAssetBundle(this.files);

  final Map<String, Uint8List> files;

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.json') {
      final manifest = <String, List<String>>{
        for (final path in files.keys) path: <String>[path],
      };
      return ByteData.sublistView(
        Uint8List.fromList(utf8.encode(jsonEncode(manifest))),
      );
    }
    if (key == 'AssetManifest.bin') {
      final manifest = <String, List<Map<String, Object>>>{
        for (final path in files.keys)
          path: <Map<String, Object>>[
            <String, Object>{'asset': path},
          ],
      };
      return const StandardMessageCodec().encodeMessage(manifest)!;
    }
    final bytes = files[key] ?? files[Uri.decodeFull(key)];
    if (bytes == null) {
      throw Exception('Asset not found: $key');
    }
    return ByteData.sublistView(bytes);
  }
}

Uint8List _sampleGpxBytes({
  required double startLat,
  required double startLon,
  required double summitLat,
  required double summitLon,
  bool gzipped = false,
}) {
  final xml = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test">
  <metadata><name>Test</name></metadata>
  <trk><trkseg>
    <trkpt lat="$startLat" lon="$startLon"><ele>1800</ele></trkpt>
    <trkpt lat="$summitLat" lon="$summitLon"><ele>2560</ele></trkpt>
  </trkseg></trk>
</gpx>''';
  final raw = utf8.encode(xml);
  return Uint8List.fromList(gzipped ? gzip.encode(raw) : raw);
}

void main() {
  group('Jogging KartuData & Responsive Kartu UI', () {
    test('averagePaceLabel dan joggingTimeLabel memformat dengan benar', () {
      final t0 = DateTime.utc(2026, 11, 24, 6);
      final fast5k = KartuData(
        sessionId: 'j1',
        startedAtUtc: t0,
        distanceM: 5000,
        movingSeconds: 1650, // 5:30 /km (27:30 total)
        elevationGainM: 40,
        profile: null,
        peakFraction: null,
        route: const <Offset>[Offset(0, 1), Offset(1, 0)],
        activityType: TrackingSession.activityJogging,
      );
      expect(fast5k.averagePaceLabel, '5:30 /km');
      expect(fast5k.joggingTimeLabel, '27:30');

      final longRun = KartuData(
        sessionId: 'j2',
        startedAtUtc: t0,
        distanceM: 12000,
        movingSeconds: 3912, // 1:05:12
        elevationGainM: 110,
        profile: null,
        peakFraction: null,
        route: null,
        activityType: TrackingSession.activityJogging,
      );
      expect(longRun.joggingTimeLabel, '1:05:12');
      expect(longRun.averagePaceLabel, '5:26 /km');

      final zero = KartuData(
        sessionId: 'j3',
        startedAtUtc: t0,
        distanceM: 0,
        movingSeconds: 0,
        elevationGainM: 0,
        profile: null,
        peakFraction: null,
        route: null,
        activityType: TrackingSession.activityJogging,
      );
      expect(zero.averagePaceLabel, '—');
      expect(zero.joggingTimeLabel, '00:00');
    });

    testWidgets(
      'LastTripSummaryCard & KartuPage mode Jogging tetap rapi tanpa overflow pada layar 320px',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final start = DateTime.utc(2026, 11, 24, 6);
        final jogSession = TrackingSession(
          id: 'jog-narrow',
          startedAtUtc: start,
          endedAtUtc: start.add(const Duration(minutes: 33)),
          distanceM: 6000,
          movingSeconds: 1980, // 5:30 /km, 33:00
          elevationGainM: 55,
          status: TrackingSessionStatus.completed,
          activityType: TrackingSession.activityJogging,
        );
        final pts = <TrackPoint>[
          TrackPoint(
            lat: -6.9,
            lon: 107.6,
            altitudeM: 710,
            accuracyM: 5,
            timestampUtc: start,
          ),
          TrackPoint(
            lat: -6.904,
            lon: 107.604,
            altitudeM: 725,
            accuracyM: 5,
            timestampUtc: start.add(const Duration(minutes: 15)),
          ),
          TrackPoint(
            lat: -6.901,
            lon: 107.608,
            altitudeM: 715,
            accuracyM: 5,
            timestampUtc: start.add(const Duration(minutes: 33)),
          ),
        ];
        final data = KartuData.fromSession(jogSession, pts)!;

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: LastTripSummaryCard(data: data, onViewKartu: () {}),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 800));
        expect(tester.takeException(), isNull);
        expect(find.text('JARAK'), findsOneWidget);
        expect(find.text('PACE RATA-RATA'), findsOneWidget);
        expect(find.text('WAKTU'), findsOneWidget);
        expect(find.text('5:30 /km'), findsOneWidget);
        expect(find.text('33:00'), findsOneWidget);
        expect(find.text('TANJAKAN'), findsNothing);
        expect(find.text('TERTINGGI'), findsNothing);

        final repo = _MemoryTrackingRepo(
          <TrackingSession>[jogSession],
          <String, List<TrackPoint>>{'jog-narrow': pts},
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: KartuPage(
              repository: repo,
              exporter: _FakeExporter(),
              photoPicker: _FakePicker(),
              sessionId: 'jog-narrow',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('HIQEO · JOGGING'), findsOneWidget);
        expect(find.text('24 NOV 2026'), findsNothing);
        expect(find.byKey(const ValueKey('kartu-style-profil')), findsOneWidget);
        expect(find.byKey(const ValueKey('kartu-style-tengah')), findsOneWidget);
        expect(find.byKey(const ValueKey('kartu-style-peta')), findsNothing);
        expect(
          find.byKey(const ValueKey('kartu-hide-endpoints')),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey('kartu-style-tengah')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('kartu-card-tengah')), findsOneWidget);
        expect(find.byKey(const ValueKey('kartu-route')), findsOneWidget);
        expect(find.text('TERTINGGI'), findsNothing);
      },
    );
  });

  group('GPX Anti-Duplikasi, Kompresi .gpx.gz, & Integritas Aset', () {
    test('normalisasi kanonis & .gpx.gz menggabungkan duplikat gunung dan jalur', () async {
      expect(MountainPackData.canonicalMountainKey('Gunung Prau'), 'prau');
      expect(MountainPackData.canonicalMountainKey('Gn. Prau'), 'prau');
      expect(
        MountainPackData.canonicalTrailKey(
          'Via Patak Banteng',
          mountainKey: 'prau',
        ),
        'patak_banteng',
      );
      expect(
        MountainPackData.canonicalTrailKey(
          'prau_patak_banteng',
          mountainKey: 'prau',
        ),
        'patak_banteng',
      );

      final bundle = _BytesGpxAssetBundle(<String, Uint8List>{
        'assets/routes/GUNUNG PRAU VIA PATAK BANTENG.gpx': _sampleGpxBytes(
          startLat: -7.2093,
          startLon: 109.9259,
          summitLat: -7.1972,
          summitLon: 109.9322,
        ),
        'assets/gpx/Gn. Prau - Via Patak Banteng.gpx': _sampleGpxBytes(
          startLat: -7.2093,
          startLon: 109.9259,
          summitLat: -7.1972,
          summitLon: 109.9322,
        ),
        'assets/gpx/PRAU VIA DIENG.gpx.gz': _sampleGpxBytes(
          startLat: -7.2110,
          startLon: 109.9080,
          summitLat: -7.1972,
          summitLon: 109.9322,
          gzipped: true,
        ),
      });

      final packs = await MountainPackData.loadHydratedPacks(bundle: bundle);
      expect(packs, hasLength(1));
      expect(packs.single.name, 'Gunung Prau');
      expect(packs.single.package.trails, hasLength(2));
      expect(
        packs.single.package.trails.map((t) => t.name).toList(),
        <String>['Via Dieng', 'Via Patak Banteng'],
      );
    });

    test('seluruh 13 file assets/gpx/*.gpx tetap valid dan terparse setelah minifikasi', () async {
      final dir = Directory('assets/gpx');
      expect(dir.existsSync(), isTrue);
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.gpx'))
          .toList();
      expect(files, hasLength(13));
      for (final file in files) {
        final route = GpxLoader.parseString(await file.readAsString());
        expect(
          route.points.length,
          greaterThanOrEqualTo(2),
          reason: file.path,
        );
        expect(
          route.totalDistanceM,
          greaterThan(500),
          reason: file.path,
        );
      }
    });
  });

  group('Validasi Siapkan Pendakian', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      GroupHikePlanStore.setInstanceForTesting(GroupHikePlanStore());
    });

    testWidgets(
      'menekan Mulai pendakian tanpa memilih gunung & jalur diblokir dan menampilkan peringatan',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var startCalled = 0;
        final account = AccountController(
          authService: FakeAuthService(isConfigured: false),
          profileRepository: FakeProfileRepository(),
          keyDirectory: FakeKeyDirectory(),
          identity: FakeIdentity(Uint8List(32)),
        );
        addTearDown(account.dispose);

        final router = GoRouter(
          initialLocation: '/siap-naik',
          routes: <RouteBase>[
            GoRoute(
              path: '/siap-naik',
              builder: (_, __) => SiapNaikPage(
                onStartHike: () async {
                  startCalled++;
                  return true;
                },
              ),
            ),
            GoRoute(
              path: '/peta',
              builder: (_, __) => const Scaffold(body: Text('Halaman Peta')),
            ),
            GoRoute(
              path: '/peta/jalur',
              builder: (_, __) => const Scaffold(body: Text('Peta Jalur')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            theme: hiqeoLightTheme,
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();

        final sliderFinder = find.byKey(const ValueKey<String>('siap-naik-mulai'));
        await tester.scrollUntilVisible(
          sliderFinder,
          250.0,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(sliderFinder);
        await tester.pumpAndSettle();
        await tester.drag(sliderFinder, const Offset(340, 0));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(startCalled, 0);
        expect(find.text('Halaman Peta'), findsNothing);
        expect(find.text('Peta Jalur'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('siap-naik-mountain-required-warning')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Pilih gunung dan jalur terlebih dahulu untuk memulai pendakian.',
          ),
          findsAtLeastNWidgets(2),
        );
      },
    );
  });
}
