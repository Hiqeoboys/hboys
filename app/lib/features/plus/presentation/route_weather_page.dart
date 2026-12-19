import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/prism.dart';
import '../../../design/gooey/gooey_selector.dart';
import '../../../design/motion/visual_effect_policy.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/line_icons.dart';
import '../application/plus_navigation.dart';
import '../domain/plus_format.dart';
import '../domain/route_weather.dart';
import '../infrastructure/open_meteo_route_weather.dart';
import '../plus_content_dependencies.dart';
import 'widgets/plus_widgets.dart';

/// D2 Cuaca Rute.
///
/// Mengambil prakiraan nyata langsung dari perangkat via Open-Meteo API
/// (`https://api.open-meteo.com/v1/forecast`) dan
/// menyimpannya di cache lokal agar tetap terbaca saat offline di gunung.
class RouteWeatherPage extends StatefulWidget {
  const RouteWeatherPage({
    super.key,
    required this.routeName,
    this.routeContext,
    this.repository,
    this.cache,
    this.nowUtc,
  });

  final String routeName;
  final PlusRouteContext? routeContext;
  final RouteWeatherRepository? repository;
  final RouteWeatherCache? cache;
  final DateTime? nowUtc;

  static const Duration refreshInterval = RouteWeatherForecast.cacheTtl;

  @override
  State<RouteWeatherPage> createState() => _RouteWeatherPageState();
}

class _RouteWeatherPageState extends State<RouteWeatherPage> {
  RouteWeatherForecast? _forecast;
  bool _fromCache = false;
  bool _loading = true;
  String? _error;
  int _selectedDay = 0;

  String get _routeName {
    final name = widget.routeName.trim();
    return name.isEmpty ? 'Rute pendakian' : name;
  }

  String get _cacheKey => widget.routeContext?.weatherCacheKey ?? _routeName;

  DateTime get _nowUtc => widget.nowUtc ?? DateTime.now().toUtc();

  RouteWeatherRepository get _repository =>
      widget.repository ?? PlusContentDependencies.routeWeather;

  RouteWeatherCache get _cache =>
      widget.cache ?? PlusContentDependencies.weatherCache;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    RouteWeatherForecast? cached;
    try {
      cached = await _cache.read(_cacheKey);
      if (cached == null && _cacheKey != _routeName) {
        cached = await _cache.read(_routeName);
      }
    } catch (_) {
      cached = null;
    }
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _forecast = cached;
        _fromCache = true;
        _selectedDay = _selectedDay.clamp(0, cached!.days.length - 1);
      });
      final age = _nowUtc.difference(cached.fetchedAtUtc);
      if (!forceRefresh &&
          age >= Duration.zero &&
          age < RouteWeatherPage.refreshInterval) {
        setState(() => _loading = false);
        return;
      }
    }
    try {
      final repo = _repository;
      final nowLocal = _nowUtc.toLocal();
      final fresh =
          repo is OpenMeteoRouteWeatherRepository && widget.routeContext != null
              ? await repo.fetchForContext(
                  route: widget.routeContext!,
                  nowLocal: nowLocal,
                )
              : await repo.fetch(
                  routeName: _routeName,
                  nowLocal: nowLocal,
                );
      try {
        await _cache.write(fresh);
      } catch (_) {
        // Cache gagal ditulis; data tetap dipakai untuk sesi ini.
      }
      PlusContentDependencies.notifyWeatherUpdated(fresh);
      if (!mounted) return;
      setState(() {
        _forecast = fresh;
        _fromCache = false;
        _loading = false;
        _selectedDay = _selectedDay.clamp(0, fresh.days.length - 1);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is RouteWeatherUnavailable
            ? error.message
            : 'Cuaca rute belum dapat dimuat.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final forecast = _forecast;
    final day = forecast == null ||
            forecast.days.isEmpty ||
            _selectedDay >= forecast.days.length
        ? null
        : forecast.days[_selectedDay];

    return PlusScrollPage(
      topBar: PlusTopBar(
        title: 'Cuaca rute',
        subtitle: _routeName,
        onBack: () => Navigator.of(context).maybePop(),
      ),
      children: <Widget>[
        if (forecast == null)
          _emptyOrLoading()
        else ...<Widget>[
          _DayTabs(
            days: forecast.days,
            selected: day?.dateLocal,
            onChanged: (date) {
              final index = forecast.days.indexWhere(
                (item) => item.dateLocal == date,
              );
              if (index >= 0) {
                unawaited(HapticFeedback.selectionClick());
                setState(() => _selectedDay = index);
              }
            },
          ),
          const SizedBox(height: HiqeoSpacing.lg),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: day == null
                ? const SizedBox.shrink()
                : _DayContent(
                    key: ValueKey<String>(day.dateLocal.toIso8601String()),
                    forecast: forecast,
                    day: day,
                    dayIndex: _selectedDay,
                    nowLocal: _nowUtc.toLocal(),
                  ),
          ),
          const HiqeoOpenCanvasDivider(verticalSpacing: 26),
          _attribution(forecast),
          if (_loading) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: HiqeoSpacing.sm),
                Text(
                  'Memperbarui prakiraan...',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: HiqeoColors.of(context).textSecondary,
                      ),
                ),
              ],
            ),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.md),
            PlusNotice(
              icon: HiqeoIcons.warning,
              text: '$_error Data tersimpan tetap dipakai.',
            ),
          ],
        ],
      ],
    );
  }

  Widget _emptyOrLoading() {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    if (_loading) {
      final barColor = colors.hairline.withValues(alpha: 0.75);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 8),
          Container(
            height: 136,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.secondary.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  height: 11,
                  width: 120,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  height: 36,
                  width: 100,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 11,
                  width: 170,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          const HiqeoOpenCanvasDivider(verticalSpacing: 26),
          for (var i = 0; i < 3; i++) ...<Widget>[
            if (i > 0)
              Divider(height: 24, thickness: 0.75, color: colors.hairline),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Container(
                  height: 14,
                  width: 116,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Container(
                  height: 14,
                  width: 68,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: HiqeoSpacing.xl),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(
                'Memuat prakiraan cuaca rute...',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      );
    }
    return PlusEmptyState(
      icon: HiqeoIcons.cloud,
      title: 'Cuaca belum tersedia',
      message: _error ??
          'Prakiraan cuaca rute belum bisa dimuat. Periksa koneksi internet '
              'lalu coba lagi agar tersimpan untuk dipakai offline.',
      action: HiqeoButton(
        label: 'Coba lagi',
        variant: HiqeoButtonVariant.secondary,
        onPressed: () => unawaited(_load(forceRefresh: true)),
      ),
    );
  }

  Widget _attribution(RouteWeatherForecast forecast) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final String sourceText;
    if (forecast.isOfficial) {
      sourceText = 'Sumber: BMKG · perkiraan, bukan jaminan. Cuaca gunung '
          'dapat berubah cepat.';
    } else if (forecast.isOpenMeteo) {
      sourceText = 'Sumber: Open-Meteo · suhu puncak disesuaikan dengan '
          'ketinggian. Cuaca gunung dapat berubah cepat.';
    } else {
      sourceText = 'Menampilkan perkiraan cuaca lokal. Cuaca gunung dapat '
          'berubah sewaktu-waktu.';
    }
    final relativeAgo =
        formatRelativeUpdatedAgo(forecast.fetchedAtUtc, _nowUtc);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PlusNotice(
          icon: HiqeoIcons.cloud,
          text: sourceText,
        ),
        const SizedBox(height: HiqeoSpacing.sm),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '$relativeAgo · ${formatDate(forecast.fetchedAtUtc)} '
                '${formatClock(forecast.fetchedAtUtc.toLocal())}'
                '${_fromCache ? ' · tersimpan offline' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey<String>('weather-refresh-btn'),
              onPressed: _loading
                  ? null
                  : () {
                      unawaited(HapticFeedback.selectionClick());
                      unawaited(_load(forceRefresh: true));
                    },
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                minimumSize: const Size(44, 44),
              ),
              child: const Text('Perbarui'),
            ),
          ],
        ),
      ],
    );
  }
}

