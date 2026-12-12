import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/brand/app_brand.dart';
import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/mountain_terrain_3d_view.dart';
import '../../history/presentation/widgets/history_route_tile_preview.dart';
import '../domain/kartu_data.dart';

/// 10 preset kartu aktivitas (2 peta GPX + 8 gaya foto modern).
enum KartuPreset {
  map2d,
  map3d,
  alpenglowDot,
  editorialPoster,
  prismGlassHud,
  alpinePolaroid,
  splitTelemetry,
  radialDial,
  clearStoryStamp,
  obsidianTopo,
}

typedef KartuStyle = KartuPreset;

extension KartuPresetMeta on KartuPreset {
  String get title => switch (this) {
        KartuPreset.map2d => 'Peta 2D GPX',
        KartuPreset.map3d => 'Peta 3D GPX',
        KartuPreset.alpenglowDot => 'Alpenglow Dot',
        KartuPreset.editorialPoster => 'Editorial Poster',
        KartuPreset.prismGlassHud => 'Prism Glass HUD',
        KartuPreset.alpinePolaroid => 'Alpine Polaroid',
        KartuPreset.splitTelemetry => 'Split Telemetry',
        KartuPreset.radialDial => 'Radial Dial',
        KartuPreset.clearStoryStamp => 'Clear Story Stamp',
        KartuPreset.obsidianTopo => 'Obsidian Topo',
      };

  String get subtitle => switch (this) {
        KartuPreset.map2d => 'Peta & jalur GPX',
        KartuPreset.map3d => 'Relief 3D & rute',
        KartuPreset.alpenglowDot => 'Foto · Dot-matrix',
        KartuPreset.editorialPoster => 'Foto · Tipografi tegas',
        KartuPreset.prismGlassHud => 'Foto · Panel kaca',
        KartuPreset.alpinePolaroid => 'Foto · Bingkai bersih',
        KartuPreset.splitTelemetry => 'Foto · Kolom data',
        KartuPreset.radialDial => 'Foto · Ring progres',
        KartuPreset.clearStoryStamp => 'Foto · Minimalis sudut',
        KartuPreset.obsidianTopo => 'Foto · Kontur peta',
      };

  String get badge => switch (this) {
        KartuPreset.map2d => 'PETA 2D GPX',
        KartuPreset.map3d => 'PETA 3D GPX',
        KartuPreset.alpenglowDot => 'ALPENGLOW',
        KartuPreset.editorialPoster => 'EDITORIAL',
        KartuPreset.prismGlassHud => 'PRISM-HUD',
        KartuPreset.alpinePolaroid => 'POLAROID',
        KartuPreset.splitTelemetry => 'SPLIT',
        KartuPreset.radialDial => 'RADIAL',
        KartuPreset.clearStoryStamp => 'STAMP',
        KartuPreset.obsidianTopo => 'TOPO',
      };

  bool get requiresPhoto =>
      this != KartuPreset.map2d && this != KartuPreset.map3d;
}

/// Kartu ringkasan aktivitas 4:5 untuk 10 preset modern Hiqeo 2.0.
/// Tanpa [BackdropFilter] agar ringan di galeri preset maupun tajam saat diekspor.
class KartuCard extends StatelessWidget {
  const KartuCard({
    super.key,
    required this.data,
    required this.preset,
    this.photoBytes,
    this.mapSnapshotBytes,
    this.transparentMapBackdrop = false,
    this.previewThumbnail = false,
    this.animateGradient = true,
  });

  final KartuData data;
  final KartuPreset preset;
  final Uint8List? photoBytes;
  final Uint8List? mapSnapshotBytes;
  final bool transparentMapBackdrop;
  final bool previewThumbnail;
  final bool animateGradient;

  static const Color _ink = Color(0xFFF8FAFC);

  String get _cleanPace =>
      data.averagePaceLabel == '\u2014' ? '-' : data.averagePaceLabel;

