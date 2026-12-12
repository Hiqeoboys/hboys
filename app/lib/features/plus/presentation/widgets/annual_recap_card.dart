import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/brand/app_brand.dart';
import '../../../../design/widgets/hiqeo_logo.dart';
import '../../../../core/ui/prism/prism.dart';
import '../../../../design/tokens.dart';
import '../../../../design/typography.dart';
import '../../domain/annual_recap.dart';
import '../../domain/plus_format.dart';

/// Kartu Rekap Tahunan yang selalu memakai palet gelap, di tema terang
/// maupun malam, karena kartu ini juga dibagikan sebagai PNG.
class AnnualRecapCard extends StatelessWidget {
  const AnnualRecapCard({
    super.key,
    required this.recap,
    required this.hideLocations,
    required this.peakBadgesEnabled,
    this.compactForStory = false,
    this.transparentCanvas = false,
    this.animateGradient = true,
  });

  final AnnualRecap recap;
  final bool hideLocations;
  final bool peakBadgesEnabled;
  final bool compactForStory;
  final bool transparentCanvas;
  final bool animateGradient;

  static const HiqeoColors _dark = HiqeoColors.dark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gapMd = compactForStory ? 10.0 : HiqeoSpacing.md;
    final gapLg = compactForStory ? 12.0 : HiqeoSpacing.lg;
    return Container(
      color: transparentCanvas ? Colors.transparent : _dark.background,
      padding: EdgeInsets.fromLTRB(
        compactForStory ? 18 : HiqeoSpacing.lg,
        compactForStory ? 4 : HiqeoSpacing.sm,
        compactForStory ? 18 : HiqeoSpacing.lg,
        compactForStory ? 8 : HiqeoSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          HiqeoGradientCard(
            key: const ValueKey<String>('recap-hero-card'),
            palette: HiqeoMeshPaletteId.solsticeGold,
            brightnessOverride: Brightness.dark,
            borderRadius: 24,
            animate: animateGradient,
            padding: EdgeInsets.all(compactForStory ? 15 : 18),
            child: Builder(
              builder: (cardCtx) {
                final fg = HiqeoGradientCard.foregroundFor(cardCtx);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Rekap ${recap.year}',
                        maxLines: 1,
                        style: theme.textTheme.displayLarge?.copyWith(
                          fontSize: compactForStory ? 34 : 40,
                          height: 1.05,
                          letterSpacing: -1.2,
                          color: fg,
                        ),
                      ),
                    ),
                    SizedBox(height: compactForStory ? 14 : HiqeoSpacing.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: _BigStat(
                        digits: '${recap.sessionCount}',
                        unit: '',
                        label: 'Pendakian',
                        semanticValue: '${recap.sessionCount}',
                      ),
                    ),
                    Expanded(
                      child: _BigStat(
                        digits: (recap.distanceM / 1000).toStringAsFixed(1),
                        unit: 'km',
                        label: 'Jarak',
                        semanticValue: formatKm(recap.distanceM),
                      ),
                    ),
                    Expanded(
                      child: _BigStat(
                        digits: '${recap.elevationGainM.round()}',
                        unit: 'm',
                        label: 'Tanjakan',
                        semanticValue: formatMeters(recap.elevationGainM),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
          SizedBox(height: gapLg),
          _ComparisonPanel(recap: recap, compact: compactForStory),
          SizedBox(height: gapMd),
          RepaintBoundary(
            key: const ValueKey<String>('recap-monthly-rhythm'),
            child: _MonthlyRhythmPanel(
              counts: recap.monthlySessionCounts,
              compact: compactForStory,
            ),
          ),
          SizedBox(height: gapMd),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _HighlightPanel(
                    label: 'GUNUNG TERTINGGI',
                    value: recap.highestAltitudeM == null
                        ? 'Belum tercatat'
                        : formatMeters(recap.highestAltitudeM!),
                    detail: recap.highestAltitudeAtUtc == null
                        ? 'Altitude belum terekam'
                        : 'Titik GPS tertinggi · '
                            '${formatDayMonth(recap.highestAltitudeAtUtc!)}',
                    compact: compactForStory,
                  ),
                ),
                const SizedBox(width: HiqeoSpacing.sm),
                Expanded(
                  child: _HighlightPanel(
                    label: 'PENDAKIAN TERBERAT',
                    value: recap.hardestAtUtc == null
                        ? 'Belum ada'
                        : formatDayMonth(recap.hardestAtUtc!),
                    detail: recap.hardestAtUtc == null
                        ? 'Belum ada sesi selesai'
                        : '${formatKm(recap.hardestDistanceM)} · '
                            '${formatMeters(recap.hardestElevationGainM)} naik',
                    compact: compactForStory,
                  ),
                ),
              ],
            ),
          ),
          if (recap.route != null) ...<Widget>[
            SizedBox(height: gapMd),
            _RoutePanel(
              recap: recap,
              hideLocations: hideLocations,
              compact: compactForStory,
            ),
          ],
          if (peakBadgesEnabled) ...<Widget>[
            SizedBox(height: gapMd),
            const _PeakBadgesPanel(),
          ],
          SizedBox(height: compactForStory ? 12 : HiqeoSpacing.lg),
          Row(
            children: <Widget>[
              const HiqeoLogo(
                size: 16,
                brightnessOverride: Brightness.dark,
              ),
              const SizedBox(width: HiqeoSpacing.xs),
              Text(
                '${AppBrand.lockup} · ${recap.year}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: _dark.textSecondary,
                  letterSpacing: 1.6,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Kanvas ekspor Story 9:16 (360x640 logis -> 1080x1920 px pada rasio 3x)
/// dengan ruang aman atas (~120 px) dan bawah (~168 px) agar tidak terpotong UI Story.
class AnnualRecapStoryExportCanvas extends StatelessWidget {
  const AnnualRecapStoryExportCanvas({
    super.key,
    required this.recap,
    required this.hideLocations,
    required this.peakBadgesEnabled,
  });

  final AnnualRecap recap;
  final bool hideLocations;
  final bool peakBadgesEnabled;

  static const double logicalWidth = 360.0;
  static const double logicalHeight = 640.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey<String>('recap-story-export-canvas'),
      width: logicalWidth,
      height: logicalHeight,
      child: ColoredBox(
        color: AnnualRecapCard._dark.background,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const Positioned.fill(
              child: HiqeoMicroDotGrid(dotColor: Color(0x1AF5F7FA)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 40, 0, 56),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: logicalWidth,
                    child: AnnualRecapCard(
                      recap: recap,
                      hideLocations: hideLocations,
                      peakBadgesEnabled: peakBadgesEnabled,
                      compactForStory: true,
                      transparentCanvas: true,
                      animateGradient: false,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BigStat extends StatelessWidget {
  const _BigStat({
    required this.digits,
    required this.unit,
    required this.label,
    required this.semanticValue,
  });

  final String digits;
  final String unit;
  final String label;
  final String semanticValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    return Semantics(
      label: '$semanticValue $label',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 28,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  DotMatrixText(
                    digits,
                    dotSize: 2.35,
                    dotGap: 0.85,
                    letterSpacing: 2.0,
                    color: fg,
                  ),
                  if (unit.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 4),
                    Text(
                      unit,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: fgSub,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            style: theme.textTheme.bodySmall?.copyWith(
              color: fgSub,
            ),
          ),
        ],
      ),
    );
  }
}

class _ComparisonPanel extends StatelessWidget {
  const _ComparisonPanel({
    required this.recap,
    this.compact = false,
  });

  final AnnualRecap recap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentDistance = recap.distanceM;
    final previousDistance = recap.previousDistanceM;
    final distanceMax =
        currentDistance > previousDistance ? currentDistance : previousDistance;
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 10.5,
      fontWeight: FontWeight.w600,
      color: AnnualRecapCard._dark.textSecondary.withValues(alpha: 0.88),
    );
    return _RecapPanel(
      padding: EdgeInsets.all(compact ? 12 : HiqeoSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'DIBANDINGKAN ${recap.previousYear}',
                  style: HiqeoTypography.overline(
                    AnnualRecapCard._dark.textSecondary,
                  ).copyWith(fontSize: 10, letterSpacing: 1.4),
                ),
              ),
              Text(
                's.d. ${formatDayMonth(recap.comparisonEndLocal)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 10,
                  color: AnnualRecapCard._dark.textSecondary,
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 7 : HiqeoSpacing.sm),
          Text('Pendakian', style: subtitleStyle),
          const SizedBox(height: 4),
          _ComparisonRow(
            year: recap.previousYear,
            value: '${recap.previousSessionCount}',
            fraction: AnnualRecap.barFraction(
              recap.previousSessionCount.toDouble(),
              recap.sessionCount.toDouble(),
            ),
          ),
          const SizedBox(height: 5),
          _ComparisonRow(
            year: recap.year,
            value: _sessionValue(recap),
            fraction: AnnualRecap.barFraction(
              recap.sessionCount.toDouble(),
              recap.previousSessionCount.toDouble(),
            ),
            active: true,
          ),
          SizedBox(height: compact ? 7 : HiqeoSpacing.sm),
          Text('Jarak', style: subtitleStyle),
          const SizedBox(height: 4),
          _ComparisonRow(
            year: recap.previousYear,
            value: previousDistance <= 0 ? '-' : formatKm(previousDistance),
            fraction: AnnualRecap.barFraction(previousDistance, distanceMax),
          ),
          const SizedBox(height: 5),
          _ComparisonRow(
            year: recap.year,
            value: formatKm(currentDistance),
            fraction: AnnualRecap.barFraction(currentDistance, distanceMax),
            active: true,
          ),
          if (recap.previousSessionCount == 0 &&
              recap.previousDistanceM <= 0) ...<Widget>[
            SizedBox(height: compact ? 6 : HiqeoSpacing.sm),
            Text(
              'Belum ada sesi ${recap.previousYear} di HP ini.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 10,
                color: AnnualRecapCard._dark.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _sessionValue(AnnualRecap recap) {
    final delta = recap.sessionDelta;
    if (delta == 0) return '${recap.sessionCount}';
    final sign = delta > 0 ? '+' : '−';
    return '${recap.sessionCount} ($sign${delta.abs()})';
  }
}

class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({
    required this.year,
    required this.value,
    required this.fraction,
    this.active = false,
  });

  final int year;
  final String value;
  final double fraction;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AnnualRecapCard._dark;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 34,
          child: Text(
            '$year',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(HiqeoRadius.pill),
            child: SizedBox(
              height: 7,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ColoredBox(
                    color: colors.primary.withValues(alpha: 0.14),
                  ),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: fraction,
                    child: ColoredBox(
                      color: active
                          ? colors.primary
                          : colors.primary.withValues(alpha: 0.38),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: HiqeoSpacing.sm),
        SizedBox(
          width: 66,
          child: Text(
            value,
            maxLines: 1,
            textAlign: TextAlign.right,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _HighlightPanel extends StatelessWidget {
  const _HighlightPanel({
    required this.label,
    required this.value,
    required this.detail,
    this.compact = false,
  });

  final String label;
  final String value;
  final String detail;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AnnualRecapCard._dark;
    return _RecapPanel(
      padding: EdgeInsets.all(compact ? 12 : HiqeoSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: HiqeoTypography.overline(colors.textSecondary).copyWith(
              fontSize: 9,
              letterSpacing: 1.1,
            ),
          ),
          SizedBox(height: compact ? 5 : HiqeoSpacing.sm),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontSize: 17,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            detail,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 10.5,
              height: 1.3,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoutePanel extends StatelessWidget {
  const _RoutePanel({
    required this.recap,
    required this.hideLocations,
    this.compact = false,
  });

  final AnnualRecap recap;
  final bool hideLocations;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AnnualRecapCard._dark;
    final route = recap.route!;
    return _RecapPanel(
      padding: EdgeInsets.fromLTRB(
        compact ? 12 : HiqeoSpacing.md,
        HiqeoSpacing.sm,
        compact ? 12 : HiqeoSpacing.md,
        HiqeoSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'RUTE TAHUN INI',
                  style:
                      HiqeoTypography.overline(colors.textSecondary).copyWith(
                    fontSize: 9,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              Text(
                'Sesi terberat',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 10,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: compact ? 74 : 92,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const padding = 10.0;
                final start = _routePoint(
                  route.first,
                  constraints.biggest,
                  padding,
                );
                final end = _routePoint(
                  route.last,
                  constraints.biggest,
                  padding,
                );
                return Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _RecapRoutePainter(
                          route: route,
                          color: colors.primary,
                        ),
                      ),
                    ),
                    if (!hideLocations)
                      Positioned(
                        key: const ValueKey<String>('recap-start-marker'),
                        left: start.dx - 4,
                        top: start.dy - 4,
                        child: _marker(filled: true),
                      ),
                    if (!hideLocations)
                      Positioned(
                        key: const ValueKey<String>('recap-end-marker'),
                        left: end.dx - 4,
                        top: end.dy - 4,
                        child: _marker(filled: false),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Offset _routePoint(Offset normalized, Size size, double padding) {
    final width = size.width - padding * 2;
    final height = size.height - padding * 2;
    return Offset(
      padding + normalized.dx * width,
      padding + normalized.dy * height,
    );
  }

  Widget _marker({required bool filled}) {
    final colors = AnnualRecapCard._dark;
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? colors.primary : colors.background,
        border: Border.all(color: colors.primary, width: 1.5),
      ),
    );
  }
}

class _RecapRoutePainter extends CustomPainter {
  const _RecapRoutePainter({required this.route, required this.color});

  final List<Offset> route;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (route.length < 2) return;
    const padding = 10.0;
    final width = size.width - padding * 2;
    final height = size.height - padding * 2;
    final path = Path();
    for (var index = 0; index < route.length; index++) {
      final point = Offset(
        padding + route[index].dx * width,
        padding + route[index].dy * height,
      );
      if (index == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_RecapRoutePainter oldDelegate) =>
      oldDelegate.route != route || oldDelegate.color != color;
}

class _PeakBadgesPanel extends StatelessWidget {
  const _PeakBadgesPanel();

  static const int _slotCount = 5;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AnnualRecapCard._dark;
    return _RecapPanel(
      padding: const EdgeInsets.all(HiqeoSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'LENCANA PUNCAK',
            style: HiqeoTypography.overline(colors.textSecondary).copyWith(
              fontSize: 10,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: HiqeoSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (var index = 0; index < _slotCount; index++)
                Semantics(
                  label: 'Lencana puncak ${index + 1}, terkunci',
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: CustomPaint(
                      painter: const _DashedCirclePainter(),
                      child: Center(
                        child: Icon(
                          LucideIcons.lock,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: HiqeoSpacing.sm),
          Text(
            'Lencana puncak akan terbuka secara bertahap seiring bertambahnya '
            'daftar gunung yang didukung.',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 10.5,
              height: 1.3,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AnnualRecapCard._dark.primary.withValues(alpha: 0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final circle = Path()
      ..addOval(Rect.fromCircle(
        center: size.center(Offset.zero),
        radius: size.shortestSide / 2 - 1,
      ));
    for (final metric in circle.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + 3.2;
        canvas.drawPath(
          metric.extractPath(
            distance,
            next > metric.length ? metric.length : next,
          ),
          paint,
        );
        distance = next + 3.2;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) => false;
}

class _RecapPanel extends StatelessWidget {
  const _RecapPanel({
    required this.child,
    this.padding = const EdgeInsets.all(HiqeoSpacing.md),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = AnnualRecapCard._dark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(HiqeoRadius.floating),
        border: Border.all(color: colors.glassBorder),
      ),
      child: child,
    );
  }
}

class _MonthlyRhythmPanel extends StatelessWidget {
  const _MonthlyRhythmPanel({
    required this.counts,
    this.compact = false,
  });

  final List<int> counts;
  final bool compact;

  static const List<String> _monthLetters = <String>[
    'J',
    'F',
    'M',
    'A',
    'M',
    'J',
    'J',
    'A',
    'S',
    'O',
    'N',
    'D',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AnnualRecapCard._dark;
    var maxCount = 1;
    for (var i = 0; i < 12; i++) {
      final v = i < counts.length ? counts[i] : 0;
      if (v > maxCount) maxCount = v;
    }
    return _RecapPanel(
      padding: EdgeInsets.all(compact ? 12 : HiqeoSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'RITME BULANAN',
            style: HiqeoTypography.overline(colors.textSecondary).copyWith(
              fontSize: 10,
              letterSpacing: 1.4,
            ),
          ),
          SizedBox(height: compact ? 6 : HiqeoSpacing.sm),
          SizedBox(
            height: compact ? 44 : 54,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (var i = 0; i < 12; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          Container(
                            height: (compact ? 5.0 : 6.0) +
                                (compact ? 22.0 : 28.0) *
                                    ((i < counts.length ? counts[i] : 0) /
                                        maxCount),
                            decoration: BoxDecoration(
                              color: (i < counts.length ? counts[i] : 0) > 0
                                  ? colors.primary
                                  : colors.hairline.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _monthLetters[i],
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 9.5,
                              color: colors.textSecondary,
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
    );
  }
}