class _DayTabs extends StatelessWidget {
  const _DayTabs({
    required this.days,
    required this.selected,
    required this.onChanged,
  });

  final List<RouteWeatherDay> days;
  final DateTime? selected;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final selector = GooeySelector<DateTime>(
      key: const ValueKey('weather-day-tabs'),
      axis: Axis.horizontal,
      items: <GooeySelectorItem<DateTime>>[
        for (final day in days)
          GooeySelectorItem<DateTime>(
            value: day.dateLocal,
            semanticsLabel:
                '${formatDayDate(day.dateLocal)}, ${day.condition.label}',
            builder: (context, state) => Text(
              formatDayShort(day.dateLocal),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Color.lerp(
                      HiqeoColors.of(context).textSecondary,
                      HiqeoColors.of(context).onPrimary,
                      state.coverage,
                    ),
                  ),
            ),
          ),
      ],
      selected: selected ?? days.first.dateLocal,
      gap: 6,
      itemPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onChanged: onChanged,
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: selector,
    );
  }
}

class _DayContent extends StatefulWidget {
  const _DayContent({
    super.key,
    required this.forecast,
    required this.day,
    required this.dayIndex,
    required this.nowLocal,
  });

  final RouteWeatherForecast forecast;
  final RouteWeatherDay day;
  final int dayIndex;
  final DateTime nowLocal;

  @override
  State<_DayContent> createState() => _DayContentState();
}

class _DayContentState extends State<_DayContent> {
  String? _activeAlertId;
  int _selectedChartIndex = 0;
  int? _expandedPostIndex;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final forecast = widget.forecast;
    final day = widget.day;
    final dayIndex = widget.dayIndex;
    final nowLocal = widget.nowLocal;

    final activeSummary = forecast.daySummaryAt(
      dayIndex: dayIndex,
      nowLocal: nowLocal,
    );
    final upcoming24h = dayIndex == 0
        ? forecast.upcoming24HoursAt(nowLocal)
        : day.dayHours;
    final chartSeries = upcoming24h.length >= 2 ? upcoming24h : day.hours;
    final displayPosts = forecast.postsForDay(
      dayIndex: dayIndex,
      nowLocal: nowLocal,
    );
    final heroTempC = activeSummary.summitTemperatureC;
    final heroRainPct = activeSummary.rainPercent;
    final heroCondition = activeSummary.condition;
    final basecampTemp =
        activeSummary.basecampTemperatureC ?? day.basecampTemperatureC;