  String get _cleanMaxEle =>
      data.maxElevationLabel == '\u2014' ? '–' : data.maxElevationLabel;

  String get _maxEleDigits {
    final ele = data.maxElevationM;
    if (ele == null || !ele.isFinite || ele <= 0) return '–';
    return ele.round().toString();
  }

  String get _distDigits {
    final km = (data.distanceM / 1000.0).clamp(0.0, 999.0);
    return km.toStringAsFixed(1);
  }

  String? get _customActivityTitle {
    final trimmed = data.mountainName?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  String get _headerContext => data.isJogging
      ? (_customActivityTitle?.toUpperCase() ?? 'HIQEO · JOGGING')
      : data.mountainTitle.toUpperCase();

  List<TerrainRoutePoint>? _terrainPoints() {
    if (data.hasRealGeoPoints) {
      return TerrainRoutePoint.fromGeoCoordinates(
        data.geoPoints
            .map(
              (p) => (lat: p.lat, lng: p.lon, eleMeters: p.altitudeM),
            )
            .toList(growable: false),
      );
    }
    final route = data.route;
    if (route == null || route.length < 2) return null;
    final profile = data.profile;
    double? minAlt;
    double? maxAlt;
    if (profile != null && profile.length >= 2) {
      minAlt = profile.map((e) => e.altitudeM).reduce(math.min);
      maxAlt = profile.map((e) => e.altitudeM).reduce(math.max);
    }
    final altSpan = (minAlt != null && maxAlt != null && (maxAlt - minAlt) > 1)
        ? (maxAlt - minAlt)
        : null;
    return List<TerrainRoutePoint>.generate(route.length, (i) {
      final p = route[i];
      double? eleNorm;
      if (altSpan != null && profile != null && profile.isNotEmpty) {
        final idx = ((i / math.max(1, route.length - 1)) * (profile.length - 1))
            .round()
            .clamp(0, profile.length - 1);
        eleNorm = ((profile[idx].altitudeM - minAlt!) / altSpan).clamp(0.0, 1.0);
      }
      return TerrainRoutePoint(
        u: (0.14 + p.dx.clamp(0.0, 1.0) * 0.72),
        v: (0.14 + p.dy.clamp(0.0, 1.0) * 0.72),
        elevationNormalized: eleNorm,
      );
    }, growable: false);
  }

  Widget _photoBackdrop({
    HiqeoMeshPaletteId? palette,
    double topScrimAlpha = 0.50,
    double bottomScrimAlpha = 0.74,
  }) {
    final resolvedPalette = palette ?? _presetPaletteId(preset);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        HiqeoAnimatedGradient(
          palette: resolvedPalette,
          brightnessOverride: Brightness.light,
          borderRadius: 0,
          showBorder: false,
          animate: animateGradient && photoBytes == null,
        ),
        if (photoBytes != null)
          Image.memory(
            photoBytes!,
            key: const ValueKey<String>('kartu-photo'),
            fit: BoxFit.cover,
            gaplessPlayback: true,
          ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Colors.black.withValues(
                    alpha: photoBytes == null
                        ? (topScrimAlpha < 0.56 ? 0.56 : topScrimAlpha)
                        : topScrimAlpha,
                  ),
                  Colors.black.withValues(alpha: photoBytes == null ? 0.42 : 0.14),
                  Colors.black.withValues(
                    alpha: photoBytes == null
                        ? (bottomScrimAlpha < 0.80 ? 0.80 : bottomScrimAlpha)
                        : bottomScrimAlpha,
                  ),
                ],
                stops: const <double>[0.0, 0.45, 1.0],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static HiqeoMeshPaletteId _presetPaletteId(KartuPreset preset) {
    return switch (preset) {
      KartuPreset.alpenglowDot => HiqeoMeshPaletteId.kartuAlpenglowDot,
      KartuPreset.editorialPoster => HiqeoMeshPaletteId.kartuEditorialPoster,
      KartuPreset.prismGlassHud => HiqeoMeshPaletteId.kartuPrismGlassHud,
      KartuPreset.alpinePolaroid => HiqeoMeshPaletteId.kartuAlpinePolaroid,
      KartuPreset.splitTelemetry => HiqeoMeshPaletteId.kartuSplitTelemetry,
      KartuPreset.radialDial => HiqeoMeshPaletteId.kartuRadialDial,
      KartuPreset.clearStoryStamp => HiqeoMeshPaletteId.kartuClearStoryStamp,
      KartuPreset.obsidianTopo ||
      KartuPreset.map2d ||
      KartuPreset.map3d =>
        HiqeoMeshPaletteId.kartuObsidianTopo,
    };
  }

  @override
  Widget build(BuildContext context) {
    // Gunakan kanvas desain konsisten 320x400 lalu skalakan bersih agar 10
    // preset identik proporsinya baik di grid kecil maupun ekspor resolusi penuh.
    return Container(
      key: ValueKey<String>('kartu-card-${preset.name}'),
      color: transparentMapBackdrop
          ? Colors.transparent
          : const Color(0xFF0F172A),
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: 320,
          height: 400,
          child: switch (preset) {
            KartuPreset.map2d => _buildMap2d(),
            KartuPreset.map3d => _buildMap3d(),
            KartuPreset.alpenglowDot => _buildAlpenglowDot(),
            KartuPreset.editorialPoster => _buildEditorialPoster(),
            KartuPreset.prismGlassHud => _buildPrismGlassHud(),
            KartuPreset.alpinePolaroid => _buildAlpinePolaroid(),
            KartuPreset.splitTelemetry => _buildSplitTelemetry(),
            KartuPreset.radialDial => _buildRadialDial(),
            KartuPreset.clearStoryStamp => _buildClearStoryStamp(),
            KartuPreset.obsidianTopo => _buildObsidianTopo(),
          },
        ),
      ),
    );
  }

