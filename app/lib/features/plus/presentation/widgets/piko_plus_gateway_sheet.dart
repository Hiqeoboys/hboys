import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../config/plans.dart';
import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../../core/ui/prism/piko_companion.dart';
import '../../../../design/glass/glass_surface.dart';
import '../../../../design/tokens.dart';
import '../../../../design/widgets/hiqeo_button.dart';
import '../../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../auth/presentation/account_page.dart';
import '../../../map/application/offline_map_access_guard.dart';
import '../../application/plus_navigation.dart';
import '../../application/plus_scope.dart';
import '../../domain/plus_entitlement.dart';
import '../../domain/plus_plan.dart';

/// Gerbang terpusat saat akun Free atau Anonim terbentur batas 1 peta offline.
///
/// - Akun Free (sudah login, non-Plus): membuka [PikoPlusGatewaySheet] dengan
///   pesan kontekstual jalur aktif serta tombol `Buka Hiqeo Plus` dan `Nanti saja`.
/// - Akun Anonim (belum login): membuka [PikoOfflineLoginSheet] (arahan login
///   terlebih dahulu, bukan paywall Hiqeo Plus) dengan tombol `Masuk / Daftar`
///   dan `Nanti saja`.
Future<void> showOfflineMapAccessGateway(
  BuildContext context, {
  required OfflineMapAccessDecision decision,
  VoidCallback? onManageSavedMaps,
}) {
  if (!decision.isSignedIn) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PikoOfflineLoginSheet(
        activeRouteName: decision.unlockedRouteName,
        targetRouteName: decision.targetRouteName,
      ),
    );
  }

  final activeRoute = decision.unlockedRouteName?.trim();
  final hasActiveRoute = activeRoute != null && activeRoute.isNotEmpty;
  final targetRoute = decision.targetRouteName.trim().isNotEmpty
      ? decision.targetRouteName.trim()
      : 'jalur ini';
  final description = hasActiveRoute
      ? 'Batas 1 peta offline aktif sudah digunakan pada jalur $activeRoute. '
          'Buka Hiqeo Plus untuk mengakses $targetRoute dan seluruh peta tersimpan tanpa batas.'
      : 'Paket Free hanya dapat membuka 1 peta offline aktif. '
          'Buka Hiqeo Plus untuk mengakses $targetRoute dan seluruh peta tersimpan tanpa batas.';
  final notice = hasActiveRoute
      ? 'Slot 1 peta offline Free sedang dipakai pada jalur $activeRoute. Aktifkan Hiqeo Plus untuk membuka semua peta offline.'
      : 'Aktifkan Hiqeo Plus untuk membuka seluruh peta offline tanpa batas.';

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => PikoPlusGatewaySheet(
      isSignedIn: true,
      mountainName: targetRoute,
      titleOverride: 'Batas 1 Peta Offline Aktif',
      subtitleOverride: hasActiveRoute
          ? 'Slot aktif: $activeRoute'
          : 'Hiqeo Plus membuka semua peta offline',
      descriptionOverride: description,
      paywallNotice: notice,
      primaryCtaLabelOverride: 'Buka Hiqeo Plus',
      onManageSavedMaps: onManageSavedMaps,
    ),
  );
}

/// Gerbang Piko saat pengguna anonim atau Free mencoba mengunduh peta offline ke-2.
Future<void> showPikoOfflineLimitGateway(
  BuildContext context, {
  required bool isSignedIn,
  String? mountainName,
  String? activeRouteName,
  VoidCallback? onManageSavedMaps,
}) {
  return showOfflineMapAccessGateway(
    context,
    decision: OfflineMapAccessDecision(
      allowed: false,
      identity: OfflineMapIdentity(
        userId: isSignedIn ? 'signed_in' : null,
        isSignedIn: isSignedIn,
        isPlus: false,
      ),
      targetRouteId: mountainName ?? '',
      targetRouteName: mountainName ?? 'peta berikutnya',
      unlockedRouteName: activeRouteName,
    ),
    onManageSavedMaps: onManageSavedMaps,
  );
}

