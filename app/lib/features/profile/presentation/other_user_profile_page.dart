import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/hiqeo_user_avatar.dart';
import '../../../design/app_theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/account_badges.dart';
import '../../../design/widgets/fullscreen_avatar_viewer_page.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/hiqeo_state_view.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/supabase/supabase_services.dart';
import '../../auth/domain/username_policy.dart';
import '../../social/data/friends_service.dart';
import '../../social/data/moderation_service.dart';
import '../../tracking/presentation/tracking_view_data.dart';

/// Halaman Profil Pendaki (dibuka melalui `rootNavigator: true` tanpa dock bawah).
///
/// Menampilkan lencana Hiqeo Plus, statistik pendakian dengan tinggi kartu seragam,
/// riwayat aktivitas publik terbaru sesuai privasi pengguna (`everyone` / `friends` / `none`),
/// serta tombol "Laporkan akun" (disembunyikan saat membuka profil sendiri).
class OtherUserProfilePage extends StatefulWidget {
  const OtherUserProfilePage({
    super.key,
    required this.userId,
    this.initialName,
    this.initialUsername,
    this.initialAvatarUrl,
  });

  final String userId;
  final String? initialName;
  final String? initialUsername;
  final String? initialAvatarUrl;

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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await FriendsService.instance.fetchUserProfile(widget.userId);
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
        _error = 'Belum bisa memuat profil pendaki. Periksa sinyal lalu coba lagi.';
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
    final avatarUrl = profile?.avatarUrl ??
        widget.initialAvatarUrl ??
        cached?.avatarUrl;
    final isOfficial = (profile?.isOfficial == true) ||
        (cached?.isOfficial == true) ||
        UsernamePolicy.isOfficialUsername(username);
    final isUltima = profile?.isUltima ?? false;
    final hasAvatar = (avatarUrl != null && avatarUrl.trim().isNotEmpty);
    final heroTag = profileAvatarHeroTag('other_${widget.userId}');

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

    return Theme(
      data: hiqeoDarkTheme,
      child: Builder(
        builder: (darkContext) {
          final colors = HiqeoColors.of(darkContext);
          final prism = HiqeoPrismTheme.obsidian;
          return Scaffold(
            backgroundColor: prism.canvasColor,
            extendBodyBehindAppBar: true,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: const HiqeoBackButton(inAppBar: true),
              leadingWidth: HiqeoBackButton.appBarWidth,
              title: const Text('Profil pendaki'),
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
                                  24 +
                                      MediaQuery.paddingOf(darkContext).bottom,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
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
                                                    darkContext,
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
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        Flexible(
                                          child: Text(
                                            displayName,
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
                                        if (isUltima) ...<Widget>[
                                          const SizedBox(width: 8),
                                          const UltimaBadge(
                                            key: ValueKey(
                                              'other-user-ultima-badge',
                                            ),
                                          ),
                                        ] else if (profile?.showPlusBadge ==
                                            true) ...<Widget>[
                                          const SizedBox(width: 8),
                                          Container(
                                            key: const ValueKey(
                                              'other-user-plus-badge',
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.primary,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                HiqeoRadius.pill,
                                              ),
                                            ),
                                            child: Text(
                                              'Hiqeo Plus',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: colors.onPrimary,
                                              ),
                                            ),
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
                                    const SizedBox(height: 24),
                                    if (!canViewStats)
                                      _PrivateProfileNoticeCard(
                                        statsVisibility:
                                            profile.statsVisibility,
                                        colors: colors,
                                      )
                                    else ...<Widget>[
                                      IntrinsicHeight(
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: <Widget>[
                                            Expanded(
                                              child: _StatTile(
                                                label: 'Gunung didaki',
                                                digits:
                                                    '${profile?.mountainsClimbed ?? 0}',
                                                unit: '',
                                                colors: colors,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: _StatTile(
                                                label: 'Total jarak',
                                                digits:
                                                    ((profile?.totalDistanceM ??
                                                                0) /
                                                            1000)
                                                        .toStringAsFixed(1),
                                                unit: 'km',
                                                colors: colors,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: _StatTile(
                                                label: 'Total waktu',
                                                digits: durationFormatted.$1,
                                                unit: durationFormatted.$2,
                                                colors: colors,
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
                                            backgroundColor:
                                                HiqeoPrismTheme.obsidian.cardSurface,
                                            borderColor: Colors.white
                                                .withValues(alpha: 0.12),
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
                                            ),
                                            const SizedBox(height: 8),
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
        },
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.digits,
    required this.unit,
    required this.colors,
  });

  final String label;
  final String digits;
  final String unit;
  final HiqeoColors colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: unit.isEmpty ? '$digits $label' : '$digits $unit $label',
      excludeSemantics: true,
      child: HiqeoTelemetrySurface(
        borderRadius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        backgroundColor: HiqeoPrismTheme.obsidian.cardSurface,
        borderColor: Colors.white.withValues(alpha: 0.14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            SizedBox(
              height: 24,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: DotMatrixText(
                  digits,
                  dotSize: 2.0,
                  dotGap: 0.75,
                  letterSpacing: 1.5,
                  color: Colors.white,
                  inactiveDotColor: Colors.white.withValues(alpha: 0.14),
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 14,
              child: unit.isNotEmpty
                  ? Text(
                      unit,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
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
  });

  final String statsVisibility;
  final HiqeoColors colors;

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
      backgroundColor: HiqeoPrismTheme.obsidian.cardSurface,
      borderColor: Colors.white.withValues(alpha: 0.14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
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
  });

  final ClimberActivityItem item;
  final HiqeoColors colors;

  @override
  Widget build(BuildContext context) {
    final isJogging = item.isJogging;
    final accent = isJogging ? const Color(0xFF10B981) : colors.primary;
    final distKm =
        '${(item.distanceM / 1000).clamp(0.0, 9999.0).toStringAsFixed(1).replaceAll('.', ',')} km';
    final thirdMetric = isJogging
        ? (item.avgPaceSecPerKm != null
            ? '${formatPaceValue(item.avgPaceSecPerKm!)} /km'
            : null)
        : (item.maxElevationM != null && item.maxElevationM! > 0
            ? '${formatElevationValue(item.maxElevationM!)} mdpl'
            : null);
    final durationLabel = _formatActivityDuration(item.movingSeconds);
    final dateLabel = _formatIndonesianShortDate(item.startedAt);

    final metrics = <String>[
      dateLabel,
      distKm,
      if (thirdMetric != null) thirdMetric,
      durationLabel,
    ].join(' · ');

    return HiqeoTelemetrySurface(
      borderRadius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      backgroundColor: HiqeoPrismTheme.obsidian.cardSurface,
      borderColor: Colors.white.withValues(alpha: 0.12),
      child: Row(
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
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isJogging ? 'Jogging' : 'Pendakian',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  metrics,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
