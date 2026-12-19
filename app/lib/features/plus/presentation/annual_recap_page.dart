import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/brand/app_brand.dart';
import '../../../core/ui/prism/prism.dart';
import '../../../design/gooey/gooey_switch.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/line_icons.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../kartu/application/kartu_exporter.dart';
import '../../map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../application/annual_recap_video_exporter.dart';
import '../application/plus_scope.dart';
import '../domain/annual_recap.dart';
import '../domain/hike_analytics.dart';
import 'widgets/annual_recap_card.dart';
import 'widgets/plus_widgets.dart';

/// D5 Rekap Tahunan bergaya Open Canvas (Peta 2D + Putar Rute, Video 9:16, Dek Story 9:16).
class AnnualRecapPage extends StatefulWidget {
  const AnnualRecapPage({
    super.key,
    this.repository,
    this.exporter = const DeviceKartuExporter(),
    this.videoExporter = const DeviceRecapVideoExporter(),
    this.nowLocal,
  });

  final TrackingRepository? repository;
  final KartuExporter exporter;
  final RecapVideoExporter videoExporter;
  final DateTime? nowLocal;

  @override
  State<AnnualRecapPage> createState() => _AnnualRecapPageState();
}

class _AnnualRecapPageState extends State<AnnualRecapPage> {
  final GlobalKey _boundaryKey = GlobalKey();
  final GlobalKey<HiqeoRoute3DMapViewState> _recapMapKey =
      GlobalKey<HiqeoRoute3DMapViewState>();

