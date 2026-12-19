import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../../design/glass/hiqeo_liquid_glass.dart';
import '../../../../design/tokens.dart';
import '../../domain/field_sketch_spec.dart';
import 'field_sketch_tokens.dart';

/// Tampilan diagram sketsa teknis offline berbasis aset terkompresi `.webp`.
class _GuideSketchImage extends StatelessWidget {
  const _GuideSketchImage({
    required this.sketchId,
    required this.fit,
    required this.isZoom,
    this.overlay,
    this.fallbackTitle,
  });

  final FieldSketchId sketchId;
  final BoxFit fit;
  final bool isZoom;
  final FieldSketchOverlay? overlay;
  final String? fallbackTitle;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final logicalW = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : 360.0;
        final cacheWidth = (logicalW * dpr).round().clamp(320, isZoom ? 2048 : 1200);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset(
              sketchId.assetPath,
              fit: fit,
              cacheWidth: cacheWidth,
              filterQuality: isZoom ? FilterQuality.high : FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _SketchAssetFallback(
                assetPath: sketchId.assetPath,
                title: fallbackTitle,
              ),
            ),
            if (overlay != null)
              Positioned(
                left: 10,
                top: 10,
                right: 10,
                child: IgnorePointer(
                  child: _SketchOverlayPills(overlay: overlay!),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SketchAssetFallback extends StatelessWidget {
  const _SketchAssetFallback({
    required this.assetPath,
    this.title,
  });

  final String assetPath;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: FieldSketchPalette.canvas),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
              const Icon(
                LucideIcons.compass,
                size: 32,
                color: FieldSketchPalette.sage,
              ),
              const SizedBox(height: 8),
              Text(
                title ?? 'Ilustrasi Teknis Lapangan',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: FieldSketchPalette.ink,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: FieldSketchPalette.ink.withValues(alpha: 0.18),
                  ),
                ),
                child: Text(
                  assetPath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: FieldSketchPalette.inkSoft,
                  ),
                ),
              ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SketchOverlayPills extends StatelessWidget {
  const _SketchOverlayPills({required this.overlay});

  final FieldSketchOverlay overlay;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        _badge(overlay.sizeTag, accent: true),
        _badge(overlay.personBadge),
        _badge(overlay.stakesBadge),
        if (overlay.showVestibuleRidgePole) _badge('+ Ridge Pole', accent: true),
      ],
    );
  }

  Widget _badge(String text, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: FieldSketchPalette.canvas.withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (accent ? FieldSketchPalette.sage : FieldSketchPalette.ink)
              .withValues(alpha: 0.42),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: accent ? FieldSketchPalette.sage : FieldSketchPalette.ink,
        ),
      ),
    );
  }
}

/// Kanvas sketsa teknis terisolasi `RepaintBoundary` dengan dukungan Tap-to-Zoom layar penuh.
class FieldSketchCanvas extends StatelessWidget {
  const FieldSketchCanvas({
    super.key,
    required this.sketchId,
    this.overlay,
    this.height = 196,
    this.borderRadius = 18,
    this.enableZoom = true,
    this.stepLabel,
    this.stepTitle,
    this.stepInstruction,
    this.steps,
    this.initialStepIndex = 0,
    this.onStepChanged,
  });

  final FieldSketchId sketchId;
  final FieldSketchOverlay? overlay;
  final double height;
  final double borderRadius;
  final bool enableZoom;
  final String? stepLabel;
  final String? stepTitle;
  final String? stepInstruction;
  final List<GuideStep>? steps;
  final int initialStepIndex;
  final ValueChanged<int>? onStepChanged;