    final alerts = evaluateWeatherSafetyWarnings(
      day,
      currentSummitTempC: activeSummary.summitTemperatureC,
      currentWindKmh: activeSummary.windSpeedKmh,
      currentRainPercent: activeSummary.rainPercent,
      currentCondition: activeSummary.condition,
      currentWeatherCode: activeSummary.weatherCode,
    );
    RouteWeatherAlert? activeAlert;
    if (_activeAlertId != null) {
      for (final a in alerts) {
        if (a.id == _activeAlertId) {
          activeAlert = a;
          break;
        }
      }
    }

    final displayWind = activeSummary.windSpeedKmh ?? day.windSpeedKmh;
    final displayHumidity = activeSummary.humidityPercent ?? day.humidityPercent;
    final displayUv = activeSummary.uvIndex ?? day.uvIndexMax;
    final showUvMax = dayIndex == 0 &&
        day.uvIndexMax != null &&
        (displayUv == null || (day.uvIndexMax! - displayUv).abs() >= 0.5);
    final hasAtmosMetrics = displayWind != null ||
        displayHumidity != null ||
        displayUv != null ||
        showUvMax;
    final hasSolar = day.sunriseLocal != null && day.sunsetLocal != null;

    double minPostTemp = 0;
    double maxPostTemp = 0;
    if (displayPosts.isNotEmpty) {
      minPostTemp = displayPosts.first.temperatureC;
      maxPostTemp = displayPosts.first.temperatureC;
      for (final p in displayPosts) {
        if (p.temperatureC < minPostTemp) minPostTemp = p.temperatureC;
        if (p.temperatureC > maxPostTemp) maxPostTemp = p.temperatureC;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1. Hero Gradien Dot-Matrix + Radial Peluang Hujan
        HiqeoGradientCard(
          key: const ValueKey<String>('weather-hero-card'),
          palette: HiqeoMeshPaletteId.cobaltMist,
          borderRadius: 26,
          padding: const EdgeInsets.all(20),
          child: Builder(
            builder: (cardCtx) {
              final fg = HiqeoGradientCard.foregroundFor(cardCtx);
              final fgSub = HiqeoGradientCard.secondaryForegroundFor(cardCtx);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Suhu puncak · perkiraan',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: fgSub,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            DotMatrixText(
                              '${heroTempC.round()}',
                              dotSize: 3.4,
                              dotGap: 1.15,
                              letterSpacing: 3.0,
                              color: fg,
                              semanticLabel: formatTemperature(heroTempC),
                            ),
                            const SizedBox(width: 6),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Text(
                                '°C',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: fgSub,
                                  fontFeatures: kHiqeoTabularFigures,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          heroCondition.label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ClockwiseRadialTicks(
                    key: const ValueKey<String>('weather-rain-radial-ticks'),
                    progress: (heroRainPct / 100.0).clamp(0.0, 1.0),
                    size: 104,
                    activeColor: fg,
                    inactiveColor: fg.withValues(alpha: 0.22),
                    strokeWidth: 2.0,
                    baseTickLength: 6.0,
                    maxAdditionalLength: 6.0,
                    semanticLabel: 'Peluang hujan $heroRainPct%',
                    centerChild: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          LucideIcons.cloud,
                          size: 16,
                          color: fg,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$heroRainPct%',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: fg,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                        Text(
                          'hujan',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: fgSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),

        // 2. Rel Ketinggian Kompak Basecamp -> Puncak + Δ°C (Open Canvas)
        if (basecampTemp != null) ...<Widget>[
          const SizedBox(height: 18),
          _ElevationThermalRail(
            basecampElevationM: forecast.basecampElevationM,
            summitElevationM: forecast.summitElevationM,
            basecampTempC: basecampTemp,
            summitTempC: heroTempC,
          ),
        ],

        // 3. Baris Sinyal Keselamatan Ringkas Interaktif (maks 3-4 yang aktif)
        if (alerts.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          _SafetySignalsStrip(
            alerts: alerts,
            activeAlertId: activeAlert?.id,
            summitTempC: heroTempC,
            rainPercent: heroRainPct,
            windKmh: displayWind,
            uvMax: day.uvIndexMax,
            onToggle: (id) {
              unawaited(HapticFeedback.selectionClick());
              setState(() {
                _activeAlertId = _activeAlertId == id ? null : id;
              });
            },
          ),
        ],

        // 4. Kurva Prakiraan Terpadu (Gabungan 24 Jam & Per 3 Jam)
        if (chartSeries.isNotEmpty) ...<Widget>[
          const HiqeoOpenCanvasDivider(verticalSpacing: 26),
          _UnifiedForecastChart(
            key: const ValueKey<String>('weather-24h-card'),
            title: dayIndex == 0
                ? 'Prakiraan 24 jam'
                : 'Prakiraan ${formatDayShort(day.dateLocal)}',
            hours: chartSeries,
            selectedIndex: _selectedChartIndex.clamp(0, chartSeries.length - 1),
            onSelectedChanged: (idx) {
              if (idx != _selectedChartIndex) {
                unawaited(HapticFeedback.selectionClick());
                setState(() => _selectedChartIndex = idx);
              }
            },
          ),
        ],

        // 5. Telemetri Atmosfer (Grid Hairline) & Solar Arc
        if (hasAtmosMetrics || hasSolar) ...<Widget>[
          const HiqeoOpenCanvasDivider(verticalSpacing: 26),
          if (hasAtmosMetrics)
            _AtmosphereTelemetryGrid(
              key: const ValueKey<String>('weather-hiker-metrics'),
              windKmh: displayWind,
              humidityPercent: displayHumidity,
              uvIndex: displayUv,
              uvIndexMax: showUvMax ? day.uvIndexMax : null,
            ),
          if (hasAtmosMetrics && hasSolar) const SizedBox(height: 20),
          if (hasSolar)
            _SolarArcStrip(
              sunriseLocal: day.sunriseLocal!,
              sunsetLocal: day.sunsetLocal!,
              nowLocal: nowLocal,
              isToday: dayIndex == 0,
            ),
        ],

        // 6. Tangga Termal Per Pos (Open Canvas berpemisah hairline)
        if (displayPosts.isNotEmpty) ...<Widget>[
          const HiqeoOpenCanvasDivider(verticalSpacing: 26),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Per pos',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Ketuk pos untuk detail',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < displayPosts.length; i++) ...<Widget>[
            if (i > 0)
              Divider(
                color: colors.hairline,
                height: 1,
                thickness: 0.75,
              ),
            _ThermalPostRow(
              post: displayPosts[i],
              dayWeatherCode: activeSummary.weatherCode ?? day.weatherCode,
              minPostTempC: minPostTemp,
              maxPostTempC: maxPostTemp,
              routeWindKmh: displayWind,
              routeHumidityPercent: displayHumidity,
              basecampElevationM: forecast.basecampElevationM,
              summitElevationM: forecast.summitElevationM,
              expanded: _expandedPostIndex == i,
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                setState(() {
                  _expandedPostIndex = _expandedPostIndex == i ? null : i;
                });
              },
            ),
          ],
        ],
      ],
    );
  }
}

