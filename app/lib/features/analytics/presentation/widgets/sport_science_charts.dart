import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/ui/prism/prism.dart';
import '../../../../design/tokens.dart';
import '../../../../design/widgets/hiqeo_logo.dart';
import '../../../plus/domain/plus_format.dart';
import '../../domain/sport_science_analytics.dart';

class DonutSliceData {
  const DonutSliceData({
    required this.label,
    required this.value,
    required this.valueText,
    required this.percentText,
    required this.color,
    this.shortLabel,
    this.detailHint,
  });

  final String label;
  final String? shortLabel;
  final String? detailHint;
  final double value;
  final String valueText;
  final String percentText;
  final Color color;
}

class BarChartItemData {
  const BarChartItemData({
    required this.label,
    required this.value,
    required this.topValueLabel,
    required this.color,
  });

  final String label;
  final double value;
  final String topValueLabel;
  final Color color;
}

/// Catatan disclaimer Open Canvas tanpa kotak/border.
class SportScienceDisclaimerBanner extends StatelessWidget {
  const SportScienceDisclaimerBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey<String>('sport-science-disclaimer'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              LucideIcons.shieldCheck,
              size: 15,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Perkiraan fisiologis berbasis sensor GPS ini disusun sebagai panduan latihan, bukan diagnosis medis.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11.5,
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Wadah Open Canvas (tanpa border & tanpa warna latar kotak) dengan dukungan
/// ketuk modul untuk menampilkan catatan penjelasan.
class _OpenCanvasModule extends StatelessWidget {
  const _OpenCanvasModule({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (selected)
          Container(
            height: 2,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        child,
      ],
    );
    if (onTap == null) return body;
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            unawaited(HapticFeedback.selectionClick());
            onTap!();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: body,
          ),
        ),
      ),
    );
  }
}

/// Donut chart ringan dengan angka tabular untuk modul ketinggian/ringkasan.
class HiqeoDonutChart extends StatelessWidget {
  const HiqeoDonutChart({
    super.key,
    required this.slices,
    required this.centerValue,
    required this.centerLabel,
    this.compact = false,
  });

