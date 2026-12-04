import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Mesin angka dot-matrix 5x7 tunggal berbasis `CustomPainter` yang di-cache
/// sebagai [ui.Picture] agar nol alokasi frame saat menampilkan metrik GPS.
class DotMatrixText extends StatelessWidget {
  const DotMatrixText(
    this.text, {
    super.key,
    this.dotSize = 3.0,
    this.dotGap = 1.1,
    this.letterSpacing = 3.2,
    this.color,
    this.inactiveDotColor,
    this.showInactiveDots = false,
    this.semanticLabel,
  });

  final String text;
  final double dotSize;
  final double dotGap;
  final double letterSpacing;
  final Color? color;
  final Color? inactiveDotColor;
  final bool showInactiveDots;
  final String? semanticLabel;

  static const int columnsPerGlyph = 5;
  static const int rowsPerGlyph = 7;

  double get _glyphWidth =>
      columnsPerGlyph * dotSize + (columnsPerGlyph - 1) * dotGap;

  double get _glyphHeight =>
      rowsPerGlyph * dotSize + (rowsPerGlyph - 1) * dotGap;

  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ??
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurface;
    final clean = text;
    final count = clean.isEmpty ? 1 : clean.length;
    final totalWidth = count * _glyphWidth +
        (count > 1 ? (count - 1) * letterSpacing : 0.0);

    return Semantics(
      label: semanticLabel ?? clean,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: SizedBox(
          width: totalWidth,
          height: _glyphHeight,
          child: CustomPaint(
            isComplex: true,
            willChange: false,
            painter: DotMatrixPainter(
              text: clean,
              dotSize: dotSize,
              dotGap: dotGap,
              letterSpacing: letterSpacing,
              color: resolvedColor,
              inactiveDotColor: inactiveDotColor,
              showInactiveDots: showInactiveDots,
            ),
          ),
        ),
      ),
    );
  }
}

class DotMatrixPainter extends CustomPainter {
  const DotMatrixPainter({
    required this.text,
    required this.dotSize,
    required this.dotGap,
    required this.letterSpacing,
    required this.color,
    this.inactiveDotColor,
    this.showInactiveDots = false,
  });

  final String text;
  final double dotSize;
  final double dotGap;
  final double letterSpacing;
  final Color color;
  final Color? inactiveDotColor;
  final bool showInactiveDots;

  static final LinkedHashMap<String, ui.Picture> _cache =
      LinkedHashMap<String, ui.Picture>();
  static const int _maxCacheEntries = 96;

  // Tiap glif terdiri atas 7 baris 5-bit (bit 4 kiri -> bit 0 kanan).
  static const Map<String, List<int>> glyphs = <String, List<int>>{
    '0': <int>[0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
    '1': <int>[0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
    '2': <int>[0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F],
    '3': <int>[0x1F, 0x01, 0x02, 0x06, 0x01, 0x11, 0x0E],
    '4': <int>[0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
    '5': <int>[0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
    '6': <int>[0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
    '7': <int>[0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
    '8': <int>[0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
    '9': <int>[0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
    '.': <int>[0x00, 0x00, 0x00, 0x00, 0x00, 0x06, 0x06],
    ',': <int>[0x00, 0x00, 0x00, 0x00, 0x06, 0x02, 0x04],
    ':': <int>[0x00, 0x06, 0x06, 0x00, 0x06, 0x06, 0x00],
    '-': <int>[0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
    '–': <int>[0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
    ' ': <int>[0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || text.isEmpty) return;
    final effectiveInactive = showInactiveDots ? inactiveDotColor : null;
    final key =
        '$text|${color.toARGB32()}|${effectiveInactive?.toARGB32() ?? 0}|$dotSize|$dotGap|$letterSpacing';
    var picture = _cache.remove(key);
    if (picture == null) {
      final recorder = ui.PictureRecorder();
      final recCanvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, size.width + 2, size.height + 2),
      );
      paintGlyphs(
        recCanvas,
        text: text,
        color: color,
        inactiveDotColor: effectiveInactive,
        showInactiveDots: showInactiveDots,
        dotSize: dotSize,
        dotGap: dotGap,
        letterSpacing: letterSpacing,
      );
      picture = recorder.endRecording();
      if (_cache.length >= _maxCacheEntries) {
        final oldest = _cache.keys.first;
        _cache.remove(oldest)?.dispose();
      }
    }
    _cache[key] = picture;
    canvas.drawPicture(picture);
  }

  /// Menggambar matriks piksel aktif (`1`) secara bersih; titik kosong (`0`)
  /// dilewati penuh kecuali [showInactiveDots] diaktifkan secara eksplisit.
  @visibleForTesting
  static void paintGlyphs(
    Canvas canvas, {
    required String text,
    required Color color,
    Color? inactiveDotColor,
    bool showInactiveDots = false,
    required double dotSize,
    required double dotGap,
    required double letterSpacing,
  }) {
    final activePaint = Paint()..color = color;
    final inactivePaint = (showInactiveDots && inactiveDotColor != null)
        ? (Paint()..color = inactiveDotColor)
        : null;

    final step = dotSize + dotGap;
    final glyphWidth = 5 * dotSize + 4 * dotGap;
    final radius = Radius.circular(dotSize * 0.28);

    for (var c = 0; c < text.length; c++) {
      final ch = text[c];
      final rows = glyphs[ch] ?? glyphs[' ']!;
      final baseX = c * (glyphWidth + letterSpacing);
      for (var r = 0; r < 7; r++) {
        final mask = rows[r];
        final py = r * step;
        for (var col = 0; col < 5; col++) {
          final isOn = (mask & (1 << (4 - col))) != 0;
          if (!isOn && inactivePaint == null) continue;
          final px = baseX + col * step;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(px, py, dotSize, dotSize),
              radius,
            ),
            isOn ? activePaint : inactivePaint!,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(DotMatrixPainter oldDelegate) =>
      oldDelegate.text != text ||
      oldDelegate.dotSize != dotSize ||
      oldDelegate.dotGap != dotGap ||
      oldDelegate.letterSpacing != letterSpacing ||
      oldDelegate.color != color ||
      oldDelegate.showInactiveDots != showInactiveDots ||
      oldDelegate.inactiveDotColor != inactiveDotColor;
}