class _ElevationThermalRail extends StatelessWidget {
  const _ElevationThermalRail({
    required this.basecampElevationM,
    required this.summitElevationM,
    required this.basecampTempC,
    required this.summitTempC,
  });

  final double? basecampElevationM;
  final double? summitElevationM;
  final double basecampTempC;
  final double summitTempC;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final delta = (summitTempC - basecampTempC).round();
    final deltaText = delta < 0
        ? '−${delta.abs()}°C'
        : (delta > 0 ? '+$delta°C' : '0°C');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          flex: 4,
          child: Column(
            key: const ValueKey<String>('weather-basecamp-temp'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                basecampElevationM != null
                    ? 'Basecamp · ${groupDigits(basecampElevationM!.round())} mdpl'
                    : 'Basecamp',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                formatTemperature(basecampTempC),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                deltaText,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: delta <= -8 ? colors.warningText : colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.6),
                      shape: BoxShape.circle,
                    ),
                  ),
                  Container(
                    width: 34,
                    height: 1.2,
                    color: colors.hairline.withValues(alpha: 0.9),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 13,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          flex: 4,
          child: Column(
            key: const ValueKey<String>('weather-summit-temp'),
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                summitElevationM != null
                    ? 'Puncak · ${groupDigits(summitElevationM!.round())} mdpl'
                    : 'Puncak',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                formatTemperature(summitTempC),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SafetySignalsStrip extends StatelessWidget {
  const _SafetySignalsStrip({
    required this.alerts,
    required this.activeAlertId,
    required this.summitTempC,
    required this.rainPercent,
    required this.windKmh,
    required this.uvMax,
    required this.onToggle,
  });

  final List<RouteWeatherAlert> alerts;
  final String? activeAlertId;
  final double summitTempC;
  final int rainPercent;
  final double? windKmh;
  final double? uvMax;
  final ValueChanged<String> onToggle;

  String _shortLabel(RouteWeatherAlert alert) => switch (alert.id) {
        'hypothermia' => 'Hipotermia',
        'storm' => 'Hujan',
        'wind' => 'Angin',
        'uv' => 'UV',
        _ => alert.title,
      };

  IconData _iconFor(RouteWeatherAlert alert) => switch (alert.id) {
        'hypothermia' => LucideIcons.thermometerSnowflake,
        'storm' => LucideIcons.cloudRainWind,
        'wind' => LucideIcons.wind,
        'uv' => LucideIcons.sun,
        _ => LucideIcons.triangleAlert,
      };

  String _actionOneLine(RouteWeatherAlert alert) => switch (alert.id) {
        'hypothermia' =>
          'Puncak ${summitTempC.round()}°C: siapkan jaket insulasi, sarung tangan, kupluk, dan selimut darurat.',
        'storm' =>
          'Hujan $rainPercent%: pakai jas hujan kedap air dan hindari punggungan terbuka saat awan gelap.',
        'wind' =>
          'Angin ${(windKmh ?? 35).round()} km/jam: waspadai wind chill di punggungan, pertimbangkan tunda summit.',
        'uv' =>
          'UV maks ${formatUvIndex(uvMax ?? 8)}: pakai tabir surya, topi, dan kacamata di jalur terbuka.',
        _ => alert.message,
      };

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    RouteWeatherAlert? selectedAlert;
    for (final a in alerts) {
      if (a.id == activeAlertId) {
        selectedAlert = a;
        break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final alert in alerts)
              _SafetySignalPill(
                key: ValueKey<String>('weather-warning-${alert.id}'),
                icon: _iconFor(alert),
                label: _shortLabel(alert),
                isHigh: alert.severity == WeatherAlertSeverity.high,
                selected: alert.id == activeAlertId,
                onTap: () => onToggle(alert.id),
              ),
          ],
        ),
        AnimatedSize(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: selectedAlert == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        width: 2.5,
                        height: 32,
                        margin: const EdgeInsets.only(top: 2),
                        decoration: BoxDecoration(
                          color: colors.warning,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _actionOneLine(selectedAlert),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.warningText,
                            height: 1.38,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _SafetySignalPill extends StatelessWidget {
  const _SafetySignalPill({
    super.key,
    required this.icon,
    required this.label,
    required this.isHigh,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isHigh;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final isDark = colors.brightness == Brightness.dark;
    final tint = isHigh ? colors.warningText : colors.textPrimary;
    final fill = selected
        ? colors.warning.withValues(alpha: isDark ? 0.24 : 0.14)
        : Colors.transparent;
    final border = selected
        ? colors.warning
        : colors.hairline.withValues(alpha: isDark ? 0.95 : 1.0);

    return Semantics(
      button: true,
      selected: selected,
      label: 'Sinyal $label, ketuk untuk aksi pencegahan',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HiqeoRadius.pill),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Center(
              widthFactor: 1.0,
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                  border: Border.all(color: border, width: selected ? 1.2 : 0.8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isHigh ? colors.warning : colors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Icon(icon, size: 14, color: tint),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: tint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UnifiedForecastChart extends StatelessWidget {
  const _UnifiedForecastChart({
    super.key,
    required this.title,
    required this.hours,
    required this.selectedIndex,
    required this.onSelectedChanged,
  });

  final String title;
  final List<RouteWeatherHour> hours;
  final int selectedIndex;
  final ValueChanged<int> onSelectedChanged;

  void _updateFromLocalDx(double dx, double width) {
    if (hours.length <= 1 || width <= 0) return;
    const padX = 12.0;
    final usable = math.max(1.0, width - padX * 2);
    final fraction = ((dx - padX) / usable).clamp(0.0, 1.0);
    final idx = (fraction * (hours.length - 1)).round().clamp(0, hours.length - 1);
    onSelectedChanged(idx);
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);
    final active = hours[selectedIndex];
    final rainAccent = analytics.weatherRain;
    final reduceMotion = VisualEffectPolicyScope.of(context).reduceMotion ||
        MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            _LegendChip(color: colors.primary, label: 'Suhu', isLine: true),
            const SizedBox(width: 10),
            _LegendChip(color: rainAccent, label: 'Hujan', isLine: false),
          ],
        ),
        const SizedBox(height: 10),
        // Pembacaan titik aktif (jam, suhu, peluang hujan)
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            Text(
              formatClock(active.timeLocal),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              formatTemperature(active.temperatureC),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${active.rainPercent}% hujan · ${active.condition.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: active.rainPercent >= 50
                      ? rainAccent
                      : colors.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final chartWidth = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _updateFromLocalDx(d.localPosition.dx, chartWidth),
              onHorizontalDragStart: (d) =>
                  _updateFromLocalDx(d.localPosition.dx, chartWidth),
              onHorizontalDragUpdate: (d) =>
                  _updateFromLocalDx(d.localPosition.dx, chartWidth),
              child: RepaintBoundary(
                key: const ValueKey<String>('weather-3h-chart-boundary'),
                child: TweenAnimationBuilder<double>(
                  key: ValueKey<String>(
                    'weather-curve-${hours.first.timeLocal.toIso8601String()}',
                  ),
                  tween: Tween<double>(begin: reduceMotion ? 1.0 : 0.0, end: 1.0),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  builder: (context, reveal, _) => SizedBox(
                    height: 144,
                    width: chartWidth,
                    child: CustomPaint(
                      painter: _UnifiedForecastPainter(
                        hours: hours,
                        selectedIndex: selectedIndex,
                        reveal: reveal,
                        lineColor: colors.primary,
                        rainColor: rainAccent,
                        hairlineColor: colors.hairline,
                        labelColor: colors.textSecondary,
                        surfaceColor: colors.background,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({
    required this.color,
    required this.label,
    required this.isLine,
  });

  final Color color;
  final String label;
  final bool isLine;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: isLine ? 12 : 7,
          height: isLine ? 2.2 : 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 10.5,
                color: HiqeoColors.of(context).textSecondary,
              ),
        ),
      ],
    );
  }
}

class _UnifiedForecastPainter extends CustomPainter {
  const _UnifiedForecastPainter({
    required this.hours,
    required this.selectedIndex,
    required this.reveal,
    required this.lineColor,
    required this.rainColor,
    required this.hairlineColor,
    required this.labelColor,
    required this.surfaceColor,
  });

  final List<RouteWeatherHour> hours;
  final int selectedIndex;
  final double reveal;
  final Color lineColor;
  final Color rainColor;
  final Color hairlineColor;
  final Color labelColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (hours.isEmpty || size.width <= 0 || size.height <= 0) return;

    const padLeft = 12.0;
    const padRight = 12.0;
    const padTop = 18.0;
    const axisHeight = 22.0;
    final plotBottom = size.height - axisHeight;
    final plotHeight = math.max(24.0, plotBottom - padTop);
    final usableWidth = math.max(1.0, size.width - padLeft - padRight);

    var minT = hours.first.temperatureC;
    var maxT = hours.first.temperatureC;
    for (final h in hours) {
      if (h.temperatureC < minT) minT = h.temperatureC;
      if (h.temperatureC > maxT) maxT = h.temperatureC;
    }
    final tempSpan = math.max(2.0, maxT - minT);

    // Garis panduan horizontal tipis
    final guidePaint = Paint()
      ..color = hairlineColor.withValues(alpha: 0.7)
      ..strokeWidth = 0.75;
    canvas.drawLine(
      Offset(padLeft, plotBottom),
      Offset(size.width - padRight, plotBottom),
      guidePaint,
    );
    canvas.drawLine(
      Offset(padLeft, padTop + plotHeight * 0.5),
      Offset(size.width - padRight, padTop + plotHeight * 0.5),
      guidePaint..color = hairlineColor.withValues(alpha: 0.45),
    );

    final count = hours.length;
    double xAt(int i) => count == 1
        ? padLeft + usableWidth * 0.5
        : padLeft + (usableWidth * i / (count - 1));

    double yForTemp(double t) {
      final norm = ((t - minT) / tempSpan).clamp(0.0, 1.0);
      return plotBottom - (plotHeight * (0.18 + norm * 0.72));
    }

    // 1. Batang peluang hujan di lapisan bawah
    final barMaxHeight = plotHeight * 0.54;
    final stepX = count > 1 ? usableWidth / (count - 1) : usableWidth;
    final barWidth = (stepX * 0.46).clamp(3.0, 12.0);
    for (var i = 0; i < count; i++) {
      final pct = hours[i].rainPercent.clamp(0, 100) / 100.0;
      if (pct <= 0) continue;
      final h = math.max(3.0, pct * barMaxHeight * reveal);
      final x = xAt(i);
      final isSel = i == selectedIndex;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x - barWidth * 0.5, plotBottom - h, barWidth, h),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = rainColor.withValues(alpha: isSel ? 0.62 : 0.24),
      );
    }

    // 2. Kurva suhu halus + area gradasi tipis
    final points = <Offset>[
      for (var i = 0; i < count; i++) Offset(xAt(i), yForTemp(hours[i].temperatureC)),
    ];

    if (points.length >= 2) {
      final curvePath = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 0; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final midX = (p0.dx + p1.dx) * 0.5;
        curvePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      final fillPath = Path.from(curvePath)
        ..lineTo(points.last.dx, plotBottom)
        ..lineTo(points.first.dx, plotBottom)
        ..close();

      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              lineColor.withValues(alpha: 0.14 * reveal),
              lineColor.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTRB(0, padTop, size.width, plotBottom)),
      );

      canvas.drawPath(
        curvePath,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 3. Kursor vertikal & titik aktif
    final selPt = points[selectedIndex.clamp(0, points.length - 1)];
    canvas.drawLine(
      Offset(selPt.dx, padTop - 4),
      Offset(selPt.dx, plotBottom),
      Paint()
        ..color = lineColor.withValues(alpha: 0.32)
        ..strokeWidth = 1.0,
    );
    canvas.drawCircle(selPt, 5.5, Paint()..color = surfaceColor);
    canvas.drawCircle(selPt, 4.0, Paint()..color = lineColor);

    // 4. Label sumbu jam merata tanpa tumpang tindih
    final targetTicks = count <= 6 ? count : 6;
    final tickIndices = <int>{0, count - 1};
    if (count > 2) {
      for (var t = 1; t < targetTicks - 1; t++) {
        final idx = ((count - 1) * t / (targetTicks - 1)).round();
        tickIndices.add(idx);
      }
    }
    final sortedTicks = tickIndices.toList()..sort();
    for (final idx in sortedTicks) {
      final label = hours[idx].timeLocal.hour.toString().padLeft(2, '0');
      final isSel = idx == selectedIndex;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: isSel ? FontWeight.w800 : FontWeight.w500,
            color: isSel ? lineColor : labelColor,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (xAt(idx) - tp.width * 0.5)
          .clamp(0.0, math.max(0.0, size.width - tp.width))
          .toDouble();
      tp.paint(canvas, Offset(dx, plotBottom + 6));
    }
  }

  @override
  bool shouldRepaint(_UnifiedForecastPainter oldDelegate) =>
      oldDelegate.hours != hours ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.reveal != reveal ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.rainColor != rainColor ||
      oldDelegate.hairlineColor != hairlineColor;
}

class _AtmosphereTelemetryGrid extends StatelessWidget {
  const _AtmosphereTelemetryGrid({
    super.key,
    this.windKmh,
    this.humidityPercent,
    this.uvIndex,
    this.uvIndexMax,
  });

  final double? windKmh;
  final int? humidityPercent;
  final double? uvIndex;
  final double? uvIndexMax;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final cells = <Widget>[
      if (windKmh != null)
        _TelemetryCell(
          label: 'Angin',
          value: '${windKmh!.round()} km/jam',
        ),
      if (humidityPercent != null)
        _TelemetryCell(
          label: 'Kelembapan',
          value: '$humidityPercent%',
        ),
      if (uvIndex != null)
        _TelemetryCell(
          key: const ValueKey<String>('weather-metric-uv'),
          label: 'Indeks UV',
          value: formatUvIndex(uvIndex!),
        ),
      if (uvIndexMax != null)
        _TelemetryCell(
          key: const ValueKey<String>('weather-metric-uv-max'),
          label: 'UV maks',
          value: formatUvIndex(uvIndexMax!),
        ),
    ];

    if (cells.isEmpty) return const SizedBox.shrink();

    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 2) {
      if (i > 0) {
        rows.add(
          Divider(
            height: 22,
            thickness: 0.75,
            color: colors.hairline,
          ),
        );
      }
      final left = cells[i];
      final right = i + 1 < cells.length ? cells[i + 1] : null;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: left),
              if (right != null) ...<Widget>[
                VerticalDivider(
                  width: 24,
                  thickness: 0.75,
                  color: colors.hairline,
                ),
                Expanded(child: right),
              ] else
                const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _TelemetryCell extends StatelessWidget {
  const _TelemetryCell({
    super.key,
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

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
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            softWrap: false,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

class _SolarArcStrip extends StatelessWidget {
  const _SolarArcStrip({
    required this.sunriseLocal,
    required this.sunsetLocal,
    required this.nowLocal,
    required this.isToday,
  });

  final DateTime sunriseLocal;
  final DateTime sunsetLocal;
  final DateTime nowLocal;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);

    final totalMinutes =
        math.max(1, sunsetLocal.difference(sunriseLocal).inMinutes);
    double? sunProgress;
    String centerNote;
    if (isToday) {
      final elapsed = nowLocal.difference(sunriseLocal).inMinutes;
      if (elapsed < 0) {
        sunProgress = null;
        centerNote = 'Belum terbit';
      } else if (elapsed > totalMinutes) {
        sunProgress = 1.0;
        centerNote = 'Sudah terbenam';
      } else {
        sunProgress = (elapsed / totalMinutes).clamp(0.0, 1.0);
        final rem = totalMinutes - elapsed;
        centerNote = 'Sisa siang ${formatDuration(rem * 60)}';
      }
    } else {
      sunProgress = null;
      centerNote = 'Durasi siang ${formatDuration(totalMinutes * 60)}';
    }

    final solarColor = HiqeoAnalyticsColors.of(context).weatherSolar;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 54,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _SolarArcPainter(
                progress: sunProgress,
                isToday: isToday,
                solarColor: solarColor,
                horizonColor: colors.hairline,
                trackColor: colors.hairline.withValues(alpha: 0.9),
                surfaceColor: colors.background,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(LucideIcons.sunrise, size: 14, color: solarColor),
                const SizedBox(width: 5),
                Text(
                  formatClock(sunriseLocal),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: kHiqeoTabularFigures,
                  ),
                ),
              ],
            ),
            Expanded(
              child: Text(
                centerNote,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  formatClock(sunsetLocal),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: kHiqeoTabularFigures,
                  ),
                ),
                const SizedBox(width: 5),
                Icon(LucideIcons.sunset, size: 14, color: colors.textSecondary),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _SolarArcPainter extends CustomPainter {
  const _SolarArcPainter({
    required this.progress,
    required this.isToday,
    required this.solarColor,
    required this.horizonColor,
    required this.trackColor,
    required this.surfaceColor,
  });

  final double? progress;
  final bool isToday;
  final Color solarColor;
  final Color horizonColor;
  final Color trackColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    const padX = 14.0;
    final horizonY = size.height - 6.0;
    final spanX = math.max(1.0, size.width - padX * 2);
    final peakY = 8.0;

    // Garis horizon tipis
    canvas.drawLine(
      Offset(0, horizonY),
      Offset(size.width, horizonY),
      Paint()
        ..color = horizonColor
        ..strokeWidth = 0.8,
    );

    Offset pointAt(double t) {
      final x = padX + spanX * t;
      final y = horizonY - math.sin(t * math.pi) * (horizonY - peakY);
      return Offset(x, y);
    }

    // Jalur busur matahari dasar
    final fullPath = Path();
    const steps = 36;
    for (var i = 0; i <= steps; i++) {
      final p = pointAt(i / steps);
      if (i == 0) {
        fullPath.moveTo(p.dx, p.dy);
      } else {
        fullPath.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      fullPath,
      Paint()
        ..color = isToday ? trackColor : solarColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    // Busur terlewati + penanda matahari aktif pada hari berjalan
    if (progress != null && progress! > 0) {
      final activePath = Path();
      final activeSteps = math.max(2, (steps * progress!).round());
      for (var i = 0; i <= activeSteps; i++) {
        final t = (i / activeSteps) * progress!;
        final p = pointAt(t);
        if (i == 0) {
          activePath.moveTo(p.dx, p.dy);
        } else {
          activePath.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(
        activePath,
        Paint()
          ..color = solarColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );

      if (progress! < 1.0) {
        final sunPt = pointAt(progress!);
        canvas.drawCircle(sunPt, 6.5, Paint()..color = surfaceColor);
        canvas.drawCircle(sunPt, 4.6, Paint()..color = solarColor);
      }
    }

    // Titik terbit & terbenam di garis horizon
    final endpointPaint = Paint()..color = solarColor.withValues(alpha: 0.8);
    canvas.drawCircle(Offset(padX, horizonY), 2.8, endpointPaint);
    canvas.drawCircle(
      Offset(size.width - padX, horizonY),
      2.8,
      Paint()..color = horizonColor.withValues(alpha: 1.0),
    );
  }

  @override
  bool shouldRepaint(_SolarArcPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isToday != isToday ||
      oldDelegate.solarColor != solarColor ||
      oldDelegate.horizonColor != horizonColor;
}

IconData _weatherIconForPost(RouteWeatherPost post, int? dayWeatherCode) {
  final code = post.weatherCode ?? dayWeatherCode;
  if (code != null) {
    if (code == 0 || code == 1) return LucideIcons.sun;
    if (code == 2) return LucideIcons.cloudSun;
    if (code == 3) return LucideIcons.cloud;
    if (code == 45 || code == 48) return LucideIcons.cloudFog;
    if (code == 51 ||
        code == 53 ||
        code == 55 ||
        code == 56 ||
        code == 57 ||
        code == 61 ||
        code == 80) {
      return LucideIcons.cloudDrizzle;
    }
    if (code >= 95) return LucideIcons.cloudLightning;
    return LucideIcons.cloudRain;
  }
  return switch (post.condition) {
    WeatherCondition.clear => LucideIcons.sun,
    WeatherCondition.partlyCloudy =>
      post.rainPercent >= 45 ? LucideIcons.cloud : LucideIcons.cloudSun,
    WeatherCondition.lightRain => LucideIcons.cloudDrizzle,
    WeatherCondition.rain => LucideIcons.cloudRain,
    WeatherCondition.heavyRain => post.rainPercent >= 80
        ? LucideIcons.cloudLightning
        : LucideIcons.cloudRain,
  };
}

Color _weatherIconColorFor(IconData icon, HiqeoPrismTheme prism) {
  final analytics =
      prism.isDark ? HiqeoAnalyticsColors.dark : HiqeoAnalyticsColors.light;
  if (icon == LucideIcons.sun || icon == LucideIcons.cloudSun) {
    return analytics.weatherSolar;
  }
  if (icon == LucideIcons.cloudDrizzle || icon == LucideIcons.cloudRain) {
    return analytics.weatherRain;
  }
  if (icon == LucideIcons.cloudLightning) {
    return analytics.weatherStorm;
  }
  return prism.textSecondary;
}

double _estimateFeelsLikeC(double tempC, double? windKmh) {
  if (windKmh == null || windKmh < 4.8) return tempC;
  if (tempC <= 10.0) {
    final vPow = math.pow(windKmh, 0.16).toDouble();
    return 13.12 + 0.6215 * tempC - 11.37 * vPow + 0.3965 * tempC * vPow;
  }
  return tempC - (windKmh * 0.06).clamp(0.0, 3.0);
}

class _ThermalPostRow extends StatelessWidget {
  const _ThermalPostRow({
    required this.post,
    required this.minPostTempC,
    required this.maxPostTempC,
    required this.expanded,
    required this.onTap,
    this.dayWeatherCode,
    this.routeWindKmh,
    this.routeHumidityPercent,
    this.basecampElevationM,
    this.summitElevationM,
  });

  final RouteWeatherPost post;
  final double minPostTempC;
  final double maxPostTempC;
  final bool expanded;
  final VoidCallback onTap;
  final int? dayWeatherCode;
  final double? routeWindKmh;
  final int? routeHumidityPercent;
  final double? basecampElevationM;
  final double? summitElevationM;

  double? _estimatedPostWind() {
    final w = routeWindKmh;
    if (w == null) return null;
    if (post.altitudeM != null &&
        basecampElevationM != null &&
        summitElevationM != null &&
        summitElevationM! > basecampElevationM!) {
      final frac = ((post.altitudeM! - basecampElevationM!) /
              (summitElevationM! - basecampElevationM!))
          .clamp(0.0, 1.0);
      return (w * (0.65 + frac * 0.35)).clamp(1.0, 150.0);
    }
    return w;
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final iconData = _weatherIconForPost(post, dayWeatherCode);
    final iconTint = _weatherIconColorFor(iconData, prism);

    final span = math.max(1.0, maxPostTempC - minPostTempC);
    final warmthFraction =
        ((post.temperatureC - minPostTempC) / span).clamp(0.15, 1.0);
    final postWind = _estimatedPostWind();
    final feelsLike = _estimateFeelsLikeC(post.temperatureC, postWind);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final detailParts = <String>[
      'Terasa ${feelsLike.round()}°C',
      if (postWind != null) 'Angin ~${postWind.round()} km/jam',
      if (routeHumidityPercent != null) 'Lembap $routeHumidityPercent%',
    ];

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  SizedBox(
                    key: ValueKey<String>('weather-post-icon-${post.name}'),
                    width: 24,
                    child: Icon(iconData, size: 18, color: iconTint),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          post.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: <Widget>[
                            if (post.altitudeM != null) ...<Widget>[
                              Text(
                                '${groupDigits(post.altitudeM!.round())} mdpl',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                  fontFeatures: kHiqeoTabularFigures,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: SizedBox(
                                  height: 3.5,
                                  child: Stack(
                                    children: <Widget>[
                                      Container(
                                        color: colors.hairline
                                            .withValues(alpha: 0.7),
                                      ),
                                      FractionallySizedBox(
                                        widthFactor: warmthFraction,
                                        child: Container(
                                          color: post.temperatureC < 8.0
                                              ? colors.warning
                                              : colors.primary
                                                  .withValues(alpha: 0.65),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 136),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          formatTemperature(post.temperatureC),
                          maxLines: 1,
                          softWrap: false,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            '${post.condition.label} · ${post.rainPercent}%',
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.end,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              color: colors.textSecondary,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              AnimatedSize(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topLeft,
                child: !expanded
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(left: 34, top: 8),
                        child: Text(
                          detailParts.join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
