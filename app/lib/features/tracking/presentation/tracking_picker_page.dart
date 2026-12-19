import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/background/app_background.dart';
import '../../../design/layout.dart';
import '../../plus/application/plus_navigation.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import '../application/tracking_controller.dart';
import '../domain/tracking_session.dart';
import 'tracking_page.dart';
import 'tracking_view_data.dart';

/// Layar pemilih aktivitas pada tab Track (`/lacak`).
class TrackingPickerPage extends StatelessWidget {
  const TrackingPickerPage({
    super.key,
    this.trackingController,
    this.onSelectActivity,
  });

  final TrackingController? trackingController;
  final ValueChanged<String>? onSelectActivity;

  void _openTracking(BuildContext context, String activityType) {
    unawaited(HapticFeedback.lightImpact());
    if (onSelectActivity != null) {
      onSelectActivity!(activityType);
      return;
    }
    final route = activityType == TrackingSession.activityJogging
        ? '/lacak/jogging'
        : '/lacak/hiking';
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(router.push(route));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TrackingPage(initialActivityType: activityType),
      ),
    );
  }

  void _openFullPlanFeature(
    BuildContext context, {
    required String route,
    required String featureName,
  }) {
    unawaited(HapticFeedback.selectionClick());
    final plus = PlusScope.maybeOf(context);
    final hasFullPlan = plus?.hasFullPlanIncludingGrace ?? false;
    if (!hasFullPlan) {
      unawaited(
        showPikoPlusFeatureGateway(
          context,
          featureName: featureName,
          requireFullPlan: true,
          featureSummary:
              '$featureName khusus untuk pelanggan Hiqeo Plus Mahasiswa dan Tahunan.',
        ),
      );
      return;
    }
    GoRouter.maybeOf(context)?.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final controller = trackingController ?? TrackingController.instance;
    final hasBackdrop = AppBackgroundScope.maybeOf(context) != null;
    final bottomInset = AppLayout.bottomInset(context);

    final content = SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Mau aktivitas apa\nhari ini?',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: 30,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.7,
                      color: prism.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 20),

                  AnimatedBuilder(
                    animation: Listenable.merge(<Listenable>[
                      controller,
                      controller.liveMovingSecondsNotifier,
                    ]),
                    builder: (context, _) {
                      final isActive =
                          controller.isRecording || controller.isPaused;
                      if (!isActive) return const SizedBox.shrink();
                      final isJogging = controller.isJoggingSession;
                      final timer = formatTimer(controller.liveMovingSeconds);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: HiqeoTelemetrySurface(
                          key: const ValueKey<String>(
                            'picker-active-session-banner',
                          ),
                          borderRadius: 22,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          onTap: () => _openTracking(
                            context,
                            isJogging
                                ? TrackingSession.activityJogging
                                : TrackingSession.activityHiking,
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: controller.isPaused
                                      ? prism.textSecondary
                                      : prism.crimson,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      isJogging
                                          ? (controller.isPaused
                                              ? 'Sesi Jogging dijeda'
                                              : 'Sesi Jogging sedang berjalan')
                                          : (controller.isPaused
                                              ? 'Sesi Hiking dijeda'
                                              : 'Sesi Hiking sedang berjalan'),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: prism.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      controller.isPaused
                                          ? 'Terjeda di $timer · Ketuk untuk membuka'
                                          : 'Waktu bergerak $timer · Ketuk untuk membuka',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: prism.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                LucideIcons.chevronRight,
                                size: 18,
                                color: prism.textPrimary,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),

                  // Dua Kartu Gradien Utama (proporsi squircle selaras Beranda)
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 184),
                          child: AspectRatio(
                            aspectRatio: 1.0,
                            child: HiqeoGradientCard(
                              key: const ValueKey<String>('picker-hiking-card'),
                              palette: HiqeoMeshPaletteId.apricotRidge,
                              borderRadius: 26,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 18,
                              ),
                              semanticLabel: 'Mulai Tracking Hiking',
                              onTap: () => _openTracking(
                                context,
                                TrackingSession.activityHiking,
                              ),
                              child: Builder(
                                builder: (cardCtx) {
                                  final fg =
                                      HiqeoGradientCard.foregroundFor(cardCtx);
                                  final fgSub = HiqeoGradientCard
                                      .secondaryForegroundFor(cardCtx);
                                  return Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      Icon(
                                        LucideIcons.mountain,
                                        size: 30,
                                        color: fg,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Hiking',
                                        style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                          color: fg,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Elevasi, jalur & puncak',
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: fgSub,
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 184),
                          child: AspectRatio(
                            aspectRatio: 1.0,
                            child: HiqeoGradientCard(
                              key: const ValueKey<String>(
                                'picker-jogging-card',
                              ),
                              palette: HiqeoMeshPaletteId.aquaSprint,
                              borderRadius: 26,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 18,
                              ),
                              semanticLabel: 'Mulai Tracking Jogging',
                              onTap: () => _openTracking(
                                context,
                                TrackingSession.activityJogging,
                              ),
                              child: Builder(
                                builder: (cardCtx) {
                                  final fg =
                                      HiqeoGradientCard.foregroundFor(cardCtx);
                                  final fgSub = HiqeoGradientCard
                                      .secondaryForegroundFor(cardCtx);
                                  return Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      Icon(
                                        LucideIcons.footprints,
                                        size: 30,
                                        color: fg,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Jogging',
                                        style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                          color: fg,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Jarak & ritme pace',
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: fgSub,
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
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Dua Kartu Pintasan Analitik & Rekap Tahunan
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: HiqeoTelemetrySurface(
                          key: const ValueKey<String>('picker-analytics-card'),
                          borderRadius: 22,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                          onTap: () => _openFullPlanFeature(
                            context,
                            route: PlusRoutes.analytics,
                            featureName: 'Analitik Lanjutan',
                          ),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Analitik',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: prism.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'VAM & ACWR',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: prism.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                LucideIcons.chartColumn,
                                size: 19,
                                color: prism.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: HiqeoTelemetrySurface(
                          key: const ValueKey<String>('picker-recap-card'),
                          borderRadius: 22,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                          onTap: () => _openFullPlanFeature(
                            context,
                            route: PlusRoutes.recap,
                            featureName: 'Rekap Tahunan',
                          ),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Rekap ${DateTime.now().year}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: prism.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Tahunan',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: prism.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                LucideIcons.calendar,
                                size: 19,
                                color: prism.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      backgroundColor: hasBackdrop ? Colors.transparent : prism.canvasColor,
      body: hasBackdrop
          ? content
          : Stack(
              fit: StackFit.expand,
              children: <Widget>[
                const Positioned.fill(child: HiqeoMicroDotGrid()),
                content,
              ],
            ),
    );
  }
}
