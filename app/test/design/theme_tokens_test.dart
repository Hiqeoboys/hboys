import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/tokens.dart';
import 'package:nama_app/design/typography.dart';

import '../support/contrast.dart';

void main() {
  const light = HiqeoColors.light;
  const dark = HiqeoColors.dark;

  group('kontras token memenuhi 4,5:1 untuk teks', () {
    test('mode terang', () {
      expect(contrastRatio(light.textPrimary, light.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(light.textSecondary, light.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(light.textSecondary, light.surface), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(light.warningText, light.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(light.warningText, light.surface), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(light.successText, light.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(light.successText, light.surface), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(light.onPrimary, light.primary), greaterThanOrEqualTo(4.5));
    });

    test('mode gelap', () {
      expect(contrastRatio(dark.textPrimary, dark.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.textSecondary, dark.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.textSecondary, dark.surface), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.warningText, dark.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.warningText, dark.surface), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.successText, dark.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.successText, dark.surface), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(dark.onPrimary, dark.primary), greaterThanOrEqualTo(4.5));
    });
  });

  test('warna rancangan tidak berubah', () {
    expect(light.background, const Color(0xFFEEF2F7));
    expect(light.primary, const Color(0xFF182032));
    expect(light.secondary, const Color(0xFFD6DFEB));
    expect(light.surface, const Color(0xFFFFFFFF));
    expect(light.warning, const Color(0xFFB82934));
    expect(light.successText, const Color(0xFF166534));
    expect(dark.background, const Color(0xFF080B12));
    expect(dark.primary, const Color(0xFFF4F1EA));
    expect(dark.secondary, const Color(0xFF252D3F));
    expect(dark.textSecondary, const Color(0xFF9BA6B8));
    expect(dark.warning, const Color(0xFFE0705C));
    expect(dark.warningText, const Color(0xFFF7A191));
    expect(dark.successText, const Color(0xFF86EFAC));
  });

  test('tema membawa extension dan bobot tipografi rancangan', () {
    final theme = hiqeoLightTheme;
    expect(theme.extension<HiqeoColors>(), light);
    expect(HiqeoTypography.textTheme.displayLarge?.fontWeight, FontWeight.w800);
    expect(HiqeoTypography.textTheme.labelLarge?.fontWeight, FontWeight.w700);
    expect(hiqeoDarkTheme.brightness, Brightness.dark);
    expect(hiqeoDarkTheme.scaffoldBackgroundColor, const Color(0xFF080B12));
  });

  testWidgets('teks memakai Plus Jakarta Sans dari tema', (tester) async {
    late String? family;
    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoLightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              family = DefaultTextStyle.of(context).style.fontFamily;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(family, HiqeoTypography.family);
  });

  testWidgets('HiqeoColors.of membaca token dari tema aktif', (tester) async {
    late HiqeoColors resolved;
    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoDarkTheme,
        home: Builder(
          builder: (context) {
            resolved = HiqeoColors.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(resolved, dark);
    expect(resolved.brightness, Brightness.dark);
  });
}
