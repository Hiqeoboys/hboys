import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../domain/share_card_config.dart';

/// Lapisan media latar penuh (foto, video looping muted, atau kanvas editorial
/// default) dengan clamping cover-fit sehingga drag & zoom tidak pernah
/// meninggalkan tepi kosong pada rasio apa pun.
class ShareCardMediaLayer extends StatelessWidget {
  const ShareCardMediaLayer({
    super.key,
    required this.preset,
    required this.mediaScale,
    required this.mediaOffset,
    this.photoBytes,
    this.videoController,
    this.mediaNaturalAspectRatio,
    this.monochrome = false,
    this.transparentBackdrop = false,
    this.topScrimAlpha = 0.28,
    this.midScrimAlpha = 0.14,
    this.bottomScrimAlpha = 0.58,
    this.lateralScrimAlpha = 0.0,
  });

  final KartuPreset preset;
  final double mediaScale;
  final Offset mediaOffset;
  final Uint8List? photoBytes;
  final VideoPlayerController? videoController;
  final double? mediaNaturalAspectRatio;
  final bool monochrome;
  final bool transparentBackdrop;
  final double topScrimAlpha;
  final double midScrimAlpha;
  final double bottomScrimAlpha;
  final double lateralScrimAlpha;

  static const ColorFilter _grayscaleFilter = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    if (transparentBackdrop) {
      return const SizedBox.expand();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        if (w <= 0 || h <= 0) return const SizedBox.shrink();

        final hasVideo = preset.supportsVideo &&
            videoController != null &&
            videoController!.value.isInitialized;
        final hasPhoto = !hasVideo && photoBytes != null && photoBytes!.isNotEmpty;

        Widget mediaContent;
        if (hasVideo) {
          final vRatio = videoController!.value.aspectRatio > 0
              ? videoController!.value.aspectRatio
              : (mediaNaturalAspectRatio ?? (w / h));
          mediaContent = _buildCoverTransformedChild(
            canvasWidth: w,
            canvasHeight: h,
            mediaRatio: vRatio,
            child: VideoPlayer(
              videoController!,
              key: const ValueKey<String>('kartu-video-backdrop'),
            ),
          );
        } else if (hasPhoto) {
          final pRatio = (mediaNaturalAspectRatio != null &&
                  mediaNaturalAspectRatio!.isFinite &&
                  mediaNaturalAspectRatio! > 0)
              ? mediaNaturalAspectRatio!
              : (w / h);
          mediaContent = _buildCoverTransformedChild(
            canvasWidth: w,
            canvasHeight: h,
            mediaRatio: pRatio,
            child: Image.memory(
              photoBytes!,
              key: const ValueKey<String>('kartu-photo'),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
            ),
          );
        } else {
          mediaContent = _EditorialDefaultBackdrop(preset: preset);
        }

        if (monochrome) {
          mediaContent = ColorFiltered(
            colorFilter: _grayscaleFilter,
            child: mediaContent,
          );
        }

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              mediaContent,
              if (topScrimAlpha > 0 || midScrimAlpha > 0 || bottomScrimAlpha > 0)
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.black.withValues(alpha: topScrimAlpha),
                          Colors.black.withValues(alpha: midScrimAlpha),
                          Colors.black.withValues(alpha: bottomScrimAlpha),
                        ],
                        stops: const <double>[0.0, 0.48, 1.0],
                      ),
                    ),
                  ),
                ),
              if (lateralScrimAlpha > 0)
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: <Color>[
                          Colors.black.withValues(alpha: lateralScrimAlpha),
                          Colors.transparent,
                          Colors.black.withValues(alpha: lateralScrimAlpha),
                        ],
                        stops: const <double>[0.0, 0.5, 1.0],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCoverTransformedChild({
    required double canvasWidth,
    required double canvasHeight,
    required double mediaRatio,
    required Widget child,
  }) {
    final safeRatio = mediaRatio.clamp(0.25, 4.0);
    final canvasRatio = canvasWidth / canvasHeight;
    final double baseW;
    final double baseH;
    if (safeRatio > canvasRatio) {
      baseH = canvasHeight;
      baseW = canvasHeight * safeRatio;
    } else {
      baseW = canvasWidth;
      baseH = canvasWidth / safeRatio;
    }

    final clampedScale = mediaScale.clamp(1.0, 4.5);
    final scaledW = baseW * clampedScale;
    final scaledH = baseH * clampedScale;
    final maxDx = math.max(0.0, (scaledW - canvasWidth) / 2.0);
    final maxDy = math.max(0.0, (scaledH - canvasHeight) / 2.0);
    final tx = (mediaOffset.dx * canvasWidth).clamp(-maxDx, maxDx);
    final ty = (mediaOffset.dy * canvasHeight).clamp(-maxDy, maxDy);

    return OverflowBox(
      minWidth: scaledW,
      maxWidth: scaledW,
      minHeight: scaledH,
      maxHeight: scaledH,
      alignment: Alignment.center,
      child: Transform.translate(
        offset: Offset(tx, ty),
        child: SizedBox(
          width: scaledW,
          height: scaledH,
          child: child,
        ),
      ),
    );
  }
}

