import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/brand/app_brand.dart';
import '../../../../core/ui/prism/prism.dart';
import '../../../../design/tokens.dart';
import '../../../../design/typography.dart';
import '../../../../design/widgets/hiqeo_logo.dart';
import '../../../history/presentation/widgets/history_route_tile_preview.dart';
import '../../../kartu/domain/kartu_data.dart';
import '../../../map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import '../../domain/annual_recap.dart';
import '../../domain/plus_format.dart';

/// Varian kartu Dek Story 9:16 siap bagikan untuk Rekap Tahunan.
enum RecapStoryVariant {
  summary('Ringkasan'),
  archetype('Arketipe'),
  perspectiveRoute('Perspektif & Rute');

  const RecapStoryVariant(this.label);
  final String label;
}

/// Konten Rekap Tahunan bergaya Open Canvas (borderless, tanpa tonal surface di
/// luar kartu gradien hero) yang mengikuti tema Terang/Gelap aplikasi.
class AnnualRecapCard extends StatefulWidget {
  const AnnualRecapCard({
    super.key,
    required this.recap,
    required this.hideLocations,
    required this.peakBadgesEnabled,
    this.mapKey,
    this.isSatellite = false,
    this.onSatelliteChanged,
    this.onShareReplayVideo,
    this.exportingVideo = false,
    this.videoProgress = 0.0,
    this.compactForStory = false,
    this.transparentCanvas = false,
    this.animateGradient = true,
  });

  final AnnualRecap recap;
  final bool hideLocations;
  final bool peakBadgesEnabled;
  final GlobalKey<HiqeoRoute3DMapViewState>? mapKey;
  final bool isSatellite;
  final ValueChanged<bool>? onSatelliteChanged;
  final VoidCallback? onShareReplayVideo;
  final bool exportingVideo;
  final double videoProgress;
  final bool compactForStory;
  final bool transparentCanvas;
  final bool animateGradient;

  @override
  State<AnnualRecapCard> createState() => _AnnualRecapCardState();
}

class _AnnualRecapCardState extends State<AnnualRecapCard> {
  int? _selectedMonthIndex;