  AppDatabase? _database;
  bool _loading = true;
  String? _error;
  AnnualRecap? _recap;
  bool _hideLocations = false;
  bool _isSatellite = false;
  bool _sharing = false;
  bool _exportingVideo = false;
  double _videoProgress = 0.0;
  RecapStoryVariant _selectedVariant = RecapStoryVariant.summary;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    final database = _database;
    if (database != null) {
      DriftTrackingRepository.unregisterDatabase(database);
      unawaited(database.close());
    }
    super.dispose();
  }

  Future<TrackingRepository?> _openRepository() async {
    final injected = widget.repository;
    if (injected != null) return injected;
    final existing = _database;
    if (existing != null) return DriftTrackingRepository(existing);
    try {
      final file = await defaultAppDatabaseFile();
      final database = openAppDatabase(file);
      if (!mounted) {
        await database.close();
        return null;
      }
      _database = database;
      return DriftTrackingRepository(database);
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repository = await _openRepository();
    if (!mounted) return;
    if (repository == null) {
      setState(() {
        _loading = false;
        _error = 'Data pendakian lokal belum dapat dibuka.';
      });
      return;
    }
    try {
      final sessions = await repository.watchSessions().first;
      final completed = sessions
          .where((session) => session.status == TrackingSessionStatus.completed)
          .toList()
        ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
      final samples = <HikeSample>[];
      for (final session in completed) {
        List<TrackPoint> points = const <TrackPoint>[];
        try {
          points = await repository.points(session.id);
        } catch (_) {
          points = const <TrackPoint>[];
        }
        samples.add(HikeSample(session: session, points: points));
      }
      if (!mounted) return;
      final body = BodyMetricsStore.instance;
      setState(() {
        _recap = AnnualRecap.build(
          samples: samples,
          nowLocal: widget.nowLocal ?? DateTime.now(),
          weightKg: body.effectiveWeightKg,
          heightCm: body.effectiveHeightCm,
        );
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Riwayat pendakian belum dapat dibaca.';
      });
    }
  }

  ThemeData _buildDarkExportTheme(BuildContext context) =>
      Theme.of(context).copyWith(
        brightness: Brightness.dark,
        extensions: const <ThemeExtension<dynamic>>[
          HiqeoColors.dark,
          HiqeoPrismTheme.obsidian,
        ],
      );

  Future<void> _shareCard(RecapStoryVariant variant) async {
    if (_sharing || _exportingVideo) return;
    setState(() => _sharing = true);
    OverlayEntry? exportOverlay;
    try {
      var targetKey = _boundaryKey;
      final recap = _recap;
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      Uint8List? mapSnapshot;
      if (!_hideLocations && variant == RecapStoryVariant.perspectiveRoute) {
        try {
          mapSnapshot = await _recapMapKey.currentState?.captureSnapshot();
        } catch (_) {
          mapSnapshot = null;
        }
      }
      if (recap != null && overlay != null && mounted) {
        final exportKey = GlobalKey();
        final peakBadges =
            PlusScope.maybeOf(context)?.peakBadgesEnabled ?? false;
        final darkTheme = _buildDarkExportTheme(context);
        final mediaQuery = MediaQuery.of(context).copyWith(
          textScaler: TextScaler.noScaling,
        );
        exportOverlay = OverlayEntry(
          builder: (_) => Positioned(
            left: -10000,
            top: 0,
            width: AnnualRecapStoryExportCanvas.logicalWidth,
            height: AnnualRecapStoryExportCanvas.logicalHeight,
            child: MediaQuery(
              data: mediaQuery,
              child: Theme(
                data: darkTheme,
                child: Material(
                  type: MaterialType.transparency,
                  child: RepaintBoundary(
                    key: exportKey,
                    child: AnnualRecapStoryExportCanvas(
                      recap: recap,
                      hideLocations: _hideLocations,
                      peakBadgesEnabled: peakBadges,
                      variant: variant,
                      mapSnapshotBytes: mapSnapshot,
                      isSatellite: _isSatellite,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        overlay.insert(exportOverlay);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        targetKey = exportKey;
      }

      final bytes = await widget.exporter.capturePng(targetKey);
      exportOverlay?.remove();
      exportOverlay = null;
      if (!mounted) return;
      if (bytes == null) {
        _notify('Kartu belum bisa dibuat. Coba lagi.');
        return;
      }
      final shared = await widget.exporter.sharePng(
        bytes,
        'hiqeo-rekap-${_recap?.year ?? DateTime.now().year}-${variant.name}-9x16.png',
      );
      if (!mounted) return;
      _notify(
        shared
            ? 'Kartu 9:16 siap dibagikan.'
            : 'Lembar berbagi belum bisa dibuka di perangkat ini.',
      );
    } finally {
      exportOverlay?.remove();
      if (mounted) setState(() => _sharing = false);
    }
  }

  bool get _hasShareableRoute {
    final recap = _recap;
    if (recap == null) return false;
    return recap.hardestRouteGeoPoints.length >= 2 ||
        (recap.route != null && recap.route!.length >= 2);
  }

  Future<void> _shareReplayVideo() async {
    final recap = _recap;
    if (_sharing || _exportingVideo || recap == null) return;
    if (!_hasShareableRoute) {
      _notify('Rute belum tersedia untuk dirender menjadi video 9:16.');
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _exportingVideo = true;
      _videoProgress = 0.02;
    });
    try {
      final renderer = AnnualRecapReplayVideoRenderer(
        exporter: widget.videoExporter,
      );
      final mp4Path = await renderer.renderMp4(
        recap: recap,
        hideLocations: _hideLocations,
        isSatellite: _isSatellite,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _videoProgress = p);
        },
      );
      if (!mounted) return;
      if (mp4Path == null || mp4Path.isEmpty) {
        _notify('Video replay 9:16 belum bisa dibuat di perangkat ini.');
        return;
      }
      final shared = await widget.videoExporter.shareVideo(
        mp4Path,
        subject: '${AppBrand.shareSubject} · Rekap ${recap.year}',
      );
      if (!mounted) return;
      _notify(
        shared
            ? 'Video replay 9:16 siap dibagikan.'
            : 'Lembar berbagi belum bisa dibuka di perangkat ini.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _exportingVideo = false;
          _videoProgress = 0.0;
        });
      }
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return Scaffold(
      backgroundColor: prism.canvasColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HiqeoSpacing.lg,
                    HiqeoSpacing.sm,
                    HiqeoSpacing.lg,
                    HiqeoSpacing.sm,
                  ),
                  child: Row(
                    children: <Widget>[
                      PlusCircleButton(
                        icon: HiqeoIcons.chevronLeft,
                        label: 'Kembali',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Rekap Tahunan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: prism.textPrimary,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: HiqeoSpacing.lg),
                    child: _content(context),
                  ),
                ),
                if (_recap != null && !_recap!.isEmpty)
                  _bottomControls(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: HiqeoSpacing.xxl),
        child: Center(
          child: CircularProgressIndicator(color: colors.primary),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: PlusEmptyState(
          icon: HiqeoIcons.warning,
          title: 'Rekap belum bisa dibuka',
          message: _error!,
          action: HiqeoButton(
            label: 'Coba lagi',
            variant: HiqeoButtonVariant.secondary,
            onPressed: _load,
          ),
        ),
      );
    }
    final recap = _recap;
    if (recap == null || recap.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: PlusEmptyState(
          icon: HiqeoIcons.mountain,
          title: 'Belum ada aktivitas di ${recap?.year ?? DateTime.now().year}',
          message: 'Rekap terbentuk dari sesi selesai yang tersimpan di HP ini. '
              'Selesaikan satu sesi untuk membuka kartunya.',
          action: HiqeoButton(
            label: 'Mulai aktivitas',
            onPressed: () => context.go('/lacak'),
          ),
        ),
      );
    }
    final peakBadges = PlusScope.maybeOf(context)?.peakBadgesEnabled ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RepaintBoundary(
          key: _boundaryKey,
          child: AnnualRecapCard(
            recap: recap,
            hideLocations: _hideLocations,
            peakBadgesEnabled: peakBadges,
            mapKey: _recapMapKey,
            isSatellite: _isSatellite,
            onSatelliteChanged: (sat) {
              if (mounted && _isSatellite != sat) {
                setState(() => _isSatellite = sat);
              }
            },
            onShareReplayVideo: _hasShareableRoute ? _shareReplayVideo : null,
            exportingVideo: _exportingVideo,
            videoProgress: _videoProgress,
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: HiqeoOpenCanvasDivider(verticalSpacing: 22),
        ),
        // Dek Story 9:16 (3 varian vertikal siap bagikan yang menghormati sakelar privasi)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            key: const ValueKey<String>('recap-story-deck-section'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'DEK STORY 9:16',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Pilih varian kartu 9:16 untuk dibagikan',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final variant in RecapStoryVariant.values) ...<Widget>[
                      if (variant != RecapStoryVariant.values.first)
                        const SizedBox(width: 8),
                      Material(
                        color: _selectedVariant == variant
                            ? colors.primary
                            : Colors.transparent,
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: _selectedVariant == variant
                                ? colors.primary
                                : colors.hairline,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: ValueKey<String>(
                            'recap-story-variant-${variant.name}',
                          ),
                          customBorder: const StadiumBorder(),
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            setState(() => _selectedVariant = variant);
                          },
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: 44,
                              minWidth: 44,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Center(
                                widthFactor: 1.0,
                                child: Text(
                                  variant.label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: _selectedVariant == variant
                                        ? colors.onPrimary
                                        : colors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: AspectRatio(
                    key: const ValueKey<String>('recap-story-preview-aspect'),
                    aspectRatio: AnnualRecapStoryExportCanvas.aspectRatio,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Theme(
                          data: _buildDarkExportTheme(context),
                          child: AnnualRecapStoryExportCanvas(
                            recap: recap,
                            hideLocations: _hideLocations,
                            peakBadgesEnabled: peakBadges,
                            variant: _selectedVariant,
                            isSatellite: _isSatellite,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              PlusNotice(
                icon: HiqeoIcons.lock,
                text: 'Lokasi hanya disembunyikan di kartu. Data GPS dan '
                    'riwayat di HP ini tetap utuh.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bottomControls(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: colors.hairline, width: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          20,
          HiqeoSpacing.sm,
          20,
          HiqeoSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Sembunyikan lokasi di kartu',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                GooeySwitch(
                  key: const ValueKey<String>('recap-location-switch'),
                  value: _hideLocations,
                  onChanged: (value) => setState(() => _hideLocations = value),
                  semanticsLabel: 'Sembunyikan lokasi di kartu',
                  style: GooeySwitchStyle.standard(colors),
                ),
              ],
            ),
            const SizedBox(height: HiqeoSpacing.sm),
            Row(
              children: <Widget>[
                Expanded(
                  flex: 3,
                  child: HiqeoButton(
                    key: const ValueKey<String>('recap-share-card-btn'),
                    label: _sharing
                        ? 'Menyiapkan...'
                        : 'Kartu 9:16 (${_selectedVariant.label})',
                    semanticLabel:
                        'Bagikan kartu 9 banding 16 varian ${_selectedVariant.label}',
                    isLoading: _sharing,
                    onPressed: (_sharing || _exportingVideo)
                        ? null
                        : () => _shareCard(_selectedVariant),
                  ),
                ),
                if (_hasShareableRoute) ...<Widget>[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: HiqeoButton(
                      key: const ValueKey<String>('recap-share-video-btn'),
                      variant: HiqeoButtonVariant.secondary,
                      label: _exportingVideo
                          ? '${(_videoProgress * 100).round()}%'
                          : 'Video 9:16',
                      semanticLabel: 'Bagikan video replay rute 9 banding 16',
                      isLoading: _exportingVideo,
                      onPressed: (_sharing || _exportingVideo)
                          ? null
                          : _shareReplayVideo,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