  final List<DonutSliceData> slices;
  final String centerValue;
  final String centerLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final total = slices.fold<double>(0.0, (sum, s) => sum + s.value);
    final dialSize = compact ? 104.0 : 142.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: SizedBox(
            width: dialSize,
            height: dialSize,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _DonutPainter(
                  slices: slices,
                  trackColor: colors.hairline,
                  strokeWidth: compact ? 12.0 : 16.0,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        centerValue,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: compact ? 14 : 16,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        centerLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: compact ? 10 : 11,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: compact ? 10 : HiqeoSpacing.md),
        for (final slice in slices)
          if (slice.value > 0 || total == 0)
            Padding(
              padding: EdgeInsets.only(bottom: compact ? 5 : 8),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: slice.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      compact ? (slice.shortLabel ?? slice.label) : slice.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: compact ? 11.5 : 13,
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    slice.percentText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: compact ? 11.5 : 12.5,
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                  if (!compact) ...<Widget>[
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 64,
                      child: Text(
                        slice.valueText,
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.slices,
    required this.trackColor,
    this.strokeWidth = 16.0,
  });

  final List<DonutSliceData> slices;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    if (radius <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = trackColor,
    );

    final positive = slices.where((s) => s.value > 0).toList(growable: false);
    final total = positive.fold<double>(0.0, (sum, s) => sum + s.value);
    if (total <= 0) return;

    final gapRad = positive.length > 1 ? 0.05 : 0.0;
    var startAngle = -math.pi / 2;

    for (final slice in positive) {
      final sweep = (slice.value / total) * (2 * math.pi);
      final drawSweep = math.max(0.02, sweep - gapRad);
      canvas.drawArc(
        rect,
        startAngle + gapRad / 2,
        drawSweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..color = slice.color,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.slices != slices ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// Bar chart ringan dengan garis kisi tipis dan angka tabular.
class HiqeoBarChart extends StatelessWidget {
  const HiqeoBarChart({
    super.key,
    required this.items,
    this.height = 120,
    this.maxBarWidth = 26,
  });

  final List<BarChartItemData> items;
  final double height;
  final double maxBarWidth;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final maxVal = items.fold<double>(
      1.0,
      (prev, item) => math.max(prev, item.value),
    );

    return SizedBox(
      height: height,
      child: RepaintBoundary(
        child: Column(
          children: <Widget>[
            Expanded(
              child: CustomPaint(
                size: Size.infinite,
                painter: _SimpleBarGridPainter(gridColor: colors.hairline),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    for (final item in items)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              Text(
                                item.topValueLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 9.5,
                                  color: colors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: kHiqeoTabularFigures,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Flexible(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: maxBarWidth,
                                    ),
                                    child: FractionallySizedBox(
                                      heightFactor: item.value <= 0
                                          ? 0.06
                                          : (item.value / maxVal)
                                              .clamp(0.08, 1.0),
                                      widthFactor: 0.72,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: item.value <= 0
                                              ? colors.hairline
                                              : item.color,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                      ),
                                    ),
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
            ),
            const SizedBox(height: 5),
            Row(
              children: <Widget>[
                for (final item in items)
                  Expanded(
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 10,
                        color: colors.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SimpleBarGridPainter extends CustomPainter {
  const _SimpleBarGridPainter({required this.gridColor});

  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.75;
    for (final frac in const <double>[0.25, 0.62, 0.99]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_SimpleBarGridPainter oldDelegate) =>
      oldDelegate.gridColor != gridColor;
}

/// Grafik radial kelopak membulat 4 sektor dengan aura inti lembut dan medali
/// logomark Hiqeo di pusat, dapat diketuk per sektor untuk melihat detail.
class TerrainDistributionCard extends StatefulWidget {
  const TerrainDistributionCard({
    super.key,
    required this.distribution,
  });

  final TerrainDistribution distribution;

  @override
  State<TerrainDistributionCard> createState() =>
      _TerrainDistributionCardState();
}

class _TerrainDistributionCardState extends State<TerrainDistributionCard> {
  int? _selectedIndex;

  List<DonutSliceData> _buildSlices(
    TerrainDistribution d,
    HiqeoAnalyticsColors analytics,
  ) =>
      <DonutSliceData>[
        DonutSliceData(
          label: 'Menanjak',
          shortLabel: 'Tanjakan',
          detailHint: 'Kemiringan di atas +3%',
          value: d.uphillSeconds.toDouble(),
          valueText: formatDuration(d.uphillSeconds),
          percentText: '${d.uphillPct.round()}%',
          color: analytics.zoneClimb,
        ),
        DonutSliceData(
          label: 'Datar',
          shortLabel: 'Datar',
          detailHint: 'Kemiringan -3% sampai +3%',
          value: d.flatSeconds.toDouble(),
          valueText: formatDuration(d.flatSeconds),
          percentText: '${d.flatPct.round()}%',
          color: analytics.zoneFlat,
        ),
        DonutSliceData(
          label: 'Menurun',
          shortLabel: 'Turunan',
          detailHint: 'Kemiringan di bawah -3%',
          value: d.downhillSeconds.toDouble(),
          valueText: formatDuration(d.downhillSeconds),
          percentText: '${d.downhillPct.round()}%',
          color: analytics.zoneDescent,
        ),
        DonutSliceData(
          label: 'Berhenti',
          shortLabel: 'Istirahat',
          detailHint: 'Jeda & istirahat di jalur',
          value: d.stoppedSeconds.toDouble(),
          valueText: formatDuration(d.stoppedSeconds),
          percentText: '${d.stoppedPct.round()}%',
          color: analytics.zoneStop,
        ),
      ];

  int _dominantIndex(List<DonutSliceData> slices) {
    var bestIdx = 0;
    var bestVal = -1.0;
    for (var i = 0; i < slices.length; i++) {
      if (slices[i].value > bestVal) {
        bestVal = slices[i].value;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  void _selectSector(int idx) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectedIndex = idx;
    });
  }

  void _handleChartTap(TapUpDetails details, double dialSize) {
    final center = Offset(dialSize / 2, dialSize / 2);
    final delta = details.localPosition - center;
    final dist = delta.distance;
    if (dist < 22 || dist > dialSize / 2) return;
    // Sektor 0 berada di atas (-pi/2), masing-masing 90 derajat searah jarum jam.
    var angle = math.atan2(delta.dy, delta.dx) + (3 * math.pi / 4);
    while (angle < 0) {
      angle += 2 * math.pi;
    }
    final idx = ((angle / (math.pi / 2)).floor()) % 4;
    _selectSector(idx);
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final d = widget.distribution;
    final slices = _buildSlices(d, analytics);
    final activeIdx = (_selectedIndex ?? _dominantIndex(slices)).clamp(0, 3);
    final activeSlice = slices[activeIdx];

    return Column(
      key: const ValueKey<String>('history-terrain-donut-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            Expanded(
              child: Text(
                'Distribusi waktu & medan',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                ),
              ),
            ),
            Text(
              formatDuration(d.totalSeconds),
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w700,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          d.usedSummaryFallback
              ? 'Diperkirakan dari ringkasan elevasi sesi. Ketuk kelopak untuk detail durasi.'
              : 'Ketuk salah satu sektor kelopak untuk membaca proporsi dan durasinya.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 18),
        if (!d.hasData)
          Text(
            'Durasi sesi belum cukup untuk memecah distribusi waktu medan.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          )
        else ...<Widget>[
          LayoutBuilder(
            builder: (context, constraints) {
              final dialSize = math.min(constraints.maxWidth, 268.0).clamp(
                    210.0,
                    268.0,
                  );
              return Center(
                child: GestureDetector(
                  key: const ValueKey<String>('terrain-radial-petal-chart'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => _handleChartTap(details, dialSize),
                  child: SizedBox(
                    width: dialSize,
                    height: dialSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _RadialPetalChartPainter(
                                slices: slices,
                                selectedIndex: activeIdx,
                                isDark: prism.isDark,
                                coreWarmColor: analytics.acwrHighRisk,
                                canvasColor: colors.background,
                                textPrimary: colors.textPrimary,
                                textSecondary: colors.textSecondary,
                                hairline: colors.hairline,
                              ),
                            ),
                          ),
                        ),
                        // Label persen & nama sektor di dalam tiap kelopak
                        for (var i = 0; i < 4; i++)
                          _PetalLabelPosition(
                            index: i,
                            dialSize: dialSize,
                            percentText: slices[i].percentText,
                            label: slices[i].label,
                            selected: i == activeIdx,
                            textPrimary: colors.textPrimary,
                            textSecondary: colors.textSecondary,
                            onTap: () => _selectSector(i),
                          ),
                        // Medali logomark Hiqeo di pusat
                        Container(
                          key: const ValueKey<String>(
                            'terrain-radial-center-medallion',
                          ),
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: prism.isDark
                                ? const Color(0xFF141B29)
                                : colors.surface,
                            border: Border.all(
                              color: colors.hairline,
                              width: 1.0,
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: prism.isDark
                                    ? const Color(0x55000000)
                                    : const Color(0x180F172A),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Center(
                            child: HiqeoLogo(size: 22),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          // Strip detail sektor aktif (Open Canvas, dipisahkan hairline)
          Container(
            key: const ValueKey<String>('terrain-radial-active-detail'),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: colors.hairline, width: 0.75),
                bottom: BorderSide(color: colors.hairline, width: 0.75),
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: activeSlice.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        activeSlice.label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: activeSlice.color,
                        ),
                      ),
                      if (activeSlice.detailHint != null)
                        Text(
                          activeSlice.detailHint!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      activeSlice.percentText,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.textPrimary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                    Text(
                      activeSlice.valueText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Selector cepat 4 sektor agar mudah dijangkau ibu jari & screen reader
          Row(
            children: <Widget>[
              for (var i = 0; i < slices.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == activeIdx,
                    label:
                        '${slices[i].label} ${slices[i].percentText} ${slices[i].valueText}',
                    child: InkWell(
                      key: ValueKey<String>('terrain-sector-btn-$i'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _selectSector(i),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: slices[i].color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    slices[i].label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 11,
                                      fontWeight: i == activeIdx
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: i == activeIdx
                                          ? slices[i].color
                                          : colors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              slices[i].valueText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10.5,
                                fontWeight: i == activeIdx
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: i == activeIdx
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                                fontFeatures: kHiqeoTabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PetalLabelPosition extends StatelessWidget {
  const _PetalLabelPosition({
    required this.index,
    required this.dialSize,
    required this.percentText,
    required this.label,
    required this.selected,
    required this.textPrimary,
    required this.textSecondary,
    required this.onTap,
  });

  final int index;
  final double dialSize;
  final String percentText;
  final String label;
  final bool selected;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final angle = -math.pi / 2 + index * (math.pi / 2);
    final labelRadius = dialSize * 0.345;
    final cx = dialSize / 2 + math.cos(angle) * labelRadius;
    final cy = dialSize / 2 + math.sin(angle) * labelRadius;
    const boxW = 74.0;
    const boxH = 44.0;

    return Positioned(
      left: cx - boxW / 2,
      top: cy - boxH / 2,
      width: boxW,
      height: boxH,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              percentText,
              maxLines: 1,
              style: TextStyle(
                fontSize: selected ? 15.5 : 14.0,
                fontWeight: FontWeight.w800,
                color: textPrimary,
                height: 1.1,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? textPrimary : textSecondary,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadialPetalChartPainter extends CustomPainter {
  const _RadialPetalChartPainter({
    required this.slices,
    required this.selectedIndex,
    required this.isDark,
    required this.coreWarmColor,
    required this.canvasColor,
    required this.textPrimary,
    required this.textSecondary,
    required this.hairline,
  });

  final List<DonutSliceData> slices;
  final int selectedIndex;
  final bool isDark;
  final Color coreWarmColor;
  final Color canvasColor;
  final Color textPrimary;
  final Color textSecondary;
  final Color hairline;

  Path _buildRoundedPetalPath({
    required Offset center,
    required double innerR,
    required double outerR,
    required double startAngle,
    required double sweepAngle,
    required double cornerRadius,
  }) {
    final endAngle = startAngle + sweepAngle;
    final outerArcPad = (cornerRadius / outerR).clamp(0.02, sweepAngle * 0.25);
    final innerArcPad =
        ((cornerRadius * 0.55) / innerR).clamp(0.02, sweepAngle * 0.25);

    final pInnerStart = Offset(
      center.dx + (innerR + cornerRadius * 0.4) * math.cos(startAngle),
      center.dy + (innerR + cornerRadius * 0.4) * math.sin(startAngle),
    );
    final pOuterStartPre = Offset(
      center.dx + (outerR - cornerRadius) * math.cos(startAngle),
      center.dy + (outerR - cornerRadius) * math.sin(startAngle),
    );
    final pOuterStartCorner = Offset(
      center.dx + outerR * math.cos(startAngle),
      center.dy + outerR * math.sin(startAngle),
    );
    final pOuterStartArc = Offset(
      center.dx + outerR * math.cos(startAngle + outerArcPad),
      center.dy + outerR * math.sin(startAngle + outerArcPad),
    );
    final pOuterEndCorner = Offset(
      center.dx + outerR * math.cos(endAngle),
      center.dy + outerR * math.sin(endAngle),
    );
    final pOuterEndPost = Offset(
      center.dx + (outerR - cornerRadius) * math.cos(endAngle),
      center.dy + (outerR - cornerRadius) * math.sin(endAngle),
    );
    final pInnerEndPre = Offset(
      center.dx + (innerR + cornerRadius * 0.4) * math.cos(endAngle),
      center.dy + (innerR + cornerRadius * 0.4) * math.sin(endAngle),
    );
    final pInnerEndCorner = Offset(
      center.dx + innerR * math.cos(endAngle),
      center.dy + innerR * math.sin(endAngle),
    );
    final pInnerEndArc = Offset(
      center.dx + innerR * math.cos(endAngle - innerArcPad),
      center.dy + innerR * math.sin(endAngle - innerArcPad),
    );
    final pInnerStartCorner = Offset(
      center.dx + innerR * math.cos(startAngle),
      center.dy + innerR * math.sin(startAngle),
    );

    final path = Path()
      ..moveTo(pInnerStart.dx, pInnerStart.dy)
      ..lineTo(pOuterStartPre.dx, pOuterStartPre.dy)
      ..quadraticBezierTo(
        pOuterStartCorner.dx,
        pOuterStartCorner.dy,
        pOuterStartArc.dx,
        pOuterStartArc.dy,
      )
      ..arcTo(
        Rect.fromCircle(center: center, radius: outerR),
        startAngle + outerArcPad,
        sweepAngle - outerArcPad * 2,
        false,
      )
      ..quadraticBezierTo(
        pOuterEndCorner.dx,
        pOuterEndCorner.dy,
        pOuterEndPost.dx,
        pOuterEndPost.dy,
      )
      ..lineTo(pInnerEndPre.dx, pInnerEndPre.dy)
      ..quadraticBezierTo(
        pInnerEndCorner.dx,
        pInnerEndCorner.dy,
        pInnerEndArc.dx,
        pInnerEndArc.dy,
      )
      ..arcTo(
        Rect.fromCircle(center: center, radius: innerR),
        endAngle - innerArcPad,
        -(sweepAngle - innerArcPad * 2),
        false,
      )
      ..quadraticBezierTo(
        pInnerStartCorner.dx,
        pInnerStartCorner.dy,
        pInnerStart.dx,
        pInnerStart.dy,
      )
      ..close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = math.min(size.width, size.height) * 0.485;
    final innerR = 26.0;
    if (outerR <= innerR + 12) return;

    final maxVal = slices.fold<double>(
      1.0,
      (prev, s) => math.max(prev, s.value),
    );
    final total = slices.fold<double>(0.0, (sum, s) => sum + s.value);

    const sectorSweep = math.pi / 2;
    const gapRad = 0.055;

    for (var i = 0; i < slices.length && i < 4; i++) {
      final slice = slices[i];
      final isSelected = i == selectedIndex;
      final startAngle = -3 * math.pi / 4 + i * sectorSweep + gapRad / 2;
      final sweep = sectorSweep - gapRad;

      final petalPath = _buildRoundedPetalPath(
        center: center,
        innerR: innerR,
        outerR: outerR,
        startAngle: startAngle,
        sweepAngle: sweep,
        cornerRadius: 14.0,
      );

      // Dasar kelopak lembut kontras dengan kanvas
      final petalFill = isDark
          ? Colors.white.withValues(alpha: isSelected ? 0.095 : 0.055)
          : Colors.white.withValues(alpha: isSelected ? 0.96 : 0.84);
      canvas.drawPath(
        petalPath,
        Paint()
          ..color = petalFill
          ..style = PaintingStyle.fill,
      );

      // Aura inti lembut yang memancar keluar proporsional terhadap persentase
      final share = total > 0 ? (slice.value / maxVal).clamp(0.0, 1.0) : 0.0;
      if (share > 0.01) {
        final auraRadius = innerR + (outerR - innerR) * (0.28 + 0.56 * share);
        final coreWarm = coreWarmColor;
        final outerAura = slice.color;
        final alphaScale = isSelected ? 1.0 : 0.72;

        canvas.save();
        canvas.clipPath(petalPath);
        final auraRect = Rect.fromCircle(center: center, radius: auraRadius);
        canvas.drawCircle(
          center,
          auraRadius,
          Paint()
            ..shader = RadialGradient(
              colors: <Color>[
                coreWarm.withValues(alpha: (isDark ? 0.62 : 0.54) * alphaScale),
                outerAura.withValues(
                  alpha: (isDark ? 0.50 : 0.46) * alphaScale,
                ),
                outerAura.withValues(alpha: 0.0),
              ],
              stops: const <double>[0.18, 0.64, 1.0],
            ).createShader(auraRect),
        );
        canvas.restore();
      }

      // Garis tepi kelopak aktif agar fokus pilihan jelas
      canvas.drawPath(
        petalPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 1.5 : 0.75
          ..color = isSelected
              ? slice.color.withValues(alpha: isDark ? 0.85 : 0.75)
              : hairline,
      );
    }
  }

  @override
  bool shouldRepaint(_RadialPetalChartPainter oldDelegate) =>
      oldDelegate.slices != slices ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.isDark != isDark ||
      oldDelegate.canvasColor != canvasColor;
}

/// Split Pace & Elevasi (GAP) bergaya Open Canvas dengan lebar batang proporsional
/// untuk sesi pendek (<1 km) dan tombol ikon Perluas/Ringkas untuk sesi panjang.
class KmPaceSplitCard extends StatelessWidget {
  const KmPaceSplitCard({
    super.key,
    required this.splitReport,
    this.compact = false,
    this.expanded = false,
    this.onToggleExpand,
  });

  final KmSplitReport splitReport;
  final bool compact;
  final bool expanded;
  final VoidCallback? onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);
    final splits = splitReport.splits;
    final avgGap = splitReport.averageGapSecondsPerKm;
    final collapseThreshold = compact ? 4 : 6;
    final canExpand = splits.length > collapseThreshold && onToggleExpand != null;
    final visibleSplits = (!expanded && splits.length > collapseThreshold)
        ? splits.take(collapseThreshold).toList(growable: false)
        : splits;

    return Column(
      key: const ValueKey<String>('history-km-split-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Text(
                compact ? 'Split Pace & GAP' : 'Split pace & elevasi (GAP)',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: compact ? 14 : 16,
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (canExpand)
              Tooltip(
                message: expanded ? 'Ringkas' : 'Lihat semua split',
                child: Semantics(
                  button: true,
                  label: expanded
                      ? 'Ringkas grafik split'
                      : 'Perluas grafik split',
                  child: InkWell(
                    key: const ValueKey<String>('history-km-split-expand-btn'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      unawaited(HapticFeedback.selectionClick());
                      onToggleExpand!();
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              expanded ? 'Ringkas' : 'Semua (${splits.length})',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: colors.textSecondary,
                                fontFeatures: kHiqeoTabularFigures,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              expanded
                                  ? LucideIcons.minimize2
                                  : LucideIcons.maximize2,
                              size: 14,
                              color: colors.textPrimary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (avgGap != null) ...<Widget>[
          const SizedBox(height: 3),
          Row(
            children: <Widget>[
              Container(
                width: 12,
                height: 2,
                decoration: BoxDecoration(
                  color: analytics.gapSeries,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: 'GAP rata-rata ',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: compact ? 11.5 : 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                      TextSpan(
                        text: formatPace(avgGap),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: compact ? 11.5 : 12,
                          fontWeight: FontWeight.w700,
                          color: analytics.gapSeries,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        if (!splitReport.hasData)
          Text(
            splitReport.pacingConsistencyNote,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: colors.textSecondary,
              height: 1.45,
            ),
          )
        else ...<Widget>[
          _KmSplitChartBox(
            splits: visibleSplits,
            averageGap: avgGap,
            compact: compact && !expanded,
          ),
          if (!expanded && splits.length > collapseThreshold) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              'Menampilkan $collapseThreshold dari ${splits.length} split',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            splitReport.pacingConsistencyNote,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: colors.textSecondary,
              height: 1.45,
            ),
          ),
        ],
      ],
    );
  }
}

class _KmSplitChartBox extends StatelessWidget {
  const _KmSplitChartBox({
    required this.splits,
    required this.averageGap,
    this.compact = false,
  });

  final List<KmSplitEntry> splits;
  final double? averageGap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);

    var maxPace = 1.0;
    for (final s in splits) {
      maxPace = math.max(maxPace, s.paceSecondsPerKm);
    }
    if (averageGap != null) {
      maxPace = math.max(maxPace, averageGap!);
    }
    maxPace *= 1.15;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : 160.0;
        final slotMinW = compact ? 42.0 : 52.0;
        final barMaxW = compact ? 20.0 : 26.0;
        final needsScroll = splits.length * slotMinW > availW;
        final chartWidth = needsScroll ? splits.length * slotMinW : availW;
        final slotW = needsScroll
            ? slotMinW
            : math.min(
                availW / math.max(1, splits.length),
                compact ? 56.0 : 68.0,
              );
        final barStageHeight = compact ? 114.0 : 128.0;

        final barColumns = <Widget>[
          for (final split in splits)
            SizedBox(
              width: slotW,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      '+${split.elevationGainM.round()}m',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: compact ? 9 : 10,
                        fontWeight: FontWeight.w700,
                        color: analytics.zoneClimb,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      formatPaceValueShort(split.paceSecondsPerKm),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: compact ? 9.5 : 10,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: barMaxW),
                          child: FractionallySizedBox(
                            heightFactor: (split.paceSecondsPerKm / maxPace)
                                .clamp(0.14, 0.94),
                            widthFactor: 0.78,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6),
                                  bottom: Radius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ];

        final axisLabels = <Widget>[
          for (final split in splits)
            SizedBox(
              width: slotW,
              child: Text(
                split.label.replaceAll('KM ', 'K'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: compact ? 10 : 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
        ];

        final rowAlign = splits.length <= 2
            ? MainAxisAlignment.start
            : MainAxisAlignment.spaceBetween;

        final chartContent = SizedBox(
          width: chartWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                height: barStageHeight,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _GapReferenceLinePainter(
                      averageGap: averageGap,
                      maxPace: maxPace,
                      lineColor: analytics.gapSeries,
                      gridColor: colors.hairline,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: rowAlign,
                      children: barColumns,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: rowAlign,
                children: axisLabels,
              ),
            ],
          ),
        );

        if (needsScroll) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: chartContent,
          );
        }
        return chartContent;
      },
    );
  }

  static String formatPaceValueShort(double secondsPerKm) {
    final total = secondsPerKm.round();
    final min = total ~/ 60;
    final sec = (total % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }
}

class _GapReferenceLinePainter extends CustomPainter {
  const _GapReferenceLinePainter({
    required this.averageGap,
    required this.maxPace,
    required this.lineColor,
    required this.gridColor,
  });

  final double? averageGap;
  final double maxPace;
  final Color lineColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const topReserve = 34.0;
    const bottomReserve = 1.0;
    final plotHeight = math.max(10.0, size.height - topReserve - bottomReserve);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.75;
    for (final frac in const <double>[0.25, 0.62, 1.0]) {
      final y = topReserve + plotHeight * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final gap = averageGap;
    if (gap == null || maxPace <= 0) return;

    final ratio = (gap / maxPace).clamp(0.05, 0.95);
    final gapY = topReserve + plotHeight * (1.0 - ratio);

    final dashPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, gapY),
        Offset(math.min(x + 5, size.width), gapY),
        dashPaint,
      );
      x += 10;
    }
  }

  @override
  bool shouldRepaint(_GapReferenceLinePainter oldDelegate) =>
      oldDelegate.averageGap != averageGap ||
      oldDelegate.maxPace != maxPace ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor;
}

/// Pemulihan Energi & Hidrasi bergaya Open Canvas (tanpa border & tonal surface).
class RecoveryHydrationCard extends StatelessWidget {
  const RecoveryHydrationCard({
    super.key,
    required this.recovery,
    this.compact = false,
  });

  final RecoveryHydrationEstimate recovery;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey<String>('history-recovery-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          compact ? 'Energi & Hidrasi' : 'Pemulihan energi & hidrasi',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: compact ? 14 : 16,
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        if (compact) ...<Widget>[
          _OpenMetricPair(
            label: 'Perkiraan energi',
            value: '${groupDigits(recovery.totalKcal.round())} kkal',
            compact: true,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 0.75, thickness: 0.75, color: colors.hairline),
          ),
          _OpenMetricPair(
            label: 'Pengganti cairan',
            value: '${groupDigits(recovery.fluidReplacementMl)} ml',
            compact: true,
          ),
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _OpenMetricPair(
                    label: 'Perkiraan energi',
                    value: '${groupDigits(recovery.totalKcal.round())} kkal',
                  ),
                ),
                VerticalDivider(
                  width: 24,
                  thickness: 0.75,
                  color: colors.hairline,
                ),
                Expanded(
                  child: _OpenMetricPair(
                    label: 'Pengganti cairan',
                    value: '${groupDigits(recovery.fluidReplacementMl)} ml',
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        Text(
          recovery.recoveryNote,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            color: colors.textSecondary,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

class _OpenMetricPair extends StatelessWidget {
  const _OpenMetricPair({
    required this.label,
    required this.value,
    this.compact = false,
  });

  final String label;
  final String value;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: compact ? 10.5 : 11.5,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: compact ? 15.5 : 17.5,
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
      ],
    );
  }
}

/// ACWR 7 hr vs 28 hr bergaya Open Canvas horizontal:
/// rasio + pita spektrum zona di kiri, 4 batang mingguan di kanan.
class AcwrLoadCard extends StatelessWidget {
  const AcwrLoadCard({
    super.key,
    required this.report,
    this.selected = false,
    this.onTap,
    this.showExplanation = false,
  });

  final AcwrReport report;
  final bool selected;
  final VoidCallback? onTap;
  final bool showExplanation;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);
    final statusColor = switch (report.zone) {
      AcwrZone.highRisk => analytics.acwrHighRisk,
      AcwrZone.elevated => analytics.acwrElevated,
      AcwrZone.optimal => analytics.acwrOptimal,
      AcwrZone.recovery => analytics.acwrRecovery,
      AcwrZone.insufficientData => colors.textSecondary,
    };

    return _OpenCanvasModule(
      key: const ValueKey<String>('analytics-acwr-card'),
      selected: selected,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Beban latihan 7 hr vs 28 hr (ACWR)',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              // Kiri: angka rasio + status + pita spektrum zona
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      report.ratio == null
                          ? '-'
                          : formatDecimal(report.ratio!, digits: 2),
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                        height: 1.05,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      report.zoneLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _AcwrSpectrumBar(
                      ratio: report.ratio,
                      indicatorColor: colors.textPrimary,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          '0,8',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: colors.textSecondary,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                        Text(
                          '1,3',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: colors.textSecondary,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                        Text(
                          '1,5+',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: colors.textSecondary,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              // Kanan: 4 batang mingguan
              Expanded(
                flex: 6,
                child: RepaintBoundary(
                  key: const ValueKey<String>('acwr-chart-boundary'),
                  child: HiqeoBarChart(
                    height: 104,
                    maxBarWidth: 20,
                    items: <BarChartItemData>[
                      for (var i = 0; i < report.weeklyBuckets.length; i++)
                        BarChartItemData(
                          label: report.weeklyBuckets[i].label,
                          value: report.weeklyBuckets[i].loadScore,
                          topValueLabel: report.weeklyBuckets[i].loadScore
                              .toStringAsFixed(0),
                          color: i == report.weeklyBuckets.length - 1
                              ? statusColor
                              : colors.primary.withValues(alpha: 0.45),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (showExplanation) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              report.explanation,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AcwrSpectrumBar extends StatelessWidget {
  const _AcwrSpectrumBar({
    required this.ratio,
    required this.indicatorColor,
  });

  final double? ratio;
  final Color indicatorColor;

  @override
  Widget build(BuildContext context) {
    final analytics = HiqeoAnalyticsColors.of(context);
    final normalized = ratio == null ? null : (ratio! / 2.0).clamp(0.03, 0.97);
    return SizedBox(
      height: 12,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          return Stack(
            alignment: Alignment.centerLeft,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 6,
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        flex: 40,
                        child: ColoredBox(color: analytics.acwrRecovery),
                      ),
                      Expanded(
                        flex: 25,
                        child: ColoredBox(color: analytics.acwrOptimal),
                      ),
                      Expanded(
                        flex: 10,
                        child: ColoredBox(color: analytics.acwrElevated),
                      ),
                      Expanded(
                        flex: 25,
                        child: ColoredBox(color: analytics.acwrHighRisk),
                      ),
                    ],
                  ),
                ),
              ),
              if (normalized != null)
                Positioned(
                  left: (w * normalized - 3).clamp(0.0, math.max(0.0, w - 6)),
                  child: Container(
                    width: 6,
                    height: 12,
                    decoration: BoxDecoration(
                      color: indicatorColor,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Beban turun jalur (eksentrik) bergaya Open Canvas, mendukung mode 2 kolom.
class EccentricDownhillCard extends StatelessWidget {
  const EccentricDownhillCard({
    super.key,
    required this.report,
    this.compact = false,
    this.selected = false,
    this.onTap,
    this.showExplanation = true,
  });

  final EccentricDownhillReport report;
  final bool compact;
  final bool selected;
  final VoidCallback? onTap;
  final bool showExplanation;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);

    return _OpenCanvasModule(
      key: const ValueKey<String>('analytics-eccentric-card'),
      selected: selected,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            compact ? 'Beban turun (eksentrik)' : 'Beban turun jalur (eksentrik)',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: compact ? 13 : 15,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            report.kneeLoadLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 10),
          _OpenMetricPair(
            label: 'Elevasi turun',
            value: '-${groupDigits(report.totalElevationLossM.round())} m',
            compact: compact,
          ),
          const SizedBox(height: 8),
          _OpenMetricPair(
            label: 'Laju turun',
            value: report.avgDescentSpeedMPerHour == null
                ? '-'
                : '${report.avgDescentSpeedMPerHour!.round()} m/jam',
            compact: compact,
          ),
          if (report.bars.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            HiqeoBarChart(
              height: compact ? 78 : 112,
              maxBarWidth: compact ? 14 : 22,
              items: <BarChartItemData>[
                for (final bar in report.bars.take(compact ? 4 : 6))
                  BarChartItemData(
                    label: bar.label,
                    value: bar.elevationLossM,
                    topValueLabel: '-${bar.elevationLossM.round()}',
                    color: analytics.zoneDescent,
                  ),
              ],
            ),
          ],
          if (showExplanation) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              report.guidance,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Kecepatan vertikal (VAM) & Zona ketinggian bergaya Open Canvas, mendukung mode 2 kolom.
class AltitudeVamCard extends StatelessWidget {
  const AltitudeVamCard({
    super.key,
    required this.report,
    this.fallbackVamMPerHour,
    this.compact = false,
    this.selected = false,
    this.onTap,
    this.showExplanation = true,
  });

  final AltitudeVamReport report;
  final double? fallbackVamMPerHour;
  final bool compact;
  final bool selected;
  final VoidCallback? onTap;
  final bool showExplanation;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);
    final effectiveVam = report.steepVamMPerHour ?? fallbackVamMPerHour;
    final slices = <DonutSliceData>[
      DonutSliceData(
        label: '<2.000 mdpl (rendah)',
        shortLabel: '<2.000 m',
        value: report.below2000Seconds.toDouble(),
        valueText: formatDuration(report.below2000Seconds),
        percentText: '${report.below2000Pct.round()}%',
        color: analytics.altitudeLow,
      ),
      DonutSliceData(
        label: '2.000-2.500 mdpl (transisi)',
        shortLabel: '2-2,5k m',
        value: report.between2000And2500Seconds.toDouble(),
        valueText: formatDuration(report.between2000And2500Seconds),
        percentText: '${report.between2000And2500Pct.round()}%',
        color: analytics.altitudeMid,
      ),
      DonutSliceData(
        label: '>2.500 mdpl (waspada AMS)',
        shortLabel: '>2.500 m',
        value: report.above2500Seconds.toDouble(),
        valueText: formatDuration(report.above2500Seconds),
        percentText: '${report.above2500Pct.round()}%',
        color: analytics.altitudeHigh,
      ),
    ];

    return _OpenCanvasModule(
      key: const ValueKey<String>('analytics-altitude-vam-card'),
      selected: selected,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            compact ? 'VAM & Zona Ketinggian' : 'Zona ketinggian & kecepatan naik (VAM)',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: compact ? 13 : 15,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (effectiveVam == null)
            Text(
              '- m/jam',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                DotMatrixText(
                  '${effectiveVam.round()}',
                  dotSize: compact ? 1.85 : 2.1,
                  dotGap: 0.7,
                  letterSpacing: 1.6,
                  color: colors.primary,
                  semanticLabel: '${effectiveVam.round()} m/jam',
                ),
                const SizedBox(width: 4),
                Text(
                  'm/jam',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          if (!report.hasAltitudeData)
            Text(
              'Ketinggian GPS belum tersedia pada sesi terpilih.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: compact ? 11 : 12,
                color: colors.textSecondary,
              ),
            )
          else
            RepaintBoundary(
              key: const ValueKey<String>('vam-donut-boundary'),
              child: HiqeoDonutChart(
                compact: compact,
                slices: slices,
                centerValue: effectiveVam == null
                    ? formatDuration(report.totalAltitudeSeconds)
                    : '${effectiveVam.round()}',
                centerLabel: effectiveVam == null ? 'GPS' : 'VAM',
              ),
            ),
          if (showExplanation) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              report.vamNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Indeks penurunan ritme (Fatigue Drift GAP) bergaya Open Canvas, mendukung mode 2 kolom.
class FatigueDriftCard extends StatelessWidget {
  const FatigueDriftCard({
    super.key,
    required this.report,
    this.compact = false,
    this.selected = false,
    this.onTap,
    this.showExplanation = true,
  });

  final FatigueDriftReport report;
  final bool compact;
  final bool selected;
  final VoidCallback? onTap;
  final bool showExplanation;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);
    final drift = report.driftPercent;

    return _OpenCanvasModule(
      key: const ValueKey<String>('analytics-fatigue-drift-card'),
      selected: selected,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            compact
                ? 'Penurunan ritme (Fatigue Drift)'
                : 'Indeks penurunan ritme (Fatigue Drift GAP)',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: compact ? 13 : 15,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            drift == null
                ? 'Belum cukup'
                : '${drift >= 0 ? '+' : '-'}${formatDecimal(drift.abs(), digits: 1)}%',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontSize: compact ? 22 : 26,
              color: drift == null
                  ? colors.textSecondary
                  : (drift >= 12
                      ? analytics.statCaution
                      : analytics.statPositive),
              fontWeight: FontWeight.w800,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
          if (report.hasData) ...<Widget>[
            const SizedBox(height: 10),
            _OpenMetricPair(
              label: 'GAP paruh awal',
              value: formatPace(report.firstHalfGapSecPerKm!),
              compact: compact,
            ),
            const SizedBox(height: 8),
            _OpenMetricPair(
              label: 'GAP paruh akhir',
              value: formatPace(report.secondHalfGapSecPerKm!),
              compact: compact,
            ),
          ] else ...<Widget>[
            const SizedBox(height: 8),
            Text(
              'Butuh sesi >= 500 m dengan GPS lengkap.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: compact ? 11 : 12,
                color: colors.textSecondary,
              ),
            ),
          ],
          if (showExplanation) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              report.guidance,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
