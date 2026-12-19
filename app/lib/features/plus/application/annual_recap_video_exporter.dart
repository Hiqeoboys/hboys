import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/brand/app_brand.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../infrastructure/network/hiqeo_http_overrides.dart';
import '../../kartu/domain/kartu_data.dart';
import '../domain/annual_recap.dart';
import '../domain/plus_format.dart';

/// Antarmuka ekspor & berbagi video MP4 9:16 agar dapat diuji tanpa channel native.
abstract interface class RecapVideoExporter {
  Future<String?> encodeMp4FromFrames({
    required List<String> framePaths,
    required String outputPath,
    required int width,
    required int height,
    required int fps,
    required int bitrateBps,
  });

  Future<bool> shareVideo(String filePath, {String? subject});
}

class DeviceRecapVideoExporter implements RecapVideoExporter {
  const DeviceRecapVideoExporter();

  static const MethodChannel _media = MethodChannel('id.nama.nama_app/media');

  @override
  Future<String?> encodeMp4FromFrames({
    required List<String> framePaths,
    required String outputPath,
    required int width,
    required int height,
    required int fps,
    required int bitrateBps,
  }) async {
    try {
      final path = await _media.invokeMethod<String>(
        'encodeVideoFromFrames',
        <String, Object?>{
          'framePaths': framePaths,
          'outputPath': outputPath,
          'width': width,
          'height': height,
          'fps': fps,
          'bitrateBps': bitrateBps,
        },
      );
      return (path != null && path.isNotEmpty) ? path : null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> shareVideo(String filePath, {String? subject}) async {
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(filePath, mimeType: 'video/mp4')],
          subject: subject ?? AppBrand.shareSubject,
        ),
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (_) {
      return false;
    }
  }
}

/// Merender video replay rute Rekap Tahunan berasio ketat 9:16 (720x1280 HD)
/// dengan peta 2D Default/Satelit (tanpa watermark Mapbox, tanpa 3D) atau kanvas
/// anonim saat privasi aktif, lalu menyusunnya menjadi MP4 H.264 siap bagikan.
class AnnualRecapReplayVideoRenderer {
  const AnnualRecapReplayVideoRenderer({
    this.exporter = const DeviceRecapVideoExporter(),
  });

  final RecapVideoExporter exporter;

  /// Resolusi vertikal ketat 9:16 (720 / 1280 = 9 / 16).
  static const int videoWidth = 720;
  static const int videoHeight = 1280;
  static const double aspectRatio = 9 / 16;
  static const int fps = 24;
  static const int defaultFrameCount = 108; // 4,5 detik @ 24fps
  static const int bitrateBps = 4500000;

  static const Rect _mapRect = Rect.fromLTWH(44, 214, 632, 616);