  static const List<String> _monthShortNames = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  int _peakMonthIndex() {
    var bestIdx = 0;
    var bestVal = -1;
    for (var i = 0; i < widget.recap.monthlySessionCounts.length; i++) {
      if (widget.recap.monthlySessionCounts[i] > bestVal) {
        bestVal = widget.recap.monthlySessionCounts[i];
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final recap = widget.recap;
    final hideLocations = widget.hideLocations;
    final activeMonth = (_selectedMonthIndex ?? _peakMonthIndex()).clamp(0, 11);
    final activeMonthCount = activeMonth < recap.monthlySessionCounts.length
        ? recap.monthlySessionCounts[activeMonth]
        : 0;
    final activeMonthDist = activeMonth < recap.monthlyDistanceM.length
        ? recap.monthlyDistanceM[activeMonth]
        : 0.0;

    return Container(
      color: widget.transparentCanvas ? Colors.transparent : Colors.transparent,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 1. Hero Gradien Dot-Matrix + Badge Status Pengguna
          HiqeoGradientCard(
            key: const ValueKey<String>('recap-hero-card'),
            palette: HiqeoMeshPaletteId.solsticeGold,
            borderRadius: 26,
            animate: widget.animateGradient,
            padding: const EdgeInsets.all(20),
            child: Builder(
              builder: (cardCtx) {
                final fg = HiqeoGradientCard.foregroundFor(cardCtx);
                final fgSub = HiqeoGradientCard.secondaryForegroundFor(cardCtx);
                final chipFill = HiqeoGradientCard.chipFillFor(cardCtx);
                final chipBorder = HiqeoGradientCard.chipBorderFor(cardCtx);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Rekap ${recap.year}',
                              maxLines: 1,
                              style: theme.textTheme.displayMedium?.copyWith(
                                fontSize: 34,
                                height: 1.05,
                                letterSpacing: -1.0,
                                color: fg,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          key: const ValueKey<String>('recap-status-badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: chipFill,
                            borderRadius:
                                BorderRadius.circular(HiqeoRadius.pill),
                            border: Border.all(color: chipBorder),
                          ),
                          child: Text(
                            recap.statusBadgeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                              color: fg,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: _BigStat(
                            digits: '${recap.sessionCount}',
                            unit: '',
                            label: 'Sesi',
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
                    const SizedBox(height: 14),
                    Text(
                      '${formatDuration(recap.movingSeconds)} bergerak · ${groupDigits(recap.totalSteps)} langkah',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: fgSub,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 26),

          // 2. Arketipe Pendaki Tahun Ini + 3 Bukti Kebiasaan Nyata
          Column(
            key: const ValueKey<String>('recap-archetype-section'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'ARKETIPE TAHUN INI',
                style: HiqeoTypography.overline(colors.textSecondary),
              ),
              const SizedBox(height: 6),
              Text(
                recap.archetype.title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                recap.archetype.tagline,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                  height: 1.4,
                ),
              ),
              if (recap.archetype.evidences.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                for (final ev in recap.archetype.evidences)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            ev,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),

          const HiqeoOpenCanvasDivider(verticalSpacing: 26),

          // 3. Peta Rute Tahun Ini (Mapbox 2D Default/Satelit + Putar Rute, atau kanvas anonim)
          _RecapRouteMapSection(
            key: const ValueKey<String>('recap-route-map-section'),
            recap: recap,
            hideLocations: hideLocations,
            mapKey: widget.mapKey,
            isSatellite: widget.isSatellite,
            onSatelliteChanged: widget.onSatelliteChanged,
            onShareReplayVideo: widget.onShareReplayVideo,
            exportingVideo: widget.exportingVideo,
            videoProgress: widget.videoProgress,
          ),

          const HiqeoOpenCanvasDivider(verticalSpacing: 26),

          // 4. Perspektif Vertikal + Total Langkah & Energi Tahunan
          Column(
            key: const ValueKey<String>('recap-vertical-perspective'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'PERSPEKTIF VERTIKAL',
                style: HiqeoTypography.overline(colors.textSecondary),
              ),
              const SizedBox(height: 6),
              Text(
                recap.verticalPerspective.summaryLabel,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: SizedBox(
                  height: 8,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ColoredBox(color: colors.hairline),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor:
                            recap.verticalPerspective.ratio.clamp(0.04, 1.0),
                        child: ColoredBox(color: prism.accentTeal),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _RecapStatCell(
                        label: 'Total langkah',
                        value: groupDigits(recap.totalSteps),
                        sub: 'sepanjang ${recap.year}',
                      ),
                    ),
                    VerticalDivider(
                      width: 22,
                      thickness: 0.75,
                      color: colors.hairline,
                    ),
                    Expanded(
                      child: _RecapStatCell(
                        label: 'Total energi',
                        value: '${groupDigits(recap.totalCaloriesKcal)} kkal',
                        sub: formatDuration(recap.movingSeconds),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const HiqeoOpenCanvasDivider(verticalSpacing: 26),

          // 5. Perbandingan Tahun Sebelumnya
          _ComparisonOpenSection(recap: recap),

          const HiqeoOpenCanvasDivider(verticalSpacing: 26),

          // 6. Ritme Bulanan (12 batang interaktif + streak terbaik & hari favorit)
          RepaintBoundary(
            key: const ValueKey<String>('recap-monthly-rhythm'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'RITME BULANAN',
                        style: HiqeoTypography.overline(colors.textSecondary),
                      ),
                    ),
                    Text(
                      '${_monthShortNames[activeMonth]}: $activeMonthCount sesi · ${formatKm(activeMonthDist)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _InteractiveMonthlyBars(
                  counts: recap.monthlySessionCounts,
                  selectedMonth: activeMonth,
                  onSelectMonth: (idx) {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() => _selectedMonthIndex = idx);
                  },
                ),
                const SizedBox(height: 14),
                IntrinsicHeight(
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _RecapStatCell(
                          label: 'Streak terbaik',
                          value: '${recap.bestMonthStreak} bulan',
                          sub: '${recap.activeMonthCount} bulan aktif',
                        ),
                      ),
                      VerticalDivider(
                        width: 22,
                        thickness: 0.75,
                        color: colors.hairline,
                      ),
                      Expanded(
                        child: _RecapStatCell(
                          label: 'Hari favorit',
                          value: recap.favoriteDayName ?? '-',
                          sub: recap.favoriteDayCount > 0
                              ? '${recap.favoriteDayCount} sesi'
                              : 'Belum dominan',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (recap.destinations.isNotEmpty) ...<Widget>[
            const HiqeoOpenCanvasDivider(verticalSpacing: 26),
            // 7. Koleksi Puncak / Destinasi Tahun Ini
            Column(
              key: const ValueKey<String>('recap-destinations-section'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'KOLEKSI DESTINASI ${recap.year}',
                        style: HiqeoTypography.overline(colors.textSecondary),
                      ),
                    ),
                    Text(
                      '${recap.destinations.length} lokasi',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (var i = 0;
                    i < math.min(recap.destinations.length, 6);
                    i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 0.75,
                      color: colors.hairline,
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            hideLocations
                                ? 'Destinasi #${i + 1}'
                                : recap.destinations[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (recap.destinations[i].maxElevationM != null) ...<Widget>[
                          Text(
                            '${groupDigits(recap.destinations[i].maxElevationM!.round())} mdpl',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              fontWeight: FontWeight.w600,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Text(
                          '${recap.destinations[i].visits}x',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],

          const HiqeoOpenCanvasDivider(verticalSpacing: 26),

          // 8. Grid Pencapaian 2x2 (Open Canvas dengan hairline)
          Column(
            key: const ValueKey<String>('recap-achievements-2x2'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'PENCAPAIAN ${recap.year}',
                style: HiqeoTypography.overline(colors.textSecondary),
              ),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _RecapStatCell(
                        label: 'Titik tertinggi',
                        value: recap.highestAltitudeM == null
                            ? 'Belum tercatat'
                            : '${groupDigits(recap.highestAltitudeM!.round())} mdpl',
                        sub: hideLocations
                            ? (recap.highestAltitudeAtUtc != null
                                ? formatDayMonth(recap.highestAltitudeAtUtc!)
                                : 'Lokasi disembunyikan')
                            : (recap.highestDestinationName ??
                                (recap.highestAltitudeAtUtc != null
                                    ? formatDayMonth(
                                        recap.highestAltitudeAtUtc!,
                                      )
                                    : 'GPS')),
                      ),
                    ),
                    VerticalDivider(
                      width: 22,
                      thickness: 0.75,
                      color: colors.hairline,
                    ),
                    Expanded(
                      child: _RecapStatCell(
                        label: 'Sesi terberat',
                        value: recap.hardestAtUtc == null
                            ? '-'
                            : formatDayMonth(recap.hardestAtUtc!),
                        sub: recap.hardestAtUtc == null
                            ? 'Belum ada'
                            : '${formatKm(recap.hardestDistanceM)} · +${recap.hardestElevationGainM.round()} m',
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Divider(
                  height: 0.75,
                  thickness: 0.75,
                  color: colors.hairline,
                ),
              ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _RecapStatCell(
                        label: 'Jarak terjauh',
                        value: recap.longestDistanceM > 0
                            ? formatKm(recap.longestDistanceM)
                            : '-',
                        sub: recap.longestAtUtc != null
                            ? formatDayMonth(recap.longestAtUtc!)
                            : 'Satu sesi',
                      ),
                    ),
                    VerticalDivider(
                      width: 22,
                      thickness: 0.75,
                      color: colors.hairline,
                    ),
                    Expanded(
                      child: _RecapStatCell(
                        label: 'Puncak tercapai',
                        value: '${recap.summitCount}',
                        sub: '${recap.destinations.length} destinasi unik',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          Row(
            children: <Widget>[
              const HiqeoLogo(size: 16),
              const SizedBox(width: HiqeoSpacing.xs),
              Text(
                '${AppBrand.lockup} · ${recap.year}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.textSecondary,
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

/// Kanvas ekspor Dek Story 9:16 ketat (360x640 logis -> 1080x1920 px pada rasio 3x)
/// dengan 3 varian: Ringkasan, Arketipe, dan Perspektif & Rute.
class AnnualRecapStoryExportCanvas extends StatelessWidget {
  const AnnualRecapStoryExportCanvas({
    super.key,
    required this.recap,
    required this.hideLocations,
    required this.peakBadgesEnabled,
    this.variant = RecapStoryVariant.summary,
    this.mapSnapshotBytes,
    this.isSatellite = false,
  });

  final AnnualRecap recap;
  final bool hideLocations;
  final bool peakBadgesEnabled;
  final RecapStoryVariant variant;
  final Uint8List? mapSnapshotBytes;
  final bool isSatellite;

  static const double aspectRatio = 9 / 16;
  static const double logicalWidth = 360.0;
  static const double logicalHeight = 640.0;

  @override
  Widget build(BuildContext context) {
    const dark = HiqeoColors.dark;
    final theme = Theme.of(context);
    return SizedBox(
      key: const ValueKey<String>('recap-story-export-canvas'),
      width: logicalWidth,
      height: logicalHeight,
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: ColoredBox(
          color: dark.background,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const Positioned.fill(
                child: HiqeoMicroDotGrid(dotColor: Color(0x1AF5F7FA)),
              ),
              Padding(
                // Margin aman atas/bawah untuk UI Instagram Story, Reels, & TikTok.
                padding: const EdgeInsets.fromLTRB(24, 38, 24, 34),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const HiqeoLogo(
                          size: 18,
                          brightnessOverride: Brightness.dark,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${AppBrand.lockup} · REKAP ${recap.year}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: dark.textSecondary,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          variant.label.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: dark.textSecondary,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Expanded(
                      child: switch (variant) {
                        RecapStoryVariant.summary => _buildSummaryBody(theme),
                        RecapStoryVariant.archetype =>
                          _buildArchetypeBody(theme),
                        RecapStoryVariant.perspectiveRoute =>
                          _buildPerspectiveRouteBody(theme),
                      },
                    ),
                    const SizedBox(height: 16),
                    Divider(height: 0.75, thickness: 0.75, color: dark.hairline),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            hideLocations
                                ? 'Lokasi disembunyikan'
                                : recap.statusBadgeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 10.5,
                              color: dark.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${recap.sessionCount} sesi · ${formatKm(recap.distanceM)}',
                          maxLines: 1,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: dark.textPrimary,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryBody(ThemeData theme) {
    const dark = HiqeoColors.dark;
    const prismDark = HiqeoPrismTheme.obsidian;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HiqeoGradientCard(
          palette: HiqeoMeshPaletteId.solsticeGold,
          brightnessOverride: Brightness.dark,
          borderRadius: 24,
          animate: false,
          padding: const EdgeInsets.all(20),
          child: Builder(
            builder: (cardCtx) {
              final fg = HiqeoGradientCard.foregroundFor(cardCtx);
              final fgSub = HiqeoGradientCard.secondaryForegroundFor(cardCtx);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Rekap ${recap.year}',
                      maxLines: 1,
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 32,
                        height: 1.05,
                        color: fg,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    recap.statusBadgeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: fgSub,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _BigStat(
                          digits: '${recap.sessionCount}',
                          unit: '',
                          label: 'Sesi',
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
                          label: 'Naik',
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
        const SizedBox(height: 22),
        IntrinsicHeight(
          child: Row(
            children: <Widget>[
              Expanded(
                child: _StoryMetricTile(
                  label: 'TOTAL LANGKAH',
                  value: groupDigits(recap.totalSteps),
                  theme: theme,
                ),
              ),
              VerticalDivider(width: 20, thickness: 0.75, color: dark.hairline),
              Expanded(
                child: _StoryMetricTile(
                  label: 'TITIK TERTINGGI',
                  value: recap.highestAltitudeM == null
                      ? '-'
                      : '${groupDigits(recap.highestAltitudeM!.round())} mdpl',
                  theme: theme,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Divider(height: 0.75, thickness: 0.75, color: dark.hairline),
        ),
        IntrinsicHeight(
          child: Row(
            children: <Widget>[
              Expanded(
                child: _StoryMetricTile(
                  label: 'WAKTU BERGERAK',
                  value: formatDuration(recap.movingSeconds),
                  theme: theme,
                ),
              ),
              VerticalDivider(width: 20, thickness: 0.75, color: dark.hairline),
              Expanded(
                child: _StoryMetricTile(
                  label: 'TOTAL ENERGI',
                  value: '${groupDigits(recap.totalCaloriesKcal)} kkal',
                  theme: theme,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'RITME 12 BULAN',
          style: HiqeoTypography.overline(dark.textSecondary)
              .copyWith(fontSize: 9.5),
        ),
        const SizedBox(height: 10),
        _StoryMonthlyMiniBars(
          counts: recap.monthlySessionCounts,
          accent: prismDark.accentTeal,
        ),
        const Spacer(),
        Text(
          recap.verticalPerspective.summaryLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            color: dark.primary,
            fontWeight: FontWeight.w800,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Arketipe: ${recap.archetype.title} · Streak terbaik ${recap.bestMonthStreak} bln',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: dark.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildArchetypeBody(ThemeData theme) {
    const dark = HiqeoColors.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HiqeoGradientCard(
          palette: HiqeoMeshPaletteId.solsticeGold,
          brightnessOverride: Brightness.dark,
          borderRadius: 24,
          animate: false,
          padding: const EdgeInsets.all(22),
          child: Builder(
            builder: (cardCtx) {
              final fg = HiqeoGradientCard.foregroundFor(cardCtx);
              final fgSub = HiqeoGradientCard.secondaryForegroundFor(cardCtx);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'ARKETIPE PENDAKI ${recap.year}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: fgSub,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    recap.archetype.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontSize: 30,
                      color: fg,
                      height: 1.08,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    recap.archetype.tagline,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: fgSub,
                      height: 1.4,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'BUKTI KEBIASAAN NYATA',
          style: HiqeoTypography.overline(dark.textSecondary)
              .copyWith(fontSize: 10),
        ),
        const SizedBox(height: 12),
        for (final ev in recap.archetype.evidences)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF4F1EA),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    ev,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13.5,
                      height: 1.42,
                      color: dark.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const Spacer(),
        Divider(height: 0.75, thickness: 0.75, color: dark.hairline),
        const SizedBox(height: 16),
        IntrinsicHeight(
          child: Row(
            children: <Widget>[
              Expanded(
                child: _StoryMetricTile(
                  label: 'STREAK TERBAIK',
                  value: '${recap.bestMonthStreak} bulan',
                  theme: theme,
                ),
              ),
              VerticalDivider(width: 20, thickness: 0.75, color: dark.hairline),
              Expanded(
                child: _StoryMetricTile(
                  label: 'HARI FAVORIT',
                  value: recap.favoriteDayName ?? '-',
                  theme: theme,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPerspectiveRouteBody(ThemeData theme) {
    const dark = HiqeoColors.dark;
    const prismDark = HiqeoPrismTheme.obsidian;
    final hasGeo = recap.hardestRouteGeoPoints.length >= 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'PERSPEKTIF VERTIKAL',
          style: HiqeoTypography.overline(dark.textSecondary)
              .copyWith(fontSize: 10),
        ),
        const SizedBox(height: 6),
        Text(
          recap.verticalPerspective.summaryLabel,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 22,
            height: 1.15,
            fontWeight: FontWeight.w800,
            color: dark.textPrimary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 6,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ColoredBox(color: dark.hairline),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: recap.verticalPerspective.ratio.clamp(0.05, 1.0),
                  child: ColoredBox(color: prismDark.accentTeal),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '+${groupDigits(recap.elevationGainM.round())} m elevasi · ${groupDigits(recap.totalCaloriesKcal)} kkal',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: dark.textSecondary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: !hideLocations && mapSnapshotBytes != null
                ? Image.memory(
                    mapSnapshotBytes!,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  )
                : (!hideLocations && hasGeo)
                    ? HistoryRouteTilePreview(
                        points: recap.hardestRouteGeoPoints,
                        isSatellite: isSatellite,
                        showEndpoints: true,
                      )
                    : _AnonymousRouteSilhouetteCanvas(
                        route: recap.route,
                        dark: true,
                        showEndpoints: !hideLocations,
                      ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          hideLocations
              ? 'Rute terberat tahun ini · Lokasi disembunyikan'
              : '${recap.hardestTitle ?? 'Sesi terberat'} · ${formatKm(recap.hardestDistanceM)} · +${recap.hardestElevationGainM.round()} m',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: dark.textPrimary,
            fontWeight: FontWeight.w700,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            children: <Widget>[
              Expanded(
                child: _StoryMetricTile(
                  label: 'JARAK TERJAUH',
                  value: recap.longestDistanceM > 0
                      ? formatKm(recap.longestDistanceM)
                      : '-',
                  theme: theme,
                ),
              ),
              VerticalDivider(width: 20, thickness: 0.75, color: dark.hairline),
              Expanded(
                child: _StoryMetricTile(
                  label: 'PUNCAK TERCAPAI',
                  value: '${recap.summitCount} puncak',
                  theme: theme,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StoryMetricTile extends StatelessWidget {
  const _StoryMetricTile({
    required this.label,
    required this.value,
    required this.theme,
  });

  final String label;
  final String value;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    const dark = HiqeoColors.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: HiqeoTypography.overline(dark.textSecondary)
              .copyWith(fontSize: 9.5),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 18,
              color: dark.textPrimary,
              fontWeight: FontWeight.w800,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

class _StoryMonthlyMiniBars extends StatelessWidget {
  const _StoryMonthlyMiniBars({
    required this.counts,
    required this.accent,
  });

  final List<int> counts;
  final Color accent;

  static const List<String> _letters = <String>[
    'J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D',
  ];

  @override
  Widget build(BuildContext context) {
    const dark = HiqeoColors.dark;
    var maxCount = 1;
    var peakIdx = 0;
    for (var i = 0; i < 12; i++) {
      final v = i < counts.length ? counts[i] : 0;
      if (v > maxCount) {
        maxCount = v;
        peakIdx = i;
      }
    }
    return SizedBox(
      height: 54,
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
                      height: 6.0 +
                          28.0 *
                              ((i < counts.length ? counts[i] : 0) / maxCount),
                      decoration: BoxDecoration(
                        color: (i == peakIdx &&
                                i < counts.length &&
                                counts[i] > 0)
                            ? accent
                            : ((i < counts.length ? counts[i] : 0) > 0
                                ? dark.primary.withValues(alpha: 0.72)
                                : dark.hairline),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _letters[i],
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: dark.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecapRouteMapSection extends StatefulWidget {
  const _RecapRouteMapSection({
    super.key,
    required this.recap,
    required this.hideLocations,
    this.mapKey,
    this.isSatellite = false,
    this.onSatelliteChanged,
    this.onShareReplayVideo,
    this.exportingVideo = false,
    this.videoProgress = 0.0,
  });

  final AnnualRecap recap;
  final bool hideLocations;
  final GlobalKey<HiqeoRoute3DMapViewState>? mapKey;
  final bool isSatellite;
  final ValueChanged<bool>? onSatelliteChanged;
  final VoidCallback? onShareReplayVideo;
  final bool exportingVideo;
  final double videoProgress;

  @override
  State<_RecapRouteMapSection> createState() => _RecapRouteMapSectionState();
}

class _RecapRouteMapSectionState extends State<_RecapRouteMapSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _playbackController;
  double? _scrubProgress;

  @override
  void initState() {
    super.initState();
    _playbackController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    )
      ..addListener(_onPlaybackTick)
      ..addStatusListener(_onPlaybackStatus);
  }

  @override
  void dispose() {
    _playbackController.removeListener(_onPlaybackTick);
    _playbackController.removeStatusListener(_onPlaybackStatus);
    _playbackController.dispose();
    super.dispose();
  }

  void _onPlaybackTick() {
    if (!mounted) return;
    setState(() {
      _scrubProgress = _playbackController.value;
    });
  }

  void _onPlaybackStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed) {
      setState(() {
        _scrubProgress = 1.0;
      });
    }
  }

  void _togglePlayback() {
    unawaited(HapticFeedback.selectionClick());
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _scrubProgress = (_scrubProgress == null || _scrubProgress! >= 1.0)
            ? 0.5
            : 1.0;
      });
      return;
    }
    if (_playbackController.isAnimating) {
      _playbackController.stop();
      setState(() {});
      return;
    }
    if (_playbackController.value >= 0.99 || _scrubProgress == null) {
      _playbackController.value = 0.0;
    }
    unawaited(_playbackController.forward());
    setState(() {});
  }

  void _resetPlayback() {
    unawaited(HapticFeedback.selectionClick());
    _playbackController.stop();
    _playbackController.value = 0.0;
    setState(() => _scrubProgress = null);
  }

  KartuGeoPoint? _pointAtProgress(List<KartuGeoPoint> pts, double? progress) {
    if (progress == null || pts.length < 2) return null;
    final t = progress.clamp(0.0, 1.0);
    final scaled = t * (pts.length - 1);
    final idx = scaled.floor().clamp(0, pts.length - 2);
    final frac = (scaled - idx).clamp(0.0, 1.0);
    final a = pts[idx];
    final b = pts[idx + 1];
    final alt = (a.altitudeM != null && b.altitudeM != null)
        ? a.altitudeM! + (b.altitudeM! - a.altitudeM!) * frac
        : (a.altitudeM ?? b.altitudeM);
    return KartuGeoPoint(
      lat: a.lat + (b.lat - a.lat) * frac,
      lon: a.lon + (b.lon - a.lon) * frac,
      altitudeM: alt,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final recap = widget.recap;
    final hideLocations = widget.hideLocations;
    final pts = recap.hardestRouteGeoPoints;
    final hasGeo = pts.length >= 2;
    final hasRoute = hasGeo || (recap.route != null && recap.route!.length >= 2);
    final isPlaying = _playbackController.isAnimating;
    final isScrubbing = _scrubProgress != null;
    final progress = _scrubProgress?.clamp(0.0, 1.0);
    final activePoint = hasGeo ? _pointAtProgress(pts, progress) : null;
    final activeEndIdx = (hasGeo && progress != null)
        ? (progress * (pts.length - 1)).round().clamp(0, pts.length - 1)
        : null;
    final hasProgressiveHighlight =
        activeEndIdx != null && activeEndIdx >= 1 && progress! < 0.995;

    final analytics = HiqeoAnalyticsColors.of(context);
    final routeAccent = analytics.seriesHiking;
    final activeAccent = analytics.seriesHiking;
    final liveDistM =
        isScrubbing ? recap.hardestDistanceM * progress! : recap.hardestDistanceM;
    final liveGainM = isScrubbing
        ? recap.hardestElevationGainM * progress!
        : recap.hardestElevationGainM;
    final pct = isScrubbing ? (progress! * 100).round().clamp(0, 100) : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'PETA RUTE TAHUN INI',
                style: HiqeoTypography.overline(colors.textSecondary),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                hideLocations
                    ? 'Jalur anonim'
                    : (recap.hardestTitle ?? 'Sesi terberat'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          hideLocations
              ? 'Label peta dan koordinat disembunyikan sesuai sakelar privasi.'
              : '${formatKm(recap.hardestDistanceM)} · +${groupDigits(recap.hardestElevationGainM.round())} m tanjakan',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(height: 12),
        if (!hasRoute)
          Text(
            'Titik GPS sesi terberat belum tersedia untuk menampilkan peta rute.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          )
        else ...<Widget>[
          if (hideLocations)
            SizedBox(
              key: const ValueKey<String>('recap-anonymous-route-canvas'),
              height: 176,
              child: _AnonymousRouteSilhouetteCanvas(
                route: recap.route,
                dark: prism.isDark,
                showEndpoints: false,
                activeProgress: progress,
              ),
            )
          else
            ClipRRect(
              key: const ValueKey<String>('recap-mapbox-route-view'),
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 228,
                child: hasGeo
                    ? HiqeoRoute3DMapView(
                        key: widget.mapKey,
                        points: pts,
                        height: 228,
                        showEndpoints: true,
                        interactive: true,
                        showControls: true,
                        hideMapWatermark: true,
                        showStyleLabelToggle: true,
                        show2D3DToggle: false,
                        allow3D: false,
                        keepAlive: true,
                        showResetButton: false,
                        initialSatellite: widget.isSatellite,
                        initial3D: false,
                        initialPitchDeg: 0.0,
                        initialBearingDeg: 0.0,
                        activePoint: activePoint,
                        activeProgress: progress,
                        highlightStartIndex: hasProgressiveHighlight ? 0 : null,
                        highlightEndIndex:
                            hasProgressiveHighlight ? activeEndIdx : null,
                        onStyleChanged: widget.onSatelliteChanged,
                        routeColor: routeAccent,
                        fallbackMountainSeed:
                            (recap.highestAltitudeM ?? 3145).round(),
                      )
                    : _AnonymousRouteSilhouetteCanvas(
                        route: recap.route,
                        dark: prism.isDark,
                        showEndpoints: true,
                        activeProgress: progress,
                      ),
              ),
            ),

          // Bilah progres animasi tipis saat memutar rute
          if (isScrubbing) ...<Widget>[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(
                height: 3.5,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ColoredBox(color: colors.hairline),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress!.clamp(0.0, 1.0),
                      child: ColoredBox(color: routeAccent),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),

          // Strip kontrol Putar Rute + Telemetri langsung + Video 9:16
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: prism.cardBorderSubtle,
                  width: 0.75,
                ),
              ),
            ),
            child: Row(
              children: <Widget>[
                Material(
                  color: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: isPlaying ? routeAccent : prism.cardBorderSubtle,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Semantics(
                    button: true,
                    label: isPlaying ? 'Jeda putar rute' : 'Putar rute',
                    child: InkWell(
                      key: const ValueKey<String>('recap-route-replay-btn'),
                      onTap: _togglePlayback,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 44,
                          minWidth: 44,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                isPlaying
                                    ? LucideIcons.pause
                                    : LucideIcons.play,
                                size: 13.5,
                                color: isPlaying
                                    ? activeAccent
                                    : prism.textPrimary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                isPlaying ? 'Jeda' : 'Putar rute',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: isPlaying
                                      ? activeAccent
                                      : prism.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isScrubbing
                        ? '${formatKm(liveDistM)} · +${liveGainM.round()} m · $pct%'
                        : 'Animasi jalur 2D',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: prism.textSecondary,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (isScrubbing)
                  Semantics(
                    button: true,
                    label: 'Ulang posisi rute',
                    child: InkWell(
                      key: const ValueKey<String>('recap-route-replay-reset'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: _resetPlayback,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 44,
                          minWidth: 44,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Center(
                            child: Text(
                              'Reset',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: activeAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (widget.onShareReplayVideo != null)
                  Material(
                    color: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(color: prism.cardBorderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Semantics(
                      button: true,
                      label: 'Bagikan replay sebagai video 9 banding 16',
                      child: InkWell(
                        key: const ValueKey<String>(
                          'recap-map-share-video-btn',
                        ),
                        onTap: widget.exportingVideo
                            ? null
                            : widget.onShareReplayVideo,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 44,
                            minWidth: 44,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  LucideIcons.video,
                                  size: 13.5,
                                  color: prism.accentTeal,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  widget.exportingVideo
                                      ? '${(widget.videoProgress * 100).round()}%'
                                      : 'Video 9:16',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: prism.textPrimary,
                                    fontFeatures: kHiqeoTabularFigures,
                                  ),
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
          ),
        ],
      ],
    );
  }
}

class _AnonymousRouteSilhouetteCanvas extends StatelessWidget {
  const _AnonymousRouteSilhouetteCanvas({
    required this.route,
    required this.dark,
    required this.showEndpoints,
    this.activeProgress,
  });

  final List<Offset>? route;
  final bool dark;
  final bool showEndpoints;
  final double? activeProgress;

  @override
  Widget build(BuildContext context) {
    final colors = dark ? HiqeoColors.dark : HiqeoColors.light;
    final pts = route;
    if (pts == null || pts.length < 2) {
      return Center(
        child: Text(
          'Jalur anonim belum tersedia',
          style: TextStyle(fontSize: 12, color: colors.textSecondary),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(color: colors.hairline, width: 0.75),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const padding = 16.0;
          final innerW = constraints.maxWidth - padding * 2;
          final innerH = constraints.maxHeight - padding * 2;
          final start = Offset(
            padding + pts.first.dx * innerW,
            padding + pts.first.dy * innerH,
          );
          final end = Offset(
            padding + pts.last.dx * innerW,
            padding + pts.last.dy * innerH,
          );
          return Stack(
            children: <Widget>[
              Positioned.fill(
                child: CustomPaint(
                  painter: _RecapRoutePainter(
                    route: pts,
                    color: colors.primary,
                    activeProgress: activeProgress,
                  ),
                ),
              ),
              if (showEndpoints) ...<Widget>[
                Positioned(
                  key: const ValueKey<String>('recap-start-marker'),
                  left: start.dx - 4.5,
                  top: start.dy - 4.5,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.primary,
                    ),
                  ),
                ),
                Positioned(
                  key: const ValueKey<String>('recap-end-marker'),
                  left: end.dx - 4.5,
                  top: end.dy - 4.5,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.background,
                      border: Border.all(color: colors.primary, width: 2),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RecapRoutePainter extends CustomPainter {
  const _RecapRoutePainter({
    required this.route,
    required this.color,
    this.activeProgress,
  });

  final List<Offset> route;
  final Color color;
  final double? activeProgress;

  @override
  void paint(Canvas canvas, Size size) {
    if (route.length < 2) return;
    const padding = 16.0;
    final width = size.width - padding * 2;
    final height = size.height - padding * 2;
    final pts = <Offset>[
      for (final p in route)
        Offset(padding + p.dx * width, padding + p.dy * height),
    ];

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final progress = activeProgress?.clamp(0.0, 1.0);
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: progress != null ? 0.28 : 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );

    if (progress != null) {
      const accent = Color(0xFFF97316);
      final scaled = progress * (pts.length - 1);
      final lastIdx = scaled.floor().clamp(0, pts.length - 1);
      final frac = (scaled - lastIdx).clamp(0.0, 1.0);
      final head = lastIdx < pts.length - 1
          ? Offset.lerp(pts[lastIdx], pts[lastIdx + 1], frac)!
          : pts.last;

      if (progress > 0.0) {
        final activePath = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (var i = 1; i <= lastIdx; i++) {
          activePath.lineTo(pts[i].dx, pts[i].dy);
        }
        activePath.lineTo(head.dx, head.dy);
        canvas.drawPath(
          activePath,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..isAntiAlias = true,
        );
      }

      canvas.drawCircle(
        head,
        9.5,
        Paint()..color = accent.withValues(alpha: 0.28),
      );
      canvas.drawCircle(head, 5.2, Paint()..color = Colors.white);
      canvas.drawCircle(head, 3.4, Paint()..color = accent);
    }
  }

  @override
  bool shouldRepaint(_RecapRoutePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.color != color ||
      oldDelegate.activeProgress != activeProgress;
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
            style: theme.textTheme.bodySmall?.copyWith(color: fgSub),
          ),
        ],
      ),
    );
  }
}

class _RecapStatCell extends StatelessWidget {
  const _RecapStatCell({
    required this.label,
    required this.value,
    required this.sub,
  });

  final String label;
  final String value;
  final String sub;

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
            fontSize: 11.5,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 11,
            color: colors.textSecondary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
      ],
    );
  }
}

class _ComparisonOpenSection extends StatelessWidget {
  const _ComparisonOpenSection({required this.recap});

  final AnnualRecap recap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final currentDistance = recap.distanceM;
    final previousDistance = recap.previousDistanceM;
    final distanceMax =
        currentDistance > previousDistance ? currentDistance : previousDistance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'DIBANDINGKAN ${recap.previousYear}',
                style: HiqeoTypography.overline(colors.textSecondary),
              ),
            ),
            Text(
              's.d. ${formatDayMonth(recap.comparisonEndLocal)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Jumlah sesi',
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        _ComparisonBarRow(
          year: recap.previousYear,
          value: '${recap.previousSessionCount}',
          fraction: AnnualRecap.barFraction(
            recap.previousSessionCount.toDouble(),
            recap.sessionCount.toDouble(),
          ),
        ),
        const SizedBox(height: 6),
        _ComparisonBarRow(
          year: recap.year,
          value: _sessionValue(recap),
          fraction: AnnualRecap.barFraction(
            recap.sessionCount.toDouble(),
            recap.previousSessionCount.toDouble(),
          ),
          active: true,
        ),
        const SizedBox(height: 14),
        Text(
          'Total jarak',
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        _ComparisonBarRow(
          year: recap.previousYear,
          value: previousDistance <= 0 ? '-' : formatKm(previousDistance),
          fraction: AnnualRecap.barFraction(previousDistance, distanceMax),
        ),
        const SizedBox(height: 6),
        _ComparisonBarRow(
          year: recap.year,
          value: formatKm(currentDistance),
          fraction: AnnualRecap.barFraction(currentDistance, distanceMax),
          active: true,
        ),
        if (recap.previousSessionCount == 0 &&
            recap.previousDistanceM <= 0) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Belum ada sesi ${recap.previousYear} di HP ini.',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11,
              color: colors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  String _sessionValue(AnnualRecap recap) {
    final delta = recap.sessionDelta;
    if (delta == 0) return '${recap.sessionCount}';
    final sign = delta > 0 ? '+' : '-';
    return '${recap.sessionCount} ($sign${delta.abs()})';
  }
}

class _ComparisonBarRow extends StatelessWidget {
  const _ComparisonBarRow({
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
    final colors = HiqeoColors.of(context);
    return Row(
      children: <Widget>[
        SizedBox(
          width: 38,
          child: Text(
            '$year',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
              fontSize: 11.5,
              fontFeatures: kHiqeoTabularFigures,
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
                  ColoredBox(color: colors.hairline),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: fraction,
                    child: ColoredBox(
                      color: active
                          ? colors.primary
                          : colors.primary.withValues(alpha: 0.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 74,
          child: Text(
            value,
            maxLines: 1,
            textAlign: TextAlign.right,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

class _InteractiveMonthlyBars extends StatelessWidget {
  const _InteractiveMonthlyBars({
    required this.counts,
    required this.selectedMonth,
    required this.onSelectMonth,
  });

  final List<int> counts;
  final int selectedMonth;
  final ValueChanged<int> onSelectMonth;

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
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    var maxCount = 1;
    for (var i = 0; i < 12; i++) {
      final v = i < counts.length ? counts[i] : 0;
      if (v > maxCount) maxCount = v;
    }

    return SizedBox(
      height: 74,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (var i = 0; i < 12; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selectedMonth,
                label: 'Bulan ${i + 1}, ${i < counts.length ? counts[i] : 0} sesi',
                child: InkWell(
                  key: ValueKey<String>('recap-month-bar-$i'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => onSelectMonth(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        Container(
                          height: 8.0 +
                              38.0 *
                                  ((i < counts.length ? counts[i] : 0) /
                                      maxCount),
                          decoration: BoxDecoration(
                            color: i == selectedMonth
                                ? prism.accentTeal
                                : ((i < counts.length ? counts[i] : 0) > 0
                                    ? colors.primary.withValues(alpha: 0.72)
                                    : colors.hairline),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _monthLetters[i],
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            fontWeight: i == selectedMonth
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: i == selectedMonth
                                ? colors.textPrimary
                                : colors.textSecondary,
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
    );
  }
}
