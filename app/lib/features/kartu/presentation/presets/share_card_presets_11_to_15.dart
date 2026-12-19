import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../domain/share_card_config.dart';
import '../widgets/share_card_brand_mark.dart';
import '../widgets/share_card_media_layer.dart';
import '../widgets/share_card_painters_stage2.dart';
import 'share_card_presets_1_to_5.dart';

/// Preset #11 (`ref_11`): Peak Window Matte.
/// Media penuh di belakang + blok matte solid tajam (0 derajat) di tengah
/// dengan jendela potongan siluet puncak transparan (`PathOperation.difference`)
/// + tajuk atas & catatan bawah bebas diedit + 1 baris metrik ringkas.
class PeakWindowPreset extends StatelessWidget {
  const PeakWindowPreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);
        final aspect = w / h;
        final isLandscape = aspect > 1.15;
        final isSquare = aspect >= 0.88 && aspect <= 1.15;

        final matteFill = p.accentColor;
        final ink = p.customization.textColor ?? readableInkOn(matteFill);
        final buckets = p.data.elevationProfileBuckets(10);

        final boxW = (w * (isLandscape ? 0.74 : 0.78)).clamp(110.0, w - 16.0);
        final boxH = (h * (isLandscape ? 0.78 : (isSquare ? 0.72 : 0.56)))
            .clamp(110.0, h - 16.0);
        final padH = (boxW * 0.075).clamp(8.0, 22.0);
        final topBandH = (boxH * 0.19).clamp(22.0, 48.0);
        final bottomBandH = (boxH * 0.28).clamp(36.0, 72.0);
        final apertureRect = Rect.fromLTRB(
          padH,
          topBandH,
          math.max(padH + 12, boxW - padH),
          math.max(topBandH + 16, boxH - bottomBandH),
        );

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
              midScrimAlpha: 0.04,
              bottomScrimAlpha: 0.12,
            ),
            p.wrapOverlayTransform(
              size,
              Center(
                child: SizedBox(
                  width: boxW,
                  height: boxH,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      // Blok matte solid tajam 0 derajat dengan lubang siluet kontur transparan.
                      ClipPath(
                        key: const ValueKey<String>('kartu-peak-window-cutout'),
                        clipper: PeakWindowCutoutClipper(
                          apertureRect: apertureRect,
                          buckets: buckets,
                        ),
                        child: ColoredBox(color: matteFill),
                      ),
                      // Tajuk atas & catatan bawah + 1 baris metrik ringkas.
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: padH,
                          vertical: (boxH * 0.04).clamp(4.0, 12.0),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            SizedBox(
                              height: math.max(14.0, topBandH - (boxH * 0.05)),
                              child: Align(
                                alignment: Alignment.center,
                                child: p.editableTapZone(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      p.title.toUpperCase(),
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontFamily: 'PlusJakartaSans',
                                        fontSize: (u * 0.052).clamp(9.0, 20.0),
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                        color: ink,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const Spacer(),
                            SizedBox(
                              height: math.max(24.0, bottomBandH - (boxH * 0.06)),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.bottomCenter,
                                child: SizedBox(
                                  width: math.max(80.0, boxW - padH * 2),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      p.editableTapZone(
                                        child: Text(
                                          p.subtitle.toUpperCase(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontFamily: 'PlusJakartaSans',
                                            fontSize:
                                                (u * 0.036).clamp(7.5, 13.5),
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.7,
                                            color: ink,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        height: (boxH * 0.015).clamp(2.0, 5.0),
                                      ),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: <Widget>[
                                          Flexible(
                                            child: Text(
                                              '${p.data.distanceLabel}  ·  ${p.data.gainLabel}  ·  ${p.data.timeLabel}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: 'PlusJakartaSans',
                                                fontSize: (u * 0.028)
                                                    .clamp(6.5, 11.0),
                                                fontWeight: FontWeight.w700,
                                                color:
                                                    ink.withValues(alpha: 0.74),
                                                fontFeatures:
                                                    kHiqeoTabularFigures,
                                              ),
                                            ),
                                          ),
                                          if (p.preset.brandingPolicy
                                              .shouldShowBranding(
                                            p.accountTier,
                                          ))
                                            Padding(
                                              padding:
                                                  const EdgeInsets.only(left: 6),
                                              child: ShareCardBrandMark(
                                                policy: p.preset.brandingPolicy,
                                                accountTier: p.accountTier,
                                                color:
                                                    ink.withValues(alpha: 0.85),
                                                variant: ShareCardBrandVariant
                                                    .wordmark,
                                                scale:
                                                    (u / 380).clamp(0.55, 0.85),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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

/// Preset #12 (`ref_12`): Smoked Telemetry Panel.
/// Panel gelap semi-transparan bersudut tajam (0 derajat) melayang di atas
/// media: judul kustom, jarak + grafik elevasi, pace + kurva pace, durasi +
/// deretan blok split km tajam di bawah.
class SmokedPanelPreset extends StatelessWidget {
  const SmokedPanelPreset({super.key, required this.p});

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
        final mutedInk = ink.withValues(alpha: 0.72);
        final accent = p.accentColor;
        final buckets = p.data.elevationProfileBuckets(14);
        final splitCount = 6;
        final splitBuckets = p.data.elevationProfileBuckets(splitCount);
        var bestSplitIdx = 0;
        for (var i = 1; i < splitBuckets.length; i++) {
          if (splitBuckets[i] > splitBuckets[bestSplitIdx]) bestSplitIdx = i;
        }

        final headerBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.zero,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.24),
                        width: 0.9,
                      ),
                    ),
                    child: Text(
                      p.data.dateLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.025).clamp(6.5, 10.0),
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                ShareCardBrandMark(
                  policy: p.preset.brandingPolicy,
                  accountTier: p.accountTier,
                  color: ink.withValues(alpha: 0.90),
                  scale: (u / 350).clamp(0.55, 0.95),
                ),
              ],
            ),
            SizedBox(height: (u * 0.020).clamp(3.0, 8.0)),
            p.editableTapZone(
              child: Text(
                p.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: (u * 0.056).clamp(11.0, 22.0),
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ),
            if (p.subtitle.isNotEmpty)
              p.editableTapZone(
                child: Text(
                  p.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: (u * 0.028).clamp(7.0, 11.5),
                    fontWeight: FontWeight.w500,
                    color: mutedInk,
                  ),
                ),
              ),
          ],
        );

        final distChartSection = _SmokedChartBand(
          label: 'Jarak',
          value: p.data.distanceLabel,
          rightMeta: 'Tanjakan: ${p.data.gainLabel}',
          ink: ink,
          mutedInk: mutedInk,
          u: u,
          chart: CustomPaint(
            painter: SmokedElevationAreaPainter(
              buckets: buckets,
              strokeColor: ink,
              fillColor: accent,
            ),
          ),
        );

        final paceChartSection = _SmokedChartBand(
          label: 'Pace rata',
          value: p.data.cleanPaceLabel,
          rightMeta: 'Elev. Maks: ${p.data.maxElevationShortLabel}',
          ink: ink,
          mutedInk: mutedInk,
          u: u,
          chart: CustomPaint(
            painter: SmokedPaceLinePainter(
              buckets: buckets,
              strokeColor: accent,
            ),
          ),
        );

        final splitBarsSection = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  'Durasi',
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: (u * 0.027).clamp(7.0, 11.0),
                    fontWeight: FontWeight.w500,
                    color: mutedInk,
                  ),
                ),
                Text(
                  p.data.timeLabel,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: (u * 0.044).clamp(10.0, 18.0),
                    fontWeight: FontWeight.w800,
                    color: ink,
                    fontFeatures: kHiqeoTabularFigures,
                  ),
                ),
              ],
            ),
            SizedBox(height: (u * 0.015).clamp(2.0, 6.0)),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  for (var i = 0; i < splitCount; i++) ...<Widget>[
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor:
                                    splitBuckets[i].clamp(0.24, 1.0),
                                widthFactor: 1.0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.zero,
                                    color: i == bestSplitIdx
                                        ? accent
                                        : ink.withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'S${i + 1}',
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: (u * 0.023).clamp(6.0, 9.5),
                              fontWeight: FontWeight.w600,
                              color: mutedInk,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (i < splitCount - 1) const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
          ],
        );

        final panelPad = (u * 0.045).clamp(8.0, 18.0);
        final marginH = (w * (isLandscape ? 0.05 : 0.075)).clamp(8.0, 26.0);
        final marginV = (h * (isLandscape ? 0.075 : 0.09)).clamp(8.0, 32.0);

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
              topScrimAlpha: 0.16,
              midScrimAlpha: 0.16,
              bottomScrimAlpha: 0.24,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: marginH,
                  vertical: marginV,
                ),
                child: Container(
                  key: const ValueKey<String>('kartu-smoked-panel'),
                  padding: EdgeInsets.all(panelPad),
                  decoration: BoxDecoration(
                    color: const Color(0xA60B0D10),
                    borderRadius: BorderRadius.zero,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.24),
                      width: 1.0,
                    ),
                  ),
                  child: isLandscape
                      ? Row(
                          children: <Widget>[
                            Expanded(
                              flex: 46,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  headerBlock,
                                  const SizedBox(height: 8),
                                  Expanded(child: splitBarsSection),
                                ],
                              ),
                            ),
                            Container(
                              width: 1,
                              margin: const EdgeInsets.symmetric(horizontal: 10),
                              color: Colors.white.withValues(alpha: 0.18),
                            ),
                            Expanded(
                              flex: 54,
                              child: Column(
                                children: <Widget>[
                                  Expanded(child: distChartSection),
                                  const SizedBox(height: 8),
                                  Expanded(child: paceChartSection),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            headerBlock,
                            SizedBox(height: (h * 0.020).clamp(4.0, 12.0)),
                            Expanded(flex: 32, child: distChartSection),
                            SizedBox(height: (h * 0.016).clamp(4.0, 10.0)),
                            Expanded(flex: 30, child: paceChartSection),
                            SizedBox(height: (h * 0.016).clamp(4.0, 10.0)),
                            Expanded(flex: 32, child: splitBarsSection),
                          ],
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

class _SmokedChartBand extends StatelessWidget {
  const _SmokedChartBand({
    required this.label,
    required this.value,
    required this.rightMeta,
    required this.ink,
    required this.mutedInk,
    required this.u,
    required this.chart,
  });

  final String label;
  final String value;
  final String rightMeta;
  final Color ink;
  final Color mutedInk;
  final double u;
  final Widget chart;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: (u * 0.026).clamp(6.5, 10.5),
                      color: mutedInk,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.056).clamp(10.5, 22.0),
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        color: ink,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                rightMeta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: (u * 0.026).clamp(6.5, 10.5),
                  fontWeight: FontWeight.w600,
                  color: mutedInk,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(child: SizedBox.expand(child: chart)),
      ],
    );
  }
}

