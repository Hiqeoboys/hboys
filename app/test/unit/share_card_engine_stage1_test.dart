import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/kartu/application/kartu_exporter.dart';
import 'package:nama_app/features/kartu/application/kartu_media_picker.dart';
import 'package:nama_app/features/kartu/application/kartu_video_exporter.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/kartu/presentation/kartu_card.dart';
import 'package:nama_app/features/kartu/presentation/kartu_page.dart';
import 'package:nama_app/features/plus/domain/plus_entitlement.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTrackingRepository implements TrackingRepository {
  _FakeTrackingRepository(this._session, this._points);

  final TrackingSession _session;
  final List<TrackPoint> _points;

  @override
  Stream<List<TrackingSession>> watchSessions() =>
      Stream<List<TrackingSession>>.value(<TrackingSession>[_session]);

  @override
  Future<TrackingSession?> findSession(String id) async =>
      id == _session.id ? _session : null;

  @override
  Future<List<TrackPoint>> points(String sessionId) async => _points;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeKartuExporter implements KartuExporter {
  int captureCalls = 0;
  int saveCalls = 0;
  int shareCalls = 0;

  @override
  Future<Uint8List?> capturePng(GlobalKey boundaryKey) async {
    captureCalls++;
    return Uint8List.fromList(const <int>[137, 80, 78, 71, 13, 10, 26, 10]);
  }

  @override
  Future<bool> savePng(Uint8List bytes, String fileName) async {
    saveCalls++;
    return true;
  }

  @override
  Future<bool> sharePng(Uint8List bytes, String fileName) async {
    shareCalls++;
    return true;
  }
}

class _FakeMediaPicker implements KartuMediaPicker {
  @override
  Future<ShareCardPickedMedia?> pickPhoto() async => null;

  @override
  Future<ShareCardPickedMedia?> pickVideo() async => null;
}

KartuData _buildTestData({
  bool jogging = false,
  String? mountainName,
  double? maxElevationM = 2480,
  int? steps = 14820,
  double? caloriesKcal = 720,
}) {
  return KartuData(
    sessionId: 'sess-full-20',
    startedAtUtc: DateTime.utc(2026, 12, 19, 1, 30),
    distanceM: 12400,
    movingSeconds: 8280,
    elevationGainM: 680,
    maxElevationM: maxElevationM,
    mountainName: mountainName,
    activityType: jogging
        ? TrackingSession.activityJogging
        : TrackingSession.activityHiking,
    steps: steps,
    caloriesKcal: caloriesKcal,
    profile: const <KartuProfilePoint>[
      KartuProfilePoint(0.0, 1800),
      KartuProfilePoint(0.25, 2020),
      KartuProfilePoint(0.50, 2260),
      KartuProfilePoint(0.75, 2480),
      KartuProfilePoint(1.0, 2190),
    ],
    peakFraction: 0.75,
    route: const <Offset>[
      Offset(0.12, 0.85),
      Offset(0.32, 0.62),
      Offset(0.55, 0.48),
      Offset(0.78, 0.25),
      Offset(0.88, 0.16),
    ],
  );
}

String _collectAllRenderedText(WidgetTester tester, Finder root) {
  final buffer = StringBuffer();
  final textWidgets = tester.widgetList<Text>(
    find.descendant(of: root, matching: find.byType(Text)),
  );
  for (final widget in textWidgets) {
    if (widget.data != null) {
      buffer.writeln(widget.data);
    } else if (widget.textSpan != null) {
      buffer.writeln(widget.textSpan!.toPlainText());
    }
  }
  return buffer.toString();
}

