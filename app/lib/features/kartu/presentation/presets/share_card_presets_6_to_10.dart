import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../domain/share_card_config.dart';
import '../widgets/share_card_brand_mark.dart';
import '../widgets/share_card_media_layer.dart';
import '../widgets/share_card_painters.dart';
import 'share_card_presets_1_to_5.dart';

/// Preset #6 (`ref_06`): Matte Print Poster.
/// Bingkai border matte solid bertepi tajam 0 derajat dengan pernyataan kustom
/// tebal rata penuh atas & bawah jendela foto tengah (tanpa sudut melengkung).
class MattePrintPreset extends StatelessWidget {
  const MattePrintPreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);
        final isLandscape = w / h > 1.15;

        final matteBg = p.accentColor;
        final ink = p.customization.textColor ?? readableInkOn(matteBg);
        final sideMargin = (u * 0.088).clamp(10.0, 34.0);
        final outerTop = (h * (isLandscape ? 0.065 : 0.115)).clamp(8.0, 48.0);
        final outerBottom = (h * (isLandscape ? 0.055 : 0.095)).clamp(8.0, 40.0);
        final barGap = (u * 0.020).clamp(3.0, 10.0);

        return ColoredBox(
          color: p.transparentBackdrop ? Colors.transparent : matteBg,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              sideMargin,
              outerTop,
              sideMargin,
              outerBottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Pernyataan atas rata lebar foto
                p.editableTapZone(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Text(
                      p.title.toUpperCase(),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.092).clamp(12.0, 36.0),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        height: 1.0,
                        color: ink,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: barGap),
                // Jendela foto sudut tajam 0 derajat penuh
                Expanded(
                  child: ClipRect(
                    child: ShareCardMediaLayer(
                      preset: p.preset,
                      mediaScale: p.customization.mediaScale,
                      mediaOffset: p.customization.mediaOffset,
                      photoBytes: p.photoBytes,
                      mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
                      transparentBackdrop: p.transparentBackdrop,
                      topScrimAlpha: 0.0,
                      midScrimAlpha: 0.0,
                      bottomScrimAlpha: 0.0,
                    ),
                  ),
                ),
                SizedBox(height: barGap),
                // Pernyataan bawah rata lebar foto
                p.editableTapZone(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Text(
                      p.subtitle.toUpperCase(),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.092).clamp(12.0, 36.0),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        height: 1.0,
                        color: ink,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: (u * 0.016).clamp(3.0, 8.0)),
                // Strip metrik tabular bersih sejajar bingkai foto
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        '${p.data.distanceLabel}  ·  ${p.data.gainLabel}  ·  ${p.data.timeLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: (u * 0.030).clamp(7.0, 11.5),
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: ink.withValues(alpha: 0.72),
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      p.data.dateLabel,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.028).clamp(7.0, 11.0),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                        color: ink.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Preset #7 (`ref_07`): Pure Bold Hero Number.
/// Kanvas lapang dengan satu angka hero raksasa (langkah nyata bila tersedia,
/// atau jarak km) + 3 kolom stat ringkas sejajar di bawahnya.
class HeroNumeralPreset extends StatelessWidget {
  const HeroNumeralPreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);
        final isLandscape = w / h > 1.15;
        final ink = p.textColor;
        final accent = p.accentColor;

        final hasSteps = p.data.stepsLabel != null;
        final heroNumber = hasSteps ? p.data.stepsLabel! : p.data.distanceKmDigits;
        final heroUnit = hasSteps ? '' : ' km';
        final subtitleLine = hasSteps
            ? 'Langkah  ·  ${p.data.dateText}'
            : '${p.title}  ·  ${p.data.dateText}';

        final thirdValue = p.data.caloriesLabel ?? p.data.timeLabel;
        final thirdLabel = p.data.caloriesLabel != null ? 'Kalori' : 'Durasi';

        final padH = (w * (isLandscape ? 0.075 : 0.11)).clamp(12.0, 42.0);
        final padBottom = (h * 0.08).clamp(10.0, 32.0);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ShareCardMediaLayer(
              preset: p.preset,
              mediaScale: p.customization.mediaScale,
              mediaOffset: p.customization.mediaOffset,
              photoBytes: p.photoBytes,
              videoController: p.videoController,
              mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
              transparentBackdrop: p.transparentBackdrop,
              topScrimAlpha: 0.08,
              midScrimAlpha: 0.16,
              bottomScrimAlpha: 0.64,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.fromLTRB(padH, padBottom, padH, padBottom),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isLandscape ? w * 0.68 : double.infinity,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (p.preset.brandingPolicy
                            .shouldShowBranding(p.accountTier)) ...<Widget>[
                          ShareCardBrandMark(
                            policy: p.preset.brandingPolicy,
                            accountTier: p.accountTier,
                            color: ink,
                            variant: ShareCardBrandVariant.pillMonogram,
                            scale: (u / 320).clamp(0.75, 1.15),
                            shadows: p.shadows,
                          ),
                          SizedBox(height: (u * 0.025).clamp(4.0, 12.0)),
                        ],
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: <Widget>[
                              Text(
                                heroNumber,
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (math.min(
                                    h * (isLandscape ? 0.24 : 0.16),
                                    w * 0.22,
                                  )).clamp(24.0, 82.0),
                                  fontWeight: FontWeight.w800,
                                  height: 0.94,
                                  letterSpacing: -2.0,
                                  color: ink,
                                  fontFeatures: kHiqeoTabularFigures,
                                  shadows: p.shadows,
                                ),
                              ),
                              if (heroUnit.isNotEmpty)
                                Text(
                                  heroUnit,
                                  style: TextStyle(
                                    fontFamily: 'PlusJakartaSans',
                                    fontSize: (u * 0.075).clamp(12.0, 28.0),
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                    shadows: p.shadows,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(height: (u * 0.015).clamp(2.0, 8.0)),
                        p.editableTapZone(
                          child: Text(
                            subtitleLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: (u * 0.042).clamp(9.0, 16.0),
                              fontWeight: FontWeight.w500,
                              color: ink.withValues(alpha: 0.90),
                              shadows: p.shadows,
                            ),
                          ),
                        ),
                        SizedBox(height: (u * 0.045).clamp(8.0, 20.0)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Expanded(
                              child: _HeroBottomCol(
                                value: p.data.distanceKmDigits,
                                unit: 'km',
                                label: 'Jarak',
                                ink: ink,
                                u: u,
                                shadows: p.shadows,
                              ),
                            ),
                            Expanded(
                              child: _HeroBottomCol(
                                value: p.data.gainLabel,
                                unit: '',
                                label: 'Elevasi',
                                ink: ink,
                                u: u,
                                shadows: p.shadows,
                              ),
                            ),
                            Expanded(
                              child: _HeroBottomCol(
                                value: thirdValue,
                                unit: '',
                                label: thirdLabel,
                                ink: ink,
                                u: u,
                                shadows: p.shadows,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeroBottomCol extends StatelessWidget {
  const _HeroBottomCol({
    required this.value,
    required this.unit,
    required this.label,
    required this.ink,
    required this.u,
    required this.shadows,
  });

  final String value;
  final String unit;
  final String label;
  final Color ink;
  final double u;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  value,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: (u * 0.068).clamp(11.0, 24.0),
                    fontWeight: FontWeight.w800,
                    color: ink,
                    fontFeatures: kHiqeoTabularFigures,
                    shadows: shadows,
                  ),
                ),
                if (unit.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 2),
                  Text(
                    unit,
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: (u * 0.038).clamp(8.0, 14.0),
                      fontWeight: FontWeight.w600,
                      color: ink.withValues(alpha: 0.90),
                      shadows: shadows,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (u * 0.032).clamp(7.5, 12.0),
              fontWeight: FontWeight.w500,
              color: ink.withValues(alpha: 0.78),
              shadows: shadows,
            ),
          ),
        ],
      ),
    );
  }
}

