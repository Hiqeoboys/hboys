import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../kartu/domain/kartu_data.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../tracking/presentation/tracking_view_data.dart';
import 'widgets/history_maplibre_view.dart';

/// Fullscreen 2D History Map (MapLibre GL JS with instant Default Topo <-> Satellite toggle).
///
/// Opens above [FloatingPrismDock] via `rootNavigator: true` with a minimalist
/// Liquid Glass HUD, automatic Start-to-Finish replay, camera auto-unlock on
/// user touch, and offline local-route fallback badge.
class HistoryFullscreenMapPage extends StatefulWidget {
  const HistoryFullscreenMapPage({
    super.key,
    required this.session,
    required this.points,
    this.maxElevationM,
    this.avgPaceSecPerKm,
    this.initialSatellite = false,
  });

  final TrackingSession session;
  final List<KartuGeoPoint> points;
  final double? maxElevationM;
  final double? avgPaceSecPerKm;
  final bool initialSatellite;

  @override
  State<HistoryFullscreenMapPage> createState() =>
      _HistoryFullscreenMapPageState();
}

class _HistoryFullscreenMapPageState extends State<HistoryFullscreenMapPage> {
  final HistoryMapLibreController _mapController = HistoryMapLibreController();
  final ValueNotifier<double> _progressNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> _playingNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _offlineNotifier = ValueNotifier<bool>(false);

  late bool _isSatellite;

  @override
  void initState() {
    super.initState();
    _isSatellite = widget.initialSatellite;
  }

  @override
  void dispose() {
    unawaited(_mapController.destroyMap());
    _progressNotifier.dispose();
    _playingNotifier.dispose();
    _offlineNotifier.dispose();
    super.dispose();
  }

  void _toggleBasemap() {
    final next = !_isSatellite;
    setState(() => _isSatellite = next);
    unawaited(_mapController.setSatellite(next));
  }

  void _replay() {
    _progressNotifier.value = 0.0;
    _playingNotifier.value = true;
    unawaited(_mapController.replay());
  }

  String _formatDuration(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final isDark = prism.isDark;
    final s = widget.session;
    final isJogging = s.isJogging;
    final accent = isJogging ? const Color(0xFF10B981) : const Color(0xFFF97316);

    final distKm = (s.distanceM / 1000).clamp(0.0, 999.0);
    final title = (s.mountainName?.trim().isNotEmpty == true)
        ? s.mountainName!.trim()
        : ((s.trailName?.trim().isNotEmpty == true)
            ? s.trailName!.trim()
            : (isJogging ? 'Catatan Jogging' : 'Pendakian Gunung'));
    final middleLabel = isJogging ? 'Pace rata-rata' : 'Elevasi maks';
    final middleValue = isJogging
        ? (widget.avgPaceSecPerKm != null
            ? '${formatPaceValue(widget.avgPaceSecPerKm!)} /km'
            : '- /km')
        : (widget.maxElevationM != null
            ? '${formatElevationValue(widget.maxElevationM!)} mdpl'
            : '-');

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0E1624) : const Color(0xFFE8EEF5),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          HistoryMapLibreView(
            key: const ValueKey<String>('history-fullscreen-maplibre'),
            controller: _mapController,
            points: widget.points,
            isJogging: isJogging,
            initialSatellite: widget.initialSatellite,
            interactive: true,
            autoPlayReplay: true,
            fallbackMountainSeed: (widget.maxElevationM ?? 3145).round(),
            onProgressChanged: (progress, playing) {
              _progressNotifier.value = progress;
              _playingNotifier.value = playing;
            },
            onOfflineChanged: (offline) {
              _offlineNotifier.value = offline;
            },
            onBasemapChanged: (sat) {
              if (mounted && _isSatellite != sat) {
                setState(() => _isSatellite = sat);
              }
            },
          ),