  Future<String?> renderMp4({
    required AnnualRecap recap,
    required bool hideLocations,
    required bool isSatellite,
    ValueChanged<double>? onProgress,
    Directory? workingDirOverride,
    int? frameCountOverride,
    bool fetchNetworkTiles = true,
  }) async {
    final validGeo = _validGeoPoints(recap.hardestRouteGeoPoints);
    final hasGeo = !hideLocations && validGeo.length >= 2;
    final hasNormalized = recap.route != null && recap.route!.length >= 2;
    if (!hasGeo && !hasNormalized) return null;

    final totalFrames = (frameCountOverride ?? defaultFrameCount).clamp(6, 240);
    final baseDir = workingDirOverride ?? await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final framesDir = Directory('${baseDir.path}/hiqeo_recap_frames_$stamp');
    await framesDir.create(recursive: true);
    final outputPath =
        '${baseDir.path}/hiqeo-rekap-${recap.year}-replay-9x16-$stamp.mp4';

    final tileImages = <_PositionedTileImage>[];
    ui.Image? backdrop;
    try {
      onProgress?.call(0.05);

      // Proyeksi rute ke ruang piksel _mapRect agar peta & animasi sinkron 100%.
      final List<Offset> projectedPoints;
      if (hasGeo) {
        final vp = _VideoMercatorViewport.fit(
          points: validGeo,
          rect: _mapRect,
          isSatellite: isSatellite,
        );
        projectedPoints = <Offset>[
          for (final pt in validGeo) vp.project(pt),
        ];
        if (fetchNetworkTiles) {
          final loaded = await _loadTilesForViewport(vp, baseDir);
          tileImages.addAll(loaded);
        }
      } else {
        const inset = 56.0;
        final innerW = _mapRect.width - inset * 2;
        final innerH = _mapRect.height - inset * 2;
        projectedPoints = <Offset>[
          for (final pt in recap.route!)
            Offset(
              _mapRect.left + inset + pt.dx * innerW,
              _mapRect.top + inset + pt.dy * innerH,
            ),
        ];
      }

      onProgress?.call(0.14);

      backdrop = await _renderStaticBackdrop(
        recap: recap,
        hideLocations: hideLocations,
        isSatellite: isSatellite,
        projectedPoints: projectedPoints,
        tiles: tileImages,
      );

      final framePaths = <String>[];
      for (var i = 0; i < totalFrames; i++) {
        final replayProgress = _replayProgressAtFrame(i, totalFrames);
        final frameImage = await _renderAnimatedFrame(
          backdrop: backdrop,
          recap: recap,
          hideLocations: hideLocations,
          isSatellite: isSatellite,
          projectedPoints: projectedPoints,
          validGeo: hasGeo ? validGeo : null,
          progress: replayProgress,
        );
        try {
          final byteData =
              await frameImage.toByteData(format: ui.ImageByteFormat.png);
          if (byteData != null) {
            final framePath =
                '${framesDir.path}/f_${i.toString().padLeft(4, '0')}.png';
            await File(framePath).writeAsBytes(
              byteData.buffer.asUint8List(),
              flush: false,
            );
            framePaths.add(framePath);
          }
        } finally {
          frameImage.dispose();
        }

        onProgress?.call(0.14 + 0.72 * ((i + 1) / totalFrames));
        if (i % 4 == 3) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      if (framePaths.isEmpty) return null;

      onProgress?.call(0.90);
      final encoded = await exporter.encodeMp4FromFrames(
        framePaths: framePaths,
        outputPath: outputPath,
        width: videoWidth,
        height: videoHeight,
        fps: fps,
        bitrateBps: bitrateBps,
      );
      onProgress?.call(1.0);
      return encoded;
    } finally {
      backdrop?.dispose();
      for (final tile in tileImages) {
        tile.image.dispose();
      }
      try {
        if (await framesDir.exists()) {
          await framesDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// Kurva waktu sinematis: 0,35 dtk intro -> 3,15 dtk gerak halus -> 1,0 dtk tahan akhir.
  static double _replayProgressAtFrame(int frameIndex, int totalFrames) {
    if (totalFrames <= 1) return 1.0;
    final t = frameIndex / (totalFrames - 1);
    const introEnd = 0.08;
    const moveEnd = 0.78;
    if (t <= introEnd) return 0.0;
    if (t >= moveEnd) return 1.0;
    final normalized = (t - introEnd) / (moveEnd - introEnd);
    return Curves.easeInOutCubic.transform(normalized.clamp(0.0, 1.0));
  }

  static List<KartuGeoPoint> _validGeoPoints(List<KartuGeoPoint> raw) {
    final out = <KartuGeoPoint>[];
    for (final p in raw) {
      if (!p.lat.isFinite || !p.lon.isFinite) continue;
      if (p.lat.abs() > 85.05 || p.lon.abs() > 180.0) continue;
      if (p.lat == 0.0 && p.lon == 0.0) continue;
      out.add(p);
    }
    return out;
  }

  Future<List<_PositionedTileImage>> _loadTilesForViewport(
    _VideoMercatorViewport vp,
    Directory baseDir,
  ) async {
    final cacheDir = Directory('${baseDir.path}/hiqeo_preview_tiles');
    try {
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
    } catch (_) {}

    final futures = <Future<_PositionedTileImage?>>[
      for (final tile in vp.tiles)
        _fetchAndDecodeTile(tile, vp, cacheDir),
    ];
    final results = await Future.wait<_PositionedTileImage?>(futures);
    return results.whereType<_PositionedTileImage>().toList(growable: false);
  }

  Future<_PositionedTileImage?> _fetchAndDecodeTile(
    _VideoTileCoord tile,
    _VideoMercatorViewport vp,
    Directory cacheDir,
  ) async {
    Uint8List? bytes;
    final diskFile = File('${cacheDir.path}/${tile.cacheKey}.png');
    try {
      if (await diskFile.exists()) {
        final raw = await diskFile.readAsBytes();
        if (raw.isNotEmpty) bytes = raw;
      }
    } catch (_) {}

    if (bytes == null) {
      try {
        final resp = await http
            .get(
              Uri.parse(tile.url),
              headers: const <String, String>{
                'User-Agent': HiqeoHttpOverrides.userAgent,
              },
            )
            .timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          bytes = resp.bodyBytes;
          try {
            await diskFile.writeAsBytes(bytes);
          } catch (_) {}
        }
      } catch (_) {}
    }

    if (bytes == null) return null;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return _PositionedTileImage(
        image: frame.image,
        dstRect: Rect.fromLTWH(
          _mapRect.left + tile.x * 256.0 - vp.originX,
          _mapRect.top + tile.y * 256.0 - vp.originY,
          256.0,
          256.0,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<ui.Image> _renderStaticBackdrop({
    required AnnualRecap recap,
    required bool hideLocations,
    required bool isSatellite,
    required List<Offset> projectedPoints,
    required List<_PositionedTileImage> tiles,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, videoWidth.toDouble(), videoHeight.toDouble()),
    );

    const bgColor = Color(0xFF080B12);
    const textPrimary = Color(0xFFF5F7FA);
    const textSecondary = Color(0xFF9BA6B8);
    const hairline = Color(0x28FFFFFF);
    const accentTeal = Color(0xFF2DD4BF);
    const routeOrange = Color(0xFFF97316);

    // 1. Latar Obsidian + micro-dot halus
    canvas.drawRect(
      Rect.fromLTWH(0, 0, videoWidth.toDouble(), videoHeight.toDouble()),
      Paint()..color = bgColor,
    );
    final dotPaint = Paint()..color = const Color(0x16F5F7FA);
    for (double y = 18; y < videoHeight; y += 36) {
      for (double x = 18; x < videoWidth; x += 36) {
        canvas.drawCircle(Offset(x, y), 1.3, dotPaint);
      }
    }

    // 2. Header aman margin Story/Reels (top = 74px)
    _drawText(
      canvas,
      text: '${AppBrand.lockup} · REKAP ${recap.year}',
      offset: const Offset(48, 72),
      maxWidth: 420,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: 2.2,
        color: textSecondary,
      ),
    );
    _drawText(
      canvas,
      text: hideLocations ? 'MODE PRIVASI' : 'REPLAY 9:16',
      offset: const Offset(440, 74),
      maxWidth: 232,
      align: TextAlign.right,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.6,
        color: accentTeal,
      ),
    );

    final routeHeading = hideLocations
        ? 'Rute Terberat ${recap.year}'
        : (recap.hardestTitle ?? 'Rute Terberat ${recap.year}');
    _drawText(
      canvas,
      text: routeHeading,
      offset: const Offset(48, 110),
      maxWidth: 624,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 38,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
        color: textPrimary,
      ),
    );
    _drawText(
      canvas,
      text: hideLocations
          ? 'Lokasi disembunyikan · ${formatKm(recap.hardestDistanceM)} · +${groupDigits(recap.hardestElevationGainM.round())} m'
          : '${formatKm(recap.hardestDistanceM)} · +${groupDigits(recap.hardestElevationGainM.round())} m tanjakan',
      offset: const Offset(48, 162),
      maxWidth: 624,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 21,
        fontWeight: FontWeight.w600,
        color: textSecondary,
        fontFeatures: kHiqeoTabularFigures,
      ),
    );

    // 3. Bingkai peta 2D (tile Esri Topo/Satelit atau grid kontur gelap)
    final mapRRect = RRect.fromRectAndRadius(
      _mapRect,
      const Radius.circular(32),
    );
    canvas.save();
    canvas.clipRRect(mapRRect);
    canvas.drawRect(
      _mapRect,
      Paint()..color = const Color(0xFF0E1624),
    );

    // Grid kontur fallback (tetap terlihat jika offline atau mode privasi)
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x18CBD5E1);
    for (var x = _mapRect.left + 28; x < _mapRect.right; x += 48) {
      canvas.drawLine(
        Offset(x, _mapRect.top),
        Offset(x, _mapRect.bottom),
        gridPaint,
      );
    }
    for (var y = _mapRect.top + 28; y < _mapRect.bottom; y += 48) {
      canvas.drawLine(
        Offset(_mapRect.left, y),
        Offset(_mapRect.right, y),
        gridPaint,
      );
    }

    if (!hideLocations && tiles.isNotEmpty) {
      final tilePaint = Paint()..filterQuality = FilterQuality.medium;
      for (final tile in tiles) {
        final src = Rect.fromLTWH(
          0,
          0,
          tile.image.width.toDouble(),
          tile.image.height.toDouble(),
        );
        canvas.drawImageRect(tile.image, src, tile.dstRect, tilePaint);
      }
      // Scrim gelap lembut agar garis rute oranye menonjol tajam
      canvas.drawRect(
        _mapRect,
        Paint()
          ..color = isSatellite
              ? const Color(0x4206101C)
              : const Color(0x5209101E),
      );
    }

    // Jejak jalur dasar redup agar konteks seluruh lintasan terlihat
    if (projectedPoints.length >= 2) {
      final fullPath = Path()
        ..moveTo(projectedPoints.first.dx, projectedPoints.first.dy);
      for (var i = 1; i < projectedPoints.length; i++) {
        fullPath.lineTo(projectedPoints[i].dx, projectedPoints[i].dy);
      }
      canvas.drawPath(
        fullPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 10.0
          ..color = const Color(0x8806101C),
      );
      canvas.drawPath(
        fullPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 4.6
          ..color = (isSatellite && !hideLocations
                  ? const Color(0xFF7DD3FC)
                  : routeOrange)
              .withValues(alpha: 0.34),
      );
    }
    canvas.restore();

    // Rim tipis bingkai peta
    canvas.drawRRect(
      mapRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = hairline,
    );

    // 4. Blok metrik Rekap Tahunan (di bawah progress bar y = 860..1180)
    canvas.drawLine(
      const Offset(48, 886),
      const Offset(672, 886),
      Paint()
        ..color = hairline
        ..strokeWidth = 1.4,
    );

    _drawStatColumn(
      canvas,
      x: 48,
      y: 912,
      width: 186,
      label: 'SESI',
      value: '${recap.sessionCount}',
    );
    _drawStatColumn(
      canvas,
      x: 258,
      y: 912,
      width: 204,
      label: 'TOTAL JARAK',
      value: formatKm(recap.distanceM),
    );
    _drawStatColumn(
      canvas,
      x: 484,
      y: 912,
      width: 188,
      label: 'TANJAKAN',
      value: '+${groupDigits(recap.elevationGainM.round())} m',
    );

    canvas.drawLine(
      const Offset(48, 1022),
      const Offset(672, 1022),
      Paint()
        ..color = hairline
        ..strokeWidth = 1.4,
    );

    _drawText(
      canvas,
      text: recap.verticalPerspective.summaryLabel,
      offset: const Offset(48, 1044),
      maxWidth: 624,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 25,
        fontWeight: FontWeight.w800,
        color: textPrimary,
        fontFeatures: kHiqeoTabularFigures,
      ),
    );
    _drawText(
      canvas,
      text:
          'Arketipe: ${recap.archetype.title} · ${formatDuration(recap.movingSeconds)} bergerak',
      offset: const Offset(48, 1084),
      maxWidth: 624,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: textSecondary,
        fontFeatures: kHiqeoTabularFigures,
      ),
    );

