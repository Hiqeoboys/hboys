import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/guides/domain/beginner_guide_data.dart';
import 'package:nama_app/features/guides/presentation/beginner_guide_page.dart';
import 'package:nama_app/features/map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import 'package:nama_app/features/plus/application/annual_recap_video_exporter.dart';
import 'package:nama_app/features/plus/domain/annual_recap.dart';
import 'package:nama_app/features/plus/domain/hike_analytics.dart';
import 'package:nama_app/features/plus/presentation/annual_recap_page.dart';
import 'package:nama_app/features/plus/presentation/widgets/annual_recap_card.dart';
import 'package:nama_app/features/safety/domain/first_aid_data.dart';
import 'package:nama_app/features/safety/presentation/first_aid_guide_page.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';

import '../support/plus_fixtures.dart';
import '../support/plus_widget_harness.dart';

class _FakeRecapVideoExporter implements RecapVideoExporter {
  int encodeCalls = 0;
  int shareCalls = 0;
  int? lastWidth;
  int? lastHeight;
  int? lastFps;
  int lastFrameCount = 0;
  String? lastSharedPath;

  @override
  Future<String?> encodeMp4FromFrames({
    required List<String> framePaths,
    required String outputPath,
    required int width,
    required int height,
    required int fps,
    required int bitrateBps,
  }) async {
    encodeCalls++;
    lastWidth = width;
    lastHeight = height;
    lastFps = fps;
    lastFrameCount = framePaths.length;
    for (final p in framePaths) {
      if (!File(p).existsSync()) return null;
    }
    final outFile = File(outputPath);
    await outFile.writeAsBytes(<int>[0, 0, 0, 24, 102, 116, 121, 112]);
    return outFile.path;
  }

  @override
  Future<bool> shareVideo(String filePath, {String? subject}) async {
    shareCalls++;
    lastSharedPath = filePath;
    return true;
  }
}

