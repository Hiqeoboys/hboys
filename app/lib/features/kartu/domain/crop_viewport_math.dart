import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';

/// State transformasi pan & zoom foto yang selalu terjaga cover-fit dalam frame crop.
@immutable
class CropTransform {
  const CropTransform({
    required this.scale,
    required this.offset,
  });

  final double scale;
  final Offset offset;

  @override
  bool operator ==(Object other) =>
      other is CropTransform && other.scale == scale && other.offset == offset;

  @override
  int get hashCode => Object.hash(scale, offset);
}

/// Matematika cover-fit dan proyeksi 1:1 antara pratinjau crop frame dan ekspor PNG.
class CropViewportMath {
  const CropViewportMath._();

  static const double defaultMaxScaleFactor = 4.5;

  /// Skala minimum agar gambar selalu menutup 100% luas [frameSize].
  static double minCoverScale({
    required Size imageSize,
    required Size frameSize,
  }) {
    if (imageSize.width <= 0 ||
        imageSize.height <= 0 ||
        frameSize.width <= 0 ||
        frameSize.height <= 0) {
      return 1.0;
    }
    return math.max(
      frameSize.width / imageSize.width,
      frameSize.height / imageSize.height,
    );
  }

  /// Posisi awal terpusat dengan skala minimum cover-fit.
  static CropTransform centeredInitial({
    required Size imageSize,
    required Size frameSize,
  }) {
    final scale = minCoverScale(imageSize: imageSize, frameSize: frameSize);
    final dx = (frameSize.width - imageSize.width * scale) / 2.0;
    final dy = (frameSize.height - imageSize.height * scale) / 2.0;
    return clamp(
      scale: scale,
      offset: Offset(dx, dy),
      imageSize: imageSize,
      frameSize: frameSize,
    );
  }

  /// Menjepit skala dan translasi sehingga tepi gambar tidak pernah masuk ke dalam frame.
  static CropTransform clamp({
    required double scale,
    required Offset offset,
    required Size imageSize,
    required Size frameSize,
    double maxScaleFactor = defaultMaxScaleFactor,
  }) {
    if (imageSize.width <= 0 ||
        imageSize.height <= 0 ||
        frameSize.width <= 0 ||
        frameSize.height <= 0) {
      return const CropTransform(scale: 1.0, offset: Offset.zero);
    }
    final minScale = minCoverScale(imageSize: imageSize, frameSize: frameSize);
    final maxScale = minScale * math.max(1.0, maxScaleFactor);
    final clampedScale = scale.clamp(minScale, maxScale).toDouble();

    final scaledW = imageSize.width * clampedScale;
    final scaledH = imageSize.height * clampedScale;
    final minTx = math.min(0.0, frameSize.width - scaledW);
    final minTy = math.min(0.0, frameSize.height - scaledH);

    final clampedDx = offset.dx.clamp(minTx, 0.0).toDouble();
    final clampedDy = offset.dy.clamp(minTy, 0.0).toDouble();

    return CropTransform(
      scale: clampedScale,
      offset: Offset(
        clampedDx == -0.0 ? 0.0 : clampedDx,
        clampedDy == -0.0 ? 0.0 : clampedDy,
      ),
    );
  }

  /// Menghitung transformasi baru setelah gestur pan & pinch zoom di sekitar [currentFocal].
  static CropTransform applyFocalZoomAndPan({
    required CropTransform startTransform,
    required Offset startFocal,
    required Offset currentFocal,
    required double gestureScale,
    required Size imageSize,
    required Size frameSize,
    double maxScaleFactor = defaultMaxScaleFactor,
  }) {
    final minScale = minCoverScale(imageSize: imageSize, frameSize: frameSize);
    final maxScale = minScale * math.max(1.0, maxScaleFactor);
    final nextScale = (startTransform.scale * gestureScale)
        .clamp(minScale, maxScale)
        .toDouble();

    final safeStartScale =
        startTransform.scale > 1e-6 ? startTransform.scale : minScale;
    final imageFocal = (startFocal - startTransform.offset) / safeStartScale;
    final rawOffset = currentFocal - imageFocal * nextScale;

    return clamp(
      scale: nextScale,
      offset: rawOffset,
      imageSize: imageSize,
      frameSize: frameSize,
      maxScaleFactor: maxScaleFactor,
    );
  }

  /// Mengonversi [transform] menjadi persegi sumber piksel asli pada gambar untuk `drawImageRect`.
  static Rect sourceRect({
    required CropTransform transform,
    required Size imageSize,
    required Size frameSize,
  }) {
    if (imageSize.width <= 0 || imageSize.height <= 0) {
      return Rect.zero;
    }
    final clamped = clamp(
      scale: transform.scale,
      offset: transform.offset,
      imageSize: imageSize,
      frameSize: frameSize,
    );
    final left = (-clamped.offset.dx / clamped.scale)
        .clamp(0.0, math.max(0.0, imageSize.width - 1.0))
        .toDouble();
    final top = (-clamped.offset.dy / clamped.scale)
        .clamp(0.0, math.max(0.0, imageSize.height - 1.0))
        .toDouble();
    final width = (frameSize.width / clamped.scale)
        .clamp(1.0, math.max(1.0, imageSize.width - left))
        .toDouble();
    final height = (frameSize.height / clamped.scale)
        .clamp(1.0, math.max(1.0, imageSize.height - top))
        .toDouble();
    return Rect.fromLTWH(left, top, width, height);
  }
}
