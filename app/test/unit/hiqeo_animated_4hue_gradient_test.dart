import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/ui/prism/dot_matrix_text.dart';
import 'package:nama_app/core/ui/prism/hiqeo_prism_theme.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/kartu/presentation/kartu_card.dart';

double _channelLum(int v) {
  final c = v / 255.0;
  return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _relativeLuminance(Color c) {
  final r = (c.r * 255.0).round();
  final g = (c.g * 255.0).round();
  final b = (c.b * 255.0).round();
  return 0.2126 * _channelLum(r) + 0.7152 * _channelLum(g) + 0.0722 * _channelLum(b);
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

/// Meniru kalibrasi proteksi kontras di `shaders/hiqeo_mesh.frag` & fallback painter.
Color _effectiveCardSurfaceTone(Color raw, {required bool isDarkMode}) {
  if (isDarkMode) {
    final lum = _relativeLuminance(raw);
    if (lum >= 0.46) return raw;
    final t = ((0.46 - lum) / (0.46 - 0.12)).clamp(0.0, 1.0) * 0.40;
    return Color.lerp(raw, const Color(0xFFF5FAFF), t)!;
  }
  return Color.lerp(raw, const Color(0xFF050812), 0.22)!;
}

class _CountingCanvas implements Canvas {
  int drawnDotCount = 0;

  @override
  void drawRRect(RRect rrect, Paint paint) {
    drawnDotCount++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('Animated 4-Hue Organic Mesh Cards, Inversion & DotMatrixText', () {
    test(
      'seluruh 40 HiqeoMeshPaletteId unik, punya 4 hue cerah (Dark Mode) & 4 hue permata gelap (Light Mode), dan lolos WCAG AA >= 4.5:1',
      () {
        final seenDarkTuples = <String, HiqeoMeshPaletteId>{};
        final seenLightTuples = <String, HiqeoMeshPaletteId>{};

        for (final id in HiqeoMeshPaletteId.values) {
          final pair = HiqeoMeshPaletteSpec.of(id);
          final darkSpec = pair.resolve(Brightness.dark);
          final lightSpec = pair.resolve(Brightness.light);

          expect(darkSpec.colors, hasLength(4), reason: '${id.name} dark != 4');
          expect(lightSpec.colors, hasLength(4), reason: '${id.name} light != 4');
          expect(
            darkSpec.colors.toSet(),
            hasLength(4),
            reason: '${id.name} dark memiliki warna duplikat',
          );
          expect(
            lightSpec.colors.toSet(),
            hasLength(4),
            reason: '${id.name} light memiliki warna duplikat',
          );

          final darkTupleKey =
              darkSpec.colors.map((c) => c.toARGB32()).join(',');
          final lightTupleKey =
              lightSpec.colors.map((c) => c.toARGB32()).join(',');
          expect(
            seenDarkTuples.containsKey(darkTupleKey),
            isFalse,
            reason: '${id.name} duplikat Dark Mode dengan '
                '${seenDarkTuples[darkTupleKey]?.name}',
          );
          expect(
            seenLightTuples.containsKey(lightTupleKey),
            isFalse,
            reason: '${id.name} duplikat Light Mode dengan '
                '${seenLightTuples[lightTupleKey]?.name}',
          );
          seenDarkTuples[darkTupleKey] = id;
          seenLightTuples[lightTupleKey] = id;

          // Samakan Light Mode (Alpine Frost) dengan palette & ink Obsidian.
          expect(darkSpec.isBrightSurface, isTrue);
          expect(darkSpec.foregroundColor, const Color(0xFF0B1020));
          expect(darkSpec.secondaryForegroundColor, const Color(0xFF1E293B));

          expect(lightSpec.isBrightSurface, isTrue);
          expect(lightSpec.colors, darkSpec.colors);
          expect(lightSpec.glowColor, darkSpec.glowColor);
          expect(lightSpec.secondaryGlowColor, darkSpec.secondaryGlowColor);
          expect(lightSpec.foregroundColor, const Color(0xFF0B1020));
          expect(lightSpec.secondaryForegroundColor, const Color(0xFF1E293B));

          for (final hue in darkSpec.colors) {
            final lifted = _effectiveCardSurfaceTone(hue, isDarkMode: true);
            expect(
              _contrastRatio(lifted, darkSpec.foregroundColor),
              greaterThanOrEqualTo(4.5),
              reason: '${id.name} dark primary gagal AA pada $hue',
            );
            expect(
              _contrastRatio(lifted, darkSpec.secondaryForegroundColor),
              greaterThanOrEqualTo(4.5),
              reason: '${id.name} dark secondary gagal AA pada $hue',
            );
          }

          for (final hue in lightSpec.colors) {
            final liftedLight = _effectiveCardSurfaceTone(hue, isDarkMode: true);
            expect(
              _contrastRatio(liftedLight, lightSpec.foregroundColor),
              greaterThanOrEqualTo(4.5),
              reason: '${id.name} light primary gagal AA pada $hue',
            );
            expect(
              _contrastRatio(liftedLight, lightSpec.secondaryForegroundColor),
              greaterThanOrEqualTo(4.5),
              reason: '${id.name} light secondary gagal AA pada $hue',
            );
          }
        }
      },
    );

    test(
      'audit statis lib/features/: setiap HiqeoMeshPaletteId hanya dipakai 1 kali (0 duplikat) & 0 inactiveDotColor',
      () {
        final featuresDir = Directory('lib/features');
        expect(featuresDir.existsSync(), isTrue);

        final usageLocations = <String, List<String>>{};
        final inactiveDotUsages = <String>[];
        final paletteRegex = RegExp(r'HiqeoMeshPaletteId\s*\.\s*([a-zA-Z0-9_]+)');

        for (final entity in featuresDir.listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final source = entity.readAsStringSync();
          if (source.contains('inactiveDotColor')) {
            inactiveDotUsages.add(entity.path);
          }
          for (final match in paletteRegex.allMatches(source)) {
            final idName = match.group(1)!;
            usageLocations
                .putIfAbsent(idName, () => <String>[])
                .add('${entity.path}:${match.start}');
          }
        }

        expect(
          inactiveDotUsages,
          isEmpty,
          reason: 'Masih ada inactiveDotColor di fitur: $inactiveDotUsages',
        );

        final duplicates = usageLocations.entries
            .where((e) => e.value.length > 1)
            .map((e) => '${e.key} -> ${e.value}')
            .toList();
        expect(
          duplicates,
          isEmpty,
          reason: 'Ditemukan palette duplikat antar kartu: $duplicates',
        );
        expect(usageLocations.keys.length, HiqeoMeshPaletteId.values.length);
      },
    );

    test('DotMatrixText tidak menggambar dot kosong / inactive (0 ghost dots)', () {
      int activeBitsOf(String text) {
        var total = 0;
        for (var i = 0; i < text.length; i++) {
          final rows = DotMatrixPainter.glyphs[text[i]] ??
              DotMatrixPainter.glyphs[' ']!;
          for (final mask in rows) {
            for (var col = 0; col < 5; col++) {
              if ((mask & (1 << (4 - col))) != 0) total++;
            }
          }
        }
        return total;
      }

      // Glif '0' memiliki tepat 19 bit aktif ('1') dari 35 sel (16 bit kosong '0').
      final zeroBits = activeBitsOf('0');
      expect(zeroBits, 19);

      final defaultCanvas = _CountingCanvas();
      DotMatrixPainter.paintGlyphs(
        defaultCanvas,
        text: '0',
        color: const Color(0xFF0B1020),
        dotSize: 3.0,
        dotGap: 1.0,
        letterSpacing: 2.0,
      );
      expect(defaultCanvas.drawnDotCount, zeroBits);

      // Meski inactiveDotColor diisi secara historis, default showInactiveDots=false tetap menggambar 0 ghost dots.
      final ignoredColorCanvas = _CountingCanvas();
      DotMatrixPainter.paintGlyphs(
        ignoredColorCanvas,
        text: '0',
        color: const Color(0xFFF8FAFC),
        inactiveDotColor: const Color(0x28F8FAFC),
        dotSize: 3.0,
        dotGap: 1.0,
        letterSpacing: 2.0,
      );
      expect(ignoredColorCanvas.drawnDotCount, zeroBits);

      // String '12:34' hanya menggambar piksel aktif dari seluruh 175 sel.
      final multiGlyphCanvas = _CountingCanvas();
      DotMatrixPainter.paintGlyphs(
        multiGlyphCanvas,
        text: '12:34',
        color: const Color(0xFF0B1020),
        dotSize: 2.5,
        dotGap: 0.9,
        letterSpacing: 2.0,
      );
      expect(multiGlyphCanvas.drawnDotCount, activeBitsOf('12:34'));
    });

    testWidgets(
      'HiqeoGradientCard & HiqeoAnimatedGradientCard membalik ink Dark/Light, memakai RepaintBoundary, 0 BackdropFilter, dan menghormati disableAnimations',
      (tester) async {
        // 1. Dark Mode -> card cerah dengan tinta utama #0B1020.
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  HiqeoGradientCard(
                    palette: HiqeoMeshPaletteId.sunburstSummit,
                    child: Builder(
                      builder: (ctx) => Text(
                        'Elevasi Maks',
                        style: TextStyle(
                          color: HiqeoGradientCard.foregroundFor(ctx),
                        ),
                      ),
                    ),
                  ),
                  HiqeoAnimatedGradientCard(
                    palette: HiqeoMeshPaletteId.alpineSky,
                    child: Builder(
                      builder: (ctx) => Text(
                        'Cuaca Rute',
                        style: TextStyle(
                          color: HiqeoGradientCard.secondaryForegroundFor(ctx),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(find.byType(HiqeoAnimatedGradient), findsAtLeastNWidgets(1));
        expect(find.byType(RepaintBoundary), findsAtLeastNWidgets(2));
        expect(find.byType(BackdropFilter), findsNothing);
        expect(
          tester.widget<Text>(find.text('Elevasi Maks')).style?.color,
          const Color(0xFF0B1020),
        );
        expect(
          tester.widget<Text>(find.text('Cuaca Rute')).style?.color,
          const Color(0xFF1E293B),
        );

        // 2. Light Mode -> samakan surface & ink dengan Obsidian (#0B1020 / #1E293B).
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  HiqeoGradientCard(
                    palette: HiqeoMeshPaletteId.sunburstSummit,
                    child: Builder(
                      builder: (ctx) => Text(
                        'Elevasi Maks',
                        style: TextStyle(
                          color: HiqeoGradientCard.foregroundFor(ctx),
                        ),
                      ),
                    ),
                  ),
                  HiqeoAnimatedGradientCard(
                    palette: HiqeoMeshPaletteId.alpineSky,
                    child: Builder(
                      builder: (ctx) => Text(
                        'Cuaca Rute',
                        style: TextStyle(
                          color: HiqeoGradientCard.secondaryForegroundFor(ctx),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          tester.widget<Text>(find.text('Elevasi Maks')).style?.color,
          const Color(0xFF0B1020),
        );
        expect(
          tester.widget<Text>(find.text('Cuaca Rute')).style?.color,
          const Color(0xFF1E293B),
        );

        // 3. KartuCard dengan Reduce Motion (disableAnimations: true).
        final data = KartuData(
          sessionId: 'sess-1',
          startedAtUtc: DateTime.utc(2026, 12, 1),
          distanceM: 7400,
          movingSeconds: 9200,
          elevationGainM: 1450,
          maxElevationM: 3145,
          mountainName: 'Gunung Merbabu',
          profile: const <KartuProfilePoint>[
            KartuProfilePoint(0.0, 1700),
            KartuProfilePoint(1.0, 3145),
          ],
          peakFraction: 1.0,
          route: const <Offset>[Offset(0.1, 0.8), Offset(0.9, 0.2)],
        );

        for (final preset in const <KartuPreset>[
          KartuPreset.editorialStem,
          KartuPreset.modularDeck,
          KartuPreset.elevationTable,
          KartuPreset.cockpitHud,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: hiqeoDarkTheme,
              home: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: Scaffold(
                  body: SizedBox(
                    width: 320,
                    height: 400,
                    child: KartuCard(
                      data: data,
                      preset: preset,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);
        }
      },
    );

    testWidgets(
      'HiqeoMeshGradientBackground & HiqeoHeroCard memakai RepaintBoundary statis, preset prismCobalt, 0 BackdropFilter di Dark/Light',
      (tester) async {
        const defaultPalette = HiqeoMeshPalette.prismCobalt();
        expect(defaultPalette.topHighlight, const Color(0xFFF7F9FF));
        expect(defaultPalette.bottomLeft, const Color(0xFF4658FF));
        expect(defaultPalette.midLeft, const Color(0xFFC596FF));
        expect(defaultPalette.centerRight, const Color(0xFF7BB3FF));

        final ordered = HiqeoMeshPalette.orderFourHues(const <Color>[
          Color(0xFF4658FF),
          Color(0xFFF7F9FF),
          Color(0xFF7BB3FF),
          Color(0xFFC596FF),
        ]);
        expect(ordered.first, const Color(0xFFF7F9FF));
        expect(ordered[2], const Color(0xFF4658FF));

        for (final id in HiqeoMeshPaletteId.values) {
          final mapped = HiqeoMeshPalette.fromId(id);
          expect(mapped.colors, hasLength(4));
        }

        expect(
          const HiqeoGradientCard(
            palette: HiqeoMeshPaletteId.irisSilk,
            child: SizedBox(),
          ).animate,
          isFalse,
        );

        for (final theme in <ThemeData>[hiqeoDarkTheme, hiqeoLightTheme]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: HiqeoHeroCard(
                  child: Builder(
                    builder: (ctx) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          'Gunung Merbabu',
                          style: TextStyle(
                            color: HiqeoGradientCard.foregroundFor(ctx),
                          ),
                        ),
                        const DotMatrixText('3145'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byType(HiqeoMeshGradientBackground), findsOneWidget);
          expect(find.byType(RepaintBoundary), findsAtLeastNWidgets(1));
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            tester.widget<Text>(find.text('Gunung Merbabu')).style?.color,
            const Color(0xFF0B1020),
          );
        }
      },
    );
  });
}
