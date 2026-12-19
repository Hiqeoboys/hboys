import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../kartu/application/kartu_exporter.dart';
import '../../kartu/application/kartu_photo_picker.dart';
import '../domain/achievement_models.dart';
import 'widgets/etched_hexagon_badge.dart';

enum StoryCardMode { badge, streak }

enum _StoryEditorStage {
  defaultCanvas,
  editingPhoto,
  readyPhoto,
}

/// Editor Kartu Story 9:16 bersih untuk Lencana maupun Dual-Layer Streak.
///
/// Mendukung mode foto dengan 1-finger drag (snap garis bantu tengah),
/// 2-finger pinch-to-zoom, dan double-tap reset tanpa slider zoom UI.
class StoryCardEditorPage extends StatefulWidget {
  const StoryCardEditorPage.badge({
    super.key,
    required EvaluatedBadge this.badge,
    this.exporter = const DeviceKartuExporter(),
    this.photoPicker = const GalleryKartuPhotoPicker(),
  })  : mode = StoryCardMode.badge,
        streak = null;

  const StoryCardEditorPage.streak({
    super.key,
    required DualLayerStreakSummary this.streak,
    this.exporter = const DeviceKartuExporter(),
    this.photoPicker = const GalleryKartuPhotoPicker(),
  })  : mode = StoryCardMode.streak,
        badge = null;

  final StoryCardMode mode;
  final EvaluatedBadge? badge;
  final DualLayerStreakSummary? streak;
  final KartuExporter exporter;
  final KartuPhotoPicker photoPicker;

  @override
  State<StoryCardEditorPage> createState() => _StoryCardEditorPageState();
}

class _StoryCardEditorPageState extends State<StoryCardEditorPage> {
  static const double _minScale = 0.55;
  static const double _maxScale = 2.20;
  static const double _snapThresholdPx = 8.0;

  final GlobalKey _boundaryKey = GlobalKey();

  _StoryEditorStage _stage = _StoryEditorStage.defaultCanvas;
  Uint8List? _photoBytes;
  Offset _overlayOffset = Offset.zero;
  double _overlayScale = 1.0;

  Offset _gestureStartOffset = Offset.zero;
  double _gestureStartScale = 1.0;
  Offset _gestureStartFocal = Offset.zero;
  bool _isDragging = false;
  bool _snappedX = false;
  bool _snappedY = false;
  bool _busy = false;