void main() {
  group('Panduan Pemula & Panduan Keselamatan (1 Instruksi Tunggal + Open Canvas)', () {
    testWidgets(
      'BeginnerGuidePage hanya menampilkan 1 instruksi aktif tanpa duplikasi daftar bernomor di Obsidian & Alpine Frost',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final topic = kBeginnerGuideTopics.first;
        expect(topic.steps.length, greaterThanOrEqualTo(3));

        for (final theme in <ThemeData>[hiqeoLightTheme, hiqeoDarkTheme]) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey<String>('beginner-dedup-${theme.brightness.name}'),
              theme: theme,
              home: BeginnerGuidePage(initialTopicId: topic.id),
            ),
          );
          await tester.pumpAndSettle();

          // Langkah 1 tampil tepat satu kali; langkah 2 & 3 tidak terduplikasi di bawahnya.
          expect(find.text(topic.steps[0].instruction), findsOneWidget);
          expect(find.text(topic.steps[1].instruction), findsNothing);
          expect(find.text(topic.steps[2].instruction), findsNothing);

          // Navigasi ke langkah 2 lewat tombol '>' menyinkronkan instruksi tunggal.
          final nextBtn = find.bySemanticsLabel('Langkah berikutnya');
          await tester.ensureVisible(nextBtn);
          await tester.pumpAndSettle();
          await tester.tap(nextBtn);
          await tester.pumpAndSettle();

          expect(find.text(topic.steps[0].instruction), findsNothing);
          expect(find.text(topic.steps[1].instruction), findsOneWidget);
        }
      },
    );

    testWidgets(
      'FirstAidGuidePage hanya menampilkan 1 instruksi aktif tanpa duplikasi di Obsidian & Alpine Frost',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final topic = kFirstAidTopics.first;
        expect(topic.firstAidSteps.length, greaterThanOrEqualTo(3));

        for (final theme in <ThemeData>[hiqeoLightTheme, hiqeoDarkTheme]) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey<String>('safety-dedup-${theme.brightness.name}'),
              theme: theme,
              home: const FirstAidGuidePage(),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(ValueKey<String>('p3k-topic-${topic.id}')));
          await tester.pumpAndSettle();

          expect(find.text(topic.firstAidSteps[0]), findsOneWidget);
          expect(find.text(topic.firstAidSteps[1]), findsNothing);
          expect(find.text(topic.firstAidSteps[2]), findsNothing);

          final nextBtn = find.bySemanticsLabel('Langkah berikutnya');
          await tester.ensureVisible(nextBtn);
          await tester.pumpAndSettle();
          await tester.tap(nextBtn);
          await tester.pumpAndSettle();

          expect(find.text(topic.firstAidSteps[0]), findsNothing);
          expect(find.text(topic.firstAidSteps[1]), findsOneWidget);
        }
      },
    );
  });

  group('Rekap Tahunan: Putar Rute 2D, Kartu 9:16, & Video Replay 9:16', () {
    List<HikeSample> buildSamples() {
      final session = completedSession(
        id: 'recap-s1',
        startedAtUtc: DateTime.utc(2026, 6, 12, 2),
        distanceM: 7400,
        movingSeconds: 10800,
        elevationGainM: 920,
      );
      final pts = samplePoints(
        count: 10,
        startUtc: DateTime.utc(2026, 6, 12, 2),
        startAltitudeM: 1850,
        stepAltitudeM: 95,
      );
      return <HikeSample>[HikeSample(session: session, points: pts)];
    }

    testWidgets(
      'semua 3 preset kartu Rekap Tahunan wajib berasio 9:16 (360x640) tanpa overflow & peta 2D mendukung Putar Rute',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final samples = buildSamples();
        final repo = FakeTrackingRepository(
          sessions: samples.map((s) => s.session).toList(),
          pointsBySession: <String, List<TrackPoint>>{
            for (final s in samples) s.session.id: s.points,
          },
        );
        final cardExporter = RecordingKartuExporter();
        final videoExporter = _FakeRecapVideoExporter();

        await pumpPlusPage(
          tester,
          AnnualRecapPage(
            repository: repo,
            exporter: cardExporter,
            videoExporter: videoExporter,
            nowLocal: DateTime(2026, 10, 31, 8),
          ),
        );

        // 1. Peta 2D murni tanpa 3D dan tanpa watermark Mapbox
        final mapView = tester.widget<HiqeoRoute3DMapView>(
          find.byType(HiqeoRoute3DMapView),
        );
        expect(mapView.allow3D, isFalse);
        expect(mapView.initial3D, isFalse);
        expect(mapView.show2D3DToggle, isFalse);
        expect(mapView.hideMapWatermark, isTrue);

        // 2. Kontrol Putar Rute bekerja: Putar -> Jeda + Reset -> Reset kembali
        final replayBtn = find.byKey(
          const ValueKey<String>('recap-route-replay-btn'),
        );
        await tester.ensureVisible(replayBtn);
        await tester.pump();
        await tester.tap(replayBtn);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Jeda'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('recap-route-replay-reset')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('recap-route-replay-reset')),
        );
        await tester.pump();
        expect(find.text('Putar rute'), findsOneWidget);

        // 3. Pratinjau & kanvas ekspor seluruh 3 preset ketat 9:16 (360 x 640)
        expect(AnnualRecapStoryExportCanvas.logicalWidth, 360.0);
        expect(AnnualRecapStoryExportCanvas.logicalHeight, 640.0);
        expect(
          AnnualRecapStoryExportCanvas.logicalWidth /
              AnnualRecapStoryExportCanvas.logicalHeight,
          closeTo(9 / 16, 1e-6),
        );

        final previewAspect = tester.widget<AspectRatio>(
          find.byKey(const ValueKey<String>('recap-story-preview-aspect')),
        );
        expect(previewAspect.aspectRatio, closeTo(9 / 16, 1e-6));

        for (final variant in RecapStoryVariant.values) {
          final chip = find.byKey(
            ValueKey<String>('recap-story-variant-${variant.name}'),
          );
          await tester.ensureVisible(chip);
          await tester.pump();
          await tester.tap(chip);
          await tester.pump();

          final canvasBox = tester.widget<SizedBox>(
            find.byKey(const ValueKey<String>('recap-story-export-canvas')),
          );
          expect(canvasBox.width, 360.0);
          expect(canvasBox.height, 640.0);
        }

        // 4. Ekspor kartu 9:16 mengirim PNG dengan nama berkas 9x16
        await tester.tap(
          find.byKey(const ValueKey<String>('recap-share-card-btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(cardExporter.captures, 1);
        expect(cardExporter.sharedFileName, contains('-9x16.png'));
        expect(find.text('Kartu 9:16 siap dibagikan.'), findsOneWidget);
      },
    );

    test(
      'AnnualRecapReplayVideoRenderer merender frame 9:16 (720x1280) lalu membersihkan folder frame sementara',
      () async {
        final samples = buildSamples();
        final recap = AnnualRecap.build(
          samples: samples,
          nowLocal: DateTime(2026, 10, 31, 8),
        );
        final tempDir = await Directory.systemTemp.createTemp('hiqeo_recap_vid_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final fakeExporter = _FakeRecapVideoExporter();
        final renderer = AnnualRecapReplayVideoRenderer(exporter: fakeExporter);
        final progressLog = <double>[];

        final outPath = await renderer.renderMp4(
          recap: recap,
          hideLocations: false,
          isSatellite: false,
          workingDirOverride: tempDir,
          frameCountOverride: 6,
          fetchNetworkTiles: false,
          onProgress: progressLog.add,
        );

        expect(outPath, isNotNull);
        expect(File(outPath!).existsSync(), isTrue);
        expect(fakeExporter.encodeCalls, 1);
        expect(fakeExporter.lastWidth, 720);
        expect(fakeExporter.lastHeight, 1280);
        expect(
          fakeExporter.lastWidth! / fakeExporter.lastHeight!,
          closeTo(9 / 16, 1e-6),
        );
        expect(fakeExporter.lastFps, AnnualRecapReplayVideoRenderer.fps);
        expect(fakeExporter.lastFrameCount, 6);
        expect(progressLog, isNotEmpty);
        expect(progressLog.last, 1.0);

        // Folder frame sementara wajib sudah dibersihkan setelah encoding selesai.
        final leftovers = tempDir
            .listSync()
            .whereType<Directory>()
            .where((d) => d.path.contains('hiqeo_recap_frames_'))
            .toList();
        expect(leftovers, isEmpty);
      },
    );
  });
}
