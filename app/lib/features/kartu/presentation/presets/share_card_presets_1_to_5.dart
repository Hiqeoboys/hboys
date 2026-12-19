import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../domain/kartu_data.dart';
import '../../domain/share_card_config.dart';
import '../widgets/share_card_brand_mark.dart';
import '../widgets/share_card_media_layer.dart';
import '../widgets/share_card_painters.dart';

/// Input bersama yang dikirim engine [KartuCard] ke setiap renderer preset.
@immutable
class ShareCardRenderPayload {
  const ShareCardRenderPayload({
    required this.data,
    required this.preset,
    required this.customization,
    required this.accountTier,
    this.photoBytes,
    this.videoController,
    this.mediaNaturalAspectRatio,
    this.transparentBackdrop = false,
    this.previewThumbnail = false,
    this.onTapEditableText,
  });

  final KartuData data;
  final KartuPreset preset;
  final ShareCardCustomization customization;
  final ShareCardAccountTier accountTier;
  final Uint8List? photoBytes;
  final VideoPlayerController? videoController;
  final double? mediaNaturalAspectRatio;
  final bool transparentBackdrop;
  final bool previewThumbnail;
  final VoidCallback? onTapEditableText;

  String get title => customization.resolvedTitle(preset);
  String get subtitle => customization.resolvedSubtitle(preset);
  Color get textColor => customization.resolvedTextColor(preset);
  Color get accentColor => customization.resolvedAccentColor(preset);
  List<Shadow> get shadows => readableTextShadows(textColor);

  Widget wrapOverlayTransform(Size size, Widget child) {
    final dx = customization.overlayOffset.dx * size.width;
    final dy = customization.overlayOffset.dy * size.height;
    return Transform.translate(
      offset: Offset(dx, dy),
      child: Transform.scale(
        scale: customization.overlayScale.clamp(0.60, 1.85),
        child: child,
      ),
    );
  }

  Widget editableTapZone({required Widget child}) {
    final cb = onTapEditableText;
    if (cb == null || previewThumbnail) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: cb,
      child: child,
    );
  }
}