/// Gerbang Piko kontekstual untuk seluruh gating fitur Hiqeo Plus maupun
/// peningkatan dari tier Starter ke Mahasiswa/Tahunan.
Future<void> showPikoPlusFeatureGateway(
  BuildContext context, {
  bool? isSignedIn,
  required String featureName,
  String? featureSummary,
  bool requireFullPlan = false,
  String? paywallNotice,
  bool showPlansList = false,
}) {
  final signedIn = isSignedIn ?? HiqeoBackendServices.isSignedIn;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => PikoPlusGatewaySheet(
      isSignedIn: signedIn,
      featureName: featureName,
      descriptionOverride: featureSummary,
      requireFullPlan: requireFullPlan,
      paywallNotice: paywallNotice,
      showPlansList: showPlansList,
    ),
  );
}

/// Konten lembar modal gerbang Plus yang kompak (`MainAxisSize.min`) dengan
/// maskot Piko bertengger rapi di tepi atas sheet.
class PikoPlusGatewaySheet extends StatelessWidget {
  const PikoPlusGatewaySheet({
    super.key,
    required this.isSignedIn,
    this.featureName,
    this.mountainName,
    this.onManageSavedMaps,
    this.scrollController,
    this.titleOverride,
    this.subtitleOverride,
    this.descriptionOverride,
    this.paywallNotice,
    this.primaryCtaLabelOverride,
    this.requireFullPlan = false,
    this.showPlansList = false,
  });

  final bool isSignedIn;
  final String? featureName;
  final String? mountainName;
  final VoidCallback? onManageSavedMaps;
  final ScrollController? scrollController;
  final String? titleOverride;
  final String? subtitleOverride;
  final String? descriptionOverride;
  final String? paywallNotice;
  final String? primaryCtaLabelOverride;
  final bool requireFullPlan;
  final bool showPlansList;

  static const double _pikoWidth = 126.0;
  static const double _pikoHeight = 94.0;
  // Proporsi sama dengan AccountSetupPage (108 / 126) agar tangan Piko tepat
  // bertumpu di tepi atas sheet tanpa mengambang atau terlalu turun.
  static const double _pikoTopOffset = 80.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final plus = PlusScope.maybeOf(context);
    final hasPlus = plus?.hasPlus ?? false;
    final isCurrentStarter =
        hasPlus && !PlusAccess.isFullSocialPlan(plus?.access.planId);
    final isStarterTierUpgrade = requireFullPlan && isCurrentStarter;

    final cleanFeature = featureName?.trim();
    final hasFeatureName = cleanFeature != null && cleanFeature.isNotEmpty;
    final targetLabel = (mountainName != null && mountainName!.trim().isNotEmpty)
        ? mountainName!.trim()
        : 'peta berikutnya';

    final String title;
    final String subtitle;
    final String description;
    final String resolvedPaywallNotice;

