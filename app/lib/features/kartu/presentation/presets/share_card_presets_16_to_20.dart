import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../domain/share_card_config.dart';
import '../widgets/share_card_brand_mark.dart';
import '../widgets/share_card_media_layer.dart';
import '../widgets/share_card_painters_stage2.dart';
import 'share_card_presets_1_to_5.dart';

/// Preset #16 (`ref_16`): Split-Axis Floating Stats.
/// Tipografi metrik 2 kolom x 3 baris bersih mengambang langsung di atas media
/// penuh dengan celah tengah lega + garis siluet rute aksen di kanan atas.
class SplitAxisStatsPreset extends StatelessWidget {
  const SplitAxisStatsPreset({super.key, required this.p});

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

        final thirdLeftLabel = p.data.stepsLabel != null
            ? 'Langkah'
            : (p.data.caloriesLabel != null ? 'Kalori' : 'Elev. Min');
        final thirdLeftValue = p.data.stepsLabel ??
            p.data.caloriesLabel ??
            p.data.minElevationLabel;

        final leftItems = <(String, String)>[
          ('Jarak', p.data.distanceLabel),
          ('Durasi', p.data.timeLabel),
          (thirdLeftLabel, thirdLeftValue),
        ];
        final rightItems = <(String, String)>[
          ('Pace rata', p.data.cleanPaceLabel),
          ('Tanjakan', p.data.gainLabel),
          ('Elev. Maks', p.data.maxElevationShortLabel),
        ];