/// Latar editorial bawaan ketika pengguna belum memilih foto/video.
/// Memakai palet alam gelap/netral berkarakter tanpa gradien biru-ungu AI.
class _EditorialDefaultBackdrop extends StatelessWidget {
  const _EditorialDefaultBackdrop({required this.preset});

  final KartuPreset preset;

  @override
  Widget build(BuildContext context) {
    final (Color top, Color mid, Color bottom, Color ridge) = switch (preset) {
      KartuPreset.editorialStem => (
          const Color(0xFF47525E),
          const Color(0xFF28313B),
          const Color(0xFF0E1319),
          const Color(0xFF1A222C),
        ),
      KartuPreset.giantMetric => (
          const Color(0xFF5A564D),
          const Color(0xFF33302B),
          const Color(0xFF141311),
          const Color(0xFF23211D),
        ),
      KartuPreset.routeSilhouette => (
          const Color(0xFF203538),
          const Color(0xFF132225),
          const Color(0xFF080F12),
          const Color(0xFF182C30),
        ),
      KartuPreset.modularDeck => (
          const Color(0xFF080808),
          const Color(0xFF050505),
          const Color(0xFF000000),
          const Color(0xFF0A0A0A),
        ),
      KartuPreset.verticalIndex => (
          const Color(0xFF2D3C33),
          const Color(0xFF1C2721),
          const Color(0xFF0D1410),
          const Color(0xFF233229),
        ),
      KartuPreset.mattePrint => (
          const Color(0xFF6B2D22),
          const Color(0xFF3E1C17),
          const Color(0xFF1A0F0E),
          const Color(0xFF4F231B),
        ),
      KartuPreset.heroNumeral => (
          const Color(0xFF2B3B31),
          const Color(0xFF1B2720),
          const Color(0xFF0C120E),
          const Color(0xFF1D2C23),
        ),
      KartuPreset.elevationTable => (
          const Color(0xFF34383D),
          const Color(0xFF1E2126),
          const Color(0xFF0D0F12),
          const Color(0xFF25292E),
        ),
      KartuPreset.slicedBands => (
          const Color(0xFF3F4A56),
          const Color(0xFF232B34),
          const Color(0xFF10141A),
          const Color(0xFF1E2630),
        ),
      KartuPreset.spikyTrend => (
          const Color(0xFF2C2630),
          const Color(0xFF1B1921),
          const Color(0xFF090A0F),
          const Color(0xFF1F1C26),
        ),
      KartuPreset.peakWindow => (
          const Color(0xFF4F6B48),
          const Color(0xFF2F452C),
          const Color(0xFF131F13),
          const Color(0xFF233521),
        ),
      KartuPreset.smokedPanel => (
          const Color(0xFF3E444D),
          const Color(0xFF232830),
          const Color(0xFF0D1014),
          const Color(0xFF1C2129),
        ),
      KartuPreset.paceDualWave => (
          const Color(0xFF151920),
          const Color(0xFF0E1116),
          const Color(0xFF07090D),
          const Color(0xFF11151C),
        ),
      KartuPreset.waypointLine => (
          const Color(0xFF535D67),
          const Color(0xFF2F3841),
          const Color(0xFF11171D),
          const Color(0xFF242D36),
        ),
      KartuPreset.kineticDash => (
          const Color(0xFF0C6A60),
          const Color(0xFF09564E),
          const Color(0xFF063C37),
          const Color(0xFF0A4D46),
        ),
      KartuPreset.splitAxisStats => (
          const Color(0xFF474E45),
          const Color(0xFF2A3029),
          const Color(0xFF101410),
          const Color(0xFF20261F),
        ),
      KartuPreset.microEditorial => (
          const Color(0xFF2A3038),
          const Color(0xFF1A1F26),
          const Color(0xFF0B0D11),
          const Color(0xFF171C23),
        ),
      KartuPreset.hairlineLog => (
          const Color(0xFF3E4752),
          const Color(0xFF232A33),
          const Color(0xFF0D1117),
          const Color(0xFF1D242C),
        ),
      KartuPreset.routeReceipt => (
          const Color(0xFF34383F),
          const Color(0xFF20242A),
          const Color(0xFF0B0D11),
          const Color(0xFF1B1F25),
        ),
      KartuPreset.cockpitHud => (
          const Color(0xFF364B59),
          const Color(0xFF1E2D38),
          const Color(0xFF0B1218),
          const Color(0xFF1A2934),
        ),
    };

    return CustomPaint(
      painter: _AlpineAtmospherePainter(
        top: top,
        mid: mid,
        bottom: bottom,
        ridge: ridge,
        drawRidges: preset != KartuPreset.modularDeck,
      ),
    );
  }
}

