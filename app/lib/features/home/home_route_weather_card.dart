import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/ui/prism/dot_matrix_text.dart';
import '../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../core/utils/clock.dart';
import '../map/data/mountain_catalog_repository.dart';
import '../map/domain/mountain_pack.dart';
import '../map/domain/mountain_pack_data.dart';
import '../plus/application/plus_navigation.dart';
import '../plus/application/plus_scope.dart';
import '../plus/domain/route_weather.dart';
import '../plus/infrastructure/open_meteo_route_weather.dart';
import '../plus/plus_content_dependencies.dart';
import '../plus/presentation/widgets/piko_plus_gateway_sheet.dart';

/// Ringkasan cuaca satu gunung pada kartu Cuaca Rute di Beranda.
@immutable
class HomeMountainWeatherSnapshot {
  const HomeMountainWeatherSnapshot({
    required this.mountainId,
    required this.mountainName,
    required this.shortLabel,
    required this.elevationM,
    required this.temperatureC,
    required this.rainPercent,
    required this.condition,
    this.routeContext,
  });

  final String mountainId;
  final String mountainName;
  final String shortLabel;
  final int elevationM;
  final int temperatureC;
  final int rainPercent;
  final WeatherCondition condition;
  final PlusRouteContext? routeContext;

  HiqeoMeshPaletteId get palette => switch (condition) {
        WeatherCondition.lightRain ||
        WeatherCondition.rain ||
        WeatherCondition.heavyRain =>
          HiqeoMeshPaletteId.alpineMonsoon,
        WeatherCondition.partlyCloudy => HiqeoMeshPaletteId.alpineCloudMist,
        WeatherCondition.clear => HiqeoMeshPaletteId.alpineSky,
      };
}

/// Kartu Cuaca Rute Beranda yang memutar seluruh daftar gunung secara acak
/// tanpa pengulangan menggunakan Fisher-Yates Shuffle Bag: diam 3 detik
/// setelah transisi selesai, lalu bertransisi halus (gradien + glow + angka
/// suhu dot-matrix hitung naik/turun) ke gunung berikutnya di antrean acak.
class HomeRouteWeatherCard extends StatefulWidget {
  const HomeRouteWeatherCard({
    super.key,
    this.isActive = true,
    this.initialSnapshots,
    this.disableNetworkFetch = false,
    this.random,
    this.clock = const SystemClock(),
  });

  final bool isActive;
  final List<HomeMountainWeatherSnapshot>? initialSnapshots;
  final bool disableNetworkFetch;
  final math.Random? random;
  final Clock clock;

  /// Mengacak indeks `[0..length-1]` memakai Fisher-Yates dan mencegah elemen
  /// pertama siklus baru sama dengan elemen terakhir siklus sebelumnya.
  @visibleForTesting
  static List<int> buildShuffledDeck(
    int length,
    math.Random random, {
    int? avoidFirstIndex,
  }) {
    if (length <= 0) return const <int>[];
    final deck = List<int>.generate(length, (i) => i);
    for (var i = length - 1; i > 0; i--) {
      final j = random.nextInt(i + 1);
      final tmp = deck[i];
      deck[i] = deck[j];
      deck[j] = tmp;
    }
    if (length > 1 &&
        avoidFirstIndex != null &&
        deck.first == avoidFirstIndex) {
      final swapWith = deck[1];
      deck[1] = deck[0];
      deck[0] = swapWith;
    }
    return deck;
  }

  @override
  State<HomeRouteWeatherCard> createState() => _HomeRouteWeatherCardState();
}