  Future<void> _pickPhoto() async {
    if (_busy) return;
    final bytes = await widget.photoPicker.pick();
    if (!mounted || bytes == null) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _photoBytes = bytes;
      _overlayOffset = Offset.zero;
      _overlayScale = 1.0;
      _isDragging = false;
      _snappedX = false;
      _snappedY = false;
      _stage = _StoryEditorStage.editingPhoto;
    });
  }

  void _confirmPhoto() {
    if (_photoBytes == null) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _isDragging = false;
      _snappedX = false;
      _snappedY = false;
      _stage = _StoryEditorStage.readyPhoto;
    });
  }

  void _resetOverlayTransform() {
    if (_stage != _StoryEditorStage.editingPhoto) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _overlayOffset = Offset.zero;
      _overlayScale = 1.0;
      _snappedX = false;
      _snappedY = false;
    });
  }

  void _handleScaleStart(ScaleStartDetails details) {
    if (_stage != _StoryEditorStage.editingPhoto) return;
    _gestureStartOffset = _overlayOffset;
    _gestureStartScale = _overlayScale;
    _gestureStartFocal = details.localFocalPoint;
    setState(() => _isDragging = true);
  }

  void _handleScaleUpdate(ScaleUpdateDetails details, Size canvasSize) {
    if (_stage != _StoryEditorStage.editingPhoto) return;
    final delta = details.localFocalPoint - _gestureStartFocal;
    final rawScale =
        (_gestureStartScale * details.scale).clamp(_minScale, _maxScale);
    final maxDx = canvasSize.width * 0.38;
    final maxDy = canvasSize.height * 0.40;
    var nextDx = (_gestureStartOffset.dx + delta.dx).clamp(-maxDx, maxDx);
    var nextDy = (_gestureStartOffset.dy + delta.dy).clamp(-maxDy, maxDy);

    var snapX = false;
    var snapY = false;
    if (nextDx.abs() <= _snapThresholdPx) {
      nextDx = 0.0;
      snapX = true;
    }
    if (nextDy.abs() <= _snapThresholdPx) {
      nextDy = 0.0;
      snapY = true;
    }

    if ((snapX && !_snappedX) || (snapY && !_snappedY)) {
      unawaited(HapticFeedback.selectionClick());
    }

    setState(() {
      _overlayScale = rawScale;
      _overlayOffset = Offset(nextDx, nextDy);
      _snappedX = snapX;
      _snappedY = snapY;
    });
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    if (!_isDragging) return;
    setState(() {
      _isDragging = false;
      _snappedX = false;
      _snappedY = false;
    });
  }

  String _exportFileName() {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    if (widget.mode == StoryCardMode.badge) {
      final id = widget.badge?.definition.id ?? 'lencana';
      return 'hiqeo_lencana_${id}_$stamp.png';
    }
    return 'hiqeo_streak_$stamp.png';
  }

  Future<void> _export({required bool share}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final bytes = await widget.exporter.capturePng(_boundaryKey);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        _showNotice('Kartu belum siap diekspor. Coba lagi sebentar.');
        return;
      }
      final fileName = _exportFileName();
      final ok = share
          ? await widget.exporter.sharePng(bytes, fileName)
          : await widget.exporter.savePng(bytes, fileName);
      if (!mounted) return;
      if (ok) {
        if (!share) {
          _showNotice('PNG berhasil disimpan ke galeri.');
        }
      } else {
        _showNotice(
          share
              ? 'Lembar bagikan belum tersedia di perangkat ini.'
              : 'PNG belum berhasil disimpan ke galeri.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showNotice(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final title = widget.mode == StoryCardMode.badge
        ? 'Kartu Lencana'
        : 'Kartu Streak';
    final isEditingPhoto = _stage == _StoryEditorStage.editingPhoto;
    final hasPhoto = _photoBytes != null && _stage != _StoryEditorStage.defaultCanvas;

    return Scaffold(
      backgroundColor: prism.canvasColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Row(
                    children: <Widget>[
                      const HiqeoBackButton(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: prism.textPrimary,
                          ),
                        ),
                      ),
                      if (_stage == _StoryEditorStage.readyPhoto)
                        TextButton(
                          key: const ValueKey<String>('story-edit-photo-again'),
                          onPressed: () => setState(
                            () => _stage = _StoryEditorStage.editingPhoto,
                          ),
                          child: Text(
                            'Atur posisi',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: prism.accentTeal,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: AspectRatio(
                        aspectRatio: 9 / 16,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final canvasSize = Size(
                              constraints.maxWidth,
                              constraints.maxHeight,
                            );
                            final canvasWidget = ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: RepaintBoundary(
                                key: _boundaryKey,
                                child: _buildStoryCanvas(
                                  hasPhoto: hasPhoto,
                                  canvasSize: canvasSize,
                                ),
                              ),
                            );

                            if (!isEditingPhoto) {
                              return canvasWidget;
                            }

                            return Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                canvasWidget,
                                // Garis bantu tengah & gestur berada DI LUAR RepaintBoundary
                                // agar hasil ekspor PNG murni tanpa garis bantu.
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _SnapGuidesPainter(
                                        showVertical: _isDragging && _snappedX,
                                        showHorizontal:
                                            _isDragging && _snappedY,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: Semantics(
                                    label:
                                        'Geser dengan satu jari atau cubit dengan dua jari untuk mengatur posisi dan ukuran overlay. Ketuk dua kali untuk mengatur ulang.',
                                    child: GestureDetector(
                                      key: const ValueKey<String>(
                                        'story-photo-gesture-layer',
                                      ),
                                      behavior: HitTestBehavior.opaque,
                                      onDoubleTap: _resetOverlayTransform,
                                      onScaleStart: _handleScaleStart,
                                      onScaleUpdate: (d) =>
                                          _handleScaleUpdate(d, canvasSize),
                                      onScaleEnd: _handleScaleEnd,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                if (isEditingPhoto)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 2, 24, 6),
                    child: Text(
                      'Geser 1 jari, cubit 2 jari untuk ubah ukuran, ketuk 2x untuk reset.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: prism.textSecondary,
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + safeBottom),
                  child: _buildActionBar(prism),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStoryCanvas({
    required bool hasPhoto,
    required Size canvasSize,
  }) {
    final overlay = Transform.translate(
      offset: _overlayOffset,
      child: Transform.scale(
        scale: _overlayScale,
        child: widget.mode == StoryCardMode.badge
            ? _BadgeStoryOverlay(
                badge: widget.badge!,
                onPhoto: hasPhoto,
                canvasWidth: canvasSize.width,
              )
            : _StreakStoryOverlay(
                streak: widget.streak!,
                onPhoto: hasPhoto,
                canvasWidth: canvasSize.width,
              ),
      ),
    );

    if (hasPhoto && _photoBytes != null) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.memory(
            _photoBytes!,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
          ),
          // Scrim halus untuk menjaga keterbacaan teks overlay di atas foto cerah
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  const Color(0xFF080B12).withValues(alpha: 0.22),
                  const Color(0xFF080B12).withValues(alpha: 0.44),
                  const Color(0xFF080B12).withValues(alpha: 0.54),
                ],
              ),
            ),
          ),
          Center(child: overlay),
        ],
      );
    }

    // Kanvas default tanpa foto (Obsidian deep canvas + gradien mesh halus)
    return Container(
      color: const Color(0xFF080B12),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.25),
                  radius: 1.05,
                  colors: <Color>[
                    const Color(0xFF252D3F).withValues(alpha: 0.85),
                    const Color(0xFF080B12),
                  ],
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: HiqeoMicroDotGrid(
              dotColor: Color(0x18F4F1EA),
              spacing: 16,
            ),
          ),
          Center(child: overlay),
        ],
      ),
    );
  }

  Widget _buildActionBar(HiqeoPrismTheme prism) {
    if (_stage == _StoryEditorStage.editingPhoto) {
      return Row(
        children: <Widget>[
          Expanded(
            child: _StoryActionButton(
              key: const ValueKey<String>('story-change-photo-btn'),
              label: 'Ganti Foto',
              icon: LucideIcons.image,
              filled: false,
              busy: _busy,
              onTap: _pickPhoto,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _StoryActionButton(
              key: const ValueKey<String>('story-confirm-photo-btn'),
              label: 'Gunakan Foto Ini',
              icon: LucideIcons.check,
              filled: true,
              busy: _busy,
              onTap: _confirmPhoto,
            ),
          ),
        ],
      );
    }

    if (_stage == _StoryEditorStage.readyPhoto) {
      return Row(
        children: <Widget>[
          Expanded(
            child: _StoryActionButton(
              key: const ValueKey<String>('story-save-png-btn'),
              label: 'Simpan PNG',
              icon: LucideIcons.download,
              filled: false,
              busy: _busy,
              onTap: () => unawaited(_export(share: false)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _StoryActionButton(
              key: const ValueKey<String>('story-share-png-btn'),
              label: 'Bagikan',
              icon: LucideIcons.share2,
              filled: true,
              busy: _busy,
              onTap: () => unawaited(_export(share: true)),
            ),
          ),
        ],
      );
    }

    // Default canvas: Masukkan Foto + Bagikan / Simpan PNG
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _StoryActionButton(
          key: const ValueKey<String>('story-insert-photo-btn'),
          label: 'Masukkan Foto',
          icon: LucideIcons.imagePlus,
          filled: false,
          busy: _busy,
          onTap: _pickPhoto,
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _StoryActionButton(
                key: const ValueKey<String>('story-save-png-btn'),
                label: 'Simpan PNG',
                icon: LucideIcons.download,
                filled: false,
                busy: _busy,
                onTap: () => unawaited(_export(share: false)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StoryActionButton(
                key: const ValueKey<String>('story-share-png-btn'),
                label: 'Bagikan',
                icon: LucideIcons.share2,
                filled: true,
                busy: _busy,
                onTap: () => unawaited(_export(share: true)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Overlay Lencana 9:16: Heksagon, tingkat lencana, nama lencana, & teks alasan jenaka.
/// Tanpa label referensi, tanpa tahun, tanpa username, tanpa footer.
class _BadgeStoryOverlay extends StatelessWidget {
  const _BadgeStoryOverlay({
    required this.badge,
    required this.onPhoto,
    required this.canvasWidth,
  });

  final EvaluatedBadge badge;
  final bool onPhoto;
  final double canvasWidth;

  @override
  Widget build(BuildContext context) {
    final def = badge.definition;
    final accent = badgeTierAccentColor(def.tier, isDark: true);
    final hexSize = (canvasWidth * 0.34).clamp(84.0, 128.0);
    final maxWidth = canvasWidth * 0.82;
    final textShadow = onPhoto
        ? const <Shadow>[
            Shadow(
              color: Color(0x99000000),
              blurRadius: 12,
              offset: Offset(0, 2),
            ),
          ]
        : null;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EtchedHexagonBadge(
              badgeId: def.id,
              pillar: def.pillar,
              tier: def.tier,
              unlocked: true,
              size: hexSize,
              forceDarkOnPhoto: true,
            ),
            const SizedBox(height: 16),
            Text(
              def.tier.label.toUpperCase(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.8,
                color: accent,
                shadows: textShadow,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              def.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: (canvasWidth * 0.072).clamp(19.0, 26.0),
                height: 1.18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: const Color(0xFFF4F1EA),
                shadows: textShadow,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              def.storyCardCaption,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: (canvasWidth * 0.044).clamp(12.5, 15.5),
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFF4F1EA).withValues(alpha: 0.90),
                shadows: textShadow,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Overlay Streak 9:16: Hanya angka streak utama & label ritme yang bersih.
/// Tanpa jumlah lencana, tanpa teks shield, tanpa "terakhir", tanpa tahun, tanpa username.
class _StreakStoryOverlay extends StatelessWidget {
  const _StreakStoryOverlay({
    required this.streak,
    required this.onPhoto,
    required this.canvasWidth,
  });

  final DualLayerStreakSummary streak;
  final bool onPhoto;
  final double canvasWidth;

  @override
  Widget build(BuildContext context) {
    final textShadow = onPhoto
        ? const <Shadow>[
            Shadow(
              color: Color(0x99000000),
              blurRadius: 12,
              offset: Offset(0, 2),
            ),
          ]
        : null;
    final dotSize = (canvasWidth * 0.015).clamp(3.2, 4.8);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: canvasWidth * 0.80),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            FittedBox(
              fit: BoxFit.scaleDown,
              child: DotMatrixText(
                '${streak.weeklyCurrent}',
                dotSize: dotSize,
                dotGap: dotSize * 0.36,
                letterSpacing: dotSize * 0.9,
                color: const Color(0xFFF4F1EA),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Minggu Beruntun',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: (canvasWidth * 0.052).clamp(14.0, 18.0),
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: const Color(0xFFF4F1EA),
                shadows: textShadow,
              ),
            ),
            const SizedBox(height: 22),
            Container(
              width: 48,
              height: 1,
              color: const Color(0xFFF4F1EA).withValues(alpha: 0.34),
            ),
            const SizedBox(height: 22),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: DotMatrixText(
                '${streak.monthlyCurrent}',
                dotSize: dotSize * 0.85,
                dotGap: dotSize * 0.30,
                letterSpacing: dotSize * 0.8,
                color: const Color(0xFF2DD4BF),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Bulan Puncak',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: (canvasWidth * 0.048).clamp(13.0, 16.5),
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: const Color(0xFFF4F1EA).withValues(alpha: 0.92),
                shadows: textShadow,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SnapGuidesPainter extends CustomPainter {
  const _SnapGuidesPainter({
    required this.showVertical,
    required this.showHorizontal,
  });

  final bool showVertical;
  final bool showHorizontal;

  @override
  void paint(Canvas canvas, Size size) {
    if (!showVertical && !showHorizontal) return;
    final paint = Paint()
      ..color = const Color(0xCC2DD4BF)
      ..strokeWidth = 1.0;
    if (showVertical) {
      final cx = size.width / 2;
      canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), paint);
    }
    if (showHorizontal) {
      final cy = size.height / 2;
      canvas.drawLine(Offset(0, cy), Offset(size.width, cy), paint);
    }
  }

  @override
  bool shouldRepaint(_SnapGuidesPainter oldDelegate) =>
      oldDelegate.showVertical != showVertical ||
      oldDelegate.showHorizontal != showHorizontal;
}

class _StoryActionButton extends StatelessWidget {
  const _StoryActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.filled,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final bg = filled ? prism.ctaBackground : Colors.transparent;
    final fg = filled ? prism.ctaForeground : prism.textPrimary;

    return Semantics(
      button: true,
      enabled: !busy,
      label: label,
      child: Material(
        color: bg,
        shape: StadiumBorder(
          side: BorderSide(
            color: filled ? prism.ctaBackground : prism.cardBorderSubtle,
            width: 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (busy && filled)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: fg,
                      ),
                    )
                  else
                    Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