class _AlpineAtmospherePainter extends CustomPainter {
  const _AlpineAtmospherePainter({
    required this.top,
    required this.mid,
    required this.bottom,
    required this.ridge,
    required this.drawRidges,
  });

  final Color top;
  final Color mid;
  final Color bottom;
  final Color ridge;
  final bool drawRidges;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[top, mid, bottom],
          stops: const <double>[0.0, 0.52, 1.0],
        ).createShader(rect),
    );

    if (!drawRidges) return;

    // Siluet punggungan halus agar pratinjau tanpa foto tetap terasa editorial.
    final farRidge = Path()
      ..moveTo(0, size.height * 0.64)
      ..lineTo(size.width * 0.22, size.height * 0.54)
      ..lineTo(size.width * 0.48, size.height * 0.61)
      ..lineTo(size.width * 0.76, size.height * 0.49)
      ..lineTo(size.width, size.height * 0.58)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      farRidge,
      Paint()..color = ridge.withValues(alpha: 0.48),
    );

    final nearRidge = Path()
      ..moveTo(0, size.height * 0.76)
      ..lineTo(size.width * 0.30, size.height * 0.67)
      ..lineTo(size.width * 0.60, size.height * 0.74)
      ..lineTo(size.width * 0.88, size.height * 0.65)
      ..lineTo(size.width, size.height * 0.70)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      nearRidge,
      Paint()..color = bottom.withValues(alpha: 0.76),
    );
  }

  @override
  bool shouldRepaint(_AlpineAtmospherePainter oldDelegate) =>
      oldDelegate.top != top ||
      oldDelegate.mid != mid ||
      oldDelegate.bottom != bottom ||
      oldDelegate.ridge != ridge ||
      oldDelegate.drawRidges != drawRidges;
}