  void _openZoom(BuildContext context) {
    HapticFeedback.selectionClick();
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black87,
        transitionDuration: HiqeoMotion.screenFade,
        reverseTransitionDuration: HiqeoMotion.fast,
        pageBuilder: (_, __, ___) => FieldSketchZoomDialog(
          sketchId: sketchId,
          overlay: overlay,
          stepLabel: stepLabel,
          stepTitle: stepTitle,
          stepInstruction: stepInstruction,
          steps: steps,
          initialStepIndex: initialStepIndex,
          onStepChanged: onStepChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sketch = RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: FieldSketchPalette.canvas,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: FieldSketchPalette.ink.withValues(alpha: 0.16),
            ),
          ),
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: _GuideSketchImage(
              sketchId: sketchId,
              overlay: overlay,
              fit: BoxFit.cover,
              isZoom: false,
              fallbackTitle: stepTitle,
            ),
          ),
        ),
      ),
    );

    if (!enableZoom) return sketch;

    return Semantics(
      button: true,
      label: stepTitle != null
          ? 'Perbesar diagram langkah: $stepTitle'
          : 'Perbesar diagram sketsa teknis',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openZoom(context),
        child: sketch,
      ),
    );
  }
}

class _ZoomStepItem {
  const _ZoomStepItem({
    required this.sketchId,
    this.overlay,
    this.label,
    this.title,
    this.instruction,
  });

  final FieldSketchId sketchId;
  final FieldSketchOverlay? overlay;
  final String? label;
  final String? title;
  final String? instruction;
}

/// Layar penuh Tap-to-Zoom dengan swipe antar-langkah + `InteractiveViewer` (pinch, pan, double-tap).
class FieldSketchZoomDialog extends StatefulWidget {
  const FieldSketchZoomDialog({
    super.key,
    required this.sketchId,
    this.overlay,
    this.stepLabel,
    this.stepTitle,
    this.stepInstruction,
    this.steps,
    this.initialStepIndex = 0,
    this.onStepChanged,
  });

  final FieldSketchId sketchId;
  final FieldSketchOverlay? overlay;
  final String? stepLabel;
  final String? stepTitle;
  final String? stepInstruction;
  final List<GuideStep>? steps;
  final int initialStepIndex;
  final ValueChanged<int>? onStepChanged;

  @override
  State<FieldSketchZoomDialog> createState() => _FieldSketchZoomDialogState();
}

class _FieldSketchZoomDialogState extends State<FieldSketchZoomDialog> {
  late final List<_ZoomStepItem> _items;
  late final PageController _pageController;
  final Map<int, TransformationController> _controllers =
      <int, TransformationController>{};
  int _currentIndex = 0;
  bool _isZoomed = false;
  Offset _doubleTapLocal = Offset.zero;

  @override
  void initState() {
    super.initState();
    final stepList = widget.steps;
    if (stepList != null && stepList.isNotEmpty) {
      _items = <_ZoomStepItem>[
        for (var i = 0; i < stepList.length; i++)
          _ZoomStepItem(
            sketchId: stepList[i].sketchId,
            overlay: stepList[i].overlay,
            label: 'Langkah ${i + 1} dari ${stepList.length}',
            title: stepList[i].title,
            instruction: stepList[i].instruction,
          ),
      ];
      _currentIndex = widget.initialStepIndex.clamp(0, _items.length - 1);
    } else {
      _items = <_ZoomStepItem>[
        _ZoomStepItem(
          sketchId: widget.sketchId,
          overlay: widget.overlay,
          label: widget.stepLabel,
          title: widget.stepTitle,
          instruction: widget.stepInstruction,
        ),
      ];
      _currentIndex = 0;
    }
    _pageController = PageController(initialPage: _currentIndex);
  }

  TransformationController _controllerFor(int index) {
    return _controllers.putIfAbsent(index, () {
      final ctrl = TransformationController();
      ctrl.addListener(() {
        if (index == _currentIndex) {
          _syncZoomStateFor(index);
        }
      });
      return ctrl;
    });
  }