/// Preset #8 (`ref_08`): Course Table + Bottom Elevation Area.
/// Foto monokrom + tabel data garis hairline horizontal di atas + grafik area
/// elevasi penuh tepi bawah dengan penanda puncak segitiga.
class ElevationTablePreset extends StatelessWidget {
  const ElevationTablePreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);
        final isLandscape = w / h > 1.25;
        final ink = p.textColor;
        final accent = p.accentColor;
        final hairline = ink.withValues(alpha: 0.34);

        final tableRows = <(String, String)>[
          ('TOTAL JARAK', p.data.distanceLabel.toUpperCase()),
          ('TANJAKAN', p.data.gainLabel.toUpperCase()),
          ('ELEV. MIN', p.data.minElevationLabel.toUpperCase()),
          ('ELEV. MAKS', p.data.maxElevationShortLabel.toUpperCase()),
        ];

        final fontSize = (u * 0.031).clamp(7.5, 12.0);
        final tableWidget = Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // Baris tajuk tabel
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    'DATA\nRUTE',
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: fontSize * 0.92,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      height: 1.15,
                      color: ink.withValues(alpha: 0.88),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: p.editableTapZone(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            p.title.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: fontSize * 1.05,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: accent,
                            ),
                          ),
                          Text(
                            p.data.dateLabel,
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: fontSize * 0.88,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.6,
                              color: ink.withValues(alpha: 0.66),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < tableRows.length; i++) ...<Widget>[
              Container(height: 0.8, color: hairline),
              Padding(
                padding: EdgeInsets.symmetric(
                  vertical: (u * 0.014).clamp(2.5, 5.5),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      tableRows[i].$1,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: fontSize,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.7,
                        color: ink.withValues(alpha: 0.86),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tableRows[i].$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: fontSize,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: ink,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );

        final chartHeight = (h * (isLandscape ? 0.28 : 0.25)).clamp(42.0, 165.0);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ShareCardMediaLayer(
              preset: p.preset,
              mediaScale: p.customization.mediaScale,
              mediaOffset: p.customization.mediaOffset,
              photoBytes: p.photoBytes,
              mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
              monochrome: true,
              transparentBackdrop: p.transparentBackdrop,
              topScrimAlpha: 0.56,
              midScrimAlpha: 0.14,
              bottomScrimAlpha: 0.24,
            ),
            p.wrapOverlayTransform(
              size,
              Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Positioned(
                    top: (h * 0.05).clamp(8.0, 24.0),
                    left: isLandscape ? null : (w * 0.11).clamp(12.0, 42.0),
                    right: (w * (isLandscape ? 0.06 : 0.11)).clamp(12.0, 42.0),
                    width: isLandscape ? w * 0.48 : null,
                    child: tableWidget,
                  ),
                  if (p.preset.brandingPolicy
                      .shouldShowBranding(p.accountTier))
                    Positioned(
                      left: (w * 0.06).clamp(10.0, 24.0),
                      top: isLandscape ? (h * 0.05).clamp(8.0, 24.0) : null,
                      bottom: isLandscape ? null : chartHeight + 8,
                      child: ShareCardBrandMark(
                        policy: p.preset.brandingPolicy,
                        accountTier: p.accountTier,
                        color: ink.withValues(alpha: 0.84),
                        scale: (u / 340).clamp(0.66, 1.0),
                        shadows: p.shadows,
                      ),
                    ),
                  // Siluet profil elevasi penuh tepi bawah
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: chartHeight,
                    child: CustomPaint(
                      key: const ValueKey<String>('kartu-elevation-area'),
                      painter: ElevationAreaProfilePainter(
                        profile: p.data.profile,
                        accentColor: accent,
                        textColor: ink,
                        startAltLabel: p.data.minElevationLabel,
                        peakAltLabel: p.data.maxElevationShortLabel,
                        showMarkers: !p.previewThumbnail,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Preset #9 (`ref_09`): Horizontal Sliced Stat Bands.
/// Media latar terbelah garis horizontal penuh tepi-ke-tepi menjadi 4 pita
/// metrik (label kiri, angka tabular raksasa kanan) + emblem Hiqeo (`signatureAlways`).
class SlicedBandsPreset extends StatelessWidget {
  const SlicedBandsPreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);
        final ink = p.textColor;
        final lineColor = p.accentColor.withValues(alpha: 0.88);
        final padH = (w * 0.072).clamp(10.0, 28.0);
        final bandHeightApprox = h * 0.205;
        final compactBand = bandHeightApprox < 68;

        final bands = <(String, String, String?)>[
          (
            compactBand ? 'TOTAL JARAK' : 'TOTAL\nJARAK',
            '${p.data.distanceKmDigits} KM',
            p.data.stepsLabel != null ? '(${p.data.stepsLabel} langkah)' : null,
          ),
          (
            compactBand ? 'TANJAKAN' : 'TOTAL\nTANJAKAN',
            p.data.gainLabel.toUpperCase(),
            p.data.maxElevationM != null
                ? '(Maks ${p.data.maxElevationShortLabel})'
                : null,
          ),
          (
            compactBand ? 'DURASI' : 'WAKTU\nBERGERAK',
            p.data.timeLabel,
            null,
          ),
          (
            compactBand ? 'PACE RATA' : 'RATA-RATA\nPACE',
            p.data.cleanPaceLabel.toUpperCase(),
            p.data.caloriesLabel != null ? '(${p.data.caloriesLabel})' : null,
          ),
        ];

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ShareCardMediaLayer(
              preset: p.preset,
              mediaScale: p.customization.mediaScale,
              mediaOffset: p.customization.mediaOffset,
              photoBytes: p.photoBytes,
              videoController: p.videoController,
              mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
              transparentBackdrop: p.transparentBackdrop,
              topScrimAlpha: 0.24,
              midScrimAlpha: 0.16,
              bottomScrimAlpha: 0.28,
              lateralScrimAlpha: 0.42,
            ),
            p.wrapOverlayTransform(
              size,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Header pita atas: tagline kiri + emblem Hiqeo kanan (signatureAlways #2)
                  Expanded(
                    flex: 16,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: padH),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          Expanded(
                            child: p.editableTapZone(
                              child: Text(
                                '${p.title.toUpperCase()}\n${p.data.dateLabel}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.032).clamp(7.5, 12.5),
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.6,
                                  height: 1.25,
                                  color: ink.withValues(alpha: 0.92),
                                  shadows: p.shadows,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ShareCardBrandMark(
                            policy: p.preset.brandingPolicy,
                            accountTier: p.accountTier,
                            color: ink,
                            variant: ShareCardBrandVariant.emblem,
                            scale: (u / 310).clamp(0.70, 1.15),
                            shadows: p.shadows,
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (var i = 0; i < bands.length; i++) ...<Widget>[
                    if (i > 0)
                      Container(
                        height: 1.3,
                        color: lineColor,
                      ),
                    Expanded(
                      flex: 21,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: padH),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            Expanded(
                              flex: 42,
                              child: Text(
                                bands[i].$1,
                                maxLines: compactBand ? 1 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.034).clamp(8.0, 13.0),
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  height: 1.15,
                                  color: ink,
                                  shadows: p.shadows,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 58,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: <Widget>[
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerRight,
                                      child: Text(
                                        bands[i].$2,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontFamily: 'PlusJakartaSans',
                                          fontSize: math
                                              .min(
                                                bandHeightApprox * 0.48,
                                                w * 0.135,
                                              )
                                              .clamp(14.0, 52.0),
                                          fontWeight: FontWeight.w800,
                                          height: 0.96,
                                          letterSpacing: -1.0,
                                          color: ink,
                                          fontFeatures: kHiqeoTabularFigures,
                                          shadows: p.shadows,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!compactBand && bands[i].$3 != null)
                                    Text(
                                      bands[i].$3!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'PlusJakartaSans',
                                        fontSize: (u * 0.032).clamp(7.5, 12.5),
                                        fontWeight: FontWeight.w500,
                                        color: ink.withValues(alpha: 0.88),
                                        fontFeatures: kHiqeoTabularFigures,
                                        shadows: p.shadows,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Preset #10 (`ref_10`): Spiky Vertical Trend Graph.
/// Header periode bersih di atas + metrik melayang aman dari tabrakan + grafik
/// batang vertikal tipis & garis tren tajam di tepi bawah.
class SpikyTrendPreset extends StatelessWidget {
  const SpikyTrendPreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);
        final isLandscape = w / h > 1.15;
        final ink = p.textColor;
        final accent = p.accentColor;

        final stemCount = w < 220 ? 8 : (isLandscape ? 12 : 10);
        final buckets = p.data.elevationProfileBuckets(stemCount);
        final padH = (w * (isLandscape ? 0.08 : 0.12)).clamp(12.0, 44.0);
        final padTop = (h * (isLandscape ? 0.06 : 0.095)).clamp(8.0, 36.0);
        final padBottom = (h * 0.055).clamp(8.0, 24.0);
        final chartH = (h * (isLandscape ? 0.34 : 0.28)).clamp(56.0, 190.0);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ShareCardMediaLayer(
              preset: p.preset,
              mediaScale: p.customization.mediaScale,
              mediaOffset: p.customization.mediaOffset,
              photoBytes: p.photoBytes,
              mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
              transparentBackdrop: p.transparentBackdrop,
              topScrimAlpha: 0.34,
              midScrimAlpha: 0.14,
              bottomScrimAlpha: 0.72,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.fromLTRB(padH, padTop, padH, padBottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Header tengah: wordmark opsional (freeOnly) + judul periode
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        ShareCardBrandMark(
                          policy: p.preset.brandingPolicy,
                          accountTier: p.accountTier,
                          color: ink,
                          variant: ShareCardBrandVariant.wordmark,
                          scale: (u / 320).clamp(0.75, 1.15),
                          shadows: p.shadows,
                        ),
                        if (p.preset.brandingPolicy
                            .shouldShowBranding(p.accountTier))
                          SizedBox(height: (u * 0.012).clamp(2.0, 5.0)),
                        p.editableTapZone(
                          child: Text(
                            '${p.title.toUpperCase()}  ·  ${p.data.dateLabel}',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: (u * 0.032).clamp(8.0, 12.5),
                              fontWeight: FontWeight.w500,
                              letterSpacing: 1.5,
                              color: ink.withValues(alpha: 0.88),
                              shadows: p.shadows,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    // Zona metrik melayang tepat di atas puncak grafik
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _InlineMetricCallout(
                                value: p.data.gainLabel,
                                unit: 'elevasi',
                                ink: ink,
                                u: u,
                                shadows: p.shadows,
                              ),
                              SizedBox(height: (u * 0.010).clamp(2.0, 5.0)),
                              _InlineMetricCallout(
                                value: p.data.cleanPaceLabel,
                                unit: 'pace',
                                ink: ink,
                                u: u,
                                shadows: p.shadows,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _InlineMetricCallout(
                          value: p.data.distanceKmDigits,
                          unit: 'kilometer',
                          ink: ink,
                          u: u,
                          alignEnd: true,
                          emphasized: true,
                          shadows: p.shadows,
                        ),
                      ],
                    ),
                    SizedBox(height: (u * 0.020).clamp(4.0, 10.0)),
                    SizedBox(
                      height: chartH,
                      child: CustomPaint(
                        key: const ValueKey<String>('kartu-spiky-trend'),
                        painter: SpikyTrendGraphPainter(
                          buckets: buckets,
                          accentColor: accent,
                          textColor: ink,
                          activeCapLabel: p.data.timeLabel,
                          compactHorizontalTicks: isLandscape || chartH < 88,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _InlineMetricCallout extends StatelessWidget {
  const _InlineMetricCallout({
    required this.value,
    required this.unit,
    required this.ink,
    required this.u,
    required this.shadows,
    this.alignEnd = false,
    this.emphasized = false,
  });

  final String value;
  final String unit;
  final Color ink;
  final double u;
  final List<Shadow> shadows;
  final bool alignEnd;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (u * (emphasized ? 0.072 : 0.056)).clamp(10.0, 24.0),
              fontWeight: FontWeight.w800,
              color: ink,
              fontFeatures: kHiqeoTabularFigures,
              shadows: shadows,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            unit,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (u * 0.032).clamp(7.5, 12.0),
              fontWeight: FontWeight.w500,
              color: ink.withValues(alpha: 0.82),
              shadows: shadows,
            ),
          ),
        ],
      ),
    );
  }
}

