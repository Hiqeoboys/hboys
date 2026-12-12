import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'hiqeo_prism_theme.dart';

/// Slider geser pil halus tanpa teks petunjuk di bagian bawah.
class SwipeToStartSlider extends StatefulWidget {
  const SwipeToStartSlider({
    super.key,
    required this.onCompleted,
    this.label = 'Geser untuk mulai',
    this.enabled = true,
    this.height = 58.0,
    this.thumbIcon = LucideIcons.arrowRight,
    this.thumbChild,
    this.progressNotifier,
    this.trackColor,
    this.trackBorderColor,
    this.labelColor,
    this.thumbColor,
    this.thumbForegroundColor,
    this.resetAfterComplete = true,
  });

  final VoidCallback onCompleted;
  final String label;
  final bool enabled;
  final double height;
  final IconData thumbIcon;
  final Widget? thumbChild;
  final ValueNotifier<double>? progressNotifier;
  final Color? trackColor;
  final Color? trackBorderColor;
  final Color? labelColor;
  final Color? thumbColor;
  final Color? thumbForegroundColor;
  final bool resetAfterComplete;

  @override
  State<SwipeToStartSlider> createState() => _SwipeToStartSliderState();
}

class _SwipeToStartSliderState extends State<SwipeToStartSlider>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _progress = ValueNotifier<double>(0.0);
  late final AnimationController _springController;
  double _springStart = 0.0;
  VoidCallback? _springListener;
  Timer? _resetTimer;
  bool _completed = false;

  static const double _triggerThreshold = 0.84;

  void _setProgress(double value) {
    final clamped = value.clamp(0.0, 1.0);
    _progress.value = clamped;
    widget.progressNotifier?.value = clamped;
  }

  @override
  void initState() {
    super.initState();
    _springController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
  }

  @override
  void didUpdateWidget(covariant SwipeToStartSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled && !_completed) {
      _setProgress(0.0);
    }
  }

  void _detachSpringListener() {
    final prev = _springListener;
    if (prev != null) {
      _springController.removeListener(prev);
      _springListener = null;
    }
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _detachSpringListener();
    _springController.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _animateBackToZero() {
    final start = _progress.value;
    if (start <= 0.0) {
      _setProgress(0.0);
      return;
    }
    _springController.stop();
    _detachSpringListener();
    _springStart = start;
    void tick() {
      if (!mounted) return;
      final t = Curves.easeOutCubic.transform(_springController.value);
      _setProgress(_springStart * (1.0 - t));
    }

    _springListener = tick;
    _springController.addListener(tick);
    _springController.forward(from: 0.0).whenComplete(() {
      if (_springListener == tick) {
        _detachSpringListener();
      }
      if (mounted) _setProgress(0.0);
    });
  }

  void _completeSlide() {
    if (_completed || !widget.enabled) return;
    _completed = true;
    _setProgress(1.0);
    HapticFeedback.mediumImpact();
    widget.onCompleted();
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 360), () {
      if (!mounted) return;
      _completed = false;
      if (widget.resetAfterComplete) {
        _animateBackToZero();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final trackRadius = widget.height / 2;
    const horizontalPadding = 5.0;
    final thumbSize = widget.height - horizontalPadding * 2;
    final effectiveTrackColor = widget.trackColor ?? prism.cardSurface;
    final effectiveBorderColor =
        widget.trackBorderColor ?? prism.cardBorderSubtle;
    final effectiveLabelColor = widget.labelColor ?? prism.textPrimary;
    final effectiveThumbColor = widget.thumbColor ?? prism.ctaBackground;
    final effectiveThumbFg =
        widget.thumbForegroundColor ?? prism.ctaForeground;

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.label,
      hint: widget.enabled ? 'Geser ke kanan untuk mengaktifkan' : 'Terkunci',
      onTap: widget.enabled ? _completeSlide : null,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final trackWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 280.0;
            final maxTravel = (trackWidth - horizontalPadding * 2 - thumbSize)
                .clamp(1.0, double.infinity);

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: widget.enabled && !_completed
                  ? (_) => _springController.stop()
                  : null,
              onHorizontalDragUpdate: widget.enabled && !_completed
                  ? (details) {
                      final delta = details.delta.dx / maxTravel;
                      final next = (_progress.value + delta).clamp(0.0, 1.0);
                      _setProgress(next);
                      if (next >= _triggerThreshold) {
                        _completeSlide();
                      }
                    }
                  : null,
              onHorizontalDragEnd: widget.enabled && !_completed
                  ? (_) {
                      if (_progress.value >= _triggerThreshold) {
                        _completeSlide();
                      } else {
                        _animateBackToZero();
                      }
                    }
                  : null,
              onHorizontalDragCancel:
                  widget.enabled && !_completed ? _animateBackToZero : null,
              child: Container(
                height: widget.height,
                decoration: BoxDecoration(
                  color: effectiveTrackColor,
                  borderRadius: BorderRadius.circular(trackRadius),
                  border: Border.all(color: effectiveBorderColor),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: prism.isDark
                          ? const Color(0x33000000)
                          : const Color(0x140F172A),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ValueListenableBuilder<double>(
                  valueListenable: _progress,
                  builder: (context, p, _) {
                    final textAlpha = (1.0 - p * 1.45).clamp(0.0, 1.0);
                    final leftOffset = horizontalPadding + p * maxTravel;
                    return Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        Positioned.fill(
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: horizontalPadding + thumbSize + 8,
                              right: 12,
                            ),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.center,
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.1,
                                        color: effectiveLabelColor.withValues(
                                          alpha:
                                              (widget.enabled ? 0.92 : 0.52) *
                                                  textAlpha,
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: leftOffset,
                          top: (widget.height - thumbSize) / 2,
                          width: thumbSize,
                          height: thumbSize,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.enabled
                                  ? effectiveThumbColor
                                  : effectiveThumbColor.withValues(alpha: 0.36),
                            ),
                            child: Center(
                              child: widget.enabled
                                  ? (widget.thumbChild != null
                                      ? Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: widget.thumbChild!,
                                          ),
                                        )
                                      : Icon(
                                          widget.thumbIcon,
                                          size: 20,
                                          color: effectiveThumbFg,
                                        ))
                                  : Icon(
                                      LucideIcons.lock,
                                      size: 18,
                                      color: effectiveThumbFg.withValues(
                                        alpha: 0.78,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