  void _syncZoomStateFor(int index) {
    if (index != _currentIndex || !mounted) return;
    final ctrl = _controllers[index];
    final scale = ctrl?.value.getMaxScaleOnAxis() ?? 1.0;
    final zoomed = scale > 1.02;
    if (zoomed != _isZoomed) {
      setState(() => _isZoomed = zoomed);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final ctrl in _controllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _toggleDoubleTapZoom(int index) {
    final ctrl = _controllerFor(index);
    final currentScale = ctrl.value.getMaxScaleOnAxis();
    if (currentScale > 1.05) {
      ctrl.value = Matrix4.identity();
      if (_isZoomed && mounted) {
        setState(() => _isZoomed = false);
      }
    } else {
      const targetScale = 2.4;
      final dx = -_doubleTapLocal.dx * (targetScale - 1);
      final dy = -_doubleTapLocal.dy * (targetScale - 1);
      ctrl.value = Matrix4.identity()
        ..translateByDouble(dx, dy, 0.0, 1.0)
        ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
      if (!_isZoomed && mounted) {
        setState(() => _isZoomed = true);
      }
    }
  }

  void _resetZoom([int? index]) {
    HapticFeedback.selectionClick();
    final target = index ?? _currentIndex;
    _controllers[target]?.value = Matrix4.identity();
    if (_isZoomed && mounted) {
      setState(() => _isZoomed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeItem = _items[_currentIndex.clamp(0, _items.length - 1)];

    return Scaffold(
      backgroundColor: FieldSketchPalette.canvas,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (activeItem.label != null)
                          Text(
                            activeItem.label!,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: FieldSketchPalette.sage,
                            ),
                          ),
                        Text(
                          activeItem.title ?? 'Detail Sketsa Lapangan',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: FieldSketchPalette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: 'Reset zoom',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _resetZoom(),
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Icon(
                            LucideIcons.minimize2,
                            color: FieldSketchPalette.ink,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  HiqeoGlassCircleButton(
                    key: const ValueKey<String>('field-sketch-zoom-close'),
                    semanticsLabel: 'Tutup tampilan zoom',
                    brightness: Brightness.dark,
                    onTap: () => Navigator.of(context).pop(),
                    child: const Icon(
                      LucideIcons.x,
                      size: 20,
                      color: FieldSketchPalette.ink,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                key: const ValueKey<String>('field-sketch-zoom-pageview'),
                controller: _pageController,
                itemCount: _items.length,
                physics: _isZoomed
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                onPageChanged: (index) {
                  _controllers[_currentIndex]?.value = Matrix4.identity();
                  _controllers[index]?.value = Matrix4.identity();
                  setState(() {
                    _currentIndex = index;
                    _isZoomed = false;
                  });
                  widget.onStepChanged?.call(index);
                },
                itemBuilder: (context, index) {
                  final item = _items[index];
                  final ctrl = _controllerFor(index);
                  return GestureDetector(
                    onDoubleTapDown: (d) => _doubleTapLocal = d.localPosition,
                    onDoubleTap: () => _toggleDoubleTapZoom(index),
                    child: InteractiveViewer(
                      key: index == _currentIndex
                          ? const ValueKey<String>(
                              'field-sketch-interactive-viewer',
                            )
                          : ValueKey<String>(
                              'field-sketch-interactive-viewer-$index',
                            ),
                      transformationController: ctrl,
                      minScale: 1.0,
                      maxScale: 4.0,
                      scaleEnabled: true,
                      panEnabled: _isZoomed,
                      boundaryMargin: _isZoomed
                          ? const EdgeInsets.all(64)
                          : EdgeInsets.zero,
                      onInteractionUpdate: (_) => _syncZoomStateFor(index),
                      onInteractionEnd: (_) => _syncZoomStateFor(index),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 400 / 240,
                          child: RepaintBoundary(
                            child: _GuideSketchImage(
                              sketchId: item.sketchId,
                              overlay: item.overlay,
                              fit: BoxFit.contain,
                              isZoom: true,
                              fallbackTitle: item.title,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: FieldSketchPalette.ink.withValues(alpha: 0.16),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (activeItem.instruction != null)
                    Text(
                      activeItem.instruction!,
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: FieldSketchPalette.ink,
                      ),
                    ),
                  const SizedBox(height: 6),
                  const Text(
                    'Geser untuk pindah langkah, cubit untuk memperbesar detail.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: FieldSketchPalette.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pemutar langkah interaktif (1 Langkah = 1 Kanvas Sketsa) dengan 1 instruksi
/// aktif yang selalu sinkron dengan ilustrasi, indikator horizontal `1 · 2 · 3`,
/// swipe kiri/kanan, serta tombol `<` dan `>`.
class IllustratedStepDeck extends StatefulWidget {
  const IllustratedStepDeck({
    super.key,
    required this.steps,
    this.sectionTitle,
    this.sectionIcon = LucideIcons.compass,
    this.accentColor,
    this.deckKeyPrefix = 'guide',
  });

  final List<GuideStep> steps;
  final String? sectionTitle;
  final IconData sectionIcon;
  final Color? accentColor;
  final String deckKeyPrefix;

  @override
  State<IllustratedStepDeck> createState() => _IllustratedStepDeckState();
}

class _IllustratedStepDeckState extends State<IllustratedStepDeck> {
  late final PageController _pageController;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void didUpdateWidget(covariant IllustratedStepDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.steps.isEmpty) {
      _currentIndex = 0;
      return;
    }
    if (_currentIndex >= widget.steps.length) {
      final clamped = widget.steps.length - 1;
      _currentIndex = clamped;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(clamped);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToStep(int index) {
    if (index < 0 || index >= widget.steps.length) return;
    HapticFeedback.selectionClick();
    setState(() => _currentIndex = index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: HiqeoMotion.fast,
        curve: HiqeoMotion.standard,
      );
    }
  }

  void _syncStepFromFullscreen(int index) {
    if (index < 0 || index >= widget.steps.length || index == _currentIndex) {
      return;
    }
    setState(() => _currentIndex = index);
    if (_pageController.hasClients) {
      _pageController.jumpToPage(index);
    }
  }

  String _activeHeading(GuideStep step, int index) {
    final trimmed = step.title.trim();
    if (trimmed.isEmpty || trimmed == 'Langkah ${index + 1}') {
      return 'Langkah ${index + 1}';
    }
    return '${index + 1}. $trimmed';
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final accent = widget.accentColor ?? colors.primary;
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    if (widget.steps.isEmpty) return const SizedBox.shrink();

    final safeIndex = _currentIndex.clamp(0, widget.steps.length - 1);
    final activeStep = widget.steps[safeIndex];
    final hasPrev = safeIndex > 0;
    final hasNext = safeIndex < widget.steps.length - 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.sectionTitle != null) ...<Widget>[
          Row(
            children: <Widget>[
              Icon(widget.sectionIcon, size: 15, color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  widget.sectionTitle!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    color: accent,
                  ),
                ),
              ),
              Text(
                'Langkah ${safeIndex + 1}/${widget.steps.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        // Ilustrasi langkah bergambar penuh & bersih (geser kiri/kanan & tap-to-zoom)
        SizedBox(
          height: 210,
          child: PageView.builder(
            key: ValueKey<String>('${widget.deckKeyPrefix}-pageview'),
            controller: _pageController,
            itemCount: widget.steps.length,
            onPageChanged: (index) {
              if (_currentIndex != index) {
                setState(() => _currentIndex = index);
              }
            },
            itemBuilder: (context, index) {
              final step = widget.steps[index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: FieldSketchCanvas(
                  key: ValueKey<String>(
                    '${widget.deckKeyPrefix}-sketch-${step.sketchId.name}-$index',
                  ),
                  sketchId: step.sketchId,
                  overlay: step.overlay,
                  height: 208,
                  borderRadius: 16,
                  stepLabel: 'Langkah ${index + 1} dari ${widget.steps.length}',
                  stepTitle: step.title,
                  stepInstruction: step.instruction,
                  steps: widget.steps,
                  initialStepIndex: index,
                  onStepChanged: _syncStepFromFullscreen,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),

        // Indikator langkah horizontal (1 · 2 · 3) + tombol < > (>= 44x44 dp)
        Row(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (var i = 0; i < widget.steps.length; i++) ...<Widget>[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Text(
                            '·',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.textSecondary.withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                      Semantics(
                        button: true,
                        selected: i == safeIndex,
                        label: 'Pilih langkah ${i + 1}',
                        child: GestureDetector(
                          key: ValueKey<String>(
                            '${widget.deckKeyPrefix}-step-dot-$i',
                          ),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _goToStep(i),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            child: Center(
                              child: AnimatedContainer(
                                duration: disableAnim
                                    ? Duration.zero
                                    : HiqeoMotion.fast,
                                width: 30,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: i == safeIndex
                                      ? colors.primary
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(15),
                                  border: Border.all(
                                    color: i == safeIndex
                                        ? colors.primary
                                        : colors.hairline,
                                    width: 0.9,
                                  ),
                                ),
                                child: Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: i == safeIndex
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: i == safeIndex
                                        ? colors.onPrimary
                                        : colors.textSecondary,
                                    fontFeatures: kHiqeoTabularFigures,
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
            ),
            const SizedBox(width: 6),
            _StepNavButton(
              semanticsLabel: 'Langkah sebelumnya',
              icon: LucideIcons.chevronLeft,
              enabled: hasPrev,
              onTap: hasPrev ? () => _goToStep(safeIndex - 1) : null,
            ),
            const SizedBox(width: 6),
            _StepNavButton(
              semanticsLabel: 'Langkah berikutnya',
              icon: LucideIcons.chevronRight,
              enabled: hasNext,
              onTap: hasNext ? () => _goToStep(safeIndex + 1) : null,
            ),
          ],
        ),

        Divider(height: 16, thickness: 0.75, color: colors.hairline),

        // 1 instruksi tunggal aktif (Open Canvas, tanpa duplikasi & tanpa box-in-box)
        AnimatedSwitcher(
          duration: disableAnim
              ? Duration.zero
              : const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topLeft,
            children: <Widget>[
              ...previousChildren,
              if (currentChild != null) currentChild,
            ],
          ),
          child: Column(
            key: ValueKey<String>(
              '${widget.deckKeyPrefix}-active-step-$safeIndex',
            ),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _activeHeading(activeStep, safeIndex),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 1.32,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                activeStep.instruction,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.54,
                  color: colors.textPrimary,
                ),
              ),
              if (activeStep.tip != null || activeStep.warning != null) ...<Widget>[
                const SizedBox(height: 12),
                Divider(height: 1, thickness: 0.75, color: colors.hairline),
                const SizedBox(height: 10),
              ],
              if (activeStep.tip != null)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: activeStep.warning != null ? 8 : 0,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          LucideIcons.circleCheck,
                          size: 16,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          activeStep.tip!,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.44,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (activeStep.warning != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        LucideIcons.circleX,
                        size: 16,
                        color: colors.warningText,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        activeStep.warning!,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.44,
                          fontWeight: FontWeight.w600,
                          color: colors.warningText,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StepNavButton extends StatelessWidget {
  const _StepNavButton({
    required this.semanticsLabel,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String semanticsLabel;
  final IconData icon;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticsLabel,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: enabled
                      ? colors.hairline
                      : colors.hairline.withValues(alpha: 0.45),
                  width: 0.9,
                ),
              ),
              child: Icon(
                icon,
                size: 17,
                color: enabled
                    ? colors.textPrimary
                    : colors.textSecondary.withValues(alpha: 0.38),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