/// Preset #13 (`ref_13`): Pace-Gradient Route & Dual Wave.
/// Komposisi terbagi gelap tanpa peta jalan: jalur vektor rute gradasi kecepatan
/// + kotak milestone km tajam (0 derajat), strip telemetri hitam pekat di tengah,
/// dan grafik ganda (area elevasi scanline + gelombang pace + grid putus-putus).
class PaceDualWavePreset extends StatelessWidget {
  const PaceDualWavePreset({super.key, required this.p});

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
        final buckets = p.data.elevationProfileBuckets(16);

        final fourthStat = p.data.caloriesLabel ?? p.data.maxElevationShortLabel;
        final fourthIcon = p.data.caloriesLabel != null
            ? LucideIcons.flame
            : LucideIcons.mountain;

        final routePanel = Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (p.photoBytes != null && !p.transparentBackdrop)
              ShareCardMediaLayer(
                preset: p.preset,
                mediaScale: p.customization.mediaScale,
                mediaOffset: p.customization.mediaOffset,
                photoBytes: p.photoBytes,
                mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
                monochrome: true,
                topScrimAlpha: 0.60,
                midScrimAlpha: 0.56,
                bottomScrimAlpha: 0.64,
              )
            else if (!p.transparentBackdrop)
              const ColoredBox(color: Color(0xFF111419)),
            Positioned.fill(
              child: CustomPaint(
                key: const ValueKey<String>('kartu-pace-gradient-route'),
                painter: PaceGradientRoutePainter(
                  route: p.data.route ?? const <Offset>[],
                  buckets: buckets,
                  accentColor: accent,
                  textColor: ink,
                  distanceLabel: p.data.distanceLabel,
                  timeLabel: p.data.timeLabel,
                  totalKm: p.data.distanceM / 1000.0,
                  showMilestones: !p.previewThumbnail,
                ),
              ),
            ),
            Positioned(
              top: (u * 0.032).clamp(6.0, 14.0),
              left: 10,
              right: 10,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Flexible(
                    child: p.editableTapZone(
                      child: Text(
                        '${p.title.toUpperCase()}  ·  ${p.data.dateLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: (u * 0.030).clamp(7.5, 11.5),
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: ink,
                          shadows: p.shadows,
                        ),
                      ),
                    ),
                  ),
                  ShareCardBrandMark(
                    policy: p.preset.brandingPolicy,
                    accountTier: p.accountTier,
                    color: ink.withValues(alpha: 0.86),
                    variant: ShareCardBrandVariant.wordmark,
                    scale: (u / 360).clamp(0.55, 0.85),
                  ),
                ],
              ),
            ),
          ],
        );

        final metrics = <(IconData, String)>[
          (LucideIcons.timer, p.data.timeLabel),
          (LucideIcons.gauge, p.data.cleanPaceLabel),
          (LucideIcons.trendingUp, p.data.gainLabel),
          (fourthIcon, fourthStat),
        ];

        final stripBar = Container(
          color: const Color(0xFF16181D),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: <Widget>[
              for (final item in metrics)
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        item.$1,
                        size: (u * 0.034).clamp(9.0, 14.0),
                        color: accent,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.$2,
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: (u * 0.036).clamp(8.5, 14.0),
                              fontWeight: FontWeight.w800,
                              color: ink,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );

        final wavePanel = Container(
          color: const Color(0xFF050608),
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
          child: SizedBox.expand(
            child: CustomPaint(
              key: const ValueKey<String>('kartu-dual-wave'),
              painter: DualScanlineWavePainter(
                buckets: buckets,
                accentColor: accent,
              ),
            ),
          ),
        );

        if (isLandscape) {
          return p.wrapOverlayTransform(
            size,
            Row(
              children: <Widget>[
                Expanded(flex: 55, child: routePanel),
                Container(width: 1, color: Colors.white.withValues(alpha: 0.16)),
                Expanded(
                  flex: 45,
                  child: Column(
                    children: <Widget>[
                      Expanded(
                        flex: 48,
                        child: Container(
                          color: const Color(0xFF14161B),
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            children: <Widget>[
                              Expanded(
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: _CompactGridCell(
                                        icon: metrics[0].$1,
                                        value: metrics[0].$2,
                                        ink: ink,
                                        accent: accent,
                                        u: u,
                                      ),
                                    ),
                                    Expanded(
                                      child: _CompactGridCell(
                                        icon: metrics[1].$1,
                                        value: metrics[1].$2,
                                        ink: ink,
                                        accent: accent,
                                        u: u,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: _CompactGridCell(
                                        icon: metrics[2].$1,
                                        value: metrics[2].$2,
                                        ink: ink,
                                        accent: accent,
                                        u: u,
                                      ),
                                    ),
                                    Expanded(
                                      child: _CompactGridCell(
                                        icon: metrics[3].$1,
                                        value: metrics[3].$2,
                                        ink: ink,
                                        accent: accent,
                                        u: u,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        height: 1,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      Expanded(flex: 52, child: wavePanel),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return p.wrapOverlayTransform(
          size,
          Column(
            children: <Widget>[
              Expanded(flex: 62, child: routePanel),
              Container(height: 1, color: Colors.white.withValues(alpha: 0.14)),
              stripBar,
              Container(height: 1, color: Colors.white.withValues(alpha: 0.12)),
              Expanded(flex: 28, child: wavePanel),
            ],
          ),
        );
      },
    );
  }
}

class _CompactGridCell extends StatelessWidget {
  const _CompactGridCell({
    required this.icon,
    required this.value,
    required this.ink,
    required this.accent,
    required this.u,
  });

  final IconData icon;
  final String value;
  final Color ink;
  final Color accent;
  final double u;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0C10),
        borderRadius: BorderRadius.zero,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: (u * 0.042).clamp(9.0, 14.0), color: accent),
          const SizedBox(width: 5),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: (u * 0.044).clamp(9.0, 15.0),
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Preset #14 (`ref_14`): Waypoint Journey Line.
/// Garis vektor rute bersih melintang di atas media penuh dengan titik node
/// tajam 0 derajat (Mulai, Tengah, Puncak, Selesai), garis datum horizontal,
/// dan label samping yang dapat diedit.
class WaypointLinePreset extends StatelessWidget {
  const WaypointLinePreset({super.key, required this.p});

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
        final lineColor = p.accentColor;

        final midKm = (p.data.distanceM / 2000.0).toStringAsFixed(1).replaceAll('.', ',');
        final waypoints = <({double fraction, String label})>[
          (fraction: 0.0, label: 'MULAI · 0,0 km'),
          (fraction: 0.42, label: '$midKm km · ${p.subtitle}'),
          (
            fraction: (p.data.peakFraction ?? 0.72).clamp(0.55, 0.88),
            label: 'PUNCAK · ${p.data.maxElevationShortLabel}',
          ),
          (fraction: 1.0, label: 'SELESAI · ${p.data.distanceLabel}'),
        ];

        final datumY = h * 0.18;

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
              topScrimAlpha: 0.34,
              midScrimAlpha: 0.12,
              bottomScrimAlpha: 0.46,
            ),
            p.wrapOverlayTransform(
              size,
              Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // Garis datum horizontal 1px penuh melintasi kanvas atas.
                  Positioned(
                    top: datumY,
                    left: 0,
                    right: 0,
                    child: Container(
                      height: 1.0,
                      color: lineColor.withValues(alpha: 0.54),
                    ),
                  ),
                  Positioned(
                    top: math.max(4.0, datumY - (u * 0.055).clamp(13.0, 22.0)),
                    left: (w * 0.06).clamp(8.0, 22.0),
                    right: (w * 0.06).clamp(8.0, 22.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Flexible(
                          child: p.editableTapZone(
                            child: Text(
                              p.title.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.032).clamp(7.5, 12.5),
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                                color: ink,
                                shadows: p.shadows,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          'MAKS ${p.data.maxElevationShortLabel.toUpperCase()}',
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            fontSize: (u * 0.028).clamp(7.0, 11.0),
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.0,
                            color: ink.withValues(alpha: 0.85),
                            fontFeatures: kHiqeoTabularFigures,
                            shadows: p.shadows,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: datumY + 4,
                    right: (w * 0.06).clamp(8.0, 22.0),
                    child: Text(
                      'MIN ${p.data.minElevationLabel.toUpperCase()}',
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.026).clamp(6.5, 10.5),
                        fontWeight: FontWeight.w500,
                        letterSpacing: 1.0,
                        color: ink.withValues(alpha: 0.72),
                        fontFeatures: kHiqeoTabularFigures,
                        shadows: p.shadows,
                      ),
                    ),
                  ),
                  // Jalur vektor & node waypoint tajam.
                  Positioned(
                    top: datumY + 12,
                    left: 0,
                    right: 0,
                    bottom: (h * 0.13).clamp(28.0, 52.0),
                    child: CustomPaint(
                      key: const ValueKey<String>('kartu-waypoint-line'),
                      painter: WaypointJourneyLinePainter(
                        route: p.data.route ?? const <Offset>[],
                        lineColor: lineColor,
                        textColor: ink,
                        waypoints: waypoints,
                        isLandscape: isLandscape,
                        showLabels: !p.previewThumbnail,
                      ),
                    ),
                  ),
                  // Strip ringkasan bawah bersudut tajam 0 derajat.
                  Positioned(
                    left: (w * 0.06).clamp(8.0, 22.0),
                    right: (w * 0.06).clamp(8.0, 22.0),
                    bottom: (h * 0.04).clamp(8.0, 18.0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x7A07090D),
                        borderRadius: BorderRadius.zero,
                        border: Border.all(
                          color: lineColor.withValues(alpha: 0.45),
                          width: 0.9,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${p.data.distanceLabel}  |  ${p.data.timeLabel}  |  ${p.data.gainLabel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.030).clamp(7.5, 12.0),
                                fontWeight: FontWeight.w700,
                                color: ink,
                                fontFeatures: kHiqeoTabularFigures,
                              ),
                            ),
                          ),
                          ShareCardBrandMark(
                            policy: p.preset.brandingPolicy,
                            accountTier: p.accountTier,
                            color: ink.withValues(alpha: 0.88),
                            variant: ShareCardBrandVariant.wordmark,
                            scale: (u / 370).clamp(0.55, 0.85),
                          ),
                        ],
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

/// Preset #15 (`ref_15`): Kinetic Dash Poster.
/// Poster grafis berpola garis pendek horizontal repetitif (warna dasar & pola
/// bisa dikustom) + tipografi judul outlined italic besar + 3 kolom metrik tebal.
class KineticDashPreset extends StatelessWidget {
  const KineticDashPreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);

        // textColor mengatur warna dasar poster, accentColor mengatur warna pola dash.
        final baseColor = p.textColor;
        final dashColor = p.accentColor;
        final foregroundInk = readableInkOn(baseColor);
        final padH = (w * 0.065).clamp(10.0, 26.0);
        final padV = (h * 0.055).clamp(8.0, 22.0);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (!p.transparentBackdrop) ColoredBox(color: baseColor),
            if (p.photoBytes != null && !p.transparentBackdrop)
              Opacity(
                opacity: 0.28,
                child: ShareCardMediaLayer(
                  preset: p.preset,
                  mediaScale: p.customization.mediaScale,
                  mediaOffset: p.customization.mediaOffset,
                  photoBytes: p.photoBytes,
                  mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
                  monochrome: true,
                  topScrimAlpha: 0.2,
                  midScrimAlpha: 0.2,
                  bottomScrimAlpha: 0.3,
                ),
              ),
            Positioned.fill(
              child: CustomPaint(
                key: const ValueKey<String>('kartu-kinetic-dash-grid'),
                painter: KineticDashGridPainter(
                  dashColor: dashColor,
                  route: p.data.route,
                  outlineColor: foregroundInk,
                ),
              ),
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Baris atas: brand opsional (freeOnly) kiri + stempel tanggal tajam kanan.
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        ShareCardBrandMark(
                          policy: p.preset.brandingPolicy,
                          accountTier: p.accountTier,
                          color: foregroundInk,
                          variant: ShareCardBrandVariant.wordmark,
                          scale: (u / 340).clamp(0.62, 1.0),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: baseColor.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.zero,
                              border: Border.all(
                                color: foregroundInk.withValues(alpha: 0.72),
                                width: 1.0,
                              ),
                            ),
                            child: Text(
                              '${p.data.dateLabel}  ·  ${p.data.gainLabel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.026).clamp(7.0, 10.5),
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.7,
                                color: foregroundInk,
                                fontFeatures: kHiqeoTabularFigures,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Judul hero outlined italic transparan tengah.
                    Expanded(
                      child: Center(
                        child: p.editableTapZone(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              p.title.toUpperCase(),
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.34).clamp(36.0, 136.0),
                                fontWeight: FontWeight.w800,
                                fontStyle: FontStyle.italic,
                                letterSpacing: -1.5,
                                foreground: Paint()
                                  ..style = PaintingStyle.stroke
                                  ..strokeWidth = (u * 0.009).clamp(1.6, 3.2)
                                  ..strokeJoin = StrokeJoin.miter
                                  ..color = foregroundInk,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Footer 3 kolom metrik solid tebal (Durasi, Jarak, Pace).
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: baseColor.withValues(alpha: 0.86),
                        borderRadius: BorderRadius.zero,
                        border: Border(
                          top: BorderSide(
                            color: foregroundInk.withValues(alpha: 0.55),
                            width: 1.0,
                          ),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: _KineticBottomMetric(
                              icon: LucideIcons.timer,
                              value: p.data.timeLabel,
                              ink: foregroundInk,
                              u: u,
                              align: MainAxisAlignment.start,
                            ),
                          ),
                          Expanded(
                            child: _KineticBottomMetric(
                              icon: null,
                              value: p.data.distanceLabel.toUpperCase(),
                              ink: foregroundInk,
                              u: u,
                              align: MainAxisAlignment.center,
                              emphasized: true,
                            ),
                          ),
                          Expanded(
                            child: _KineticBottomMetric(
                              icon: LucideIcons.gauge,
                              value: p.data.cleanPaceLabel,
                              ink: foregroundInk,
                              u: u,
                              align: MainAxisAlignment.end,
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
        );
      },
    );
  }
}

class _KineticBottomMetric extends StatelessWidget {
  const _KineticBottomMetric({
    required this.icon,
    required this.value,
    required this.ink,
    required this.u,
    required this.align,
    this.emphasized = false,
  });

  final IconData? icon;
  final String value;
  final Color ink;
  final double u;
  final MainAxisAlignment align;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: align,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: (u * 0.042).clamp(10.0, 16.0), color: ink),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: (u * (emphasized ? 0.068 : 0.052)).clamp(10.0, 24.0),
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: ink,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