    if (hasFeatureName) {
      if (isStarterTierUpgrade) {
        title = titleOverride ?? 'Tingkatkan untuk $cleanFeature';
        subtitle = subtitleOverride ?? 'Khusus Hiqeo Plus Mahasiswa & Tahunan';
        description = descriptionOverride ??
            'Paket Starter belum mencakup $cleanFeature. Tingkatkan ke Hiqeo Plus '
                'Mahasiswa atau Tahunan untuk langsung membukanya.';
        resolvedPaywallNotice = paywallNotice ??
            'Paket Starter belum mencakup $cleanFeature. Pilih paket Mahasiswa atau Tahunan untuk membukanya.';
      } else if (requireFullPlan) {
        title = titleOverride ?? '$cleanFeature di Hiqeo Plus';
        subtitle = subtitleOverride ?? 'Khusus paket Mahasiswa & Tahunan';
        description = descriptionOverride ??
            'Aktifkan Hiqeo Plus Mahasiswa atau Tahunan untuk membuka '
                '$cleanFeature beserta seluruh fitur eksklusif pendaki.';
        resolvedPaywallNotice = paywallNotice ??
            '$cleanFeature khusus untuk pelanggan Hiqeo Plus Mahasiswa atau Tahunan.';
      } else {
        title = titleOverride ?? '$cleanFeature di Hiqeo Plus';
        subtitle = subtitleOverride ?? 'Tersedia di semua paket Hiqeo Plus';
        description = descriptionOverride ??
            'Aktifkan Hiqeo Plus untuk membuka $cleanFeature beserta prakiraan '
                'per pos, estimasi logistik, dan peta offline tanpa batas.';
        resolvedPaywallNotice = paywallNotice ??
            'Pilih paket Hiqeo Plus untuk langsung membuka fitur $cleanFeature.';
      }
    } else {
      title = titleOverride ??
          (isSignedIn
              ? 'Batas 1 Peta Offline Free'
              : 'Batas 1 Peta Offline Tercapai');
      subtitle = subtitleOverride ??
          (isSignedIn
              ? 'Hiqeo Plus membuka unduhan tanpa batas'
              : 'Masuk akun Hiqeo atau tingkatkan ke Plus');
      description = descriptionOverride ??
          (isSignedIn
              ? 'Paket Free hanya menyimpan 1 peta offline dalam satu waktu. '
                  'Tingkatkan ke Hiqeo Plus untuk menyimpan $targetLabel tanpa menghapus peta sebelumnya.'
              : 'Pengguna tamu (belum masuk) memiliki batas 1 peta offline sama seperti pengguna Free. '
                  'Masuk ke akun yang sudah memiliki Hiqeo Plus, atau masuk akun lalu beli Hiqeo Plus untuk mengunduh $targetLabel.');
      resolvedPaywallNotice = paywallNotice ??
          (isSignedIn
              ? 'Tingkatkan ke Hiqeo Plus untuk menyimpan banyak peta offline sekaligus tanpa batas.'
              : 'Masuk akun Hiqeo terlebih dahulu agar langganan Hiqeo Plus aktif untuk mengunduh lebih dari 1 peta offline.');
    }

    final plusPlans = plus?.plans;
    final List<PlusPlan> availablePlans = showPlansList
        ? ((plusPlans != null && plusPlans.isNotEmpty)
            ? plusPlans
            : buildDefaultPlusPlans())
        : const <PlusPlan>[];

    final primaryPlusCtaLabel = primaryCtaLabelOverride ??
        (isStarterTierUpgrade
            ? 'Tingkatkan ke Mahasiswa / Tahunan'
            : (requireFullPlan
                ? 'Lihat Paket Mahasiswa & Tahunan'
                : 'Tingkatkan ke Hiqeo Plus'));

    void openPaywallFromSheet() {
      unawaited(HapticFeedback.lightImpact());
      final rootNavContext = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
      openPlusPaywall(
        rootNavContext,
        notice: resolvedPaywallNotice,
        requireFullSocialPlan: requireFullPlan,
      );
    }