          // Minimalist Liquid Glass HUD Top Bar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        _GlassSurface(
                          isDark: isDark,
                          borderRadius: 22,
                          child: Semantics(
                            button: true,
                            label: 'Kembali',
                            child: InkWell(
                              key: const ValueKey<String>('fullscreen-map-back'),
                              borderRadius: BorderRadius.circular(22),
                              onTap: () => Navigator.of(context).pop(),
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: Icon(
                                  LucideIcons.chevronLeft,
                                  size: 20,
                                  color: prism.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        _GlassSurface(
                          isDark: isDark,
                          borderRadius: 22,
                          child: InkWell(
                            key: const ValueKey<String>('fullscreen-map-replay'),
                            borderRadius: BorderRadius.circular(22),
                            onTap: _replay,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      LucideIcons.rotateCcw,
                                      size: 15,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Putar Ulang',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: prism.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _GlassSurface(
                          isDark: isDark,
                          borderRadius: 22,
                          fillColor: _isSatellite
                              ? (isDark
                                  ? accent.withValues(alpha: 0.24)
                                  : const Color(0xFFEFF6FF))
                              : null,
                          borderColor: _isSatellite ? accent : null,
                          child: Semantics(
                            button: true,
                            selected: _isSatellite,
                            label: _isSatellite
                                ? 'Mode satelit aktif, ketuk untuk peta default'
                                : 'Peta default aktif, ketuk untuk mode satelit',
                            child: InkWell(
                              key: const ValueKey<String>(
                                'fullscreen-map-layers',
                              ),
                              borderRadius: BorderRadius.circular(22),
                              onTap: _toggleBasemap,
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: Icon(
                                  LucideIcons.layers,
                                  size: 19,
                                  color:
                                      _isSatellite ? accent : prism.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: _offlineNotifier,
                      builder: (context, offline, _) {
                        if (!offline) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: _GlassSurface(
                            isDark: isDark,
                            borderRadius: 18,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  LucideIcons.wifiOff,
                                  size: 13.5,
                                  color: prism.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Offline · Memuat jalur lokal',
                                  key: const ValueKey<String>(
                                    'fullscreen-map-offline-label',
                                  ),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: prism.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Thin Bottom Liquid Glass Summary Card + Journey Animation Progress Bar
          Positioned(
            left: 16,
            right: 16,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _GlassSurface(
                  isDark: isDark,
                  borderRadius: 24,
                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                color: prism.textPrimary,
                              ),
                            ),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: _playingNotifier,
                            builder: (context, playing, _) {
                              if (!playing) return const SizedBox.shrink();
                              return Container(
                                margin: const EdgeInsets.only(left: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(
                                    alpha: isDark ? 0.18 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Memutar jalur',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _HudMetric(
                              label: 'Jarak',
                              value:
                                  '${distKm.toStringAsFixed(1).replaceAll('.', ',')} km',
                              textPrimary: prism.textPrimary,
                              textSecondary: prism.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: _HudMetric(
                              label: middleLabel,
                              value: middleValue,
                              textPrimary: prism.textPrimary,
                              textSecondary: prism.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: _HudMetric(
                              label: 'Durasi',
                              value: _formatDuration(s.movingSeconds),
                              textPrimary: prism.textPrimary,
                              textSecondary: prism.textSecondary,
                              alignEnd: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ValueListenableBuilder<double>(
                        valueListenable: _progressNotifier,
                        builder: (context, progress, _) {
                          final pct = (progress * 100).round().clamp(0, 100);
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: SizedBox(
                                  height: 4,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: <Widget>[
                                      ColoredBox(
                                        color: prism.textPrimary
                                            .withValues(alpha: 0.12),
                                      ),
                                      FractionallySizedBox(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: progress.clamp(0.0, 1.0),
                                        child: ColoredBox(color: accent),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: <Widget>[
                                  Text(
                                    'Animasi perjalanan',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: prism.textSecondary,
                                    ),
                                  ),
                                  Text(
                                    '$pct%',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: prism.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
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

class _GlassSurface extends StatelessWidget {
  const _GlassSurface({
    required this.isDark,
    required this.borderRadius,
    required this.child,
    this.padding,
    this.fillColor,
    this.borderColor,
  });

  final bool isDark;
  final double borderRadius;
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? fillColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final fill = fillColor ??
        (isDark ? const Color(0xCC111827) : const Color(0xD9FFFFFF));
    final border = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.16)
            : const Color(0x260F172A));

    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: border, width: 1.0),
      ),
      child: child,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: content,
      ),
    );
  }
}

class _HudMetric extends StatelessWidget {
  const _HudMetric({
    required this.label,
    required this.value,
    required this.textPrimary,
    required this.textSecondary,
    this.alignEnd = false,
  });

  final String label;
  final String value;
  final Color textPrimary;
  final Color textSecondary;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: textPrimary,
          ),
        ),
      ],
    );
  }
}
