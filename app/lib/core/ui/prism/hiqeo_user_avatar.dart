import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/tokens.dart';
import '../../../design/widgets/persistent_avatar_image.dart';
import '../../../features/auth/application/account_controller.dart';
import '../../../features/plus/application/plus_scope.dart';
import '../../../features/plus/domain/plus_entitlement.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/storage/media_url_normalizer.dart';
import 'hiqeo_avatar_border_painters.dart';
import 'hiqeo_border_clock.dart';
import 'hiqeo_prism_theme.dart';

export 'hiqeo_avatar_border_painters.dart'
    show
        HiqeoAvatarBorderTier,
        canonicalPlanIdForTier,
        resolveAvatarBorderTier,
        resolveAvatarTierFromRemoteRow,
        tierHasCustomBorder;

const ColorFilter _ultimaObsidianInkFilter = ColorFilter.matrix(<double>[
  -0.90, 0, 0, 0, 246,
  0, -0.90, 0, 0, 246,
  0, 0, -0.90, 0, 250,
  0, 0, 0, 1.0, 0,
]);

/// Standard global Hiqeo avatar that displays tier-specific transparent PNG
/// frames with subtle 60 fps shared-clock animation for Student, Annual, and
/// Ultima/Founder plans while keeping Starter and Free borders untouched.
class HiqeoUserAvatar extends StatefulWidget {
  const HiqeoUserAvatar({
    super.key,
    this.userId,
    this.avatarUrl,
    this.localAvatarPath,
    this.localFile,
    this.displayName,
    this.size = 40.0,
    this.outerBoxSize,
    this.hasPlusRimOverride,
    this.borderTierOverride,
    this.plusPlanIdOverride,
    this.resolveFromCurrentUser = false,
    this.backgroundColor,
    this.textColor,
    this.gapColor,
    this.onTap,
    this.semanticLabel,
    this.heroTag,
    this.enableAnimation = true,
  });

  final String? userId;
  final String? avatarUrl;
  final String? localAvatarPath;
  final File? localFile;
  final String? displayName;
  final double size;

  /// Optional fixed outer layout box (used in chat columns so taps and
  /// borders never inflate or misalign message bubble rows).
  final double? outerBoxSize;

  final bool? hasPlusRimOverride;
  final HiqeoAvatarBorderTier? borderTierOverride;
  final String? plusPlanIdOverride;
  final bool resolveFromCurrentUser;
  final Color? backgroundColor;
  final Color? textColor;
  final Color? gapColor;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final String? heroTag;
  final bool enableAnimation;

  static const double rimStrokeWidth = 2.0;

  static bool isPlanEligible(PlusAccess access) =>
      access.state == PlusAccessState.active &&
      PlusAccess.isFullSocialPlan(access.planId);

  @override
  State<HiqeoUserAvatar> createState() => _HiqeoUserAvatarState();
}

typedef _AvatarProfileSnapshot = (
  bool,
  HiqeoAvatarBorderTier?,
  String?,
  String?,
);

class _HiqeoUserAvatarState extends State<HiqeoUserAvatar> {
  _AvatarProfileSnapshot? _lastSnapshot;
  bool _listeningToCache = false;

  bool get _shouldListenToCache {
    final uid = widget.userId?.trim() ?? '';
    return uid.isNotEmpty && !widget.resolveFromCurrentUser;
  }

  _AvatarProfileSnapshot _captureSnapshot(String? userId) {
    final uid = userId?.trim() ?? '';
    if (uid.isEmpty || widget.resolveFromCurrentUser) {
      return (false, null, null, null);
    }
    final cached = PublicProfileCacheService.instance.getCached(uid);
    return (
      cached != null,
      cached?.resolvedBorderTier,
      cached?.avatarUrl,
      cached?.displayName,
    );
  }

  void _syncCacheSubscription() {
    final want = _shouldListenToCache;
    if (want && !_listeningToCache) {
      _lastSnapshot = _captureSnapshot(widget.userId);
      PublicProfileCacheService.instance.addListener(_onProfileCacheChanged);
      _listeningToCache = true;
    } else if (!want && _listeningToCache) {
      PublicProfileCacheService.instance.removeListener(_onProfileCacheChanged);
      _listeningToCache = false;
      _lastSnapshot = null;
    } else if (want) {
      _lastSnapshot = _captureSnapshot(widget.userId);
    }
  }

  void _onProfileCacheChanged() {
    if (!mounted) return;
    final next = _captureSnapshot(widget.userId);
    if (next == _lastSnapshot) return;
    _lastSnapshot = next;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _syncCacheSubscription();
    _triggerEnsureLoaded();
  }