void main() {
  group('1. Registry 20 preset & pembersihan total preset lama', () {
    test('Total preset aktif tepat 20 dan 0 sisa dari 9 preset lama', () {
      expect(KartuPreset.values.length, 20);
      expect(kShareCardPresetSpecs.length, 20);

      final activeNames = KartuPreset.values.map((e) => e.name).toSet();
      const deletedNine = <String>[
        'map2d',
        'map3d',
        'alpenglowDot',
        'editorialPoster',
        'prismGlassHud',
        'splitTelemetry',
        'radialDial',
        'clearStoryStamp',
        'obsidianTopo',
      ];
      for (final legacyId in <String>[...deletedNine, 'alpinePolaroid']) {
        expect(
          activeNames.contains(legacyId),
          isFalse,
          reason: 'Preset lama $legacyId harus sudah dihapus',
        );
        expect(
          KartuPresetCodec.fromStorageId(legacyId),
          KartuPreset.editorialStem,
          reason: 'Cache ID lama $legacyId wajib fallback aman ke preset #1',
        );
      }
      expect(KartuPresetCodec.fromStorageId(null), KartuPreset.editorialStem);
      expect(KartuPresetCodec.fromStorageId(''), KartuPreset.editorialStem);
      expect(KartuPresetCodec.fromStorageId('cockpitHud'), KartuPreset.cockpitHud);
    });
  });

  group('2. Audit PresetBrandingPolicy 20 preset di 5 tier', () {
    test('resolveShareCardAccountTier memetakan anon, free, starter, student, annual', () {
      expect(
        resolveShareCardAccountTier(null, isAuthenticated: false),
        ShareCardAccountTier.anon,
      );
      expect(
        resolveShareCardAccountTier(null, isAuthenticated: true),
        ShareCardAccountTier.free,
      );
      expect(
        resolveShareCardAccountTier(PlusAccess.free),
        ShareCardAccountTier.free,
      );
      expect(
        resolveShareCardAccountTier(
          const PlusAccess(state: PlusAccessState.expired, planId: 'annual'),
        ),
        ShareCardAccountTier.free,
      );
      expect(
        resolveShareCardAccountTier(
          const PlusAccess(state: PlusAccessState.active, planId: 'trip_pass_3d'),
        ),
        ShareCardAccountTier.starter,
      );
      expect(
        resolveShareCardAccountTier(
          const PlusAccess(state: PlusAccessState.active, planId: 'student_annual'),
        ),
        ShareCardAccountTier.student,
      );
      expect(
        resolveShareCardAccountTier(
          const PlusAccess(state: PlusAccessState.active, planId: 'annual'),
        ),
        ShareCardAccountTier.annual,
      );
      expect(
        resolveShareCardAccountTier(
          const PlusAccess(
            state: PlusAccessState.active,
            planId: 'ultima',
            lifetime: true,
          ),
        ),
        ShareCardAccountTier.annual,
      );
    });

    test('shouldShowHiqeoBranding konsisten di anon, free, starter, mahasiswa, tahunan', () {
      int countShown(ShareCardAccountTier tier) => KartuPreset.values
          .where((preset) => shouldShowHiqeoBranding(preset, tier))
          .length;

      final anonCount = countShown(ShareCardAccountTier.anon);
      final freeCount = countShown(ShareCardAccountTier.free);
      final starterCount = countShown(ShareCardAccountTier.starter);
      final studentCount = countShown(ShareCardAccountTier.student);
      final annualCount = countShown(ShareCardAccountTier.annual);

      expect(anonCount, freeCount);
      expect(anonCount, greaterThan(starterCount));
      expect(starterCount, greaterThan(studentCount));
      expect(studentCount, annualCount);
      // Wajib 1..3 preset berlogo untuk Mahasiswa & Tahunan.
      expect(studentCount, inInclusiveRange(1, 3));
      expect(annualCount, inInclusiveRange(1, 3));

      // Periksa setiap preset per kebijakan.
      for (final preset in KartuPreset.values) {
        switch (preset.brandingPolicy) {
          case PresetBrandingPolicy.signatureAlways:
            for (final tier in ShareCardAccountTier.values) {
              expect(shouldShowHiqeoBranding(preset, tier), isTrue);
            }
          case PresetBrandingPolicy.starterAndFree:
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.anon), isTrue);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.free), isTrue);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.starter), isTrue);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.student), isFalse);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.annual), isFalse);
          case PresetBrandingPolicy.freeOnly:
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.anon), isTrue);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.free), isTrue);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.starter), isFalse);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.student), isFalse);
            expect(shouldShowHiqeoBranding(preset, ShareCardAccountTier.annual), isFalse);
          case PresetBrandingPolicy.none:
            for (final tier in ShareCardAccountTier.values) {
              expect(shouldShowHiqeoBranding(preset, tier), isFalse);
            }
        }
      }
    });
  });

  group('3. Render 20 preset: 9:16, 1:1, 16:9, BorderRadius.zero, anti-double-hiqeo', () {
    testWidgets(
      'Seluruh 20 preset lulus render di 9:16, 1:1, 16:9 tanpa overflow, BorderRadius.zero, tanpa Jogging/mountainName/double Hiqeo',
      (tester) async {
        final data = _buildTestData(
          jogging: true,
          mountainName: 'Gunung Semeru',
          maxElevationM: null,
        );

        const sizes = <Size>[
          Size(270, 480), // 9:16
          Size(320, 320), // 1:1
          Size(480, 270), // 16:9
        ];

        for (final preset in KartuPreset.values) {
          for (final sz in sizes) {
            // Uji pada tier free (maksimal branding) agar double-hiqeo ikut teruji.
            await tester.pumpWidget(
              MaterialApp(
                theme: hiqeoDarkTheme,
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: sz.width,
                      height: sz.height,
                      child: KartuCard(
                        data: data,
                        preset: preset,
                        accountTier: ShareCardAccountTier.free,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(
              tester.takeException(),
              isNull,
              reason: '${preset.name} overflowed at $sz',
            );

            final cardFinder = find.byType(KartuCard);

            // Wajib 0 ClipRRect di dalam KartuCard.
            expect(
              find.descendant(of: cardFinder, matching: find.byType(ClipRRect)),
              findsNothing,
              reason: '${preset.name} must not use ClipRRect',
            );

            // Wajib seluruh BoxDecoration di dalam KartuCard memakai BorderRadius.zero & bukan circle.
            final decoratedBoxes = tester.widgetList<DecoratedBox>(
              find.descendant(of: cardFinder, matching: find.byType(DecoratedBox)),
            );
            for (final box in decoratedBoxes) {
              final dec = box.decoration;
              if (dec is BoxDecoration) {
                expect(
                  dec.borderRadius == null || dec.borderRadius == BorderRadius.zero,
                  isTrue,
                  reason: '${preset.name} has non-zero borderRadius: ${dec.borderRadius}',
                );
                expect(
                  dec.shape,
                  BoxShape.rectangle,
                  reason: '${preset.name} must use rectangle shape, not ${dec.shape}',
                );
              }
            }

            final allText = _collectAllRenderedText(tester, cardFinder);
            expect(
              RegExp('jogging', caseSensitive: false).hasMatch(allText),
              isFalse,
              reason: '${preset.name} rendered forbidden "jogging"',
            );
            expect(
              RegExp('semeru|gunung', caseSensitive: false).hasMatch(allText),
              isFalse,
              reason: '${preset.name} rendered mountainName',
            );
            expect(
              allText.contains('\u2014'),
              isFalse,
              reason: '${preset.name} rendered em dash',
            );
            final hiqeoCount =
                RegExp('hiqeo', caseSensitive: false).allMatches(allText).length;
            expect(
              hiqeoCount,
              lessThanOrEqualTo(1),
              reason: '${preset.name} rendered double "hiqeo" ($hiqeoCount)',
            );

            final expectFreeBrand =
                shouldShowHiqeoBranding(preset, ShareCardAccountTier.free);
            expect(
              find.byKey(const ValueKey<String>('share-card-brand-mark')),
              expectFreeBrand ? findsOneWidget : findsNothing,
              reason: '${preset.name} free branding mismatch',
            );
          }

          // Cek cepat tier Tahunan untuk memastikan hanya signatureAlways yang tampil.
          await tester.pumpWidget(
            MaterialApp(
              theme: hiqeoDarkTheme,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 270,
                    height: 480,
                    child: KartuCard(
                      data: data,
                      preset: preset,
                      accountTier: ShareCardAccountTier.annual,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          final expectAnnualBrand =
              shouldShowHiqeoBranding(preset, ShareCardAccountTier.annual);
          expect(
            find.byKey(const ValueKey<String>('share-card-brand-mark')),
            expectAnnualBrand ? findsOneWidget : findsNothing,
            reason: '${preset.name} annual branding mismatch',
          );
        }
      },
    );
  });

  group('4. KartuPage interactive studio click-through & video adapter', () {
    testWidgets(
      'Gallery (20 presets) -> Editor Stage 2 preset -> ratio switch, text edit, color sheet, drag/reset, media options, save & share',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final session = TrackingSession(
          id: 'sess-ui-20',
          startedAtUtc: DateTime.utc(2026, 12, 19, 1, 0),
          endedAtUtc: DateTime.utc(2026, 12, 19, 3, 20),
          distanceM: 9600,
          movingSeconds: 5400,
          elevationGainM: 520,
          maxElevationM: 2150,
          mountainName: 'Gunung Merbabu',
          steps: 11200,
          caloriesKcal: 540,
          status: TrackingSessionStatus.completed,
        );
        final repo = _FakeTrackingRepository(
          session,
          <TrackPoint>[
            TrackPoint(
              lat: -7.455,
              lon: 110.440,
              altitudeM: 1630,
              accuracyM: 6,
              timestampUtc: DateTime.utc(2026, 12, 19, 1, 0),
            ),
            TrackPoint(
              lat: -7.451,
              lon: 110.445,
              altitudeM: 2150,
              accuracyM: 6,
              timestampUtc: DateTime.utc(2026, 12, 19, 3, 20),
            ),
          ],
        );
        final exporter = _FakeKartuExporter();

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: KartuPage(
              repository: repo,
              exporter: exporter,
              mediaPicker: _FakeMediaPicker(),
              accountTierOverride: ShareCardAccountTier.free,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        // 1. Gulir galeri ke Preset #20 (Modular Cockpit HUD) lalu buka editor.
        final gridFinder = find.byKey(const ValueKey<String>('kartu-preset-grid'));
        expect(gridFinder, findsOneWidget);
        final cockpitTile =
            find.byKey(const ValueKey<String>('kartu-preset-cockpitHud'));
        await tester.scrollUntilVisible(
          cockpitTile,
          300,
          scrollable: find.descendant(
            of: gridFinder,
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pump();
        await tester.tap(cockpitTile);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        // 2. Uji ganti rasio 16:9 dan 1:1.
        await tester.tap(find.byKey(const ValueKey<String>('kartu-ratio-ratio16x9')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey<String>('kartu-ratio-ratio1x1')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // 3. Edit teks kustom & terapkan.
        await tester.tap(find.byKey(const ValueKey<String>('kartu-tool-text')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(
          find.byKey(const ValueKey<String>('kartu-title-input')),
          'FAJAR PAGI',
        );
        await tester.tap(find.byKey(const ValueKey<String>('kartu-text-apply')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('FAJAR PAGI'), findsOneWidget);

        // 4. Pemilih warna Grid 12x10, Palet, Slider, Reset, Tutup.
        await tester.tap(find.byKey(const ValueKey<String>('kartu-tool-color')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey<String>('share-card-color-sheet')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey<String>('color-slot-accent')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('color-grid-25')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('color-tab-curated')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('color-tab-sliders')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('color-sheet-reset')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('color-sheet-close')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // 5. Opsi media pada preset supportsVideo: true menampilkan Foto & Video.
        await tester.tap(find.byKey(const ValueKey<String>('kartu-tool-media')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const ValueKey<String>('kartu-pick-photo-option')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('kartu-pick-video-option')),
          findsOneWidget,
        );
        Navigator.of(
          tester.element(find.byKey(const ValueKey<String>('kartu-pick-photo-option'))),
        ).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // 6. Drag overlay & tombol Reset posisi.
        await tester.drag(
          find.byKey(const ValueKey<String>('kartu-canvas-gesture-layer')),
          const Offset(42, 28),
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('kartu-reset-pos-btn')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey<String>('kartu-reset-pos-btn')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('kartu-reset-pos-btn')),
          findsNothing,
        );

        // 7. Simpan & Bagikan.
        await tester.tap(find.byKey(const ValueKey<String>('kartu-save')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(exporter.saveCalls, 1);

        await tester.tap(find.byKey(const ValueKey<String>('kartu-share')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(exporter.shareCalls, 1);
      },
    );

    test('DeviceShareCardVideoExporter mengembalikan status aman tanpa plugin native', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const adapter = DeviceShareCardVideoExporter();
      final result = await adapter.exportVideoWithOverlay(
        ShareCardVideoExportRequest(
          sourceVideoPath: '/tmp/sample.mp4',
          overlayPngBytes: Uint8List.fromList(const <int>[1, 2, 3, 4]),
          outputWidth: 1080,
          outputHeight: 1920,
          mediaScale: 1.0,
          mediaOffsetNormalized: Offset.zero,
          outputFileName: 'out.mp4',
        ),
      );
      expect(
        result.status,
        anyOf(
          ShareCardVideoExportStatus.nativeCompositorRequired,
          ShareCardVideoExportStatus.failed,
        ),
      );
    });
  });
}
