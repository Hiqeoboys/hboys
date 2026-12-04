import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
  group('Animated 4-Hue Prism Gradients & Global Cards', () {
    test('semua 14 HiqeoGradientPreset memakai tepat 4 hue unik & lolos WCAG AA (>= 4.5:1)', () {
      for (final preset in HiqeoGradientPreset.values) {
        final spec = HiqeoGradientSpec.of(preset);
        expect(
          spec.colors.length,
          4,
          reason: '${preset.name} harus memiliki 4 hue',
        );
        expect(
          spec.stops?.length,
          4,
          reason: '${preset.name} harus memiliki 4 stops',
        );
        expect(
          spec.colors.toSet().length,
          4,
          reason: '${preset.name} keempat hue harus berbeda satu sama lain',
        );
        for (final hue in spec.colors) {
          final ratio = _contrastRatio(hue, spec.foregroundColor);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: '${preset.name} stop $hue gagal kontras AA ($ratio)',
          );
        }
      }
    });

    testWidgets(
      'HiqeoGradientCard, HiqeoAnimatedGradientCard, dan KartuCard memakai RepaintBoundary, 0 BackdropFilter, dan menghormati disableAnimations',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: const Scaffold(
              body: Column(
                children: <Widget>[
                  HiqeoGradientCard(
                    preset: HiqeoGradientPreset.alpenglowDawn,
                    child: Text('Elevasi Maks'),
                  ),
                  HiqeoAnimatedGradientCard(
                    preset: HiqeoGradientPreset.sunny,
                    child: Text('Cuaca Rute'),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        expect(find.byType(HiqeoAnimatedGradient), findsAtLeastNWidgets(1));
        expect(find.byType(RepaintBoundary), findsAtLeastNWidgets(2));
        expect(find.byType(BackdropFilter), findsNothing);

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

        // Uji preset Kartu dengan animasi aktif lalu Mode Reduce Motion (disableAnimations: true).
        for (final preset in const <KartuPreset>[
          KartuPreset.alpenglowDot,
          KartuPreset.editorialPoster,
          KartuPreset.radialDial,
          KartuPreset.obsidianTopo,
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
  });
}
