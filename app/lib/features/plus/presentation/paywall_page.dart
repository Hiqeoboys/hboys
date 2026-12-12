import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../config/plans.dart';
import '../../../core/ui/prism/prism.dart';
import '../../../design/glass/glass_surface.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/line_icons.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../auth/application/account_controller.dart';
import '../../auth/presentation/account_page.dart';
import '../application/plus_controller.dart';
import '../application/plus_navigation.dart';
import '../application/plus_scope.dart';
import '../domain/plus_entitlement.dart';
import '../domain/plus_format.dart';
import '../domain/plus_plan.dart';
import '../domain/plus_remote_config.dart';
import 'widgets/plus_grace_warning_card.dart';
import 'widgets/plus_subscription_history_card.dart';
import 'widgets/plus_widgets.dart';

class PaywallPage extends StatefulWidget {
  const PaywallPage({
    super.key,
    this.notice,
    this.requireFullSocialPlan = false,
    this.accountController,
    this.isSignedInOverride,
    this.onOpenExternalUrl,
  });

  final String? notice;
  final bool requireFullSocialPlan;
  final AccountController? accountController;
  final bool? isSignedInOverride;
  final Future<bool> Function(String url)? onOpenExternalUrl;

  @override
  State<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends State<PaywallPage> {
  String? _selectedPlanId;
  bool _historyRequested = false;
  bool _studentVerifiedLocally = false;

  AccountController? get _account =>
      widget.accountController ?? HiqeoBackendServices.sharedAccountController;

  bool get _isStudentVerified =>
      _studentVerifiedLocally || (_account?.profile?.isStudentVerified ?? false);

  String? get _studentDomain => _account?.profile?.studentInstitutionDomain;

  bool get _isSignedIn {
    final override = widget.isSignedInOverride;
    if (override != null) return override;
    if (_account?.user != null) return true;
    return HiqeoBackendServices.isSignedIn;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_historyRequested) {
      _historyRequested = true;
      unawaited(PlusScope.maybeOf(context)?.refreshSubscriptionHistory());
    }
  }