class _HomeRouteWeatherCardState extends State<HomeRouteWeatherCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _holdDuration = Duration(seconds: 3);
  static const Duration _transitionDuration = Duration(milliseconds: 700);

  late final AnimationController _tempController;
  late final math.Random _random;
  late List<HomeMountainWeatherSnapshot> _entries;
  late List<int> _deck;
  int _deckCursor = 0;

  Timer? _holdTimer;
  StreamSubscription<RouteWeatherForecast>? _weatherSub;
  final Set<Timer> _activeTimers = <Timer>{};
  final Set<Completer<RouteWeatherForecast?>> _pendingCompleters =
      <Completer<RouteWeatherForecast?>>{};
  final Set<String> _hydratedIds = <String>{};
  final Set<String> _inFlightIds = <String>{};
  bool _hydrationBusy = false;

  double _fromTemp = 14.0;
  double _toTemp = 14.0;
  bool _disposed = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  int get _currentEntryIndex =>
      (_deck.isNotEmpty && _deckCursor < _deck.length) ? _deck[_deckCursor] : 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _random = widget.random ?? math.Random();
    _entries =
        widget.initialSnapshots != null && widget.initialSnapshots!.isNotEmpty
            ? List<HomeMountainWeatherSnapshot>.of(widget.initialSnapshots!)
            : _buildBaselineEntries();
    _deck = HomeRouteWeatherCard.buildShuffledDeck(_entries.length, _random);
    _deckCursor = 0;
    _fromTemp = _entries[_currentEntryIndex].temperatureC.toDouble();
    _toTemp = _fromTemp;

    _tempController = AnimationController(
      vsync: this,
      duration: _transitionDuration,
      value: 1.0,
    )..addStatusListener(_onTransitionStatus);

    if (widget.initialSnapshots == null) {
      MountainCatalogRepository.instance.addListener(_onCatalogChanged);
      _weatherSub =
          PlusContentDependencies.weatherUpdates.listen(_onWeatherUpdated);
    }
    if (!widget.disableNetworkFetch && widget.initialSnapshots == null) {
      unawaited(_hydrateAroundCursor());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLoop();
  }

  @override
  void didUpdateWidget(covariant HomeRouteWeatherCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSnapshots != null &&
        widget.initialSnapshots!.isNotEmpty &&
        widget.initialSnapshots != oldWidget.initialSnapshots) {
      _entries = List<HomeMountainWeatherSnapshot>.of(widget.initialSnapshots!);
      _deck = HomeRouteWeatherCard.buildShuffledDeck(_entries.length, _random);
      _deckCursor = 0;
      _toTemp = _entries[_currentEntryIndex].temperatureC.toDouble();
      _fromTemp = _toTemp;
      _syncLoop();
    }
    if (oldWidget.isActive != widget.isActive) {
      _syncLoop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncLoop();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    if (widget.initialSnapshots == null) {
      MountainCatalogRepository.instance.removeListener(_onCatalogChanged);
      unawaited(_weatherSub?.cancel());
    }
    _holdTimer?.cancel();
    for (final t in _activeTimers.toList(growable: false)) {
      t.cancel();
    }
    _activeTimers.clear();
    for (final c in _pendingCompleters.toList(growable: false)) {
      if (!c.isCompleted) c.complete(null);
    }
    _pendingCompleters.clear();
    _tempController
      ..removeStatusListener(_onTransitionStatus)
      ..dispose();
    super.dispose();
  }

  void _onWeatherUpdated(RouteWeatherForecast forecast) {
    if (_disposed || !mounted || forecast.days.isEmpty) return;
    final key = forecast.effectiveCacheKey;
    final idx =
        _entries.indexWhere((e) => e.routeContext?.weatherCacheKey == key);
    if (idx < 0) return;
    final item = _entries[idx];
    final current = forecast.currentSummaryAt(widget.clock.nowUtc().toLocal());
    final summitTemp = current.summitTemperatureC.round();
    _hydratedIds.add(item.mountainId);
    setState(() {
      _entries[idx] = HomeMountainWeatherSnapshot(
        mountainId: item.mountainId,
        mountainName: item.mountainName,
        shortLabel: item.shortLabel,
        elevationM: item.elevationM,
        temperatureC: summitTemp,
        rainPercent: current.rainPercent,
        condition: current.condition,
        routeContext: item.routeContext,
      );
      if (idx == _currentEntryIndex) {
        _toTemp = summitTemp.toDouble();
        if (!_tempController.isAnimating) {
          _fromTemp = _toTemp;
        }
      }
    });
  }

  void _onCatalogChanged() {
    if (_disposed || !mounted || widget.initialSnapshots != null) return;
    final previousById = <String, HomeMountainWeatherSnapshot>{
      for (final e in _entries)
        if (_hydratedIds.contains(e.mountainId)) e.mountainId: e,
    };
    final currentId = _entries.isNotEmpty
        ? _entries[_currentEntryIndex % _entries.length].mountainId
        : null;

    final refreshed = _buildBaselineEntries(hydratedById: previousById);
    final newDeck =
        HomeRouteWeatherCard.buildShuffledDeck(refreshed.length, _random);
    if (currentId != null && newDeck.length > 1) {
      final targetIdx =
          refreshed.indexWhere((element) => element.mountainId == currentId);
      if (targetIdx >= 0) {
        final posInDeck = newDeck.indexOf(targetIdx);
        if (posInDeck > 0) {
          final tmp = newDeck[0];
          newDeck[0] = newDeck[posInDeck];
          newDeck[posInDeck] = tmp;
        }
      }
    }

    setState(() {
      _entries = refreshed;
      _deck = newDeck;
      _deckCursor = 0;
    });
    _syncLoop();
    if (!widget.disableNetworkFetch) {
      unawaited(_hydrateAroundCursor());
    }
  }

  bool get _canRun {
    if (!mounted || !widget.isActive || _entries.length <= 1) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    if (MediaQuery.disableAnimationsOf(context)) return false;
    return _lifecycleState == AppLifecycleState.resumed;
  }

  void _syncLoop() {
    if (!_canRun) {
      _holdTimer?.cancel();
      _holdTimer = null;
      return;
    }
    if (!_tempController.isAnimating && _holdTimer == null) {
      _scheduleNextHold();
    }
  }

  void _scheduleNextHold() {
    _holdTimer?.cancel();
    if (!_canRun) return;
    _holdTimer = Timer(_holdDuration, _advanceToNextMountain);
  }

  void _onTransitionStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _fromTemp = _toTemp;
      _scheduleNextHold();
    }
  }

  void _advanceToNextMountain() {
    _holdTimer = null;
    if (!_canRun || _entries.length <= 1) return;
    final prevIdx = _currentEntryIndex;
    final current = _entries[prevIdx];
    if (_deckCursor + 1 < _deck.length) {
      _deckCursor++;
    } else {
      _deck = HomeRouteWeatherCard.buildShuffledDeck(
        _entries.length,
        _random,
        avoidFirstIndex: prevIdx,
      );
      _deckCursor = 0;
    }
    final next = _entries[_currentEntryIndex];
    setState(() {
      _fromTemp = current.temperatureC.toDouble();
      _toTemp = next.temperatureC.toDouble();
    });
    _tempController.forward(from: 0.0);
    if (!widget.disableNetworkFetch && widget.initialSnapshots == null) {
      unawaited(_hydrateAroundCursor());
    }
  }

  static String _shortMountainLabel(String name) {
    var clean = name.trim();
    final leading = RegExp(r'^(?:Gunung|Gn\.?|Mt\.?)\s+', caseSensitive: false);
    clean = clean.replaceFirst(leading, '').trim();
    return clean.isEmpty ? name.trim() : clean;
  }

  static PlusRouteContext _routeContextForPack(MountainPack pack) {
    final trail =
        pack.package.trails.isNotEmpty ? pack.package.trails.first : null;
    final summitM = (trail?.maxElevationM ?? pack.elevationM).toDouble();
    final gainM =
        trail?.elevationGainM ?? (summitM * 0.45).clamp(400.0, 2200.0);
    final basecampM = (summitM - gainM).clamp(300.0, 3500.0).toDouble();
    final center = pack.package.offline.bounds.center;
    final pts = trail?.points ?? const <dynamic>[];
    return PlusRouteContext(
      name: trail != null ? '${pack.name} - ${trail.name}' : pack.name,
      points: trail?.points ?? const [],
      trailId: trail?.id,
      mountainId: pack.id,
      trailName: trail?.name,
      gpxAssetPath: trail?.gpxAssetPath ?? pack.gpxAssetPath,
      distanceM: trail?.distanceM,
      elevationGainM: gainM,
      basecampElevationM: basecampM,
      summitElevationM: summitM,
      basecampCoord: pts.isNotEmpty ? trail!.points.first : center,
      summitCoord: pts.isNotEmpty ? trail!.points.last : center,
    );
  }

  List<HomeMountainWeatherSnapshot> _buildBaselineEntries({
    Map<String, HomeMountainWeatherSnapshot>? hydratedById,
  }) {
    final repoPacks = MountainCatalogRepository.instance.packs;
    final rawPacks = repoPacks.isNotEmpty
        ? repoPacks
        : MountainPackData.createDefaultPacks();
    const defaultConditions = <WeatherCondition>[
      WeatherCondition.lightRain,
      WeatherCondition.partlyCloudy,
      WeatherCondition.clear,
      WeatherCondition.rain,
      WeatherCondition.partlyCloudy,
      WeatherCondition.clear,
    ];
    const defaultRain = <int>[100, 35, 10, 85, 40, 15];

    final out = <HomeMountainWeatherSnapshot>[];
    for (var i = 0; i < rawPacks.length; i++) {
      final pack = rawPacks[i];
      final existing = hydratedById?[pack.id];
      if (existing != null) {
        out.add(existing);
        continue;
      }
      final cond = defaultConditions[i % defaultConditions.length];
      final rainPct = defaultRain[i % defaultRain.length];
      final estTemp =
          (26.5 - (pack.elevationM / 100.0) * 0.52).round().clamp(4, 24);
      out.add(
        HomeMountainWeatherSnapshot(
          mountainId: pack.id,
          mountainName: pack.name,
          shortLabel: _shortMountainLabel(pack.name),
          elevationM: pack.elevationM,
          temperatureC: estTemp,
          rainPercent: rainPct,
          condition: cond,
          routeContext: _routeContextForPack(pack),
        ),
      );
    }
    return out;
  }

  Future<void> _hydrateAroundCursor() async {
    if (_hydrationBusy || _disposed || !mounted || _deck.isEmpty) return;
    _hydrationBusy = true;
    try {
      final windowIds = <String>[];
      final windowCount = math.min(3, _deck.length);
      for (var offset = 0; offset < windowCount; offset++) {
        final idx = _deck[(_deckCursor + offset) % _deck.length];
        if (idx >= 0 && idx < _entries.length) {
          final id = _entries[idx].mountainId;
          if (!_hydratedIds.contains(id) && !_inFlightIds.contains(id)) {
            windowIds.add(id);
          }
        }
      }
      for (final mountainId in windowIds) {
        if (_disposed || !mounted) return;
        await _hydrateOneMountain(mountainId);
      }
    } finally {
      _hydrationBusy = false;
    }
  }

  Future<void> _hydrateOneMountain(String mountainId) async {
    final idx = _entries.indexWhere((e) => e.mountainId == mountainId);
    if (idx < 0 || _inFlightIds.contains(mountainId)) return;
    final item = _entries[idx];
    final routeCtx = item.routeContext;
    if (routeCtx == null) {
      _hydratedIds.add(mountainId);
      return;
    }

    _inFlightIds.add(mountainId);
    try {
      final cache = PlusContentDependencies.weatherCache;
      final repo = OpenMeteoRouteWeatherRepository();
      final nowUtc = widget.clock.nowUtc();
      final nowLocal = nowUtc.toLocal();
      final cacheKey = routeCtx.weatherCacheKey;

      RouteWeatherForecast? forecast;
      try {
        forecast = await cache.read(cacheKey);
      } catch (_) {}

      final stale = forecast == null ||
          nowUtc.difference(forecast.fetchedAtUtc) >=
              RouteWeatherForecast.cacheTtl;
      if (stale) {
        final completer = Completer<RouteWeatherForecast?>();
        _pendingCompleters.add(completer);
        late final Timer timeoutTimer;
        timeoutTimer = Timer(const Duration(seconds: 6), () {
          _activeTimers.remove(timeoutTimer);
          if (!completer.isCompleted) completer.complete(null);
        });
        _activeTimers.add(timeoutTimer);
        unawaited(
          repo.fetchForContext(route: routeCtx, nowLocal: nowLocal).then(
            (value) {
              if (!completer.isCompleted) completer.complete(value);
            },
            onError: (_) {
              if (!completer.isCompleted) completer.complete(null);
            },
          ),
        );
        final fresh = await completer.future;
        timeoutTimer.cancel();
        _activeTimers.remove(timeoutTimer);
        _pendingCompleters.remove(completer);
        if (fresh != null) {
          forecast = fresh;
          unawaited(cache.write(fresh));
          PlusContentDependencies.notifyWeatherUpdated(fresh);
        }
      }

      if (_disposed || !mounted || forecast == null || forecast.days.isEmpty) {
        return;
      }
      final current = forecast.currentSummaryAt(nowLocal);
      final summitTemp = current.summitTemperatureC.round();
      final rainPct = current.rainPercent;
      final cond = current.condition;

      _hydratedIds.add(mountainId);
      final targetIdx = _entries.indexWhere((e) => e.mountainId == mountainId);
      if (targetIdx < 0) return;

      setState(() {
        _entries[targetIdx] = HomeMountainWeatherSnapshot(
          mountainId: item.mountainId,
          mountainName: item.mountainName,
          shortLabel: item.shortLabel,
          elevationM: item.elevationM,
          temperatureC: summitTemp,
          rainPercent: rainPct,
          condition: cond,
          routeContext: routeCtx,
        );
        if (targetIdx == _currentEntryIndex) {
          _toTemp = summitTemp.toDouble();
          if (!_tempController.isAnimating) {
            _fromTemp = _toTemp;
          }
        }
      });
    } finally {
      _inFlightIds.remove(mountainId);
    }
  }

  void _onTapCurrent() {
    final entry = _entries[_currentEntryIndex];
    final hasPlus = PlusScope.maybeOf(context)?.hasPlus ?? false;
    if (!hasPlus) {
      unawaited(
        showPikoPlusFeatureGateway(
          context,
          featureName: 'Cuaca Rute',
          featureSummary:
              'Buka prakiraan suhu puncak, peringatan bahaya, dan cuaca tiap pos secara offline dengan Hiqeo Plus.',
        ),
      );
      return;
    }
    final routeCtx = entry.routeContext ??
        PlusRouteContext(
          name: entry.mountainName,
          mountainId: entry.mountainId,
          summitElevationM: entry.elevationM.toDouble(),
        );
    openPlusWeather(context, routeCtx.name, route: routeCtx);
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entries[_currentEntryIndex % _entries.length];
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    return HiqeoAnimatedGradientCard(
      key: const ValueKey<String>('home-route-weather-card'),
      palette: entry.palette,
      borderRadius: 26,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      semanticLabel:
          'Cuaca rute ${entry.shortLabel}, ${entry.condition.label}, '
          'peluang hujan ${entry.rainPercent} persen, suhu ${entry.temperatureC} derajat Celsius',
      onTap: _onTapCurrent,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'CUACA RUTE · ${entry.shortLabel.toUpperCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: fgSub,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${entry.condition.label} · Peluang ${entry.rainPercent}%',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          AnimatedBuilder(
            animation: _tempController,
            builder: (context, _) {
              final curvedT =
                  Curves.easeInOutCubic.transform(_tempController.value);
              final tempVal =
                  (_fromTemp + (_toTemp - _fromTemp) * curvedT).round();
              return Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  DotMatrixText(
                    '$tempVal',
                    dotSize: 3.1,
                    dotGap: 1.0,
                    letterSpacing: 3.0,
                    color: fg,
                  ),
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      '°C',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
