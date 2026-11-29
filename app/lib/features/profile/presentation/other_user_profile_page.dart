import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/hiqeo_user_avatar.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/account_badges.dart';
import '../../../design/widgets/fullscreen_avatar_viewer_page.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/hiqeo_state_view.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/supabase/supabase_services.dart';
import '../../auth/domain/username_policy.dart';
import '../../history/presentation/history_fullscreen_map_page.dart';
import '../../history/presentation/widgets/history_route_tile_preview.dart';
import '../../social/data/friends_service.dart';
import '../../social/data/moderation_service.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../tracking/presentation/tracking_view_data.dart';

/// Halaman Profil Pendaki (dibuka melalui `rootNavigator: true` tanpa dock bawah).
///
/// Menampilkan lencana tier Hiqeo Plus pada baris terpisah, kartu statistik
/// dot-matrix bergradien kontras adaptif tema (Alpine Frost / Obsidian), serta
/// riwayat aktivitas publik dengan pratinjau rute 2D ringan dan metrik lengkap
/// sesuai visibilitas privasi pengguna (`everyone` / `friends` / `none`).
class OtherUserProfilePage extends StatefulWidget {
  const OtherUserProfilePage({
    super.key,
    required this.userId,
    this.initialName,
    this.initialUsername,
    this.initialAvatarUrl,
    this.profileLoader,
  });

  final String userId;
  final String? initialName;
  final String? initialUsername;
  final String? initialAvatarUrl;

  @visibleForTesting
  final Future<OtherUserProfileData?> Function(String userId)? profileLoader;

  @override
  State<OtherUserProfilePage> createState() => _OtherUserProfilePageState();
}