  @override
  void didUpdateWidget(covariant HiqeoUserAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId ||
        oldWidget.resolveFromCurrentUser != widget.resolveFromCurrentUser) {
      _syncCacheSubscription();
    }
    if (oldWidget.userId != widget.userId ||
        oldWidget.hasPlusRimOverride != widget.hasPlusRimOverride ||
        oldWidget.borderTierOverride != widget.borderTierOverride ||
        oldWidget.plusPlanIdOverride != widget.plusPlanIdOverride) {
      _triggerEnsureLoaded();
    }
  }

  @override
  void dispose() {
    if (_listeningToCache) {
      PublicProfileCacheService.instance.removeListener(_onProfileCacheChanged);
      _listeningToCache = false;
    }
    super.dispose();
  }

  void _triggerEnsureLoaded() {
    final uid = widget.userId?.trim();
    final hasExplicitTier = widget.borderTierOverride != null ||
        (widget.plusPlanIdOverride?.trim().isNotEmpty ?? false) ||
        widget.hasPlusRimOverride == false;
    if (uid != null &&
        uid.isNotEmpty &&
        !widget.resolveFromCurrentUser &&
        !hasExplicitTier) {
      PublicProfileCacheService.instance.ensureLoaded(uid);
    }
  }

  HiqeoAvatarBorderTier _resolveBorderTier(BuildContext context) {
    if (widget.borderTierOverride != null) {
      return widget.borderTierOverride!;
    }
    if (widget.hasPlusRimOverride == false) {
      return HiqeoAvatarBorderTier.none;
    }

    final planOverride = widget.plusPlanIdOverride?.trim();
    if (planOverride != null && planOverride.isNotEmpty) {
      return resolveAvatarBorderTier(
        isPlus: true,
        planId: planOverride,
      );
    }

    final uid = widget.userId?.trim() ?? '';
    final cached = uid.isNotEmpty
        ? PublicProfileCacheService.instance.getCached(uid)
        : null;

    if (widget.resolveFromCurrentUser) {
      final plus = PlusScope.maybeOf(context);
      if (plus != null) {
        final access = plus.access;
        if (access.state == PlusAccessState.active) {
          return resolveAvatarBorderTier(
            isPlus: access.hasPlus,
            planId: access.planId,
            isLifetime: access.lifetime,
            expiresAtUtc: access.expiresAtUtc,
          );
        }
        if (access.state == PlusAccessState.free ||
            access.state == PlusAccessState.expired) {
          return HiqeoAvatarBorderTier.none;
        }
      }
      if (cached != null && cached.hasCompleteTierInfo) {
        return cached.resolvedBorderTier;
      }
      if (widget.hasPlusRimOverride == true) {
        return HiqeoAvatarBorderTier.annual;
      }
      return HiqeoAvatarBorderTier.none;
    }

    if (cached != null && cached.hasCompleteTierInfo) {
      return cached.resolvedBorderTier;
    }

    if (widget.hasPlusRimOverride == true) {
      return HiqeoAvatarBorderTier.annual;
    }
    return HiqeoAvatarBorderTier.none;
  }

  String? _initialOf(String? name) {
    final clean = name?.trim();
    if (clean == null || clean.isEmpty) return null;
    final stripped = clean.startsWith('@') ? clean.substring(1).trim() : clean;
    if (stripped.isEmpty) return null;
    return String.fromCharCode(stripped.runes.first).toUpperCase();
  }

  double _resolvePhotoDiameter(HiqeoAvatarBorderTier tier) {
    if (!tierHasCustomBorder(tier)) return widget.size;
    if (widget.outerBoxSize != null) return widget.size;
    // Slightly compact small list photos so ornate borders sit neatly without
    // crowding neighboring usernames or rank numbers.
    if (widget.size <= 44.0) {
      return (widget.size * 0.84).clamp(24.0, widget.size);
    }
    return widget.size;
  }

  Widget _buildBorderOverlay({
    required BuildContext context,
    required HiqeoAvatarBorderTier tier,
    required double photoDiameter,
    required bool isDark,
    required ValueListenable<double>? clock,
  }) {
    final assetPath = tier.assetPath!;
    final overlaySize = photoDiameter * tier.borderScale;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = (overlaySize * dpr).round().clamp(64, 512);
    final isCompact = widget.size <= 42.0;

    Widget borderImg = Image.asset(
      assetPath,
      key: ValueKey<String>('hiqeo-border-img-${tier.name}'),
      width: overlaySize,
      height: overlaySize,
      cacheWidth: decodeWidth,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
    );

    if (tier == HiqeoAvatarBorderTier.ultima && isDark) {
      borderImg = ColorFiltered(
        colorFilter: _ultimaObsidianInkFilter,
        child: borderImg,
      );
    }

    final CustomPainter effectPainter = switch (tier) {
      HiqeoAvatarBorderTier.annual => AnnualEnergySweepPainter(
          isDark: isDark,
          photoDiameter: photoDiameter,
          clock: clock,
        ),
      HiqeoAvatarBorderTier.ultima => UltimaGoldAuraPainter(
          isDark: isDark,
          photoDiameter: photoDiameter,
          isCompact: isCompact,
          clock: clock,
        ),
      HiqeoAvatarBorderTier.student => StudentGoldSheenPainter(
          isDark: isDark,
          photoDiameter: photoDiameter,
          clock: clock,
        ),
      _ => const _NoOpBorderPainter(),
    };

    Widget animatedFrame;
    if (clock == null) {
      animatedFrame = Stack(
        key: ValueKey<String>('hiqeo-border-frame-${tier.name}'),
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          SizedBox(
            width: overlaySize,
            height: overlaySize,
            child: CustomPaint(painter: effectPainter),
          ),
          borderImg,
        ],
      );
    } else if (tier == HiqeoAvatarBorderTier.annual) {
      animatedFrame = Stack(
        key: ValueKey<String>('hiqeo-border-frame-${tier.name}'),
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          SizedBox(
            width: overlaySize,
            height: overlaySize,
            child: CustomPaint(painter: effectPainter),
          ),
          AnimatedBuilder(
            animation: clock,
            child: borderImg,
            builder: (context, cachedChild) {
              final t = clock.value;
              final angle = (t / 28.0) * math.pi * 2.0;
              final scale =
                  1.015 + 0.015 * math.sin(t * math.pi * 2.0 / 3.8);
              return Transform.rotate(
                angle: angle,
                child: Transform.scale(
                  scale: scale,
                  child: cachedChild,
                ),
              );
            },
          ),
        ],
      );
    } else if (tier == HiqeoAvatarBorderTier.ultima) {
      animatedFrame = Stack(
        key: ValueKey<String>('hiqeo-border-frame-${tier.name}'),
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          AnimatedBuilder(
            animation: clock,
            child: borderImg,
            builder: (context, cachedChild) {
              final t = clock.value;
              const maxRad = 2.2 * math.pi / 180.0;
              final phase = t * math.pi * 2.0 / 6.0;
              final sway = maxRad * math.sin(phase);
              final scale = 1.014 + 0.014 * math.sin(phase + 0.6);
              return Transform.rotate(
                angle: sway,
                child: Transform.scale(
                  scale: scale,
                  child: cachedChild,
                ),
              );
            },
          ),
          SizedBox(
            width: overlaySize,
            height: overlaySize,
            child: CustomPaint(painter: effectPainter),
          ),
        ],
      );
    } else {
      // Student: never rotates so red-gold ribbon remains upright at 6 o'clock.
      animatedFrame = Stack(
        key: ValueKey<String>('hiqeo-border-frame-${tier.name}'),
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          borderImg,
          SizedBox(
            width: overlaySize,
            height: overlaySize,
            child: CustomPaint(painter: effectPainter),
          ),
        ],
      );
    }

    return Positioned(
      left: (outerBoxDimension - overlaySize) / 2.0,
      top: (outerBoxDimension - overlaySize) / 2.0,
      width: overlaySize,
      height: overlaySize,
      child: IgnorePointer(
        child: RepaintBoundary(
          key: const ValueKey<String>('hiqeo-avatar-plus-rim'),
          child: animatedFrame,
        ),
      ),
    );
  }

  double get outerBoxDimension => widget.outerBoxSize ?? widget.size;

  @override
  Widget build(BuildContext context) {
    final uid = widget.userId?.trim() ?? '';
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final tier = _resolveBorderTier(context);
    final hasCustomBorder = tierHasCustomBorder(tier);

    final resolvedUrl = uid.isNotEmpty
        ? PublicProfileCacheService.instance.resolveAvatarUrl(
            uid,
            fallback: widget.avatarUrl,
          )
        : MediaUrlNormalizer.normalize(widget.avatarUrl);

    final resolvedName = widget.displayName?.trim().isNotEmpty == true
        ? widget.displayName!.trim()
        : (uid.isNotEmpty
            ? PublicProfileCacheService.instance.resolveDisplayName(
                uid,
                    fallback: '',
                  )
                : '');
        final initial = _initialOf(resolvedName);
        final localFile = widget.localFile ??
            AccountController.cachedLocalAvatarFile(widget.localAvatarPath);

        final photoDiameter = _resolvePhotoDiameter(tier);
        final boxDim = outerBoxDimension;
        final bgColor = widget.backgroundColor ?? prism.cardSurface;
        final fgColor = widget.textColor ?? prism.textPrimary;

        Widget fallbackChild = Container(
          width: photoDiameter,
          height: photoDiameter,
          color: bgColor,
          child: Center(
            child: initial != null
                ? Text(
                    initial,
                    style: TextStyle(
                      fontSize: (photoDiameter * 0.42).clamp(11.0, 30.0),
                      fontWeight: FontWeight.w800,
                      color: fgColor,
                    ),
                  )
                : Icon(
                    LucideIcons.user,
                    size: (photoDiameter * 0.48).clamp(14.0, 36.0),
                    color: fgColor,
                  ),
          ),
        );

        Widget photo;
        if (localFile != null) {
          photo = ClipOval(
            child: Image.file(
              localFile,
              width: photoDiameter,
              height: photoDiameter,
              cacheWidth: 256,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _networkOrFallback(
                resolvedUrl: resolvedUrl,
                photoDiameter: photoDiameter,
                fallback: fallbackChild,
              ),
            ),
          );
        } else {
          photo = _networkOrFallback(
            resolvedUrl: resolvedUrl,
            photoDiameter: photoDiameter,
            fallback: fallbackChild,
          );
        }

        Widget avatarBody;
        if (hasCustomBorder) {
          final gap = widget.gapColor ?? Theme.of(context).scaffoldBackgroundColor;
          final disableAnimations = MediaQuery.disableAnimationsOf(context);
          final canAnimate = widget.enableAnimation &&
              widget.size > 40.0 &&
              tierIsAnimated(tier) &&
              TickerMode.valuesOf(context).enabled &&
              !disableAnimations;
          final clock = canAnimate ? HiqeoBorderClock.instance : null;

          avatarBody = SizedBox(
            width: boxDim,
            height: boxDim,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: photoDiameter,
                  height: photoDiameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: gap,
                  ),
                  child: ClipOval(child: photo),
                ),
                _buildBorderOverlay(
                  context: context,
                  tier: tier,
                  photoDiameter: photoDiameter,
                  isDark: prism.isDark,
                  clock: clock,
                ),
              ],
            ),
          );
        } else {
          final plainCircle = Container(
            width: photoDiameter,
            height: photoDiameter,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: bgColor,
              border: Border.all(color: colors.hairline, width: 1.0),
            ),
            child: ClipOval(child: photo),
          );
          avatarBody = widget.outerBoxSize != null
              ? SizedBox(
                  width: boxDim,
                  height: boxDim,
                  child: Center(child: plainCircle),
                )
              : plainCircle;
        }

        if (widget.heroTag != null && widget.heroTag!.isNotEmpty) {
          avatarBody = Hero(tag: widget.heroTag!, child: avatarBody);
        }

        if (widget.onTap != null) {
          final hitSize = widget.outerBoxSize ??
              (widget.size < 44.0 ? 44.0 : widget.size);
          avatarBody = Semantics(
            button: true,
            label: widget.semanticLabel ??
                (resolvedName.isNotEmpty
                    ? 'Profil $resolvedName'
                    : 'Foto profil pengguna'),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: SizedBox(
                width: hitSize,
                height: hitSize,
                child: Center(child: avatarBody),
              ),
            ),
          );
        } else if (widget.semanticLabel != null) {
          avatarBody = Semantics(
            label: widget.semanticLabel,
            container: true,
            child: avatarBody,
          );
        }

        return avatarBody;
  }

  Widget _networkOrFallback({
    required String? resolvedUrl,
    required double photoDiameter,
    required Widget fallback,
  }) {
    if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
      return PersistentAvatarImage(
        cacheKey: widget.userId?.isNotEmpty == true
            ? 'user:${widget.userId}'
            : resolvedUrl,
        avatarUrl: resolvedUrl,
        size: photoDiameter,
        fallback: fallback,
      );
    }
    return fallback;
  }
}

class _NoOpBorderPainter extends CustomPainter {
  const _NoOpBorderPainter();

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(_NoOpBorderPainter oldDelegate) => false;
}