        final padH = (w * 0.08).clamp(10.0, 30.0);
        final padV = (h * 0.06).clamp(8.0, 26.0);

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
              topScrimAlpha: 0.22,
              midScrimAlpha: 0.18,
              bottomScrimAlpha: 0.20,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
                child: isLandscape
                    ? Row(
                        children: <Widget>[
                          Expanded(
                            flex: 65,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: <Widget>[
                                    Flexible(
                                      child: p.editableTapZone(
                                        child: Text(
                                          p.title.toUpperCase(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'PlusJakartaSans',
                                            fontSize:
                                                (u * 0.032).clamp(8.0, 12.0),
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1.2,
                                            color: ink.withValues(alpha: 0.84),
                                            shadows: p.shadows,
                                          ),
                                        ),
                                      ),
                                    ),
                                    ShareCardBrandMark(
                                      policy: p.preset.brandingPolicy,
                                      accountTier: p.accountTier,
                                      color: ink.withValues(alpha: 0.88),
                                      scale: (u / 340).clamp(0.65, 1.0),
                                      shadows: p.shadows,
                                    ),
                                  ],
                                ),
                                SizedBox(height: (u * 0.05).clamp(8.0, 16.0)),
                                Row(
                                  children: <Widget>[
                                    for (final item in leftItems)
                                      Expanded(
                                        child: _SplitAxisCell(
                                          label: item.$1,
                                          value: item.$2,
                                          ink: ink,
                                          u: u,
                                          shadows: p.shadows,
                                        ),
                                      ),
                                  ],
                                ),
                                SizedBox(height: (u * 0.05).clamp(8.0, 16.0)),
                                Row(
                                  children: <Widget>[
                                    for (final item in rightItems)
                                      Expanded(
                                        child: _SplitAxisCell(
                                          label: item.$1,
                                          value: item.$2,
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
                          const SizedBox(width: 14),
                          Expanded(
                            flex: 35,
                            child: Center(
                              child: SizedBox(
                                width: double.infinity,
                                height: h * 0.56,
                                child: CustomPaint(
                                  key: const ValueKey<String>(
                                    'kartu-split-axis-route',
                                  ),
                                  painter: SharpRouteSilhouettePainter(
                                    route: p.data.route ?? const <Offset>[],
                                    strokeColor: accent,
                                    markerColor: ink,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          // Baris atas: label kiri + siluet rute aksen kanan atas.
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    p.editableTapZone(
                                      child: Text(
                                        p.title.toUpperCase(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'PlusJakartaSans',
                                          fontSize:
                                              (u * 0.032).clamp(8.0, 12.0),
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.2,
                                          color: ink.withValues(alpha: 0.84),
                                          shadows: p.shadows,
                                        ),
                                      ),
                                    ),
                                    if (p.preset.brandingPolicy
                                        .shouldShowBranding(p.accountTier))
                                      Padding(
                                        padding: const EdgeInsets.only(top: 5),
                                        child: ShareCardBrandMark(
                                          policy: p.preset.brandingPolicy,
                                          accountTier: p.accountTier,
                                          color: ink.withValues(alpha: 0.88),
                                          scale: (u / 340).clamp(0.65, 1.0),
                                          shadows: p.shadows,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: (w * 0.28).clamp(52.0, 108.0),
                                height: (h * 0.14).clamp(40.0, 86.0),
                                child: CustomPaint(
                                  key: const ValueKey<String>(
                                    'kartu-split-axis-route',
                                  ),
                                  painter: SharpRouteSilhouettePainter(
                                    route: p.data.route ?? const <Offset>[],
                                    strokeColor: accent,
                                    markerColor: ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: (h * 0.06).clamp(8.0, 28.0)),
                          // Grid 2 kolom x 3 baris dengan celah tengah lega.
                          for (var i = 0; i < 3; i++) ...<Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: _SplitAxisCell(
                                    label: leftItems[i].$1,
                                    value: leftItems[i].$2,
                                    ink: ink,
                                    u: u,
                                    shadows: p.shadows,
                                  ),
                                ),
                                SizedBox(width: (w * 0.16).clamp(14.0, 68.0)),
                                Expanded(
                                  child: _SplitAxisCell(
                                    label: rightItems[i].$1,
                                    value: rightItems[i].$2,
                                    ink: ink,
                                    u: u,
                                    shadows: p.shadows,
                                  ),
                                ),
                              ],
                            ),
                            if (i < 2)
                              SizedBox(height: (h * 0.032).clamp(6.0, 18.0)),
                          ],
                          const Spacer(),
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

class _SplitAxisCell extends StatelessWidget {
  const _SplitAxisCell({
    required this.label,
    required this.value,
    required this.ink,
    required this.u,
    required this.shadows,
  });

  final String label;
  final String value;
  final Color ink;
  final double u;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: (u * 0.034).clamp(8.0, 13.0),
            fontWeight: FontWeight.w500,
            color: ink.withValues(alpha: 0.86),
            shadows: shadows,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (u * 0.068).clamp(11.5, 24.0),
              fontWeight: FontWeight.w800,
              height: 1.08,
              color: ink,
              fontFeatures: kHiqeoTabularFigures,
              shadows: shadows,
            ),
          ),
        ),
      ],
    );
  }
}

/// Preset #17 (`ref_17`): Micro Editorial Center.
/// Blok informasi sangat ringkas di tengah atas media penuh: tanggal/tag kecil,
/// 1 judul bebas diedit, dan grid 2x3 metrik mikro-editorial agar ruang foto maksimal.
class MicroEditorialPreset extends StatelessWidget {
  const MicroEditorialPreset({super.key, required this.p});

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

        final local = p.data.startedAtUtc.toLocal();
        final clockStr =
            '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';

        final items = <(String, String)>[
          ('Jarak', p.data.distanceLabel),
          ('Pace rata', p.data.cleanPaceLabel),
          ('Durasi', p.data.timeLabel),
          ('Tanjakan', p.data.gainLabel),
          (
            p.data.caloriesLabel != null ? 'Kalori' : 'Elev. Min',
            p.data.caloriesLabel ?? p.data.minElevationLabel,
          ),
          ('Elev. Maks', p.data.maxElevationShortLabel),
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
              topScrimAlpha: 0.34,
              midScrimAlpha: 0.12,
              bottomScrimAlpha: 0.14,
            ),
            p.wrapOverlayTransform(
              size,
              Align(
                alignment: Alignment(0, isLandscape ? -0.42 : -0.44),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: w * (isLandscape ? 0.56 : 0.62),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              LucideIcons.footprints,
                              size: (u * 0.030).clamp(8.0, 12.0),
                              color: accent,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                '${p.subtitle}  ·  ${p.data.dateText}  ·  $clockStr',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: (u * 0.026).clamp(7.0, 10.5),
                                  fontWeight: FontWeight.w500,
                                  color: ink.withValues(alpha: 0.78),
                                  shadows: p.shadows,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        p.editableTapZone(
                          child: Text(
                            p.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: (u * 0.052).clamp(11.0, 20.0),
                              fontWeight: FontWeight.w800,
                              color: ink,
                              shadows: p.shadows,
                            ),
                          ),
                        ),
                        Container(
                          width: (u * 0.12).clamp(24.0, 44.0),
                          height: 1.2,
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          color: accent,
                        ),
                        if (isLandscape) ...<Widget>[
                          _MicroGridRow(
                            cells: items.sublist(0, 3),
                            ink: ink,
                            u: u,
                            shadows: p.shadows,
                          ),
                          const SizedBox(height: 6),
                          _MicroGridRow(
                            cells: items.sublist(3, 6),
                            ink: ink,
                            u: u,
                            shadows: p.shadows,
                          ),
                        ] else ...<Widget>[
                          _MicroGridRow(
                            cells: items.sublist(0, 2),
                            ink: ink,
                            u: u,
                            shadows: p.shadows,
                          ),
                          const SizedBox(height: 6),
                          _MicroGridRow(
                            cells: items.sublist(2, 4),
                            ink: ink,
                            u: u,
                            shadows: p.shadows,
                          ),
                          const SizedBox(height: 6),
                          _MicroGridRow(
                            cells: items.sublist(4, 6),
                            ink: ink,
                            u: u,
                            shadows: p.shadows,
                          ),
                        ],
                        if (p.preset.brandingPolicy
                            .shouldShowBranding(p.accountTier))
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Center(
                              child: ShareCardBrandMark(
                                policy: p.preset.brandingPolicy,
                                accountTier: p.accountTier,
                                color: ink.withValues(alpha: 0.78),
                                variant: ShareCardBrandVariant.wordmark,
                                scale: (u / 380).clamp(0.55, 0.85),
                                shadows: p.shadows,
                              ),
                            ),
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

class _MicroGridRow extends StatelessWidget {
  const _MicroGridRow({
    required this.cells,
    required this.ink,
    required this.u,
    required this.shadows,
  });

  final List<(String, String)> cells;
  final Color ink;
  final double u;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (final cell in cells)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  cell.$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: (u * 0.025).clamp(6.5, 10.0),
                    fontWeight: FontWeight.w500,
                    color: ink.withValues(alpha: 0.72),
                    shadows: shadows,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    cell.$2,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: (u * 0.042).clamp(9.0, 15.0),
                      fontWeight: FontWeight.w800,
                      color: ink,
                      fontFeatures: kHiqeoTabularFigures,
                      shadows: shadows,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Preset #18 (`ref_18`): Hairline Session Log.
/// Garis hairline atas & bawah, avatar kotak tajam 0 derajat + handle, judul
/// tebal dapat diedit, 1 kotak sorotan metrik terbaik tajam (0 derajat), grid
/// stat 2 kolom rata kiri, dan footer catatan kustom.
class HairlineLogPreset extends StatelessWidget {
  const HairlineLogPreset({super.key, required this.p});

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
        final compactStats = isLandscape || h < 360;
        final ink = p.textColor;
        final mutedInk = ink.withValues(alpha: 0.76);
        final accent = p.accentColor;
        final padH = (w * 0.065).clamp(10.0, 26.0);
        final padV = (h * 0.045).clamp(8.0, 20.0);

        final local = p.data.startedAtUtc.toLocal();
        final clockStr =
            '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';

        final highlightTitle = p.data.elevationGainM >= 200
            ? 'Tanjakan tercatat'
            : 'Jarak tempuh tercatat';
        final highlightValue = p.data.elevationGainM >= 200
            ? '${p.data.gainLabel}  ·  Maks ${p.data.maxElevationShortLabel}'
            : '${p.data.distanceLabel}  ·  ${p.data.cleanPaceLabel}';

        final showBrand =
            p.preset.brandingPolicy.shouldShowBranding(p.accountTier);

        final headerBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                // Avatar kotak tajam 0 derajat (strictly BorderRadius.zero).
                Container(
                  width: (u * 0.092).clamp(20.0, 34.0),
                  height: (u * 0.092).clamp(20.0, 34.0),
                  decoration: BoxDecoration(
                    color: const Color(0x880B0E14),
                    borderRadius: BorderRadius.zero,
                    border: Border.all(
                      color: accent.withValues(alpha: 0.85),
                      width: 1.0,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    LucideIcons.compass,
                    size: (u * 0.048).clamp(11.0, 18.0),
                    color: ink,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${p.data.dateText}  ·  $clockStr',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: (u * 0.030).clamp(7.5, 12.0),
                          fontWeight: FontWeight.w700,
                          color: ink,
                          shadows: p.shadows,
                        ),
                      ),
                      Text(
                        'Rekaman GPS  ·  ${p.data.distanceLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontSize: (u * 0.025).clamp(6.5, 10.5),
                          color: mutedInk,
                          shadows: p.shadows,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: (u * 0.024).clamp(4.0, 10.0)),
            p.editableTapZone(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  p.title,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: (u * 0.088).clamp(15.0, 32.0),
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: ink,
                    shadows: p.shadows,
                  ),
                ),
              ),
            ),
            SizedBox(height: (u * 0.024).clamp(4.0, 10.0)),
            // Kotak sorotan metrik tajam 0 derajat.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0x7A090C12),
                borderRadius: BorderRadius.zero,
                border: Border.all(color: accent, width: 1.0),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    LucideIcons.award,
                    size: (u * 0.048).clamp(12.0, 18.0),
                    color: accent,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          highlightTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            fontSize: (u * 0.028).clamp(7.0, 11.0),
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        Text(
                          highlightValue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            fontSize: (u * 0.032).clamp(7.5, 12.5),
                            fontWeight: FontWeight.w800,
                            color: accent,
                            fontFeatures: kHiqeoTabularFigures,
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

        final statsBlock = IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _LogStatItem(
                      label: 'Jarak',
                      value: p.data.distanceLabel,
                      ink: ink,
                      mutedInk: mutedInk,
                      u: u,
                      shadows: p.shadows,
                    ),
                    SizedBox(height: (u * 0.022).clamp(4.0, 10.0)),
                    _LogStatItem(
                      label: 'Durasi',
                      value: p.data.timeLabel,
                      ink: ink,
                      mutedInk: mutedInk,
                      u: u,
                      shadows: p.shadows,
                    ),
                    if (!compactStats) ...<Widget>[
                      SizedBox(height: (u * 0.022).clamp(4.0, 10.0)),
                      _LogStatItem(
                        label: 'Elev. Maks',
                        value: p.data.maxElevationShortLabel,
                        ink: ink,
                        mutedInk: mutedInk,
                        u: u,
                        shadows: p.shadows,
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                width: 1.0,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: ink.withValues(alpha: 0.28),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _LogStatItem(
                      label: 'Pace rata',
                      value: p.data.cleanPaceLabel,
                      ink: ink,
                      mutedInk: mutedInk,
                      u: u,
                      shadows: p.shadows,
                    ),
                    SizedBox(height: (u * 0.022).clamp(4.0, 10.0)),
                    _LogStatItem(
                      label: 'Tanjakan',
                      value: p.data.gainLabel,
                      ink: ink,
                      mutedInk: mutedInk,
                      u: u,
                      shadows: p.shadows,
                    ),
                    if (!compactStats) ...<Widget>[
                      SizedBox(height: (u * 0.022).clamp(4.0, 10.0)),
                      _LogStatItem(
                        label: p.data.caloriesLabel != null ? 'Kalori' : 'Elev. Min',
                        value: p.data.caloriesLabel ?? p.data.minElevationLabel,
                        ink: ink,
                        mutedInk: mutedInk,
                        u: u,
                        shadows: p.shadows,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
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
              topScrimAlpha: 0.54,
              midScrimAlpha: 0.22,
              bottomScrimAlpha: 0.56,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Top bar + hairline aksen.
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Flexible(
                          child: showBrand
                              ? ShareCardBrandMark(
                                  policy: p.preset.brandingPolicy,
                                  accountTier: p.accountTier,
                                  color: ink,
                                  variant: ShareCardBrandVariant.wordmark,
                                  scale: (u / 340).clamp(0.65, 1.0),
                                  shadows: p.shadows,
                                )
                              : Text(
                                  'CATATAN SESI',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'PlusJakartaSans',
                                    fontSize: (u * 0.030).clamp(7.5, 11.5),
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.4,
                                    color: ink,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              LucideIcons.footprints,
                              size: (u * 0.034).clamp(9.0, 13.0),
                              color: accent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'AKTIVITAS',
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.028).clamp(7.0, 11.0),
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      height: 1.0,
                      margin: EdgeInsets.symmetric(
                        vertical: (u * 0.024).clamp(4.0, 10.0),
                      ),
                      color: accent,
                    ),
                    if (isLandscape)
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            Expanded(flex: 52, child: headerBlock),
                            const SizedBox(width: 14),
                            Expanded(flex: 48, child: statsBlock),
                          ],
                        ),
                      )
                    else ...<Widget>[
                      headerBlock,
                      SizedBox(height: (h * 0.030).clamp(6.0, 16.0)),
                      statsBlock,
                      const Spacer(),
                    ],
                    // Bottom hairline + footer catatan kustom.
                    Container(
                      height: 1.0,
                      margin: EdgeInsets.only(
                        top: (u * 0.020).clamp(4.0, 8.0),
                        bottom: (u * 0.018).clamp(4.0, 8.0),
                      ),
                      color: accent,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Expanded(
                          child: p.editableTapZone(
                            child: Text(
                              p.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: (u * 0.028).clamp(7.0, 11.0),
                                fontWeight: FontWeight.w600,
                                color: mutedInk,
                                shadows: p.shadows,
                              ),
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
                            fontWeight: FontWeight.w700,
                            color: ink,
                            shadows: p.shadows,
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

class _LogStatItem extends StatelessWidget {
  const _LogStatItem({
    required this.label,
    required this.value,
    required this.ink,
    required this.mutedInk,
    required this.u,
    required this.shadows,
  });

  final String label;
  final String value;
  final Color ink;
  final Color mutedInk;
  final double u;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: (u * 0.027).clamp(7.0, 11.0),
            color: mutedInk,
            shadows: shadows,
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
              fontSize: (u * 0.058).clamp(10.5, 22.0),
              fontWeight: FontWeight.w800,
              height: 1.08,
              color: ink,
              fontFeatures: kHiqeoTabularFigures,
              shadows: shadows,
            ),
          ),
        ),
      ],
    );
  }
}

/// Preset #19 (`ref_19`): Route & Dotted Receipt.
/// Siluet garis rute vektor tebal berwarna aksen di paruh atas + daftar metrik
/// bergaya indeks titik-titik (dotted leader) berfont tabular di bawahnya.
/// Termasuk preset `signatureAlways` #3 dengan tajuk editorial Hiqeo tunggal.
class RouteReceiptPreset extends StatelessWidget {
  const RouteReceiptPreset({super.key, required this.p});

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

        final rows = <(String, String)>[
          ('Jarak', p.data.distanceLabel),
          ('Pace', p.data.cleanPaceLabel),
          ('Durasi', p.data.timeLabel),
          ('Tanjakan', p.data.gainLabel),
          ('Elev. Maks', p.data.maxElevationShortLabel),
          if (p.data.caloriesLabel != null)
            ('Kalori', p.data.caloriesLabel!)
          else if (p.data.stepsLabel != null)
            ('Langkah', p.data.stepsLabel!),
        ];

        final routeWidget = CustomPaint(
          key: const ValueKey<String>('kartu-receipt-route'),
          painter: SharpRouteSilhouettePainter(
            route: p.data.route ?? const <Offset>[],
            strokeColor: accent,
            markerColor: ink,
            strokeScale: 1.25,
          ),
        );

        final receiptColumn = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                ShareCardBrandMark(
                  policy: p.preset.brandingPolicy,
                  accountTier: p.accountTier,
                  color: ink,
                  variant: ShareCardBrandVariant.wordmark,
                  scale: (u / 340).clamp(0.68, 1.02),
                  shadows: p.shadows,
                ),
                Flexible(
                  child: p.editableTapZone(
                    child: Text(
                      '${p.title.toUpperCase()} · ${p.data.dateLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.026).clamp(7.0, 10.5),
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: ink.withValues(alpha: 0.80),
                        shadows: p.shadows,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: (u * 0.022).clamp(4.0, 9.0)),
            for (var i = 0; i < rows.length; i++) ...<Widget>[
              _DottedReceiptRow(
                label: rows[i].$1,
                value: rows[i].$2,
                ink: ink,
                u: u,
                shadows: p.shadows,
              ),
              if (i < rows.length - 1)
                SizedBox(height: (u * 0.012).clamp(2.5, 5.5)),
            ],
          ],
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
              topScrimAlpha: 0.24,
              midScrimAlpha: 0.26,
              bottomScrimAlpha: 0.34,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: (w * 0.08).clamp(12.0, 32.0),
                  vertical: (h * 0.07).clamp(10.0, 28.0),
                ),
                child: isLandscape
                    ? Row(
                        children: <Widget>[
                          Expanded(
                            flex: 46,
                            child: Center(
                              child: SizedBox(
                                width: double.infinity,
                                height: h * 0.62,
                                child: routeWidget,
                              ),
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            flex: 54,
                            child: Center(child: receiptColumn),
                          ),
                        ],
                      )
                    : Column(
                        children: <Widget>[
                          SizedBox(height: (h * 0.05).clamp(4.0, 22.0)),
                          SizedBox(
                            width: (w * 0.56).clamp(90.0, 220.0),
                            height: (h * 0.26).clamp(62.0, 150.0),
                            child: routeWidget,
                          ),
                          SizedBox(height: (h * 0.04).clamp(6.0, 18.0)),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: (w * 0.66).clamp(140.0, 260.0),
                            ),
                            child: receiptColumn,
                          ),
                          const Spacer(),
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

class _DottedReceiptRow extends StatelessWidget {
  const _DottedReceiptRow({
    required this.label,
    required this.value,
    required this.ink,
    required this.u,
    required this.shadows,
  });

  final String label;
  final String value;
  final Color ink;
  final double u;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) {
    final fontSize = (u * 0.032).clamp(7.5, 12.5);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Flexible(
          flex: 0,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              color: ink.withValues(alpha: 0.90),
              shadows: shadows,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: SizedBox(
            height: fontSize * 1.15,
            child: CustomPaint(
              painter: DottedLeaderPainter(
                color: ink.withValues(alpha: 0.52),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          flex: 0,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: (u * 0.34).clamp(58.0, 120.0)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomRight,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: fontSize,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: kHiqeoTabularFigures,
                  shadows: shadows,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Preset #20 (`ref_20`): Modular Cockpit HUD.
/// Empat modul gelap transparan bertepi hairline tajam (0 derajat) membingkai
/// media: modul kiri-atas (judul + tanggal/jam), modul vertikal kanan-atas
/// (vektor rute), 3 modul stat sejajar, dan 1 modul lebar grafik elevasi.
class CockpitHudPreset extends StatelessWidget {
  const CockpitHudPreset({super.key, required this.p});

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
        final mutedInk = ink.withValues(alpha: 0.74);
        final accent = p.accentColor;
        final pad = (u * 0.042).clamp(7.0, 16.0);
        final gap = (u * 0.024).clamp(4.0, 10.0);

        final local = p.data.startedAtUtc.toLocal();
        final clockStr =
            '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
        final buckets = p.data.elevationProfileBuckets(16);

        final infoHud = _CockpitBox(
          padding: EdgeInsets.all((u * 0.028).clamp(6.0, 12.0)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (p.preset.brandingPolicy.shouldShowBranding(p.accountTier))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ShareCardBrandMark(
                    policy: p.preset.brandingPolicy,
                    accountTier: p.accountTier,
                    color: ink.withValues(alpha: 0.90),
                    variant: ShareCardBrandVariant.wordmark,
                    scale: (u / 380).clamp(0.55, 0.85),
                  ),
                ),
              p.editableTapZone(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    p.title.toUpperCase(),
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: (u * 0.046).clamp(9.5, 18.0),
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              _CockpitMetaLine(
                icon: LucideIcons.calendar,
                text: p.data.dateText,
                ink: mutedInk,
                iconColor: accent,
                u: u,
              ),
              const SizedBox(height: 2),
              _CockpitMetaLine(
                icon: LucideIcons.clock,
                text: clockStr,
                ink: mutedInk,
                iconColor: accent,
                u: u,
              ),
            ],
          ),
        );

        final routeHud = _CockpitBox(
          padding: const EdgeInsets.all(6),
          child: SizedBox.expand(
            child: CustomPaint(
              key: const ValueKey<String>('kartu-cockpit-route'),
              painter: SharpRouteSilhouettePainter(
                route: p.data.route ?? const <Offset>[],
                strokeColor: accent,
                markerColor: ink,
                showCoordGrid: true,
              ),
            ),
          ),
        );

        final statStrip = Row(
          children: <Widget>[
            Expanded(
              child: _CockpitStatCard(
                icon: LucideIcons.timer,
                label: 'Durasi',
                value: p.data.timeLabel,
                ink: ink,
                mutedInk: mutedInk,
                accent: accent,
                u: u,
              ),
            ),
            SizedBox(width: gap),
            Expanded(
              child: _CockpitStatCard(
                icon: LucideIcons.route,
                label: 'Jarak',
                value: p.data.distanceLabel,
                ink: ink,
                mutedInk: mutedInk,
                accent: accent,
                u: u,
              ),
            ),
            SizedBox(width: gap),
            Expanded(
              child: _CockpitStatCard(
                icon: LucideIcons.trendingUp,
                label: 'Tanjakan',
                value: p.data.gainLabel,
                ink: ink,
                mutedInk: mutedInk,
                accent: accent,
                u: u,
              ),
            ),
          ],
        );

        final elevationHud = _CockpitBox(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 5),
          child: Row(
            children: <Widget>[
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    p.data.maxElevationShortLabel,
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: (u * 0.024).clamp(6.0, 9.5),
                      fontWeight: FontWeight.w600,
                      color: mutedInk,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                  Text(
                    p.data.minElevationLabel,
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: (u * 0.024).clamp(6.0, 9.5),
                      fontWeight: FontWeight.w600,
                      color: mutedInk,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox.expand(
                  child: CustomPaint(
                    key: const ValueKey<String>('kartu-cockpit-elevation'),
                    painter: CockpitElevationAreaPainter(
                      buckets: buckets,
                      accentColor: accent,
                      gridColor: ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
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
              topScrimAlpha: 0.12,
              midScrimAlpha: 0.06,
              bottomScrimAlpha: 0.22,
            ),
            p.wrapOverlayTransform(
              size,
              Padding(
                padding: EdgeInsets.all(pad),
                child: isLandscape
                    ? Column(
                        children: <Widget>[
                          Expanded(
                            flex: 68,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                SizedBox(
                                  width: (w * 0.28).clamp(96.0, 180.0),
                                  child: infoHud,
                                ),
                                const Spacer(),
                                SizedBox(
                                  width: (w * 0.25).clamp(80.0, 150.0),
                                  height: double.infinity,
                                  child: routeHud,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: gap),
                          SizedBox(
                            height: (h * 0.24).clamp(48.0, 82.0),
                            child: Row(
                              children: <Widget>[
                                Expanded(flex: 58, child: statStrip),
                                SizedBox(width: gap),
                                Expanded(flex: 42, child: elevationHud),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: <Widget>[
                          Expanded(
                            flex: 66,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                SizedBox(
                                  width: (w * 0.36).clamp(86.0, 146.0),
                                  child: infoHud,
                                ),
                                const Spacer(),
                                SizedBox(
                                  width: (w * 0.30).clamp(64.0, 124.0),
                                  height: (h * 0.44).clamp(90.0, 230.0),
                                  child: routeHud,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: gap),
                          SizedBox(
                            height: (h * 0.115).clamp(38.0, 62.0),
                            child: statStrip,
                          ),
                          SizedBox(height: gap),
                          SizedBox(
                            height: (h * 0.125).clamp(36.0, 68.0),
                            child: elevationHud,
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

class _CockpitBox extends StatelessWidget {
  const _CockpitBox({
    required this.child,
    required this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: const Color(0xAD090C11),
        borderRadius: BorderRadius.zero,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.30),
          width: 1.0,
        ),
      ),
      child: child,
    );
  }
}

class _CockpitMetaLine extends StatelessWidget {
  const _CockpitMetaLine({
    required this.icon,
    required this.text,
    required this.ink,
    required this.iconColor,
    required this.u,
  });

  final IconData icon;
  final String text;
  final Color ink;
  final Color iconColor;
  final double u;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: (u * 0.028).clamp(8.0, 12.0), color: iconColor),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (u * 0.026).clamp(6.5, 10.5),
              fontWeight: FontWeight.w600,
              color: ink,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

class _CockpitStatCard extends StatelessWidget {
  const _CockpitStatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.ink,
    required this.mutedInk,
    required this.accent,
    required this.u,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color ink;
  final Color mutedInk;
  final Color accent;
  final double u;

  @override
  Widget build(BuildContext context) {
    return _CockpitBox(
      padding: EdgeInsets.symmetric(
        horizontal: (u * 0.024).clamp(5.0, 10.0),
        vertical: 4,
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: (u * 0.042).clamp(10.0, 16.0), color: accent),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: (u * 0.024).clamp(6.0, 9.5),
                    color: mutedInk,
                  ),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: (u * 0.044).clamp(9.0, 16.0),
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
  }
}