    // 5. Footer aman margin bawah
    canvas.drawLine(
      const Offset(48, 1146),
      const Offset(672, 1146),
      Paint()
        ..color = hairline
        ..strokeWidth = 1.2,
    );
    _drawText(
      canvas,
      text: hideLocations ? 'Lokasi disembunyikan' : recap.statusBadgeLabel,
      offset: const Offset(48, 1166),
      maxWidth: 380,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: textSecondary,
      ),
    );
    _drawText(
      canvas,
      text: '${AppBrand.lockup} · ${recap.year}',
      offset: const Offset(440, 1166),
      maxWidth: 232,
      align: TextAlign.right,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.6,
        color: textPrimary,
      ),
    );

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(videoWidth, videoHeight);
    } finally {
      picture.dispose();
    }
  }

  Future<ui.Image> _renderAnimatedFrame({
    required ui.Image backdrop,
    required AnnualRecap recap,
    required bool hideLocations,
    required bool isSatellite,
    required List<Offset> projectedPoints,
    required List<KartuGeoPoint>? validGeo,
    required double progress,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, videoWidth.toDouble(), videoHeight.toDouble()),
    );

    canvas.drawImage(backdrop, Offset.zero, Paint());

    final routeColor = (isSatellite && !hideLocations)
        ? const Color(0xFF38BDF8)
        : const Color(0xFFF97316);
    final glowColor = (isSatellite && !hideLocations)
        ? const Color(0xFF7DD3FC)
        : const Color(0xFFFB923C);

    final mapRRect = RRect.fromRectAndRadius(
      _mapRect,
      const Radius.circular(32),
    );

    canvas.save();
    canvas.clipRRect(mapRRect);

    if (projectedPoints.length >= 2) {
      final t = progress.clamp(0.0, 1.0);
      final scaled = t * (projectedPoints.length - 1);
      final lastIdx = scaled.floor().clamp(0, projectedPoints.length - 1);
      final frac = (scaled - lastIdx).clamp(0.0, 1.0);

      final head = lastIdx < projectedPoints.length - 1
          ? Offset.lerp(
              projectedPoints[lastIdx],
              projectedPoints[lastIdx + 1],
              frac,
            )!
          : projectedPoints.last;

      if (t > 0.0) {
        final activePath = Path()
          ..moveTo(projectedPoints.first.dx, projectedPoints.first.dy);
        for (var i = 1; i <= lastIdx; i++) {
          activePath.lineTo(projectedPoints[i].dx, projectedPoints[i].dy);
        }
        activePath.lineTo(head.dx, head.dy);

        canvas.drawPath(
          activePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 14.0
            ..color = glowColor.withValues(alpha: 0.34),
        );
        canvas.drawPath(
          activePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 6.8
            ..color = routeColor,
        );
      }

      // Penanda titik mulai (disembunyikan saat mode privasi)
      if (!hideLocations) {
        final start = projectedPoints.first;
        canvas.drawCircle(
          start,
          10,
          Paint()..color = const Color(0xCC06101C),
        );
        canvas.drawCircle(
          start,
          7,
          Paint()..color = const Color(0xFF22C55E),
        );
        if (t >= 0.99) {
          final end = projectedPoints.last;
          canvas.drawCircle(
            end,
            11,
            Paint()..color = Colors.white,
          );
          canvas.drawCircle(
            end,
            7,
            Paint()..color = routeColor,
          );
        }
      }

      // Titik aktif pendaki bergerak menyusuri rute
      canvas.drawCircle(
        head,
        22,
        Paint()..color = routeColor.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        head,
        11.5,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        head,
        7.5,
        Paint()..color = routeColor,
      );
    }

    // Pil telemetri langsung di pojok bawah bingkai peta
    final liveDistM = recap.hardestDistanceM * progress;
    final liveGainM = recap.hardestElevationGainM * progress;
    double? liveAlt;
    if (validGeo != null && validGeo.length >= 2) {
      final idx =
          (progress * (validGeo.length - 1)).round().clamp(0, validGeo.length - 1);
      final alt = validGeo[idx].altitudeM;
      if (alt != null && alt.isFinite) liveAlt = alt;
    }
    final pct = (progress * 100).round().clamp(0, 100);
    final hudText = liveAlt != null && !hideLocations
        ? '${formatKm(liveDistM)} · +${liveGainM.round()} m · ${liveAlt.round()} mdpl'
        : '${formatKm(liveDistM)} · +${liveGainM.round()} m · $pct%';

    final hudRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(_mapRect.left + 18, _mapRect.bottom - 66, _mapRect.width - 36, 48),
      const Radius.circular(24),
    );
    canvas.drawRRect(
      hudRect,
      Paint()..color = const Color(0xD9080B12),
    );
    canvas.drawRRect(
      hudRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0x38FFFFFF),
    );
    _drawText(
      canvas,
      text: hudText,
      offset: Offset(_mapRect.left + 36, _mapRect.bottom - 54),
      maxWidth: _mapRect.width - 72,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: Color(0xFFF5F7FA),
        fontFeatures: kHiqeoTabularFigures,
      ),
    );

    canvas.restore();

    // Bilah progres tipis langsung di bawah peta
    const trackRect = Rect.fromLTWH(48, 852, 624, 8);
    final trackRRect = RRect.fromRectAndRadius(
      trackRect,
      const Radius.circular(4),
    );
    canvas.drawRRect(
      trackRRect,
      Paint()..color = const Color(0x24FFFFFF),
    );
    final fillW = (trackRect.width * progress.clamp(0.0, 1.0)).clamp(8.0, trackRect.width);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(trackRect.left, trackRect.top, fillW, trackRect.height),
        const Radius.circular(4),
      ),
      Paint()..color = routeColor,
    );

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(videoWidth, videoHeight);
    } finally {
      picture.dispose();
    }
  }

  static void _drawStatColumn(
    Canvas canvas, {
    required double x,
    required double y,
    required double width,
    required String label,
    required String value,
  }) {
    _drawText(
      canvas,
      text: label,
      offset: Offset(x, y),
      maxWidth: width,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 16,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.5,
        color: Color(0xFF9BA6B8),
      ),
    );
    _drawText(
      canvas,
      text: value,
      offset: Offset(x, y + 28),
      maxWidth: width,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontSize: 34,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: Color(0xFFF5F7FA),
        fontFeatures: kHiqeoTabularFigures,
      ),
    );
  }

  static void _drawText(
    Canvas canvas, {
    required String text,
    required Offset offset,
    required double maxWidth,
    required TextStyle style,
    TextAlign align = TextAlign.left,
    int maxLines = 2,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: '...',
    )..layout(minWidth: align == TextAlign.left ? 0 : maxWidth, maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }
}