  Future<bool> _ensureSignedInBeforePurchase() async {
    if (_isSignedIn) return true;
    final goLogin = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final prism = HiqeoPrismTheme.of(dialogCtx);
        return AlertDialog(
          key: const ValueKey<String>('paywall-login-guard-dialog'),
          backgroundColor: prism.cardSurface,
          title: const Text('Masuk akun dulu'),
          content: const Text(
            'Silakan masuk dengan Google atau Apple terlebih dahulu supaya langganan Hiqeo Plus terhubung aman ke akunmu.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Nanti saja'),
            ),
            FilledButton(
              key: const ValueKey<String>('paywall-login-confirm'),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Masuk sekarang'),
            ),
          ],
        );
      },
    );
    if (goLogin != true || !mounted) return false;

    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push('/akun?returnTo=%2Fplus');
    } else {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => AccountPage(
            controller: widget.accountController,
            returnToRoute: '/plus',
          ),
        ),
      );
    }
    if (!mounted) return false;
    setState(() {});
    unawaited(PlusScope.maybeOf(context)?.refreshSubscriptionHistory());
    return false;
  }

  PlusPlan? _selectedPlan(List<PlusPlan> plans) {
    if (plans.isEmpty) return null;
    final id = _selectedPlanId;
    if (id != null) {
      for (final plan in plans) {
        if (plan.id == id) return plan;
      }
    }
    return plans.first;
  }

  Future<void> _purchase(PlusController controller, PlusPlan plan) async {
    final signedIn = await _ensureSignedInBeforePurchase();
    if (!signedIn || !mounted) return;
    final result = await controller.purchase(plan.id);
    if (!mounted) return;
    _showMessage(
      result.success
          ? 'Plus aktif. Terima kasih.'
          : result.message ?? 'Pembelian gagal.',
    );
  }

  Future<void> _restore(PlusController controller) async {
    final signedIn = await _ensureSignedInBeforePurchase();
    if (!signedIn || !mounted) return;
    final result = await controller.restore();
    if (!mounted) return;
    _showMessage(
      result.success
          ? 'Pembelian dipulihkan.'
          : result.message ?? 'Tidak ada pembelian.',
    );
  }

  Future<void> _openStoreSubscriptions() async {
    await launchPlusStoreSubscriptions(
      context,
      onOpenExternalUrl: widget.onOpenExternalUrl,
    );
  }

  Future<void> _openStudentVerification() async {
    final signedIn = await _ensureSignedInBeforePurchase();
    if (!signedIn || !mounted) return;
    final verified = await openStudentVerification(
      context,
      accountController: widget.accountController,
    );
    if (!mounted) return;
    if (verified == true) {
      setState(() => _studentVerifiedLocally = true);
      unawaited(_account?.refresh());
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showLegal(String title, String body) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (sheetContext) {
        final safeBottom = MediaQuery.paddingOf(sheetContext).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            HiqeoSpacing.md,
            0,
            HiqeoSpacing.md,
            HiqeoSpacing.md + safeBottom,
          ),
          child: GlassSurface(
            tier: GlassTier.panel,
            borderRadius: 28,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(title, style: theme.textTheme.headlineSmall),
                const SizedBox(height: HiqeoSpacing.sm),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: HiqeoSpacing.md),
                HiqeoButton(
                  label: 'Tutup',
                  variant: HiqeoButtonVariant.secondary,
                  onPressed: () => Navigator.of(sheetContext).maybePop(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final plus = PlusScope.maybeOf(context);
    final allPlans = plus != null ? plus.plans : buildDefaultPlusPlans();
    final hasPlus = plus?.hasPlus ?? false;
    final hasFullSocial = plus?.hasFullSocialAccess ?? false;
    final showSocialUpgrade =
        widget.requireFullSocialPlan && hasPlus && !hasFullSocial;
    final plans = showSocialUpgrade
        ? allPlans
            .where((p) => PlusAccess.isFullSocialPlan(p.id))
            .toList(growable: false)
        : allPlans;
    final selected = _selectedPlan(plans);
    final access = plus?.access;
    final isGrace = access?.isGrace ?? false;
    final isExpired = access?.isExpired ?? false;
    final showGraceOrExpiredCard = (isGrace || isExpired) && !showSocialUpgrade;
    final active = hasPlus && !showSocialUpgrade && !isGrace;
    final busy = plus?.isWorking ?? false;
    final canBuy = !active && !busy && selected != null;
    final requiresStudentVerification =
        !active && selected != null && _isStudentPlanId(selected.id);
    final needsStudentVerifyFirst =
        requiresStudentVerification && !_isStudentVerified;
    final noticeText = widget.notice?.trim();
    final graceDays =
        plus?.config?.effectiveGraceDays ?? PlusRemoteConfig.fallbackGraceDays;
    final showHistory = !active &&
        (plus?.hasEverSubscribed ?? false) &&
        (plus?.subscriptionHistory.isNotEmpty ?? false);

    return PlusScrollPage(
      topBar: PlusTopBar(
        close: false,
        lockup: false,
        title: 'Hiqeo Plus',
        onBack: () => popPlusRoute(context),
      ),
      bottomBar: HiqeoButton(
        key: const ValueKey<String>('paywall-cta'),
        label: active
            ? 'Kelola Langganan'
            : (plans.isEmpty
                ? 'Paket belum tersedia'
                : (busy
                    ? 'Memproses...'
                    : (needsStudentVerifyFirst
                        ? 'Verifikasi Pelajar'
                        : 'Langganan Sekarang'))),
        onPressed: active
            ? () => unawaited(_openStoreSubscriptions())
            : (canBuy
                ? () {
                    if (needsStudentVerifyFirst) {
                      unawaited(_openStudentVerification());
                    } else if (plus != null) {
                      _purchase(plus, selected);
                    } else {
                      _showMessage('Pembayaran belum tersedia');
                    }
                  }
                : null),
      ),
      children: <Widget>[
        if (noticeText != null && noticeText.isNotEmpty) ...<Widget>[
          PlusNotice(
            key: const ValueKey<String>('paywall-custom-notice'),
            icon: HiqeoIcons.lock,
            text: noticeText,
          ),
          const SizedBox(height: HiqeoSpacing.lg),
        ],
        if (showGraceOrExpiredCard && access != null) ...<Widget>[
          PlusGraceWarningCard(
            access: access,
            graceDays: graceDays,
            onSubscribeAgain: () {
              if (plus != null && selected != null) {
                unawaited(_purchase(plus, selected));
              }
            },
          ),
          const SizedBox(height: HiqeoSpacing.lg),
        ],
        if (active && access != null) ...<Widget>[
          _SubscribedHeroCard(
            access: access,
            plan: plus?.currentPlan,
          ),
          const SizedBox(height: HiqeoSpacing.lg),
          _PlanBenefitsCard(
            heading:
                'KEUNTUNGAN PAKET ${_shortPlanLabelById(access.planId).toUpperCase()}',
            benefits: _benefitsForPlan(access.planId, plus),
          ),
          const SizedBox(height: HiqeoSpacing.lg),
          PlusNotice(
            icon: HiqeoIcons.lock,
            text:
                'Status Plus tetap aktif tanpa sinyal sampai masa berlakumu berakhir.',
          ),
        ] else ...<Widget>[
          if (plans.isEmpty)
            _PlansUnavailable(
              failed: plus?.configFetchFailed ?? false,
              onRetry:
                  plus == null ? null : () => plus.refreshRemote(force: true),
            )
          else ...<Widget>[
            _PlanTabBar(
              key: const ValueKey<String>('paywall-plans'),
              plans: plans,
              selected: selected!,
              onChanged: (plan) => setState(() => _selectedPlanId = plan.id),
            ),
            const SizedBox(height: HiqeoSpacing.lg),
            _FreePlanPriceCard(plan: selected),
            if (requiresStudentVerification) ...<Widget>[
              const SizedBox(height: HiqeoSpacing.md),
              _StudentVerificationBanner(
                verified: _isStudentVerified,
                domain: _studentDomain,
                onVerifyTap: () => unawaited(_openStudentVerification()),
              ),
            ],
            const SizedBox(height: HiqeoSpacing.lg),
            _PlanBenefitsCard(
              heading:
                  'KEUNTUNGAN PAKET ${_shortTabLabel(selected).toUpperCase()}',
              benefits: _benefitsForPlan(selected.id, plus),
            ),
            const SizedBox(height: HiqeoSpacing.md),
            PlusNotice(
              key: const ValueKey<String>('paywall-free-comparison-note'),
              icon: HiqeoIcons.map,
              text:
                  'Paket Gratis: maksimal 1 peta offline tersimpan & 3x impor riwayat Strava. Hiqeo Plus membuka keduanya tanpa batas.',
            ),
          ],
          const SizedBox(height: HiqeoSpacing.lg),
          _LegalLinks(
            enabled: !busy,
            onRestore: plus != null
                ? () => _restore(plus)
                : () => _showMessage('Pembayaran belum tersedia'),
            onTerms: () => _showLegal(
              'Syarat layanan',
              'Penggunaan layanan dan pembelian Hiqeo Plus mengikuti ketentuan '
                  'aplikasi serta kebijakan toko aplikasi.',
            ),
            onPrivacy: () => _showLegal(
              'Kebijakan privasi',
              'Data pendakian tersimpan di HP ini. Pelanggan Hiqeo Plus dapat '
                  'mengaktifkan cadangan cloud otomatis terenkripsi sesi agar '
                  'riwayat tetap aman saat berganti perangkat.',
            ),
          ),
          if (showHistory) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.md),
            PlusSubscriptionHistoryCard(entries: plus!.subscriptionHistory),
          ],
          const SizedBox(height: HiqeoSpacing.md),
          PlusNotice(
            icon: HiqeoIcons.lock,
            text:
                'Status Plus tetap aktif tanpa sinyal sampai masa berlakumu berakhir.',
          ),
        ],
      ],
    );
  }
}