    final viewBottom = MediaQuery.viewPaddingOf(context).bottom;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.80;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, _pikoTopOffset, 12, 0),
      child: Stack(
        key: const ValueKey<String>('piko-plus-gateway-stack'),
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: <Widget>[
          GlassSurface(
            key: const ValueKey<String>('piko-plus-gateway-sheet'),
            tier: GlassTier.panel,
            borderRadius: HiqeoRadius.hero,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxSheetHeight),
              child: SingleChildScrollView(
                controller: scrollController,
                physics: const ClampingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  16 + viewBottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: 8),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    if (availablePlans.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 14),
                      Divider(height: 1, thickness: 0.75, color: colors.hairline),
                      for (var i = 0; i < availablePlans.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 0.75,
                            color: colors.hairline,
                          ),
                        _GatewayPlanRow(
                          plan: availablePlans[i],
                          onTap: openPaywallFromSheet,
                        ),
                      ],
                      Divider(height: 1, thickness: 0.75, color: colors.hairline),
                    ],
                    const SizedBox(height: 18),
                    if (!isSignedIn) ...<Widget>[
                      HiqeoButton(
                        key: const ValueKey<String>('piko-gateway-signin'),
                        label: 'Masuk Akun Hiqeo',
                        onPressed: () {
                          unawaited(HapticFeedback.lightImpact());
                          final router = GoRouter.maybeOf(context);
                          Navigator.of(context).pop();
                          if (router != null) {
                            unawaited(router.push('/akun'));
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      HiqeoButton(
                        key: const ValueKey<String>('piko-gateway-plus'),
                        label: requireFullPlan
                            ? 'Lihat Paket Mahasiswa & Tahunan'
                            : 'Lihat Paket Hiqeo Plus',
                        variant: HiqeoButtonVariant.secondary,
                        onPressed: openPaywallFromSheet,
                      ),
                    ] else ...<Widget>[
                      HiqeoButton(
                        key: const ValueKey<String>('piko-gateway-plus'),
                        label: primaryPlusCtaLabel,
                        onPressed: openPaywallFromSheet,
                      ),
                    ],
                    if (onManageSavedMaps != null) ...<Widget>[
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: TextButton(
                          key: const ValueKey<String>('piko-gateway-manage-maps'),
                          onPressed: () {
                            Navigator.of(context).pop();
                            onManageSavedMaps!.call();
                          },
                          child: const Text('Kelola atau Hapus Peta Sebelumnya'),
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: TextButton(
                        key: const ValueKey<String>('piko-gateway-dismiss'),
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.textSecondary,
                          textStyle: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Nanti saja'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: -_pikoTopOffset,
            child: IgnorePointer(
              child: PikoCompanion(
                staticExpression: PikoExpression.curious,
                prism: prism,
                width: _pikoWidth,
                height: _pikoHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lembar arahan login khusus akun Anonim saat mencoba membuka atau mengunduh
/// lebih dari 1 peta offline (bukan paywall Hiqeo Plus).
class PikoOfflineLoginSheet extends StatelessWidget {
  const PikoOfflineLoginSheet({
    super.key,
    this.activeRouteName,
    this.targetRouteName,
  });

  final String? activeRouteName;
  final String? targetRouteName;

  static const double _pikoWidth = 126.0;
  static const double _pikoHeight = 94.0;
  static const double _pikoTopOffset = 80.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final active = activeRouteName?.trim();
    final hasActive = active != null && active.isNotEmpty;
    final description = hasActive
        ? 'Untuk membuka lebih dari 1 peta offline, masuk ke akun Hiqeo terlebih dahulu. '
            'Saat ini akses gratis di perangkat ini dipakai pada jalur $active.'
        : 'Untuk membuka lebih dari 1 peta offline di perangkat ini, masuk ke akun Hiqeo terlebih dahulu.';

    final viewBottom = MediaQuery.viewPaddingOf(context).bottom;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.72;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, _pikoTopOffset, 12, 0),
      child: Stack(
        key: const ValueKey<String>('piko-offline-login-stack'),
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: <Widget>[
          GlassSurface(
            key: const ValueKey<String>('piko-offline-login-sheet'),
            tier: GlassTier.panel,
            borderRadius: HiqeoRadius.hero,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxSheetHeight),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(20, 20, 20, 16 + viewBottom),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: 8),
                    Text(
                      'Masuk untuk Buka Lebih dari 1 Peta',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 20),
                    HiqeoButton(
                      key: const ValueKey<String>('piko-offline-login-cta'),
                      label: 'Masuk / Daftar',
                      onPressed: () {
                        unawaited(HapticFeedback.lightImpact());
                        final router = GoRouter.maybeOf(context);
                        final navigator = Navigator.of(
                          context,
                          rootNavigator: true,
                        );
                        Navigator.of(context).pop();
                        if (router != null) {
                          unawaited(router.push('/akun'));
                        } else {
                          unawaited(
                            navigator.push(
                              MaterialPageRoute<void>(
                                builder: (_) => AccountPage(),
                              ),
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: TextButton(
                        key: const ValueKey<String>(
                          'piko-offline-login-dismiss',
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.textSecondary,
                          textStyle: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Nanti saja'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: -_pikoTopOffset,
            child: IgnorePointer(
              child: PikoCompanion(
                staticExpression: PikoExpression.curious,
                prism: prism,
                width: _pikoWidth,
                height: _pikoHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GatewayPlanRow extends StatelessWidget {
  const _GatewayPlanRow({
    required this.plan,
    required this.onTap,
  });

  final PlusPlan plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey<String>('piko-gateway-plan-${plan.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            plan.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        if (plan.badge != null &&
                            plan.badge!.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(width: 6),
                          Text(
                            '· ${plan.badge!}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      plan.periodLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                plan.priceLabel,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