class _PositionedTileImage {
  const _PositionedTileImage({required this.image, required this.dstRect});

  final ui.Image image;
  final Rect dstRect;
}

class _VideoTileCoord {
  const _VideoTileCoord(this.z, this.x, this.y, {required this.isSatellite});

  final int z;
  final int x;
  final int y;
  final bool isSatellite;

  String get cacheKey => '${isSatellite ? 'sat' : 'topo'}_${z}_${x}_$y';

  String get url => isSatellite
      ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$z/$y/$x'
      : 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Topo_Map/MapServer/tile/$z/$y/$x';
}

class _VideoMercatorViewport {
  const _VideoMercatorViewport({
    required this.zoom,
    required this.originX,
    required this.originY,
    required this.rect,
    required this.tiles,
  });

  final int zoom;
  final double originX;
  final double originY;
  final Rect rect;
  final List<_VideoTileCoord> tiles;

  static double _worldX(double lon, int z) =>
      ((lon + 180.0) / 360.0) * (1 << z) * 256.0;

  static double _worldY(double lat, int z) {
    final sinLat = math.sin(lat * math.pi / 180.0).clamp(-0.9999, 0.9999);
    final n = 1 << z;
    return (0.5 - math.log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * math.pi)) *
        n *
        256.0;
  }

  Offset project(KartuGeoPoint pt) => Offset(
        rect.left + _worldX(pt.lon, zoom) - originX,
        rect.top + _worldY(pt.lat, zoom) - originY,
      );

  factory _VideoMercatorViewport.fit({
    required List<KartuGeoPoint> points,
    required Rect rect,
    required bool isSatellite,
  }) {
    var minLat = points.first.lat;
    var maxLat = points.first.lat;
    var minLon = points.first.lon;
    var maxLon = points.first.lon;
    for (final p in points.skip(1)) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }

    final centerLat = (minLat + maxLat) * 0.5;
    final centerLon = (minLon + maxLon) * 0.5;
    var bestZoom = 14;
    if ((maxLat - minLat).abs() >= 1e-5 || (maxLon - minLon).abs() >= 1e-5) {
      final availW = math.max(120.0, rect.width * 0.72);
      final availH = math.max(120.0, rect.height * 0.66);
      bestZoom = 11;
      for (var z = 16; z >= 10; z--) {
        final dx = (_worldX(maxLon, z) - _worldX(minLon, z)).abs();
        final dy = (_worldY(minLat, z) - _worldY(maxLat, z)).abs();
        if (dx <= availW && dy <= availH) {
          bestZoom = z;
          break;
        }
      }
    }

    final cx = _worldX(centerLon, bestZoom);
    final cy = _worldY(centerLat, bestZoom);
    final originX = cx - rect.width * 0.5;
    final originY = cy - rect.height * 0.48;
    final maxTileIndex = (1 << bestZoom) - 1;
    final minTx = math.max(0, (originX / 256.0).floor());
    final maxTx =
        math.min(maxTileIndex, ((originX + rect.width) / 256.0).floor());
    final minTy = math.max(0, (originY / 256.0).floor());
    final maxTy =
        math.min(maxTileIndex, ((originY + rect.height) / 256.0).floor());

    final list = <_VideoTileCoord>[];
    for (var ty = minTy; ty <= maxTy; ty++) {
      for (var tx = minTx; tx <= maxTx; tx++) {
        list.add(_VideoTileCoord(bestZoom, tx, ty, isSatellite: isSatellite));
      }
    }
    return _VideoMercatorViewport(
      zoom: bestZoom,
      originX: originX,
      originY: originY,
      rect: rect,
      tiles: list,
    );
  }
}