class _PlanTabBar extends StatelessWidget {
  const _PlanTabBar({
    super.key,
    required this.plans,
    required this.selected,
    required this.onChanged,
  });

  final List<PlusPlan> plans;
  final PlusPlan selected;
  final ValueChanged<PlusPlan> onChanged;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: prism.cardSurface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: prism.cardBorderSubtle),
      ),
      child: Row(
        children: <Widget>[
          for (final plan in plans)
            Expanded(
              child: Semantics(
                button: true,
                selected: plan.id == selected.id,
                label: '${plan.title}, ${plan.priceLabel} ${plan.periodLabel}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(plan),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: plan.id == selected.id
                          ? prism.ctaBackground
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _shortTabLabel(plan),
                          maxLines: 1,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: plan.id == selected.id
                                ? prism.ctaForeground
                                : prism.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FreePlanPriceCard extends StatelessWidget {
  const _FreePlanPriceCard({required this.plan});

  final PlusPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgMuted = HiqeoGradientCard.secondaryForegroundFor(context);
    final chipFill = HiqeoGradientCard.chipFillFor(context);
    final chipBorder = HiqeoGradientCard.chipBorderFor(context);
    final shortLabel = _shortTabLabel(plan).toUpperCase();
    final durationChip = _durationBadge(plan);
    final parts = _splitPrice(plan.priceLabel);
    final subtitle = plan.hasQuota
        ? 'Sisa ${plan.quotaRemaining} dari ${plan.quotaTotal}'
        : (plan.note ?? _defaultTagline(plan.id));

    return HiqeoAnimatedGradientCard(
      palette: _paletteForPlanId(plan.id),
      borderRadius: 26,
      glowIntensity: 1.05,
      padding: const EdgeInsets.all(22),
      semanticLabel: '${plan.title}, ${plan.priceLabel}, $durationChip',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'HIQEO PLUS · $shortLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: fgMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: chipFill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: chipBorder),
                ),
                child: Text(
                  durationChip,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                if (parts.prefix.isNotEmpty) ...<Widget>[
                  Text(
                    parts.prefix,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fgMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                DotMatrixText(
                  parts.digits,
                  dotSize: 3.3,
                  dotGap: 1.15,
                  letterSpacing: 3.0,
                  color: fg,
                  semanticLabel: plan.priceLabel,
                ),
                if (parts.suffix.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 6),
                  Text(
                    parts.suffix,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fgMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: fgMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _SubscribedHeroCard extends StatelessWidget {
  const _SubscribedHeroCard({
    required this.access,
    required this.plan,
  });

  final PlusAccess access;
  final PlusPlan? plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgMuted = HiqeoGradientCard.secondaryForegroundFor(context);
    final chipFill = HiqeoGradientCard.chipFillFor(context);
    final chipBorder = HiqeoGradientCard.chipBorderFor(context);
    final planId = access.planId;
    final planTitle = _canonicalActivePlanTitle(planId);
    final shortLabel = _shortPlanLabelById(planId).toUpperCase();
    final validityText = access.lifetime
        ? 'Berlaku seumur hidup'
        : (access.expiresAtUtc != null
            ? 'Berlaku sampai ${formatDate(access.expiresAtUtc!)}'
            : 'Status langganan aktif');

    return HiqeoAnimatedGradientCard(
      palette: _paletteForPlanId(planId),
      borderRadius: 26,
      glowIntensity: 1.05,
      padding: const EdgeInsets.all(22),
      semanticLabel: '$planTitle, Aktif, $validityText',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'HIQEO PLUS · $shortLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: fgMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: chipFill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: chipBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(LucideIcons.check, size: 13, color: fg),
                    const SizedBox(width: 4),
                    Text(
                      'Aktif',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            planTitle,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            validityText,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: fgMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanBenefit {
  const _PlanBenefit({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;
}

class _PlanBenefitsCard extends StatelessWidget {
  const _PlanBenefitsCard({
    required this.heading,
    required this.benefits,
  });

  final String heading;
  final List<_PlanBenefit> benefits;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final tileFill =
        prism.isDark ? const Color(0x14FFFFFF) : const Color(0x080F172A);
    return HiqeoTelemetrySurface(
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            heading,
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
              color: prism.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < benefits.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: tileFill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: prism.cardBorderSubtle),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      LucideIcons.check,
                      size: 16,
                      color: prism.emerald,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          benefits[i].title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: prism.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          benefits[i].subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: prism.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlansUnavailable extends StatelessWidget {
  const _PlansUnavailable({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return PlusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            failed ? 'Paket belum dapat dimuat' : 'Paket sedang dimuat',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: HiqeoSpacing.xs),
          Text(
            'Daftar paket sedang diperbarui. Sambungkan ke internet lalu coba '
            'muat ulang.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.md),
            HiqeoButton(
              label: 'Coba lagi',
              variant: HiqeoButtonVariant.secondary,
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

class _LegalLinks extends StatelessWidget {
  const _LegalLinks({
    required this.enabled,
    required this.onRestore,
    required this.onTerms,
    required this.onPrivacy,
  });

  final bool enabled;
  final VoidCallback? onRestore;
  final VoidCallback onTerms;
  final VoidCallback onPrivacy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = HiqeoColors.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: colors.textSecondary,
      decoration: TextDecoration.underline,
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: HiqeoSpacing.md,
      runSpacing: HiqeoSpacing.xs,
      children: <Widget>[
        TextButton(
          key: const ValueKey<String>('paywall-restore'),
          onPressed: enabled ? onRestore : null,
          child: Text('Pulihkan pembelian', style: style),
        ),
        TextButton(
          onPressed: onTerms,
          child: Text('Syarat', style: style),
        ),
        TextButton(
          onPressed: onPrivacy,
          child: Text('Privasi', style: style),
        ),
      ],
    );
  }
}

String _shortPlanLabelById(String? planId) {
  final id = (planId ?? '').trim().toLowerCase();
  if (id == 'trip_pass_3d' || id == 'starter') return 'Starter';
  if (id == 'student_annual' ||
      id == 'mahasiswa' ||
      id == 'student' ||
      id == 'pelajar') {
    return 'Pelajar';
  }
  if (id == 'annual' || id == 'tahunan' || id == 'yearly') return 'Tahunan';
  if (id == 'founding' || id == 'lifetime' || id == 'ultima') {
    return 'Founding';
  }
  return 'Tahunan';
}

String _shortTabLabel(PlusPlan plan) {
  final id = plan.id.trim().toLowerCase();
  if (id == 'trip_pass_3d' ||
      id == 'starter' ||
      id == 'student_annual' ||
      id == 'mahasiswa' ||
      id == 'student' ||
      id == 'pelajar' ||
      id == 'annual' ||
      id == 'tahunan' ||
      id == 'yearly' ||
      id == 'founding' ||
      id == 'lifetime' ||
      id == 'ultima') {
    return _shortPlanLabelById(plan.id);
  }
  return plan.title;
}

String _canonicalActivePlanTitle(String? planId) {
  final id = (planId ?? '').trim().toLowerCase();
  if (id == 'trip_pass_3d' || id == 'starter') return 'Hiqeo Plus Starter';
  if (id == 'student_annual' ||
      id == 'mahasiswa' ||
      id == 'student' ||
      id == 'pelajar') {
    return 'Hiqeo Plus Pelajar';
  }
  if (id == 'founding' || id == 'lifetime' || id == 'ultima') {
    return 'Founding Member';
  }
  return 'Hiqeo Plus Tahunan';
}

String _durationBadge(PlusPlan plan) {
  if (plan.isLifetime) return 'Seumur Hidup';
  final days = plan.durationDays;
  if (days != null) {
    if (days >= 360) return '1 Tahun';
    if (days == 3) return '3 Hari';
    return '$days Hari';
  }
  final clean = plan.periodLabel.replaceFirst(RegExp(r'^/\s*'), '').trim();
  return clean.isEmpty ? 'Aktif' : clean;
}

String _defaultTagline(String planId) {
  final id = planId.trim().toLowerCase();
  if (id == 'trip_pass_3d' || id == 'starter') {
    return 'Pas untuk satu perjalanan akhir pekan';
  }
  if (id == 'student_annual' ||
      id == 'mahasiswa' ||
      id == 'student' ||
      id == 'pelajar') {
    return 'Akses penuh dengan tarif khusus pelajar';
  }
  return 'Akses penuh seluruh fitur Hiqeo Plus';
}

HiqeoMeshPaletteId _paletteForPlanId(String? planId) {
  final id = (planId ?? '').trim().toLowerCase();
  if (id == 'trip_pass_3d' || id == 'starter') {
    return HiqeoMeshPaletteId.plusStarterAmber;
  }
  if (id == 'student_annual' ||
      id == 'mahasiswa' ||
      id == 'student' ||
      id == 'pelajar') {
    return HiqeoMeshPaletteId.plusStudentTeal;
  }
  if (id == 'founding' || id == 'lifetime' || id == 'ultima') {
    return HiqeoMeshPaletteId.plusUltimaChampagne;
  }
  return HiqeoMeshPaletteId.plusAnnualViolet;
}

({String prefix, String digits, String suffix}) _splitPrice(String raw) {
  final match =
      RegExp(r'^([^0-9]*)([0-9][0-9.,:-]*)(.*)$').firstMatch(raw.trim());
  if (match == null) return (prefix: '', digits: raw.trim(), suffix: '');
  final prefix = (match.group(1) ?? '').trim();
  final digits = (match.group(2) ?? '').trim();
  final suffix = (match.group(3) ?? '').trim();
  if (digits.isEmpty) return (prefix: '', digits: raw.trim(), suffix: '');
  return (prefix: prefix, digits: digits, suffix: suffix);
}

List<_PlanBenefit> _benefitsForPlan(String? planId, PlusController? plus) {
  final normalized = (planId ?? '').trim().toLowerCase();
  final isStarter = normalized == 'trip_pass_3d' || normalized == 'starter';
  if (isStarter) {
    return const <_PlanBenefit>[
      _PlanBenefit(
        title: 'Durasi Hiqeo Plus 3 Hari',
        subtitle: 'Akses langsung aktif selama 72 jam penuh',
      ),
      _PlanBenefit(
        title: 'Cuaca Rute Per Pos & Puncak',
        subtitle: 'Prakiraan suhu, peluang hujan & peringatan angin per pos',
      ),
      _PlanBenefit(
        title: 'Estimasi & Itinerary',
        subtitle: 'Kalkulasi waktu tempuh, air minum & kalori per pos',
      ),
      _PlanBenefit(
        title: 'Peta Offline & Impor Strava Tanpa Batas',
        subtitle:
            'Unduh banyak peta gunung dan impor riwayat Strava tanpa kuota (Gratis: 1 peta & 3x impor)',
      ),
    ];
  }

  final isLifetime = PlusAccess.isLifetimePlanId(planId);
  final showBadgesOnly = (plus?.peakBadgesEnabled ?? false) &&
      !(plus?.leaderboardEnabled ?? true);
  return <_PlanBenefit>[
    _PlanBenefit(
      title: isLifetime
          ? 'Durasi Hiqeo Plus Seumur Hidup'
          : 'Durasi Hiqeo Plus 1 Tahun',
      subtitle: isLifetime
          ? 'Aktif selamanya tanpa batas pendakian'
          : 'Aktif penuh selama 12 bulan tanpa batas pendakian',
    ),
    const _PlanBenefit(
      title: 'Peta Offline & Impor Strava Tanpa Batas',
      subtitle:
          'Simpan peta gunung sebanyaknya dan impor Strava bebas kuota (Gratis: 1 peta & 3x impor)',
    ),
    const _PlanBenefit(
      title: 'Semua Fitur di Paket Starter',
      subtitle: 'Cuaca rute per pos & estimasi itinerary lengkap',
    ),
    const _PlanBenefit(
      title: 'Analitik Lanjutan',
      subtitle: 'Pantau VAM, ACWR, beban turun & fatigue drift GAP',
    ),
    const _PlanBenefit(
      title: 'Rekap Tahunan',
      subtitle: 'Ringkasan pencapaian tahunan siap dibagikan',
    ),
    const _PlanBenefit(
      title: 'Membangun & Berinteraksi di Komunitas',
      subtitle: 'Buat komunitas pendaki dan berbagi info jalur',
    ),
    if (showBadgesOnly)
      const _PlanBenefit(
        title: 'Lencana Puncak',
        subtitle: 'Kumpulkan lencana untuk setiap puncak gunung yang tercapai',
      )
    else
      const _PlanBenefit(
        title: 'Masuk ke Papan Leaderboard',
        subtitle: 'Catat puncakmu dan tampil di peringkat global',
      ),
  ];
}

bool _isStudentPlanId(String? planId) {
  final id = (planId ?? '').trim().toLowerCase();
  return id == 'student_annual' ||
      id == 'mahasiswa' ||
      id == 'student' ||
      id == 'pelajar' ||
      id == 'plus_student';
}

class _StudentVerificationBanner extends StatelessWidget {
  const _StudentVerificationBanner({
    required this.verified,
    required this.onVerifyTap,
    this.domain,
  });

  final bool verified;
  final String? domain;
  final VoidCallback onVerifyTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    return PlusCard(
      padding: const EdgeInsets.all(HiqeoSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Icon(
            verified ? LucideIcons.badgeCheck : LucideIcons.graduationCap,
            size: 20,
            color: verified ? prism.emerald : prism.accentTeal,
          ),
          const SizedBox(width: HiqeoSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  verified
                      ? 'Status pelajar terverifikasi'
                      : 'Khusus pelajar & mahasiswa',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: prism.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  verified
                      ? (domain != null && domain!.isNotEmpty
                          ? 'Terhubung dengan $domain'
                          : 'Tarif pelajar aktif untuk akunmu')
                      : 'Verifikasi email kampus/sekolah (1 menit) atau upload KTM.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: prism.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (!verified) ...<Widget>[
            const SizedBox(width: HiqeoSpacing.sm),
            TextButton(
              key: const ValueKey<String>('paywall-student-verify-btn'),
              onPressed: onVerifyTap,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
              ),
              child: const Text('Verifikasi'),
            ),
          ],
        ],
      ),
    );
  }
}