class _OtherUserProfilePageState extends State<OtherUserProfilePage> {
  OtherUserProfileData? _profile;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant OtherUserProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId ||
        oldWidget.profileLoader != widget.profileLoader) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = widget.profileLoader != null
          ? await widget.profileLoader!(widget.userId)
          : await FriendsService.instance.fetchUserProfile(widget.userId);
      if (!mounted) return;
      setState(() {
        _profile = data;
        _loading = false;
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('OtherUserProfilePage load failed: $e');
      }
      if (!mounted) return;
      setState(() {
        _error =
            'Belum bisa memuat profil pendaki. Periksa sinyal lalu coba lagi.';
        _loading = false;
      });
    }
  }

  Future<void> _reportAccount() async {
    var reason = ModerationService.defaultReasons.first;
    final detailsCtrl = TextEditingController();
    var submitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Laporkan akun'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Pilih alasan pelaporan akun ini untuk ditinjau tim moderasi.',
                  style: TextStyle(fontSize: 13.5),
                ),
                const SizedBox(height: 10),
                for (final r in ModerationService.defaultReasons)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: submitting
                        ? null
                        : () => setDialogState(() => reason = r),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            reason == r
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 20,
                            color: reason == r
                                ? HiqeoColors.of(ctx).primary
                                : HiqeoColors.of(ctx).textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              r,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: detailsCtrl,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Detail tambahan (opsional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      setDialogState(() => submitting = true);
                      try {
                        await ModerationService.instance.submitReport(
                          targetType: ModerationTargetType.userAccount,
                          targetId: widget.userId,
                          reportedUserId: widget.userId,
                          reason: reason,
                          details: detailsCtrl.text,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Laporan akun berhasil dikirim.'),
                            ),
                          );
                        }
                      } catch (e) {
                        if (kDebugMode) {
                          debugPrint('OtherUserProfilePage report failed: $e');
                        }
                        setDialogState(() => submitting = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Laporan belum terkirim. Periksa koneksi lalu coba lagi.',
                              ),
                            ),
                          );
                        }
                      }
                    },
              child: Text(submitting ? 'Mengirim…' : 'Kirim laporan'),
            ),
          ],
        ),
      ),
    );
    detailsCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final cached = PublicProfileCacheService.instance.getCached(widget.userId);
    final displayName = profile?.label ??
        (widget.initialName?.trim().isNotEmpty == true
            ? widget.initialName!.trim()
            : null) ??
        cached?.displayName ??
        'Pendaki';
    final username = (profile?.username.trim().isNotEmpty == true
            ? profile!.username
            : null) ??
        (widget.initialUsername?.trim().isNotEmpty == true
            ? widget.initialUsername!.trim()
            : null) ??
        cached?.username ??
        '';
    final avatarUrl =
        profile?.avatarUrl ?? widget.initialAvatarUrl ?? cached?.avatarUrl;
    final isOfficial = (profile?.isOfficial == true) ||
        (cached?.isOfficial == true) ||
        UsernamePolicy.isOfficialUsername(username);
    final hasAvatar = (avatarUrl != null && avatarUrl.trim().isNotEmpty);
    final heroTag = profileAvatarHeroTag('other_${widget.userId}');

    final resolvedTier = _resolveDisplayTier(profile);

    final currentUid = SupabaseServices.clientOrNull?.auth.currentUser?.id;
    final isOwnProfile = (profile?.isOwner == true) ||
        (currentUid != null && currentUid == widget.userId);
    final canViewStats = profile == null ? true : profile.canViewStats;

    var movingSeconds = profile?.totalMovingSeconds ?? 0;
    if (movingSeconds <= 0 &&
        profile != null &&
        profile.recentHistory.isNotEmpty) {
      movingSeconds = profile.recentHistory.fold<int>(
        0,
        (sum, item) => sum + (item.movingSeconds > 0 ? item.movingSeconds : 0),
      );
      if (movingSeconds <= 0) movingSeconds = 60;
    }
    final durationFormatted = _formatDurationDisplay(movingSeconds);

    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final mountainsPreset = prism.isDark
        ? HiqeoGradientPreset.icefjordBright
        : HiqeoGradientPreset.abyssalFjordDark;
    final distancePreset = prism.isDark
        ? HiqeoGradientPreset.sunlitApricotSand
        : HiqeoGradientPreset.roastedBronzeObsidian;
    final durationPreset = prism.isDark
        ? HiqeoGradientPreset.celadonMistBright
        : HiqeoGradientPreset.midnightSpruceDark;

    return Scaffold(
      backgroundColor: prism.canvasColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: colors.textPrimary,
        leading: const HiqeoBackButton(inAppBar: true),
        leadingWidth: HiqeoBackButton.appBarWidth,
        title: Text(
          'Profil pendaki',
          style: TextStyle(color: colors.textPrimary),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          SafeArea(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : (_error != null &&
                        profile == null &&
                        cached == null &&
                        (widget.initialName == null ||
                            widget.initialName!.isEmpty))
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: HiqeoStateView(
                            icon: LucideIcons.wifiOff,
                            title: 'Profil belum bisa dimuat',
                            message: _error!,
                            isError: true,
                            actionLabel: 'Coba lagi',
                            onAction: () => unawaited(_load()),
                          ),
                        ),
                      )
                    : RepaintBoundary(
                        child: SingleChildScrollView(
                          clipBehavior: Clip.hardEdge,
                          padding: EdgeInsets.fromLTRB(
                            20,
                            20,
                            20,
                            24 + MediaQuery.paddingOf(context).bottom,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Center(
                                child: HiqeoUserAvatar(
                                  key: const ValueKey<String>(
                                    'other-user-avatar-tap',
                                  ),
                                  userId: widget.userId,
                                  avatarUrl: avatarUrl,
                                  displayName: displayName,
                                  size: 92,
                                  borderTierOverride: profile != null
                                      ? resolveAvatarBorderTier(
                                          isPlus: profile.isPlus,
                                          planId: profile.plusPlanId,
                                          isLifetime: profile.isUltima,
                                        )
                                      : null,
                                  backgroundColor: colors.hairline,
                                  textColor: colors.textPrimary,
                                  gapColor: prism.canvasColor,
                                  heroTag: heroTag,
                                  semanticLabel: hasAvatar
                                      ? 'Lihat foto profil $displayName'
                                      : null,
                                  onTap: hasAvatar
                                      ? () => unawaited(
                                            openFullscreenAvatarViewer(
                                              context,
                                              heroTag: heroTag,
                                              displayName: displayName,
                                              avatarUrl: avatarUrl,
                                              cacheKey: widget.userId,
                                              isOfficial: isOfficial,
                                            ),
                                          )
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  if (isOfficial) const SizedBox(width: 26),
                                  Flexible(
                                    child: Text(
                                      displayName,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        color: colors.textPrimary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (isOfficial) ...<Widget>[
                                    const SizedBox(width: 6),
                                    const OfficialVerifiedBadge(
                                      key: ValueKey(
                                        'other-user-official-badge',
                                      ),
                                      size: 20,
                                    ),
                                  ],
                                ],
                              ),
                              if (username.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 4),
                                Text(
                                  '@$username',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                              if (resolvedTier !=
                                  HiqeoAvatarBorderTier.none) ...<Widget>[
                                const SizedBox(height: 9),
                                Center(
                                  child: _ClimberTierBadge(
                                    tier: resolvedTier,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 24),
                              if (!canViewStats)
                                _PrivateProfileNoticeCard(
                                  statsVisibility: profile.statsVisibility,
                                  colors: colors,
                                  prism: prism,
                                )
                              else ...<Widget>[
                                IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      Expanded(
                                        child: _ProfileStatGradientCard(
                                          key: const ValueKey<String>(
                                            'other-user-stat-mountains',
                                          ),
                                          label: 'Gunung didaki',
                                          digits:
                                              '${profile?.mountainsClimbed ?? 0}',
                                          unit: 'puncak',
                                          preset: mountainsPreset,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _ProfileStatGradientCard(
                                          key: const ValueKey<String>(
                                            'other-user-stat-distance',
                                          ),
                                          label: 'Total jarak',
                                          digits:
                                              ((profile?.totalDistanceM ?? 0) /
                                                      1000)
                                                  .toStringAsFixed(1),
                                          unit: 'km',
                                          preset: distancePreset,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _ProfileStatGradientCard(
                                          key: const ValueKey<String>(
                                            'other-user-stat-duration',
                                          ),
                                          label: 'Total waktu',
                                          digits: durationFormatted.$1,
                                          unit: durationFormatted.$2,
                                          preset: durationPreset,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (profile != null) ...<Widget>[
                                  const SizedBox(height: 22),
                                  Text(
                                    'Riwayat Aktivitas',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  if (profile.recentHistory.isEmpty)
                                    HiqeoTelemetrySurface(
                                      key: const ValueKey<String>(
                                        'other-user-history-empty',
                                      ),
                                      borderRadius: 18,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 18,
                                      ),
                                      backgroundColor: prism.cardSurface,
                                      borderColor: prism.cardBorderSubtle,
                                      child: Row(
                                        children: <Widget>[
                                          Icon(
                                            LucideIcons.footprints,
                                            size: 18,
                                            color: colors.textSecondary,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              'Belum ada riwayat aktivitas',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                color: colors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    for (final item
                                        in profile.recentHistory) ...<Widget>[
                                      _ActivityHistoryCard(
                                        item: item,
                                        colors: colors,
                                        prism: prism,
                                      ),
                                      const SizedBox(height: 12),
                                    ],
                                ],
                              ],
                              if (!isOwnProfile) ...<Widget>[
                                const SizedBox(height: 24),
                                HiqeoButton(
                                  key: const ValueKey(
                                    'other-user-report-button',
                                  ),
                                  label: 'Laporkan akun',
                                  variant: HiqeoButtonVariant.secondary,
                                  leading: Icon(
                                    LucideIcons.triangleAlert,
                                    size: 18,
                                    color: colors.warningText,
                                  ),
                                  onPressed: _reportAccount,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

HiqeoAvatarBorderTier _resolveDisplayTier(OtherUserProfileData? profile) {
  if (profile == null) return HiqeoAvatarBorderTier.none;
  final tier = resolveAvatarBorderTier(
    isPlus: profile.isPlus,
    planId: profile.plusPlanId,
    isLifetime: profile.isUltima,
  );
  if (tier != HiqeoAvatarBorderTier.none) return tier;
  if (profile.isUltima) return HiqeoAvatarBorderTier.ultima;
  if (profile.showPlusBadge) return HiqeoAvatarBorderTier.annual;
  return HiqeoAvatarBorderTier.none;
}

class _ClimberTierBadge extends StatelessWidget {
  const _ClimberTierBadge({required this.tier});

  final HiqeoAvatarBorderTier tier;

  @override
  Widget build(BuildContext context) {
    if (tier == HiqeoAvatarBorderTier.ultima) {
      return const UltimaBadge(
        key: ValueKey<String>('other-user-ultima-badge'),
      );
    }

    final colors = HiqeoColors.of(context);
    final (String label, IconData icon) = switch (tier) {
      HiqeoAvatarBorderTier.annual => (
          'Hiqeo Plus · Tahunan',
          LucideIcons.crown,
        ),
      HiqeoAvatarBorderTier.student => (
          'Hiqeo Plus · Pelajar',
          LucideIcons.graduationCap,
        ),
      HiqeoAvatarBorderTier.starter => (
          'Hiqeo Plus · Starter',
          LucideIcons.sparkles,
        ),
      HiqeoAvatarBorderTier.ultima || HiqeoAvatarBorderTier.none => (
          'Hiqeo Plus',
          LucideIcons.sparkles
        ),
    };

    return Container(
      key: const ValueKey<String>('other-user-plus-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(HiqeoRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: colors.onPrimary),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: colors.onPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileStatGradientCard extends StatelessWidget {
  const _ProfileStatGradientCard({
    super.key,
    required this.label,
    required this.digits,
    required this.unit,
    required this.preset,
  });

  final String label;
  final String digits;
  final String unit;
  final HiqeoGradientPreset preset;

  @override
  Widget build(BuildContext context) {
    final fg = HiqeoGradientSpec.of(preset).foregroundColor;
    return Semantics(
      label: unit.isEmpty ? '$digits $label' : '$digits $unit $label',
      excludeSemantics: true,
      child: HiqeoGradientCard(
        preset: preset,
        borderRadius: 22,
        glowIntensity: 0.72,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 15),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            SizedBox(
              height: 30,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: DotMatrixText(
                    digits,
                    dotSize: 2.35,
                    dotGap: 0.85,
                    letterSpacing: 2.0,
                    color: fg,
                    inactiveDotColor: fg.withValues(alpha: 0.16),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 18,
              child: Center(
                child: Text(
                  unit,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: fg.withValues(alpha: 0.86),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 30,
              child: Align(
                alignment: Alignment.topCenter,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: fg.withValues(alpha: 0.82),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivateProfileNoticeCard extends StatelessWidget {
  const _PrivateProfileNoticeCard({
    required this.statsVisibility,
    required this.colors,
    required this.prism,
  });

  final String statsVisibility;
  final HiqeoColors colors;
  final HiqeoPrismTheme prism;

  @override
  Widget build(BuildContext context) {
    final friendsOnly = statsVisibility == 'friends';
    final title = friendsOnly
        ? 'Statistik & riwayat hanya untuk teman'
        : 'Statistik & riwayat disembunyikan oleh pengguna ini';
    final subtitle = friendsOnly
        ? 'Tambahkan sebagai teman untuk melihat aktivitasnya'
        : null;

    return HiqeoTelemetrySurface(
      key: const ValueKey<String>('other-user-privacy-card'),
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      backgroundColor: prism.cardSurface,
      borderColor: prism.cardBorderSubtle,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colors.hairline.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: Icon(
              LucideIcons.lock,
              size: 18,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityHistoryCard extends StatelessWidget {
  const _ActivityHistoryCard({
    required this.item,
    required this.colors,
    required this.prism,
  });

  final ClimberActivityItem item;
  final HiqeoColors colors;
  final HiqeoPrismTheme prism;

  void _openFullscreenMap(BuildContext context) {
    if (item.routePoints.length < 2) return;
    final session = TrackingSession(
      id: item.id,
      startedAtUtc: item.startedAt,
      endedAtUtc: item.endedAt,
      distanceM: item.distanceM,
      movingSeconds: item.movingSeconds,
      elevationGainM: item.elevationGainM,
      status: TrackingSessionStatus.completed,
      mountainName: item.isJogging ? null : item.title,
      trailName: item.isJogging ? null : item.trailName,
      activityType: item.activityType,
      maxElevationM: item.maxElevationM,
      caloriesKcal: item.calories,
      steps: item.steps,
    );
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => HistoryFullscreenMapPage(
          session: session,
          points: item.routePoints,
          maxElevationM: item.maxElevationM,
          avgPaceSecPerKm: item.avgPaceSecPerKm,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isJogging = item.isJogging;
    final accent = isJogging ? const Color(0xFF10B981) : colors.primary;
    final cleanTrail = item.trailName?.trim();
    final showTrailSubtitle = !isJogging &&
        cleanTrail != null &&
        cleanTrail.isNotEmpty &&
        cleanTrail.toLowerCase() != item.title.toLowerCase();
    final dateLabel = _formatIndonesianShortDate(item.startedAt);
    final distValue =
        '${(item.distanceM / 1000).clamp(0.0, 9999.0).toStringAsFixed(1).replaceAll('.', ',')} km';
    final durationValue = _formatActivityDuration(item.movingSeconds);
    final gainValue = item.elevationGainM > 0
        ? '+${_formatIntGrouped(item.elevationGainM.round())} m'
        : '-';
    final maxElevationValue =
        (item.maxElevationM != null && item.maxElevationM! > 0)
            ? '${_formatIntGrouped(item.maxElevationM!.round())} mdpl'
            : '-';
    final paceRaw = item.avgPaceSecPerKm;
    final paceFormatted = paceRaw != null ? formatPaceValue(paceRaw) : '-';
    final paceValue = (paceFormatted != '—' && paceFormatted != '-')
        ? '$paceFormatted /km'
        : '-';
    final caloriesValue = (item.calories != null && item.calories! > 0)
        ? '${_formatIntGrouped(item.calories!.round())} kkal'
        : '-';
    final stepsValue = (item.steps != null && item.steps! > 0)
        ? _formatIntGrouped(item.steps!)
        : '-';
    final hasRoutePreview = item.routePoints.length >= 2;

    return RepaintBoundary(
      child: HiqeoTelemetrySurface(
        key: ValueKey<String>('other-user-history-card-${item.id}'),
        borderRadius: 20,
        padding: const EdgeInsets.all(14),
        backgroundColor: prism.cardSurface,
        borderColor: prism.cardBorderSubtle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isJogging ? LucideIcons.footprints : LucideIcons.mountain,
                    size: 18,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                          height: 1.2,
                        ),
                      ),
                      if (showTrailSubtitle) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          cleanTrail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isJogging ? 'Jogging' : 'Pendakian',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      dateLabel,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (hasRoutePreview) ...<Widget>[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Semantics(
                  button: true,
                  label: 'Buka pratinjau rute ${item.title}',
                  child: GestureDetector(
                    key: ValueKey<String>('other-user-history-map-${item.id}'),
                    onTap: () => _openFullscreenMap(context),
                    child: SizedBox(
                      height: 148,
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          HistoryRouteTilePreview(
                            points: item.routePoints,
                            isJogging: isJogging,
                          ),
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xD90B121F),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    LucideIcons.maximize2,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Lihat peta',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: _ActivityMetricCell(
                    label: 'Jarak',
                    value: distValue,
                    colors: colors,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActivityMetricCell(
                    label: 'Durasi',
                    value: durationValue,
                    colors: colors,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActivityMetricCell(
                    label: isJogging ? 'Pace' : 'Tanjakan',
                    value: isJogging ? paceValue : gainValue,
                    colors: colors,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: _ActivityMetricCell(
                    label: isJogging ? 'Tanjakan' : 'Elevasi Maks',
                    value: isJogging ? gainValue : maxElevationValue,
                    colors: colors,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActivityMetricCell(
                    label: 'Kalori',
                    value: caloriesValue,
                    colors: colors,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActivityMetricCell(
                    label: 'Langkah',
                    value: stepsValue,
                    colors: colors,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityMetricCell extends StatelessWidget {
  const _ActivityMetricCell({
    required this.label,
    required this.value,
    required this.colors,
  });

  final String label;
  final String value;
  final HiqeoColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: colors.hairline.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatIntGrouped(int value) {
  final str = value.toString();
  return str.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
}

(String, String) _formatDurationDisplay(int seconds) {
  if (seconds <= 0) return ('0', 'mnt');
  if (seconds < 3600) {
    final mins = ((seconds + 30) ~/ 60).clamp(1, 59);
    return ('$mins', 'mnt');
  }
  final totalMinutes = seconds ~/ 60;
  final hours = totalMinutes ~/ 60;
  final mins = totalMinutes % 60;
  if (hours >= 100) return ('$hours', 'jam');
  return ('$hours:${mins.toString().padLeft(2, '0')}', 'jam');
}

String _formatActivityDuration(int seconds) {
  if (seconds <= 0) return '0 mnt';
  if (seconds < 3600) {
    final mins = ((seconds + 30) ~/ 60).clamp(1, 59);
    return '$mins mnt';
  }
  final hours = seconds ~/ 3600;
  final mins = (seconds % 3600) ~/ 60;
  return mins > 0 ? '${hours}j ${mins}m' : '${hours}j';
}

String _formatIndonesianShortDate(DateTime utc) {
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  final local = utc.toLocal();
  final idx = (local.month - 1).clamp(0, 11);
  return '${local.day} ${months[idx]} ${local.year}';
}
