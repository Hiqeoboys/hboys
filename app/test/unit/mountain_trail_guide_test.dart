import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/map/application/offline_pack_service.dart';
import 'package:nama_app/features/map/data/mountain_trail_guide_repository.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/domain/mountain_trail_guide.dart';
import 'package:nama_app/features/map/presentation/mountain_detail_page.dart';
import 'package:nama_app/features/map/presentation/widgets/mountain_trail_guide_card.dart';
import 'package:nama_app/features/map/presentation/widgets/trail_map_bottom_panel.dart';
import 'package:nama_app/features/trails/domain/gpx_trail_parser.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Pola 2 — Shared GPX Parser & Catalog Slug Parity', () {
    test(
      'parses all 32 GPX files with distinct trail_ids, Naismith durations, and catalog parity',
      () {
        final gpxDir = Directory('assets/gpx');
        final files = gpxDir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.gpx'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

        expect(files.length, greaterThanOrEqualTo(35));

        final parsedTrailIds = <String>{};
        for (final file in files) {
          final meta = parseGpxTrailFilename(p.basename(file.path));
          expect(meta.trailId, matches(RegExp(r'^[a-z0-9]+(?:_[a-z0-9]+)*$')));
          expect(parsedTrailIds.add(meta.trailId), isTrue);

          final xml = file.readAsStringSync();
          final route = parseGpxXmlString(
            xml,
            id: meta.trailId,
            defaultName: meta.trailName,
            simplifyToleranceM: 6.0,
            elevationThresholdM: 2.5,
          );
          expect(route.isNotEmpty, isTrue);
          expect(route.totalDistanceM, greaterThan(500));

          final dur = estimateTrailDurationsNaismith(
            distanceM: route.totalDistanceM,
            elevationGainM: route.totalElevationGainM,
          );
          expect(dur.ascentMinutes, greaterThanOrEqualTo(30));
          expect(dur.descentMinutes, greaterThanOrEqualTo(20));
        }

        expect(parsedTrailIds, contains('bukittunggul_pasir_angling'));
        expect(parsedTrailIds, contains('puntang_sangar'));
        expect(parsedTrailIds, contains('merbabu_thekelan'));
        expect(parsedTrailIds, contains('pangrango_cibodas'));
        expect(parsedTrailIds, contains('agung_besakih'));
        expect(parsedTrailIds, contains('manglayang_batu_kuda'));
        expect(parsedTrailIds, contains('argopuro_baderan_bermi'));

        for (final pack in MountainPackData.createDefaultPacks()) {
          for (final trail in pack.package.trails) {
            expect(
              parsedTrailIds.contains(trail.id),
              isTrue,
              reason: 'Trail ID "${trail.id}" must match GPX auto-sync slug.',
            );
          }
        }
      },
    );

    test(
      'expands Garmin gpxx:rpt route extensions for Welirang, Liman, and Salak',
      () {
        final welirangXml = File(
          'assets/gpx/WELIRANG VIA SUMBER BRANTAS.gpx',
        ).readAsStringSync();
        final welirang = parseGpxXmlString(
          welirangXml,
          id: 'welirang_sumber_brantas',
          defaultName: 'Via Sumber Brantas',
          simplifyToleranceM: 6.0,
          elevationThresholdM: 2.5,
        );
        expect(welirang.points.length, greaterThan(100));
        expect(welirang.totalDistanceM, greaterThan(5000));
        expect(welirang.maxElevationM?.round(), 3245);
        expect(
          extractOrderedWaypointNames(welirang),
          <String>['Pos 1', 'Pos 2', 'Pos 3', 'PUNCAK WELIRANG'],
        );
        for (var i = 1; i < welirang.waypoints.length; i++) {
          expect(
            welirang.waypoints[i].distanceFromStartM,
            greaterThan(welirang.waypoints[i - 1].distanceFromStartM),
          );
        }

        final liman = parseGpxXmlString(
          File('assets/gpx/LIMAN VIA PULOSARI.gpx').readAsStringSync(),
          id: 'liman_pulosari',
          defaultName: 'Via Pulosari',
        );
        expect(liman.points.length, greaterThan(100));

        final salak = parseGpxXmlString(
          File('assets/gpx/SALAK VIA CIDAHU.gpx').readAsStringSync(),
          id: 'salak_cidahu',
          defaultName: 'Via Cidahu',
        );
        expect(salak.points.length, greaterThan(100));
      },
    );
  });

  group('Pola 2 — Drift Offline Cache & Fallback Repository', () {
    test(
      'persists online admin curation in SQLite and serves it offline; falls back to GPX when uncached',
      () async {
        final db = openInMemoryAppDatabase();
        addTearDown(db.close);

        final remoteGuide = MountainTrailGuide.fromRemoteJson(<String, dynamic>{
          'trail_id': 'ciremai_apuy',
          'mountain_name': 'Gunung Ciremai',
          'route_name': 'Via Apuy',
          'gpx_filename': 'CIREMAI VIA APUY.gpx',
          'distance_km': 5.58,
          'max_elevation_m': 3078,
          'elevation_gain_m': 1592,
          'estimated_ascent_minutes': 226,
          'estimated_descent_minutes': 147,
          'waypoint_names': <String>[
            'Pos 1',
            'Pos 2',
            'Pos 3',
            'Pos 4',
            'Pos 5',
            'Pos 6',
            'Puncak Ciremai',
          ],
          'trail_status': 'restricted',
          'trail_status_note': 'Kuota harian dibatasi maksimal 250 pendaki.',
          'difficulty_level': 'menengah',
          'beginner_friendly': false,
          'htm_estimate': 'Rp 30.000 - 45.000',
          'htm_note': 'Estimasi tiket masuk TNGC hari kerja/libur.',
          'booking_type': 'online',
          'booking_url': 'https://bookingtngc.example.com',
          'booking_label': 'Booking Online TNGC',
          'guide_policy': 'recommended',
          'requirements': <String>['KTP', 'Surat Sehat', 'Booking H-3'],
          'water_source_info': 'Mata air tersedia dekat Pos 2.',
          'facilities_info': 'Warung di basecamp & shelter di Pos 5.',
          'safety_notes': 'Kabut tebal sering turun setelah pukul 13.00.',
          'verified_at': '2026-12-01T00:00:00Z',
        });

        final onlineRepo = MountainTrailGuideRepository(
          database: db,
          remoteFetcher: (trailId) async =>
              trailId == 'ciremai_apuy' ? remoteGuide : null,
        );

        final fetched = await onlineRepo.loadForTrail(
          trailId: 'ciremai_apuy',
          mountainName: 'Gunung Ciremai',
          routeName: 'Via Apuy',
        );
        expect(fetched.isFromServer, isTrue);
        expect(fetched.trailStatus, 'restricted');
        expect(fetched.htmEstimate, 'Rp 30.000 - 45.000');

        // Fresh repo instance hitting DB after remote goes offline:
        final offlineRepo = MountainTrailGuideRepository(
          database: db,
          remoteFetcher: (_) => Future<MountainTrailGuide?>.error(
            const SocketException('Offline'),
          ),
        );

        final fromDisk = await offlineRepo.loadForTrail(
          trailId: 'ciremai_apuy',
          mountainName: 'Gunung Ciremai',
          routeName: 'Via Apuy',
        );
        expect(fromDisk.isFromServer, isTrue);
        expect(fromDisk.trailStatus, 'restricted');
        expect(
          fromDisk.requirements,
          <String>['KTP', 'Surat Sehat', 'Booking H-3'],
        );
        expect(fromDisk.waterSourceInfo, contains('Pos 2'));

        // Uncached trail while offline falls back cleanly to local GPX metrics:
        final xml =
            File('assets/gpx/PRAU VIA PATAK BANTENG.gpx').readAsStringSync();
        final route = parseGpxXmlString(
          xml,
          id: 'prau_patak_banteng',
          defaultName: 'Via Patak Banteng',
        );
        final fallback = await offlineRepo.loadForTrail(
          trailId: 'prau_patak_banteng',
          mountainName: 'Gunung Prau',
          routeName: 'Via Patak Banteng',
          gpxFilename: 'PRAU VIA PATAK BANTENG.gpx',
          route: route,
        );
        expect(fallback.isFromServer, isFalse);
        expect(fallback.hasAdminCuration, isFalse);
        expect(fallback.estimatedAscentMinutes, greaterThan(0));
        expect(fallback.waypointNames, contains('Puncak Prau'));
      },
    );
  });

  group('Polish 9 — normalizeHtmEstimate Formatter', () {
    test('normalizes spacing, dashes, and typos in rupiah estimates', () {
      expect(normalizeHtmEstimate('Rp25000'), 'Rp 25.000');
      expect(
        normalizeHtmEstimate('Rp. 20,000-35,000'),
        'Rp 20.000 - 35.000',
      );
      expect(normalizeHtmEstimate('Rp 15.0000'), 'Rp 150.000');
      expect(normalizeHtmEstimate('Rp 30.000 - 45.000'), 'Rp 30.000 - 45.000');
      expect(normalizeHtmEstimate('Rp 1,5 jt'), 'Rp 1,5 jt');
    });
  });

  group(
      'Polish 9 — MountainTrailGuideCard, TrailMapBottomPanel & MountainDetailPage',
      () {
    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      final modeLabel =
          brightness == Brightness.light ? 'Alpine Frost' : 'Obsidian';

      testWidgets(
        'renders redesigned INFORMASI JALUR without BackdropFilter, overflow, or duplicate metrics ($modeLabel)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final curated = MountainTrailGuide.fromRemoteJson(<String, dynamic>{
            'trail_id': 'gede_putri',
            'mountain_name': 'Gunung Gede',
            'route_name': 'Via Putri',
            'gpx_filename': 'GEDE VIA PUTRI.gpx',
            'distance_km': 7.05,
            'max_elevation_m': 2958,
            'elevation_gain_m': 1449,
            'estimated_ascent_minutes': 230,
            'estimated_descent_minutes': 150,
            'waypoint_names': <String>[
              'Pos 1',
              'Pos 2',
              'Pos 3',
              'Puncak Gede',
            ],
            'trail_status': 'open',
            'difficulty_level': 'pemula',
            'beginner_friendly': true,
            'htm_estimate': 'Rp30000 - 45000',
            'booking_type': 'online',
            'booking_url': 'https://booking.gedepangrango.org',
            'booking_label': 'TNGGP',
            'guide_policy': 'optional',
            'requirements': <String>['KTP', 'Surat Sehat'],
            'water_source_info': 'Alun-alun Suryakencana memiliki mata air.',
            'facilities_info': 'Warung tersedia di area basecamp Putri.',
            'safety_notes': 'Gunakan jaket tahan angin di puncak.',
            'verified_at': '2026-12-01T00:00:00Z',
          });

          Uri? launchedUri;
          await tester.pumpWidget(
            MaterialApp(
              theme: brightness == Brightness.light
                  ? hiqeoLightTheme
                  : hiqeoDarkTheme,
              home: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(20),
                  children: <Widget>[
                    MountainTrailGuideCard(
                      guide: curated,
                      onLaunchUrl: (uri) async {
                        launchedUri = uri;
                        return true;
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.text('INFORMASI JALUR'), findsOneWidget);
          expect(find.text('Jalur Buka'), findsOneWidget);
          // Tidak menduplikasi metrik hero (elevasi / jarak / tanjakan).
          expect(find.textContaining('mdpl'), findsNothing);
          expect(find.textContaining('2.958'), findsNothing);
          expect(find.textContaining('7,1 km'), findsNothing);

          expect(find.text('TINGKAT'), findsOneWidget);
          expect(find.text('Ramah Pemula'), findsOneWidget);
          expect(find.text('PEMANDU'), findsOneWidget);
          expect(find.text('Opsional'), findsOneWidget);
          expect(find.text('TIKET'), findsOneWidget);
          expect(find.text('Online'), findsOneWidget);

          expect(find.text('ESTIMASI HTM'), findsOneWidget);
          expect(find.text('Rp 30.000 - 45.000'), findsOneWidget);
          expect(
            find.text('Estimasi, dapat berubah sewaktu-waktu'),
            findsOneWidget,
          );
          expect(find.text('Booking Online TNGGP'), findsOneWidget);

          final bookingBtn = find.byKey(
            const ValueKey<String>('mountain-info-booking-button'),
          );
          await tester.ensureVisible(bookingBtn);
          await tester.tap(bookingBtn);
          await tester.pump();
          expect(launchedUri?.toString(), 'https://booking.gedepangrango.org');

          await tester.drag(find.byType(ListView), const Offset(0, -350));
          await tester.pump();
          expect(find.text('SYARAT UTAMA'), findsOneWidget);
          expect(find.text('KTP'), findsOneWidget);
          expect(find.text('Surat Sehat'), findsOneWidget);
          expect(find.text('KONDISI LAPANGAN'), findsOneWidget);
          expect(find.text('Sumber Air'), findsOneWidget);
          expect(find.text('Fasilitas & Basecamp'), findsOneWidget);
          expect(find.text('Catatan Keselamatan'), findsOneWidget);

          expect(
            find.text('Daftar Pos Jalur (5 titik)'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('guide-waypoints-stepper')),
            findsNothing,
          );

          final toggleBtn = find.byKey(
            const ValueKey<String>('guide-waypoints-toggle'),
          );
          await tester.ensureVisible(toggleBtn);
          await tester.tap(toggleBtn);
          await tester.pump();
          expect(
            find.byKey(const ValueKey<String>('guide-waypoints-stepper')),
            findsOneWidget,
          );
          expect(find.text('Basecamp'), findsOneWidget);
          expect(find.text('Pos 1'), findsOneWidget);
          expect(find.text('Puncak Gede'), findsOneWidget);
          expect(find.textContaining('Diverifikasi Hiqeo'), findsOneWidget);

          // Test GPX-only offline fallback (no admin curation yet):
          final xml =
              File('assets/gpx/CIREMAI VIA APUY.gpx').readAsStringSync();
          final route = parseGpxXmlString(
            xml,
            id: 'ciremai_apuy',
            defaultName: 'Via Apuy',
          );
          final gpxOnly = MountainTrailGuide.fromLocalGpx(
            trailId: 'ciremai_apuy',
            mountainName: 'Gunung Ciremai',
            routeName: 'Via Apuy',
            gpxFilename: 'CIREMAI VIA APUY.gpx',
            route: route,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: brightness == Brightness.light
                  ? hiqeoLightTheme
                  : hiqeoDarkTheme,
              home: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(20),
                  children: <Widget>[
                    MountainTrailGuideCard(guide: gpxOnly),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            find.byKey(const ValueKey<String>('mountain-info-status-badge')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey<String>('guide-metadata-strip')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey<String>('guide-htm-section')),
            findsNothing,
          );
          expect(find.text('SYARAT UTAMA'), findsNothing);
          expect(find.text('KONDISI LAPANGAN'), findsNothing);
          expect(
            find.byKey(const ValueKey<String>('guide-waypoints-accordion')),
            findsOneWidget,
          );
          expect(
            find.text(
              'Info tiket & syarat jalur ini sedang dalam proses verifikasi Hiqeo.',
            ),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets(
      'TrailMapBottomPanel hides Info Gunung button and keeps mountain title untruncated',
      (tester) async {
        final trail =
            MountainPackData.createDefaultPacks().first.package.trails.first;

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: TrailMapBottomPanel(
                    mountainName: 'Gunung Agung',
                    trails: <MapTrail>[trail],
                    selectedTrail: trail,
                    onSelectTrail: (_) {},
                    onStartTracking: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey<String>('map-mountain-info-button')),
          findsNothing,
        );
        expect(find.text('Info Gunung'), findsNothing);
        expect(find.text('Gunung Agung'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MountainDetailPage places INFORMASI JALUR below Cuaca Rute/Estimasi and above Hapus peta offline',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues(<String, Object>{
          'hiqeo_offline_status_ciremai':
              MountainDownloadStatus.downloaded.name,
        });
        final prefs = await SharedPreferences.getInstance();
        final offlineService = OfflinePackService(prefs: prefs);
        final pack = MountainPackData.createDefaultPacks(
          downloadedIds: const <String>{'ciremai'},
        ).firstWhere((p) => p.id == 'ciremai');

        final xml = File('assets/gpx/CIREMAI VIA APUY.gpx').readAsStringSync();
        final gpxRoute = parseGpxXmlString(
          xml,
          id: 'ciremai_apuy',
          defaultName: 'Via Apuy',
        );

        final db = openInMemoryAppDatabase();
        addTearDown(db.close);
        final guideRepo = MountainTrailGuideRepository(
          database: db,
          remoteFetcher: (_) async =>
              MountainTrailGuide.fromRemoteJson(<String, dynamic>{
            'trail_id': 'ciremai_apuy',
            'mountain_name': 'Gunung Ciremai',
            'route_name': 'Via Apuy',
            'gpx_filename': 'CIREMAI VIA APUY.gpx',
            'trail_status': 'open',
            'difficulty_level': 'menengah',
            'guide_policy': 'optional',
            'booking_type': 'online',
            'htm_estimate': 'Rp 45.000',
            'verified_at': '2026-12-01T00:00:00Z',
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: MountainDetailPage(
              pack: pack.copyWith(status: MountainDownloadStatus.downloaded),
              offlineService: offlineService,
              trailGuideRepository: guideRepo,
              gpxRouteLoader: (_) async => gpxRoute,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final guideSection = find.byKey(
          const ValueKey<String>('mountain-info-section'),
        );
        expect(
          find.descendant(
            of: guideSection,
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        expect(find.text('INFORMASI JALUR'), findsOneWidget);

        final weatherY = tester
            .getBottomLeft(
              find.byKey(const ValueKey<String>('mountain-weather-card')),
            )
            .dy;
        final guideTopY = tester.getTopLeft(guideSection).dy;
        expect(guideTopY, greaterThan(weatherY));

        final deleteFinder = find.byKey(
          const ValueKey<String>('mountain-delete-offline'),
        );
        await tester.drag(find.byType(ListView), const Offset(0, -500));
        await tester.pump();
        expect(deleteFinder, findsOneWidget);

        final guideBottomY = tester.getBottomLeft(guideSection).dy;
        final deleteTopY = tester.getTopLeft(deleteFinder).dy;
        expect(guideBottomY, lessThan(deleteTopY));
      },
    );
  });
}