  Widget _buildMap2d() {
    final Widget mapLayer;
    if (mapSnapshotBytes != null) {
      mapLayer = KeyedSubtree(
        key: const ValueKey<String>('kartu-route'),
        child: Image.memory(
          mapSnapshotBytes!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    } else if (data.hasAnyGeoLocation) {
      mapLayer = HistoryRouteTilePreview(
        key: const ValueKey<String>('kartu-route'),
        points: data.geoPoints,
        isJogging: data.isJogging,
        isSatellite: false,
        showEndpoints: !data.isJogging,
      );
    } else {
      mapLayer = ColoredBox(
        color: const Color(0xFF0E1B1A),
        child: CustomPaint(
          key: const ValueKey<String>('kartu-route'),
          painter: _RealGeo2DFallbackPainter(
            route: data.route,
            geoPoints: data.geoPoints,
            showEndpoints: !data.isJogging,
          ),
        ),
      );
    }

    return _buildFullBleedMapOverlay(
      mapLayer: mapLayer,
    );
  }

  Widget _buildMap3d() {
    final Widget mapLayer;
    if (transparentMapBackdrop) {
      mapLayer = const KeyedSubtree(
        key: ValueKey<String>('kartu-route'),
        child: SizedBox.expand(),
      );
    } else if (mapSnapshotBytes != null) {
      mapLayer = KeyedSubtree(
        key: const ValueKey<String>('kartu-route'),
        child: Image.memory(
          mapSnapshotBytes!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    } else if (data.hasAnyGeoLocation) {
      mapLayer = ClipRect(
        key: const ValueKey<String>('kartu-route'),
        child: ColoredBox(
          color: const Color(0xFF0A1220),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateX(-0.34)
              ..multiply(Matrix4.diagonal3Values(1.22, 1.22, 1.0)),
            child: HistoryRouteTilePreview(
              points: data.geoPoints,
              isJogging: data.isJogging,
              isSatellite: true,
              showEndpoints: !data.isJogging,
            ),
          ),
        ),
      );
    } else {
      final seed = (data.maxElevationM ?? 3145).round();
      mapLayer = ColoredBox(
        color: const Color(0xFF0A1020),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 48, 12, 84),
          child: KeyedSubtree(
            key: const ValueKey<String>('kartu-route'),
            child: MountainTerrain3DView(
              mountainSeed: seed,
              recordedRoutePoints: _terrainPoints(),
              height: 268,
              terrainBaseColor: const Color(0xFF1E293B),
              terrainPeakColor: const Color(0xFF38BDF8),
              routeColor: const Color(0xFF6EE7B7),
              showEndpoints: !data.isJogging,
              interactive: false,
            ),
          ),
        ),
      );
    }

    return _buildFullBleedMapOverlay(
      mapLayer: mapLayer,
    );
  }

  Widget _buildFullBleedMapOverlay({
    required Widget mapLayer,
  }) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        mapLayer,
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Colors.black.withValues(alpha: 0.62),
                  Colors.black.withValues(alpha: 0.04),
                  Colors.black.withValues(alpha: 0.06),
                  Colors.black.withValues(alpha: 0.80),
                ],
                stops: const <double>[0.0, 0.24, 0.62, 1.0],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Align(
                alignment: Alignment.topRight,
                child: Text(
                  'HIQEO',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: _ink.withValues(alpha: 0.84),
                  ),
                ),
              ),
              const Spacer(),
              if (!data.isJogging) ...<Widget>[
                Text(
                  data.mountainTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${data.distanceLabel} · $_cleanMaxEle',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _ink.withValues(alpha: 0.90),
                  ),
                ),
              ] else ...<Widget>[
                Text(
                  _customActivityTitle ?? 'Rute Jogging',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${data.distanceLabel} · $_cleanPace · ${data.joggingTimeLabel}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _ink.withValues(alpha: 0.90),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAlpenglowDot() {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _photoBackdrop(),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _topHeaderContext(_headerContext),
              const Spacer(),
              Text(
                data.isJogging ? 'JARAK TEMPUH (KM)' : 'ELEVASI MAKSIMAL (MDPL)',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  color: _ink.withValues(alpha: 0.88),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: DotMatrixText(
                  data.isJogging ? _distDigits : _maxEleDigits,
                  dotSize: 3.4,
                  dotGap: 1.2,
                  letterSpacing: 3.2,
                  color: _ink,
                ),
              ),
              const SizedBox(height: 16),
              _standardMetricBar(),
              const SizedBox(height: 10),
              if (data.route != null)
                SizedBox(
                  height: 36,
                  child: _routeStrip(showEndpoints: false),
                ),
              const SizedBox(height: 8),
              _footerBrand(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEditorialPoster() {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _photoBackdrop(topScrimAlpha: 0.44, bottomScrimAlpha: 0.86),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _topHeaderContext(_headerContext),
              const Spacer(),
              Text(
                data.isJogging ? data.distanceLabel : data.mountainTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 30,
                  height: 1.05,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.8,
                  color: _ink,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                height: 2,
                width: 48,
                color: const Color(0xFFE07A4B),
                margin: const EdgeInsets.only(right: 228),
              ),
              const SizedBox(height: 12),
              _standardMetricBar(),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  if (data.route != null)
                    SizedBox(
                      width: 90,
                      height: 28,
                      child: _routeStrip(showEndpoints: false),
                    ),
                  const Spacer(),
                  _footerBrand(),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPrismGlassHud() {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _photoBackdrop(topScrimAlpha: 0.42, bottomScrimAlpha: 0.46),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _topHeaderContext(_headerContext),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xBA0F172A),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.36),
                    width: 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            data.isJogging
                                ? (_customActivityTitle ?? 'Aktivitas Jogging')
                                : data.mountainTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: _ink,
                            ),
                          ),
                        ),
                        const Icon(LucideIcons.mountain, size: 16, color: _ink),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _standardMetricBar(),
                    if (data.route != null) ...<Widget>[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 30,
                        child: _routeStrip(showEndpoints: false),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAlpinePolaroid() {
    const darkInk = Color(0xFF111827);
    const mutedInk = Color(0xFF475569);
    return ColoredBox(
      color: const Color(0xFFF8FAFC),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _photoBackdrop(topScrimAlpha: 0.16, bottomScrimAlpha: 0.28),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        data.isJogging
                            ? (_customActivityTitle ?? 'HIQEO · JOGGING')
                            : data.mountainTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: darkInk,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        data.isJogging
                            ? '${data.distanceLabel} · $_cleanPace · ${data.joggingTimeLabel}'
                            : '${data.distanceLabel} · $_cleanMaxEle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                if (data.route != null)
                  SizedBox(
                    width: 64,
                    height: 34,
                    child: _routeStrip(
                      color: const Color(0xFF0F766E),
                      showEndpoints: false,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSplitTelemetry() {
    return Row(
      children: <Widget>[
        Expanded(
          flex: 6,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              _photoBackdrop(topScrimAlpha: 0.25, bottomScrimAlpha: 0.45),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    data.isJogging
                        ? (_customActivityTitle ?? 'JOGGING')
                        : data.mountainTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 4,
          child: ColoredBox(
            color: const Color(0xFF141B29),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 20, 14, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _verticalStat('JARAK', data.distanceLabel),
                  const SizedBox(height: 14),
                  _verticalStat(
                    data.isJogging ? 'PACE' : 'ELEVASI',
                    data.isJogging ? _cleanPace : _cleanMaxEle,
                  ),
                  if (data.isJogging) ...<Widget>[
                    const SizedBox(height: 14),
                    _verticalStat('WAKTU', data.joggingTimeLabel),
                  ],
                  const Spacer(),
                  if (data.route != null)
                    SizedBox(
                      height: 44,
                      child: _routeStrip(
                        color: const Color(0xFF2DD4BF),
                        showEndpoints: false,
                      ),
                    ),
                  const SizedBox(height: 10),
                  _footerBrand(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRadialDial() {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _photoBackdrop(topScrimAlpha: 0.48, bottomScrimAlpha: 0.72),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _topHeaderContext(_headerContext),
              const Spacer(),
              Center(
                child: SizedBox(
                  width: 176,
                  height: 176,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      const Positioned.fill(
                        child: CustomPaint(painter: _RadialDialPainter()),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            data.isJogging ? 'JARAK' : 'PUNCAK',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.4,
                              color: _ink.withValues(alpha: 0.85),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            data.isJogging ? data.distanceLabel : _cleanMaxEle,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: _ink,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              _standardMetricBar(),
              const SizedBox(height: 8),
              _footerBrand(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClearStoryStamp() {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _photoBackdrop(topScrimAlpha: 0.34, bottomScrimAlpha: 0.62),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Align(
                alignment: Alignment.topRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.65),
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'HIQEO',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: _ink,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (!data.isJogging)
                          Text(
                            data.mountainTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: _ink,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          data.isJogging
                              ? '${data.distanceLabel}\n$_cleanPace · ${data.joggingTimeLabel}'
                              : '${data.distanceLabel} · $_cleanMaxEle',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                            color: _ink.withValues(alpha: 0.94),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (data.route != null)
                    SizedBox(
                      width: 80,
                      height: 54,
                      child: _routeStrip(showEndpoints: false),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildObsidianTopo() {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _photoBackdrop(topScrimAlpha: 0.62, bottomScrimAlpha: 0.80),
        Positioned.fill(
          child: CustomPaint(
            painter: _Map2DContourRoutePainter(
              route: data.route,
              showEndpoints: !data.isJogging,
              lineColor: const Color(0xFF38BDF8),
              contourColor: Colors.white.withValues(alpha: 0.14),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _topHeaderContext(_headerContext),
              const Spacer(),
              if (!data.isJogging)
                Text(
                  data.mountainTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              const SizedBox(height: 8),
              _standardMetricBar(),
              const SizedBox(height: 10),
              _footerBrand(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topHeaderContext(String text) {
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
        color: _ink.withValues(alpha: 0.92),
      ),
    );
  }

  Widget _standardMetricBar() {
    final items = data.isJogging
        ? <(String, String)>[
            ('JARAK', data.distanceLabel),
            ('PACE', _cleanPace),
            ('WAKTU', data.joggingTimeLabel),
          ]
        : <(String, String)>[
            ('JARAK', data.distanceLabel),
            ('ELEVASI MAKS', _cleanMaxEle),
          ];

    return Row(
      children: <Widget>[
        for (var i = 0; i < items.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  items[i].$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: _ink.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    items[i].$2,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _ink,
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

  Widget _verticalStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: _ink.withValues(alpha: 0.72),
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _routeStrip({
    Color color = const Color(0xFF6EE7B7),
    required bool showEndpoints,
  }) {
    return Semantics(
      container: true,
      label: data.isJogging ? 'Garis rute jogging' : 'Garis rute pendakian',
      child: CustomPaint(
        key: const ValueKey<String>('kartu-route'),
        painter: _SimpleRoutePainter(
          route: data.route ?? const <Offset>[],
          color: color,
          showEndpoints: showEndpoints,
        ),
      ),
    );
  }

  Widget _footerBrand() {
    return Row(
      children: <Widget>[
        Icon(
          data.isJogging ? LucideIcons.footprints : LucideIcons.mountain,
          size: 14,
          color: _ink.withValues(alpha: 0.90),
        ),
        const SizedBox(width: 6),
        Text(
          AppBrand.lockup,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
            color: _ink.withValues(alpha: 0.88),
          ),
        ),
      ],
    );
  }
}

class _RealGeo2DFallbackPainter extends CustomPainter {
  const _RealGeo2DFallbackPainter({
    required this.route,
    required this.geoPoints,
    required this.showEndpoints,
  });

  final List<Offset>? route;
  final List<KartuGeoPoint> geoPoints;
  final bool showEndpoints;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 0.8;

    const cols = 5;
    const rows = 6;
    for (var c = 1; c < cols; c++) {
      final x = size.width * (c / cols);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var r = 1; r < rows; r++) {
      final y = size.height * (r / rows);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (geoPoints.length >= 2) {
      var minLat = geoPoints.first.lat;
      var maxLat = geoPoints.first.lat;
      var minLon = geoPoints.first.lon;
      var maxLon = geoPoints.first.lon;
      for (final p in geoPoints.skip(1)) {
        if (p.lat < minLat) minLat = p.lat;
        if (p.lat > maxLat) maxLat = p.lat;
        if (p.lon < minLon) minLon = p.lon;
        if (p.lon > maxLon) maxLon = p.lon;
      }
      final coordStyle = TextStyle(
        fontSize: 8.5,
        fontWeight: FontWeight.w600,
        color: Colors.white.withValues(alpha: 0.42),
        letterSpacing: 0.4,
      );
      _drawCoordLabel(
        canvas,
        '${maxLat.toStringAsFixed(3)}, ${minLon.toStringAsFixed(3)}',
        const Offset(16, 56),
        coordStyle,
      );
      _drawCoordLabel(
        canvas,
        '${minLat.toStringAsFixed(3)}, ${maxLon.toStringAsFixed(3)}',
        Offset(size.width - 118, size.height - 96),
        coordStyle,
      );
    }

    final pts = (route == null || route!.length < 2)
        ? const <Offset>[
            Offset(0.16, 0.82),
            Offset(0.36, 0.64),
            Offset(0.58, 0.52),
            Offset(0.84, 0.24),
          ]
        : route!;
    final drawRect = Rect.fromLTWH(
      28,
      74,
      math.max(1.0, size.width - 56),
      math.max(1.0, size.height - 178),
    );
    final fitted = KartuData.fitRouteToRect(pts, drawRect.size, padding: 8)
        .map((p) => Offset(p.dx + drawRect.left, p.dy + drawRect.top))
        .toList(growable: false);
    if (fitted.length < 2) return;

    final path = Path()..moveTo(fitted.first.dx, fitted.first.dy);
    for (final p in fitted.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    const lineColor = Color(0xFF34D399);
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (showEndpoints) {
      canvas.drawCircle(fitted.first, 5.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        fitted.first,
        3.5,
        Paint()..color = const Color(0xFF22C55E),
      );
      canvas.drawCircle(fitted.last, 6.0, Paint()..color = Colors.white);
      canvas.drawCircle(
        fitted.last,
        3.8,
        Paint()..color = const Color(0xFFF97316),
      );
    }
  }

  void _drawCoordLabel(
    Canvas canvas,
    String text,
    Offset offset,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 112);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _RealGeo2DFallbackPainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.geoPoints != geoPoints ||
      oldDelegate.showEndpoints != showEndpoints;
}

class _Map2DContourRoutePainter extends CustomPainter {
  const _Map2DContourRoutePainter({
    required this.route,
    required this.showEndpoints,
    this.lineColor = const Color(0xFF6EE7B7),
    this.contourColor = const Color(0x24FFFFFF),
  });

  final List<Offset>? route;
  final bool showEndpoints;
  final Color lineColor;
  final Color contourColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = contourColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    for (var i = 1; i <= 3; i++) {
      final x = size.width * (i / 4);
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final pts = (route == null || route!.length < 2)
        ? const <Offset>[
            Offset(0.16, 0.82),
            Offset(0.36, 0.64),
            Offset(0.58, 0.52),
            Offset(0.84, 0.24),
          ]
        : route!;
    final fitted = KartuData.fitRouteToRect(pts, size, padding: 16);
    if (fitted.length < 2) return;

    final path = Path()..moveTo(fitted.first.dx, fitted.first.dy);
    for (final p in fitted.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor.withValues(alpha: 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (showEndpoints) {
      canvas.drawCircle(fitted.first, 4.0, Paint()..color = Colors.white);
      canvas.drawCircle(fitted.last, 4.5, Paint()..color = lineColor);
    }
  }

  @override
  bool shouldRepaint(covariant _Map2DContourRoutePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.showEndpoints != showEndpoints ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.contourColor != contourColor;
}

class _SimpleRoutePainter extends CustomPainter {
  const _SimpleRoutePainter({
    required this.route,
    required this.color,
    required this.showEndpoints,
  });

  final List<Offset> route;
  final Color color;
  final bool showEndpoints;

  @override
  void paint(Canvas canvas, Size size) {
    if (route.length < 2) return;
    final fitted = KartuData.fitRouteToRect(route, size, padding: 4);
    if (fitted.length < 2) return;
    final path = Path()..moveTo(fitted.first.dx, fitted.first.dy);
    for (final p in fitted.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (showEndpoints) {
      canvas.drawCircle(fitted.first, 3.0, Paint()..color = Colors.white);
      canvas.drawCircle(fitted.last, 3.0, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _SimpleRoutePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.color != color ||
      oldDelegate.showEndpoints != showEndpoints;
}

class _RadialDialPainter extends CustomPainter {
  const _RadialDialPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 8;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi * 0.78,
      math.pi * 1.42,
      false,
      Paint()
        ..color = const Color(0xFF6EE7B7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RadialDialPainter oldDelegate) => false;
}