/// Preset #1 (`ref_01`): Editorial Vertical Stem.
/// Batang vertikal penuh dari tepi atas menyambung ke judul tebal + tanggal
/// vertikal -90 derajat + catatan kustom + footer metrik split.
class EditorialStemPreset extends StatelessWidget {
  const EditorialStemPreset({super.key, required this.p});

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
        final stemWidth = (u * 0.022).clamp(3.0, 9.0);
        final stemHeight = (h * (isLandscape ? 0.24 : 0.34)).clamp(24.0, h * 0.42);
        final titleSize = (u * (isLandscape ? 0.145 : 0.165)).clamp(16.0, 64.0);
        final padH = (w * 0.08).clamp(10.0, 32.0);
        final padBottom = (h * 0.055).clamp(8.0, 26.0);
        final accent = p.accentColor;
        final ink = p.textColor;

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
              midScrimAlpha: 0.08,
              bottomScrimAlpha: 0.68,
            ),
            p.wrapOverlayTransform(
              size,
              Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // Blok editorial atas dengan batang vertikal menyatu dari y = 0.
                  Positioned(
                    top: 0,
                    left: isLandscape ? padH : w * 0.22,
                    right: padH,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(
                              child: p.editableTapZone(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.bottomLeft,
                                  child: Text(
                                    p.title.toUpperCase(),
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontFamily: 'PlusJakartaSans',
                                      fontSize: titleSize,
                                      fontWeight: FontWeight.w800,
                                      height: 0.88,
                                      letterSpacing: -1.0,
                                      color: ink,
                                      shadows: p.shadows,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: (u * 0.015).clamp(2.0, 6.0)),
                            Container(
                              width: stemWidth,
                              height: stemHeight,
                              color: accent,
                            ),
                            SizedBox(width: (u * 0.016).clamp(2.0, 7.0)),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: RotatedBox(
                                quarterTurns: 3,
                                child: Text(
                                  p.data.dateText.toLowerCase(),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontFamily: 'PlusJakartaSans',
                                    fontSize: (u * 0.028).clamp(7.0, 11.5),
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 0.5,
                                    color: ink.withValues(alpha: 0.80),
                                    shadows: p.shadows,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: (u * 0.026).clamp(4.0, 12.0)),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: w * (isLandscape ? 0.44 : 0.62),
                          ),
                          child: p.editableTapZone(
                            child: Text(
                              p.subtitle,
                              maxLines: isLandscape ? 2 : 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.036).clamp(8.5, 14.5),
                                fontWeight: FontWeight.w500,
                                height: 1.28,
                                color: ink.withValues(alpha: 0.90),
                                shadows: p.shadows,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Footer minimalis di bagian bawah (tengah foto tetap lapang).
                  Positioned(
                    left: padH,
                    right: padH,
                    bottom: padBottom,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              ShareCardBrandMark(
                                policy: p.preset.brandingPolicy,
                                accountTier: p.accountTier,
                                color: ink.withValues(alpha: 0.88),
                                scale: (u / 320).clamp(0.70, 1.15),
                                shadows: p.shadows,
                              ),
                              if (p.preset.brandingPolicy
                                  .shouldShowBranding(p.accountTier))
                                SizedBox(height: (u * 0.016).clamp(3.0, 7.0)),
                              Text(
                                '${p.data.gainLabel}  ·  ${p.data.timeLabel}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.034).clamp(8.5, 13.5),
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                  fontFeatures: kHiqeoTabularFigures,
                                  shadows: p.shadows,
                                ),
                              ),
                              Text(
                                'Pace ${p.data.cleanPaceLabel}  ·  Maks ${p.data.maxElevationShortLabel}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.028).clamp(7.5, 11.5),
                                  fontWeight: FontWeight.w500,
                                  color: ink.withValues(alpha: 0.78),
                                  fontFeatures: kHiqeoTabularFigures,
                                  shadows: p.shadows,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          flex: 0,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.bottomRight,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  p.data.distanceKmDigits,
                                  style: TextStyle(
                                    fontFamily: 'PlusJakartaSans',
                                    fontSize: (u * 0.095).clamp(15.0, 36.0),
                                    fontWeight: FontWeight.w800,
                                    height: 0.95,
                                    color: ink,
                                    fontFeatures: kHiqeoTabularFigures,
                                    shadows: p.shadows,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'km',
                                    style: TextStyle(
                                      fontFamily: 'PlusJakartaSans',
                                      fontSize: (u * 0.038).clamp(8.5, 14.5),
                                      fontStyle: FontStyle.italic,
                                      fontWeight: FontWeight.w500,
                                      color: accent.withValues(alpha: 0.88),
                                      shadows: p.shadows,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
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

/// Preset #2 (`ref_02`): POV Translucent Giant Metric.
/// Header tipografi campuran (`regular | italic`) + 3 kapsul metrik ringkas +
/// angka jarak raksasa semi-transparan di tengah.
class GiantMetricPreset extends StatelessWidget {
  const GiantMetricPreset({super.key, required this.p});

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
        final pillFill = p.accentColor.withValues(alpha: 0.88);
        final pillInk = readableInkOn(p.accentColor);
        final pillWidth = (w * (isLandscape ? 0.36 : 0.48)).clamp(92.0, 210.0);

        final metrics = <(IconData, String, String)>[
          (LucideIcons.footprints, 'Jarak', p.data.distanceLabel),
          (LucideIcons.timer, 'Durasi', p.data.timeLabel),
          (LucideIcons.trendingUp, 'Elevasi', p.data.gainLabel),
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
              topScrimAlpha: 0.32,
              midScrimAlpha: 0.14,
              bottomScrimAlpha: 0.30,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: (w * 0.07).clamp(10.0, 28.0),
                  vertical: (h * 0.06).clamp(8.0, 26.0),
                ),
                child: Column(
                  children: <Widget>[
                    // Header campuran regular | italic
                    p.editableTapZone(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            children: <InlineSpan>[
                              TextSpan(
                                text: p.title,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.068).clamp(12.0, 28.0),
                                  fontWeight: FontWeight.w500,
                                  color: ink,
                                  shadows: p.shadows,
                                ),
                              ),
                              TextSpan(
                                text: '  |  ',
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.062).clamp(11.0, 24.0),
                                  fontWeight: FontWeight.w300,
                                  color: ink.withValues(alpha: 0.72),
                                ),
                              ),
                              TextSpan(
                                text: p.subtitle,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.068).clamp(12.0, 28.0),
                                  fontStyle: FontStyle.italic,
                                  fontWeight: FontWeight.w400,
                                  color: ink,
                                  shadows: p.shadows,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: (u * 0.012).clamp(2.0, 6.0)),
                    Text(
                      '${p.data.dateText}  ·  ${p.data.cleanPaceLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.032).clamp(8.0, 13.0),
                        fontWeight: FontWeight.w500,
                        color: ink.withValues(alpha: 0.88),
                        fontFeatures: kHiqeoTabularFigures,
                        shadows: p.shadows,
                      ),
                    ),
                    SizedBox(height: (h * (isLandscape ? 0.05 : 0.07)).clamp(6.0, 24.0)),
                    if (isLandscape)
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: <Widget>[
                          for (final item in metrics)
                            _MatteMetricCapsule(
                              icon: item.$1,
                              label: item.$2,
                              value: item.$3,
                              fill: pillFill,
                              ink: pillInk,
                              fontSize: (u * 0.034).clamp(8.0, 12.5),
                            ),
                        ],
                      )
                    else
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (var i = 0; i < metrics.length; i++) ...<Widget>[
                            SizedBox(
                              width: pillWidth,
                              child: _MatteMetricCapsule(
                                icon: metrics[i].$1,
                                label: metrics[i].$2,
                                value: metrics[i].$3,
                                fill: pillFill,
                                ink: pillInk,
                                fontSize: (u * 0.034).clamp(8.0, 12.5),
                              ),
                            ),
                            if (i < metrics.length - 1)
                              SizedBox(height: (u * 0.020).clamp(4.0, 8.0)),
                          ],
                        ],
                      ),
                    SizedBox(height: (h * 0.035).clamp(4.0, 18.0)),
                    // Angka jarak raksasa semi-transparan di tengah
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${p.data.distanceKmDigits} KM',
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: (u * 0.28).clamp(32.0, 112.0),
                              fontWeight: FontWeight.w800,
                              height: 0.92,
                              letterSpacing: -2.0,
                              color: ink.withValues(alpha: 0.44),
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ShareCardBrandMark(
                      policy: p.preset.brandingPolicy,
                      accountTier: p.accountTier,
                      color: ink.withValues(alpha: 0.82),
                      scale: (u / 320).clamp(0.70, 1.10),
                      shadows: p.shadows,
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

class _MatteMetricCapsule extends StatelessWidget {
  const _MatteMetricCapsule({
    required this.icon,
    required this.label,
    required this.value,
    required this.fill,
    required this.ink,
    required this.fontSize,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color fill;
  final Color ink;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: (fontSize * 0.82).clamp(6.0, 12.0),
        vertical: (fontSize * 0.45).clamp(3.0, 7.0),
      ),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.zero,
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: (fontSize * 1.15).clamp(9.0, 15.0), color: ink),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Text(
              '|',
              style: TextStyle(
                fontSize: fontSize,
                color: ink.withValues(alpha: 0.45),
              ),
            ),
          ),
          Flexible(
            child: Text(
              '$label: $value',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: ink,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Preset #3 (`ref_03`): Telemetry + Minimal Route Silhouette.
/// Blok metrik kiri bawah tegas dipasangkan siluet vektor rute kanan bawah.
class RouteSilhouettePreset extends StatelessWidget {
  const RouteSilhouettePreset({super.key, required this.p});

  final ShareCardRenderPayload p;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final w = size.width;
        final h = size.height;
        final u = math.min(w, h);
        final padH = (w * 0.072).clamp(10.0, 28.0);
        final padV = (h * 0.055).clamp(8.0, 24.0);
        final ink = p.textColor;
        final accent = p.accentColor;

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
              topScrimAlpha: 0.14,
              midScrimAlpha: 0.06,
              bottomScrimAlpha: 0.66,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Tajuk tanggal ringkas kiri atas agar area tengah 60% bersih.
                    Row(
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
                                fontSize: (u * 0.032).clamp(8.0, 12.5),
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: ink.withValues(alpha: 0.88),
                                shadows: p.shadows,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        // Kolom telemetri kiri bawah 3-tingkat
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.bottomLeft,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: <Widget>[
                                    Text(
                                      p.data.distanceKmDigits,
                                      style: TextStyle(
                                        fontFamily: 'PlusJakartaSans',
                                        fontSize: (u * 0.155).clamp(22.0, 56.0),
                                        fontWeight: FontWeight.w800,
                                        height: 0.94,
                                        letterSpacing: -1.4,
                                        color: ink,
                                        fontFeatures: kHiqeoTabularFigures,
                                        shadows: p.shadows,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      'km',
                                      style: TextStyle(
                                        fontFamily: 'PlusJakartaSans',
                                        fontSize: (u * 0.048).clamp(10.0, 18.0),
                                        fontWeight: FontWeight.w600,
                                        color: accent,
                                        shadows: p.shadows,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(height: (u * 0.025).clamp(4.0, 12.0)),
                              Row(
                                children: <Widget>[
                                  Flexible(
                                    child: _HudSecondaryStat(
                                      value: p.data.gainLabel,
                                      label: 'Tanjakan',
                                      ink: ink,
                                      u: u,
                                      shadows: p.shadows,
                                    ),
                                  ),
                                  SizedBox(width: (u * 0.055).clamp(8.0, 20.0)),
                                  Flexible(
                                    child: _HudSecondaryStat(
                                      value: p.data.timeLabel,
                                      label: 'Durasi',
                                      ink: ink,
                                      u: u,
                                      shadows: p.shadows,
                                    ),
                                  ),
                                ],
                              ),
                              if (p.preset.brandingPolicy
                                  .shouldShowBranding(p.accountTier)) ...<Widget>[
                                SizedBox(height: (u * 0.032).clamp(6.0, 14.0)),
                                ShareCardBrandMark(
                                  policy: p.preset.brandingPolicy,
                                  accountTier: p.accountTier,
                                  color: ink.withValues(alpha: 0.90),
                                  scale: (u / 320).clamp(0.72, 1.10),
                                  shadows: p.shadows,
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(width: (w * 0.04).clamp(6.0, 16.0)),
                        // Siluet garis rute vektor kanan bawah + pace/elev maks
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              SizedBox(
                                width: double.infinity,
                                height: (h * 0.16).clamp(42.0, 132.0),
                                child: CustomPaint(
                                  key: const ValueKey<String>('kartu-route'),
                                  painter: ShareCardRouteSilhouettePainter(
                                    route: p.data.route ?? const <Offset>[],
                                    strokeColor: ink,
                                    accentColor: accent,
                                    showTopoGrid: true,
                                    showEndpoints: true,
                                  ),
                                ),
                              ),
                              SizedBox(height: (u * 0.018).clamp(3.0, 8.0)),
                              _HudSecondaryStat(
                                value: p.data.cleanPaceLabel,
                                label: 'Pace rata',
                                ink: ink,
                                u: u,
                                alignEnd: true,
                                shadows: p.shadows,
                              ),
                            ],
                          ),
                        ),
                      ],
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

class _HudSecondaryStat extends StatelessWidget {
  const _HudSecondaryStat({
    required this.value,
    required this.label,
    required this.ink,
    required this.u,
    required this.shadows,
    this.alignEnd = false,
  });

  final String value;
  final String label;
  final Color ink;
  final double u;
  final List<Shadow> shadows;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (u * 0.068).clamp(11.0, 24.0),
              fontWeight: FontWeight.w800,
              height: 1.05,
              color: ink,
              fontFeatures: kHiqeoTabularFigures,
              shadows: shadows,
            ),
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: (u * 0.030).clamp(7.5, 11.5),
            fontWeight: FontWeight.w500,
            color: ink.withValues(alpha: 0.78),
            shadows: shadows,
          ),
        ),
      ],
    );
  }
}

/// Preset #4 (`ref_04`): Industrial Modular Strips.
/// 5 modul strip instrumen datar presisi (bar, dial, busur, kapsul profil,
/// durasi & tanggal) dengan 1 warna aksen kustom. Reflow otomatis 2 kolom saat lanskap.
class ModularDeckPreset extends StatelessWidget {
  const ModularDeckPreset({super.key, required this.p});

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
        final moduleBg = ink.computeLuminance() > 0.5
            ? const Color(0xFF191C22)
            : const Color(0xFFE0E0DC);
        final subInk = ink.withValues(alpha: 0.66);

        final distRatio = ((p.data.distanceM / 1000.0) / 20.0).clamp(0.22, 0.78);
        final gainRatio = (p.data.elevationGainM / 1500.0).clamp(0.15, 0.90);
        final effortRatio = (p.data.effortScore1To5 / 5.0).clamp(0.20, 0.92);
        final buckets = p.data.elevationProfileBuckets(19);
        final localDate = p.data.startedAtUtc.toLocal();
        const dayNames = <String>[
          'Senin',
          'Selasa',
          'Rabu',
          'Kamis',
          'Jumat',
          'Sabtu',
          'Minggu',
        ];
        final dayLabel = dayNames[(localDate.weekday - 1).clamp(0, 6)];

        final strip1 = _ModularStrip(
          bg: moduleBg,
          label: 'Jarak',
          value: p.data.distanceLabel,
          ink: ink,
          subInk: subInk,
          instrument: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: SizedBox.expand(
                  child: CustomPaint(
                    painter: ModularRangeBarPainter(
                      ratio: distRatio,
                      inkColor: ink,
                      accentColor: accent,
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      'Min ${p.data.minElevationLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.025).clamp(6.5, 10.0),
                        fontWeight: FontWeight.w600,
                        color: subInk,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Maks ${p.data.maxElevationShortLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.025).clamp(6.5, 10.0),
                        fontWeight: FontWeight.w600,
                        color: subInk,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

        final strip2 = _ModularStrip(
          bg: moduleBg,
          label: 'Elevasi',
          value: p.data.gainLabel,
          ink: ink,
          subInk: subInk,
          instrument: SizedBox.expand(
            child: CustomPaint(
              painter: ModularCompassDialPainter(
                progress: gainRatio,
                inkColor: ink,
                accentColor: accent,
              ),
            ),
          ),
        );

        final strip3 = _ModularStrip(
          bg: moduleBg,
          label: 'Pace rata',
          value: p.data.cleanPaceLabel,
          ink: ink,
          subInk: subInk,
          instrument: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: SizedBox.expand(
                  child: CustomPaint(
                    painter: ModularArcGaugePainter(
                      progress: effortRatio,
                      inkColor: ink,
                      accentColor: accent,
                    ),
                  ),
                ),
              ),
              Text(
                'lvl ${p.data.effortScore1To5}/5',
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: (u * 0.026).clamp(6.5, 10.5),
                  fontWeight: FontWeight.w600,
                  color: subInk,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ],
          ),
        );

        final strip4 = _ModularStrip(
          bg: moduleBg,
          label: p.title,
          value: p.data.maxElevationShortLabel,
          ink: ink,
          subInk: subInk,
          onTapLabel: p.onTapEditableText,
          instrument: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: SizedBox.expand(
              child: CustomPaint(
                painter: ModularCapsuleMeterPainter(
                  buckets: buckets,
                  inkColor: ink,
                  accentColor: accent,
                ),
              ),
            ),
          ),
        );

        final strip5 = Container(
          color: moduleBg,
          padding: EdgeInsets.symmetric(
            horizontal: (u * 0.045).clamp(8.0, 16.0),
            vertical: (u * 0.025).clamp(5.0, 12.0),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                flex: 5,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    p.data.timeLabel,
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: (u * 0.125).clamp(16.0, 44.0),
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.0,
                      color: ink,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        dayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: (u * 0.036).clamp(8.0, 14.0),
                          fontWeight: FontWeight.w600,
                          color: subInk,
                        ),
                      ),
                      Text(
                        p.data.dateText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: (u * 0.042).clamp(9.0, 16.0),
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      if (p.preset.brandingPolicy
                          .shouldShowBranding(p.accountTier))
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: ShareCardBrandMark(
                            policy: p.preset.brandingPolicy,
                            accountTier: p.accountTier,
                            color: ink.withValues(alpha: 0.72),
                            variant: ShareCardBrandVariant.wordmark,
                            scale: (u / 360).clamp(0.55, 0.90),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

        final gap = (u * 0.028).clamp(5.0, 12.0);
        final pad = (u * 0.055).clamp(8.0, 22.0);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (p.photoBytes != null && !p.transparentBackdrop)
              ShareCardMediaLayer(
                preset: p.preset,
                mediaScale: p.customization.mediaScale,
                mediaOffset: p.customization.mediaOffset,
                photoBytes: p.photoBytes,
                mediaNaturalAspectRatio: p.mediaNaturalAspectRatio,
                topScrimAlpha: 0.72,
                midScrimAlpha: 0.72,
                bottomScrimAlpha: 0.76,
              )
            else if (!p.transparentBackdrop)
              const ColoredBox(color: Color(0xFF050608)),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.all(pad),
                child: isLandscape
                    ? Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              children: <Widget>[
                                Expanded(child: strip1),
                                SizedBox(height: gap),
                                Expanded(child: strip2),
                                SizedBox(height: gap),
                                Expanded(child: strip3),
                              ],
                            ),
                          ),
                          SizedBox(width: gap),
                          Expanded(
                            child: Column(
                              children: <Widget>[
                                Expanded(child: strip4),
                                SizedBox(height: gap),
                                Expanded(child: strip5),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: <Widget>[
                          Expanded(child: strip1),
                          SizedBox(height: gap),
                          Expanded(child: strip2),
                          SizedBox(height: gap),
                          Expanded(child: strip3),
                          SizedBox(height: gap),
                          Expanded(child: strip4),
                          SizedBox(height: gap),
                          Expanded(child: strip5),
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

class _ModularStrip extends StatelessWidget {
  const _ModularStrip({
    required this.bg,
    required this.label,
    required this.value,
    required this.ink,
    required this.subInk,
    required this.instrument,
    this.onTapLabel,
  });

  final Color bg;
  final String label;
  final String value;
  final Color ink;
  final Color subInk;
  final Widget instrument;
  final VoidCallback? onTapLabel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        final padH = (constraints.maxWidth * 0.048).clamp(7.0, 16.0);
        final padV = (h * 0.12).clamp(4.0, 10.0);

        return Container(
          color: bg,
          padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
          child: Row(
            children: <Widget>[
              Expanded(
                flex: 44,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: onTapLabel,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: (h * 0.19).clamp(7.5, 13.0),
                          fontWeight: FontWeight.w500,
                          color: subInk,
                        ),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: Text(
                            value,
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: (h * 0.44).clamp(12.0, 32.0),
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                              letterSpacing: -0.6,
                              color: ink,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: (constraints.maxWidth * 0.035).clamp(5.0, 12.0)),
              Expanded(flex: 56, child: instrument),
            ],
          ),
        );
      },
    );
  }
}

/// Preset #5 (`ref_05`): Expedition Vertical Index.
/// Judul editorial serif atas + garis vertikal tipis pemisah ikon kiri & baris
/// metadata bertag terbalik tegas kanan + tanda tangan Hiqeo editorial (`signatureAlways`).
class VerticalIndexPreset extends StatelessWidget {
  const VerticalIndexPreset({super.key, required this.p});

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
        final tagFill = p.accentColor;
        final tagInk = readableInkOn(tagFill);
        final padH = (w * 0.09).clamp(12.0, 34.0);
        final padV = (h * 0.06).clamp(8.0, 26.0);

        final rows = <(IconData, String, String, bool)>[
          (
            LucideIcons.route,
            'JARAK & WAKTU',
            '${p.data.distanceLabel}  ·  ${p.data.timeLabel}',
            false,
          ),
          (
            LucideIcons.mountain,
            'ELEVASI',
            'Tanjakan ${p.data.gainLabel}  ·  Maks ${p.data.maxElevationShortLabel}',
            false,
          ),
          (
            LucideIcons.gauge,
            'RITME',
            'Pace rata ${p.data.cleanPaceLabel}  ·  ${p.data.dateText}',
            false,
          ),
          (
            LucideIcons.activity,
            'INTENSITAS',
            '${p.data.effortScore1To5}',
            true,
          ),
        ];

        final visibleRows = isLandscape ? rows.take(3).toList() : rows;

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
              topScrimAlpha: 0.42,
              midScrimAlpha: 0.34,
              bottomScrimAlpha: 0.56,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Judul serif editorial + subjudul sans
                    p.editableTapZone(
                      child: Column(
                        children: <Widget>[
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              p.title,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              style: TextStyle(
                                fontFamily: 'Georgia',
                                fontFamilyFallback: const <String>[
                                  'serif',
                                  'PlusJakartaSans',
                                ],
                                fontSize: (u * 0.092).clamp(14.0, 34.0),
                                fontWeight: FontWeight.w700,
                                height: 1.06,
                                color: ink,
                                shadows: p.shadows,
                              ),
                            ),
                          ),
                          if (p.subtitle.isNotEmpty) ...<Widget>[
                            SizedBox(height: (u * 0.012).clamp(2.0, 6.0)),
                            Text(
                              p.subtitle,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.032).clamp(8.0, 12.5),
                                fontWeight: FontWeight.w500,
                                color: ink.withValues(alpha: 0.86),
                                shadows: p.shadows,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: (h * 0.045).clamp(6.0, 20.0)),
                    // Indeks 2 kolom dengan garis vertikal tengah-kiri
                    Expanded(
                      child: IntrinsicHeight(
                        child: Stack(
                          children: <Widget>[
                            Positioned(
                              left: (w - padH * 2) * 0.22,
                              top: 0,
                              bottom: 0,
                              child: Container(
                                width: 1.0,
                                color: ink.withValues(alpha: 0.72),
                              ),
                            ),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: <Widget>[
                                for (final row in visibleRows)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      SizedBox(
                                        width: (w - padH * 2) * 0.22,
                                        child: Align(
                                          alignment: Alignment.topCenter,
                                          child: Icon(
                                            row.$1,
                                            size: (u * 0.056).clamp(12.0, 22.0),
                                            color: ink,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                          width: (u * 0.035).clamp(6.0, 14.0)),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            Container(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: (u * 0.020)
                                                    .clamp(4.0, 8.0),
                                                vertical: (u * 0.008)
                                                    .clamp(1.5, 3.5),
                                              ),
                                              color: tagFill,
                                              child: Text(
                                                row.$2,
                                                maxLines: 1,
                                                style: TextStyle(
                                                  fontFamily: 'PlusJakartaSans',
                                                  fontSize: (u * 0.026)
                                                      .clamp(6.5, 10.5),
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.9,
                                                  color: tagInk,
                                                ),
                                              ),
                                            ),
                                            SizedBox(
                                              height:
                                                  (u * 0.014).clamp(2.5, 6.0),
                                            ),
                                            if (row.$4)
                                              _EffortSquaresRow(
                                                score: p.data.effortScore1To5,
                                                fillColor: tagFill,
                                                borderColor: ink,
                                                squareSize: (u * 0.032)
                                                    .clamp(7.0, 12.5),
                                              )
                                            else
                                              Text(
                                                row.$3,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily: 'PlusJakartaSans',
                                                  fontSize: (u * 0.034)
                                                      .clamp(8.0, 13.5),
                                                  fontWeight: FontWeight.w600,
                                                  height: 1.28,
                                                  color: ink,
                                                  fontFeatures:
                                                      kHiqeoTabularFigures,
                                                  shadows: p.shadows,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: (h * 0.025).clamp(4.0, 12.0)),
                    // Tanda tangan editorial bawah (signatureAlways #1)
                    Center(
                      child: ShareCardBrandMark(
                        policy: p.preset.brandingPolicy,
                        accountTier: p.accountTier,
                        color: ink.withValues(alpha: 0.94),
                        variant: ShareCardBrandVariant.lockup,
                        scale: (u / 320).clamp(0.72, 1.12),
                        shadows: p.shadows,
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

class _EffortSquaresRow extends StatelessWidget {
  const _EffortSquaresRow({
    required this.score,
    required this.fillColor,
    required this.borderColor,
    required this.squareSize,
  });

  final int score;
  final Color fillColor;
  final Color borderColor;
  final double squareSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 1; i <= 5; i++) ...<Widget>[
          Container(
            width: squareSize,
            height: squareSize,
            decoration: BoxDecoration(
              color: i <= score ? fillColor : Colors.transparent,
              border: Border.all(
                color: i <= score ? fillColor : borderColor.withValues(alpha: 0.8),
                width: 1.2,
              ),
            ),
          ),
          if (i < 5) SizedBox(width: (squareSize * 0.36).clamp(3.0, 6.0)),
        ],
      ],
    );
  }
}
