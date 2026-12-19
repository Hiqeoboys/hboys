import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/config/hiqeo_api_config.dart';
import '../../../core/ui/prism/prism.dart';
import '../../../design/layout.dart';
import '../../../design/theme_mode_controller.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/account_badges.dart';
import '../../../design/widgets/fullscreen_avatar_viewer_page.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/hiqeo_page_header.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/cache/avatar_disk_cache.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../../infrastructure/power/power_profile_controller.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../achievements/application/achievement_controller.dart';
import '../../achievements/domain/achievement_models.dart';
import '../../achievements/presentation/achievements_page.dart';
import '../../achievements/presentation/widgets/etched_hexagon_badge.dart';
import '../../auth/application/account_controller.dart';
import '../../auth/domain/auth_service.dart';
import '../../auth/presentation/account_page.dart';
import '../../history/presentation/history_page.dart';
import '../../plus/application/plus_navigation.dart';
import '../../plus/application/plus_scope.dart';
import '../../social/presentation/friends_page.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../domain/profile_summary.dart';
import 'settings_page.dart';

/// Profil tamu dan profil setelah masuk.
///
/// Susunan profil masuk (tanpa duplikasi dengan Pengaturan / Fitur Utama Beranda):
/// 1. Identitas (avatar 84 dp, nama, @username)
/// 2. Kartu statistik pendakian
/// 3. Hiqeo Plus -> Akun -> Riwayat -> Daftar teman -> Pengaturan
class ProfilPage extends StatefulWidget {
  const ProfilPage({
    super.key,
    this.accountController,
    this.powerController,
    this.themeController,
    this.trackingRepository,
    @Deprecated('Kontak darurat dipindahkan ke Fitur Utama Beranda')
    this.safetyRepository,
    @Deprecated('Kontak darurat dipindahkan ke Fitur Utama Beranda')
    this.contactPicker,
    this.downloadedMountainCount,
  });

  /// Disuntikkan untuk uji; produksi memakai layanan perangkat.
  final AccountController? accountController;
  final PowerProfileController? powerController;
  final ThemeModeController? themeController;
  final TrackingRepository? trackingRepository;
  final Object? safetyRepository;
  final Object? contactPicker;
  final Future<int> Function()? downloadedMountainCount;

  @override
  State<ProfilPage> createState() => _ProfilPageState();
}

class _ProfilPageState extends State<ProfilPage> {
  AppDatabase? _database;
  TrackingRepository? _tracking;
  StreamSubscription<List<TrackingSession>>? _sessionsSub;

  late final AccountController _account;
  late final bool _ownsAccount;
  late final AchievementController _achievements;

  ProfileSummary? _summary;
  bool _summaryLoading = true;
  bool _summaryFailed = false;

  @override
  void initState() {
    super.initState();
    final shared = widget.accountController == null
        ? HiqeoBackendServices.sharedAccountController
        : null;
    _ownsAccount = widget.accountController == null && shared == null;
    _account = widget.accountController ??
        shared ??
        HiqeoBackendServices.createAccountController();
    _account.initialize();
    _achievements = AchievementController.instance;
    if (widget.trackingRepository == null) {
      unawaited(_achievements.initialize(syncIfOnline: false));
    }
    DriftTrackingRepository.historyRevision.addListener(_loadSummary);
    ActiveAccountScope.activeUserId.addListener(_onAccountChanged);
    _refreshOwnProfileBadgeIfSignedIn();
    unawaited(_openLocal());
  }

  void _refreshOwnProfileBadgeIfSignedIn() {
    final uid = _account.user?.id;
    if (uid != null && uid.isNotEmpty) {
      PublicProfileCacheService.instance.ensureLoaded(uid);
      unawaited(_account.refreshProfileSilently());
    }
  }

  @override
  void dispose() {
    ActiveAccountScope.activeUserId.removeListener(_onAccountChanged);
    DriftTrackingRepository.historyRevision.removeListener(_loadSummary);
    unawaited(_sessionsSub?.cancel());
    if (_ownsAccount) _account.dispose();
    final database = _database;
    if (database != null) {
      DriftTrackingRepository.unregisterDatabase(database);
      unawaited(database.close());
    }
    super.dispose();
  }

  void _onAccountChanged() {
    if (!mounted) return;
    setState(() {
      _summary = ProfileSummary.empty;
      _summaryFailed = false;
    });
    _refreshOwnProfileBadgeIfSignedIn();
    unawaited(_loadSummary());
  }

  Future<void> _openLocal() async {
    AppDatabase? database;
    try {
      if (widget.trackingRepository == null) {
        database = openAppDatabase(await defaultAppDatabaseFile());
      }
    } catch (_) {
      database = null;
    }
    if (!mounted) {
      await database?.close();
      return;
    }
    _database = database;
    _tracking = widget.trackingRepository ??
        (database == null ? null : DriftTrackingRepository(database));
    if (_tracking == null) {
      setState(() {
        _summaryLoading = false;
        _summaryFailed = true;
      });
    } else {
      await _sessionsSub?.cancel();
      _sessionsSub = _tracking!.watchSessions().listen(
        (sessions) {
          if (!mounted) return;
          setState(() {
            _summary = ProfileSummary.fromSessions(sessions);
            _summaryLoading = false;
            _summaryFailed = false;
          });
        },
        onError: (_) {},
      );
      await _loadSummary();
    }
  }

  Future<void> _loadSummary() async {
    final repository = _tracking;
    if (repository == null) return;
    try {
      final sessions = await repository.watchSessions().first;
      if (!mounted) return;
      setState(() {
        _summary = ProfileSummary.fromSessions(sessions);
        _summaryLoading = false;
        _summaryFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _summaryLoading = false;
        _summaryFailed = true;
      });
    }
  }

  void _signIn(AuthProviderKind provider) {
    if (!_account.isConfigured || _account.isBusy) return;
    unawaited(_account.signIn(provider));
  }

  void _openAccount() {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => AccountPage(controller: _account),
        ),
      ),
    );
  }

  void _openSettings() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/pengaturan');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SettingsPage(accountController: _account),
        ),
      );
    }
  }

  void _openAchievements() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/pencapaian');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AchievementsPage()),
      );
    }
  }

  void _openHistory() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/riwayat');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HistoryPage(repository: _tracking),
        ),
      );
    }
  }

  void _openFriends() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/teman');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const FriendsPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = AppLayout.bottomInset(context);
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _account,
          _achievements,
          PublicProfileCacheService.instance,
        ]),
        builder: (context, _) {
          final signedIn = _account.user != null;
          return RepaintBoundary(
            key: const ValueKey<String>('profil-scroll-boundary'),
            child: ListView(
              clipBehavior: Clip.hardEdge,
              padding: EdgeInsets.only(bottom: bottomInset),
              children: <Widget>[
                HiqeoTabHeader(
                  title: 'Profil',
                  trailing: Semantics(
                    button: true,
                    label: 'Buka Pengaturan',
                    child: HiqeoTelemetrySurface(
                      key: const ValueKey<String>('profil-settings-button'),
                      borderRadius: 22,
                      padding: const EdgeInsets.all(10),
                      onTap: _openSettings,
                      child: Icon(
                        LucideIcons.settings,
                        size: 20,
                        color: HiqeoColors.of(context).textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: signedIn ? _signedIn() : _guest(),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
    );
  }

  List<Widget> _guest() {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final enabled = _account.isConfigured && !_account.isBusy;
    final showApple = defaultTargetPlatform != TargetPlatform.android ||
        HiqeoApiConfig.isAppleConfigured;

    String? statusText;
    bool statusIsError = false;
    if (_account.isBusy) {
      statusText = 'Menghubungkan akun…';
    } else if (_account.error != null) {
      statusText = _account.error!;
      statusIsError = true;
    } else if (_account.notice != null) {
      statusText = _account.notice!;
    } else if (!_account.isConfigured) {
      statusText = 'Layanan masuk akun sedang tidak tersedia saat ini';
    }

    return <Widget>[
      const _ProfileAvatar(),
      const SizedBox(height: 16),
      Center(
        child: Text(
          'Pendaki tamu',
          style: theme.textTheme.headlineSmall,
        ),
      ),
      const SizedBox(height: 4),
      Center(
        child: Text(
          'Data pendakian tersimpan di HP ini',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.textSecondary,
          ),
        ),
      ),
      const SizedBox(height: 24),
      _StatsCard(
        summary: _summary,
        loading: _summaryLoading,
        failed: _summaryFailed,
      ),
      const HiqeoOpenCanvasDivider(verticalSpacing: 22),
      _OwnAchievementsShowcase(
        streak: _achievements.streak,
        pinnedBadges: _achievements.snapshot?.pinnedBadges ??
            const <EvaluatedBadge>[],
        onTapOpen: _openAchievements,
      ),
      const SizedBox(height: 20),
      _PlusAndSettingsSection(
        onOpenHistory: _openHistory,
        showAccountRow: false,
      ),
      const HiqeoOpenCanvasDivider(verticalSpacing: 22),
      const _GuestBenefitsCard(),
      // Spasi profil tamu terukur: 16 dp di bawah kartu "Masuk untuk membuka",
      // 12 dp di atas tombol Google (berlaku juga pada status gagal login).
      if (statusText != null) ...<Widget>[
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            statusText,
            key: ValueKey<String>(
              statusIsError ? 'guest-status-error' : 'guest-status-text',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: statusIsError ? colors.warningText : colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 12),
      ] else
        const SizedBox(height: 16),
      _AuthButtons(
        enabled: enabled,
        isBusy: _account.isBusy,
        showApple: showApple,
        onGoogle: () => _signIn(AuthProviderKind.google),
        onApple: () => _signIn(AuthProviderKind.apple),
      ),
      // Catatan kaki 16 dp di bawah tombol, rata tengah, margin horizontal 12.
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          'Jejak pendakianmu tersimpan di perangkat ini dan dicadangkan '
          'aman saat kamu masuk.',
          key: const ValueKey<String>('guest-privacy-footnote'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
      ),
    ];
  }

  List<Widget> _signedIn() {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final user = _account.user!;
    final profile = _account.profile;
    final name = profile?.fullName?.trim().isNotEmpty == true
        ? profile!.fullName!.trim()
        : (profile?.username?.trim().isNotEmpty == true
            ? profile!.username!.trim()
            : (user.displayName?.trim().isNotEmpty == true
                ? user.displayName!.trim()
                : 'Pendaki'));
    final avatarUrl = profile?.avatarUrl?.trim().isNotEmpty == true
        ? profile!.avatarUrl!.trim()
        : user.avatarUrl;
    var localAvatarPath = profile?.localAvatarPath ?? _account.localAvatarPath;
    if ((localAvatarPath == null || localAvatarPath.trim().isEmpty) &&
        avatarUrl != null &&
        avatarUrl.trim().isNotEmpty) {
      localAvatarPath =
          AvatarDiskCache.instance.cachedFileFor(user.id, avatarUrl)?.path;
    }
    final hasUsername =
        profile?.username != null && profile!.username!.trim().isNotEmpty;
    final profileCompleted =
        hasUsername || (profile?.isProfileComplete ?? false);
    final handle = hasUsername
        ? '@${profile.username}'
        : (profileCompleted || _account.isLoading || !_account.isOnline
            ? ''
            : 'Username belum dibuat');

    final plus = PlusScope.maybeOf(context);
    final isUltima = (plus?.isUltima ?? false) || (profile?.isUltima ?? false);
    final cachedSelf = PublicProfileCacheService.instance.getCached(user.id);
    final isOfficial = OfficialVerifiedBadge.shouldShow(
      isOfficial: profile?.isOfficial,
      role: profile?.role,
      username: profile?.username,
      cachedIsOfficial: cachedSelf?.isOfficial,
      cachedUsername: cachedSelf?.username,
      authUserIsOfficial: user.isOfficial,
      authUserRole: user.role,
    );

    final avatarHeroTag = profileAvatarHeroTag('self_${user.id}');
    final localAvatarFile =
        AccountController.cachedLocalAvatarFile(localAvatarPath);
    final hasAvatar = localAvatarFile != null ||
        (avatarUrl != null && avatarUrl.trim().isNotEmpty);

    return <Widget>[
      // 1. Identitas (avatar 84 dp, nama, @username)
      _ProfileAvatar(
        userId: user.id,
        displayName: name,
        hasPlusRimOverride: profile?.hasPlusRim == true ? true : null,
        plusPlanIdOverride: profile?.effectiveBorderPlanId,
        initial: _initialOf(name),
        avatarUrl: avatarUrl,
        localAvatarPath: localAvatarPath,
        heroTag: hasAvatar ? avatarHeroTag : null,
        onTap: hasAvatar
            ? () => unawaited(
                  openFullscreenAvatarViewer(
                    context,
                    heroTag: avatarHeroTag,
                    displayName: name,
                    avatarUrl: avatarUrl,
                    localFile: localAvatarFile,
                    cacheKey: user.id,
                    isOfficial: isOfficial,
                  ),
                )
            : null,
      ),
      const SizedBox(height: 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (isOfficial) const SizedBox(width: 26),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall,
              ),
            ),
            if (isOfficial) ...<Widget>[
              const SizedBox(width: 6),
              const OfficialVerifiedBadge(
                key: ValueKey<String>('profil-official-badge'),
                size: 20,
              ),
            ],
          ],
        ),
      ),
      if (handle.isNotEmpty) ...<Widget>[
        const SizedBox(height: 4),
        Center(
          child: Text(
            handle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ),
      ],
      if (isUltima) ...<Widget>[
        const SizedBox(height: 8),
        const Center(
          child: UltimaBadge(
            key: ValueKey<String>('profil-ultima-badge'),
          ),
        ),
      ],
      const SizedBox(height: 20),

      // 2. Kartu statistik (3 kartu gradien dot-matrix dipertahankan)
      _StatsCard(
        summary: _summary,
        loading: _summaryLoading,
        failed: _summaryFailed,
      ),
      const HiqeoOpenCanvasDivider(verticalSpacing: 22),
      _OwnAchievementsShowcase(
        streak: _achievements.streak,
        pinnedBadges: _achievements.snapshot?.pinnedBadges ??
            const <EvaluatedBadge>[],
        onTapOpen: _openAchievements,
      ),
      const SizedBox(height: 20),

      // 3. Menu Profil Open Canvas: Hiqeo Plus -> Akun -> Riwayat -> Daftar Teman
      _PlusAndSettingsSection(
        onOpenHistory: _openHistory,
        onOpenFriends: _openFriends,
        showAccountRow: true,
        onOpenAccount: _openAccount,
      ),
    ];
  }
}

String themeModeLabel(ThemeMode mode) => switch (mode) {
      ThemeMode.light => 'Terang',
      ThemeMode.dark => 'Gelap',
      ThemeMode.system => 'Ikuti sistem',
    };

String _initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '?';
  final rune = trimmed.runes.first;
  return String.fromCharCode(rune).toUpperCase();
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    this.userId,
    this.displayName,
    this.hasPlusRimOverride,
    this.plusPlanIdOverride,
    this.initial,
    this.avatarUrl,
    this.localAvatarPath,
    this.heroTag,
    this.onTap,
  });

  final String? userId;
  final String? displayName;
  final bool? hasPlusRimOverride;
  final String? plusPlanIdOverride;
  final String? initial;
  final String? avatarUrl;
  final String? localAvatarPath;
  final String? heroTag;
  final VoidCallback? onTap;

  static const double _size = 84;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final signedIn = initial != null;

    if (!signedIn) {
      return Center(
        child: Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.surface,
            border: Border.all(color: colors.glassBorder, width: 1.5),
          ),
          child: Center(
            child: Icon(
              LucideIcons.user,
              size: 36,
              color: colors.textPrimary,
            ),
          ),
        ),
      );
    }

    return Center(
      child: HiqeoUserAvatar(
        key: onTap != null ? const ValueKey<String>('profil-avatar-tap') : null,
        userId: userId,
        avatarUrl: avatarUrl,
        localAvatarPath: localAvatarPath,
        displayName: displayName ?? initial,
        size: _size,
        resolveFromCurrentUser: true,
        hasPlusRimOverride: hasPlusRimOverride,
        plusPlanIdOverride: plusPlanIdOverride,
        backgroundColor: colors.primary,
        textColor: colors.onPrimary,
        heroTag: heroTag,
        semanticLabel: 'Lihat foto profil',
        onTap: onTap,
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.summary,
    required this.loading,
    required this.failed,
  });

  final ProfileSummary? summary;
  final bool loading;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final summary = this.summary;
    final showLoadingSkeleton = loading && summary == null && !failed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _PrismStatCard(
                key: const ValueKey<String>('profil-stat-pendakian'),
                palette: HiqeoMeshPaletteId.irisSilk,
                value: summary?.hikeCountLabel ?? '0',
                label: 'Pendakian',
                loading: showLoadingSkeleton,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PrismStatCard(
                key: const ValueKey<String>('profil-stat-jarak'),
                palette: HiqeoMeshPaletteId.peachSunrise,
                value: summary?.distanceKmDigits ?? '0,0',
                label: 'Km Jarak',
                loading: showLoadingSkeleton,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PrismStatCard(
                key: const ValueKey<String>('profil-stat-elevasi'),
                palette: HiqeoMeshPaletteId.auroraOrchid,
                value: summary?.maxElevationDigits ?? '0',
                label: 'Maks mdpl',
                loading: showLoadingSkeleton,
              ),
            ),
          ],
        ),
        if (failed)
          Padding(
            padding: const EdgeInsets.only(top: HiqeoSpacing.sm),
            child: Text(
              'Data pendakian lokal belum dapat dibuka.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _PrismStatCard extends StatelessWidget {
  const _PrismStatCard({
    super.key,
    required this.palette,
    required this.value,
    required this.label,
    this.loading = false,
  });

  final HiqeoMeshPaletteId palette;
  final String value;
  final String label;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    return HiqeoGradientCard(
      palette: palette,
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      glowIntensity: 0.72,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 28,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: DotMatrixText(
                  loading ? '..' : value,
                  dotSize: 2.35,
                  dotGap: 0.85,
                  letterSpacing: 2.0,
                  color: fg,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fgSub,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

class _GuestBenefitsCard extends StatelessWidget {
  const _GuestBenefitsCard();

  static const List<String> _benefits = <String>[
    'Komunitas pendaki & leaderboard',
    'Pencadangan riwayat pendakian',
    'Undang teman lewat username',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey<String>('guest-benefits-card'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Masuk untuk membuka', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          for (final benefit in _benefits)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      LucideIcons.check,
                      size: 18,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      benefit,
                      style: theme.textTheme.bodyMedium,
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

class _AuthButtons extends StatelessWidget {
  const _AuthButtons({
    required this.enabled,
    this.isBusy = false,
    required this.showApple,
    required this.onGoogle,
    required this.onApple,
  });

  final bool enabled;
  final bool isBusy;
  final bool showApple;
  final VoidCallback onGoogle;
  final VoidCallback onApple;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Column(
      children: <Widget>[
        HiqeoButton(
          key: const ValueKey<String>('profil-login-google'),
          label: isBusy ? 'Menghubungkan…' : 'Lanjutkan dengan Google',
          variant: HiqeoButtonVariant.secondary,
          isLoading: isBusy,
          leading: Image.asset(
            'assets/brand/google_g.png',
            width: 20,
            height: 20,
            cacheWidth: 96,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            excludeFromSemantics: true,
          ),
          onPressed: enabled && !isBusy ? onGoogle : null,
        ),
        if (showApple) ...<Widget>[
          const SizedBox(height: 12),
          HiqeoButton(
            key: const ValueKey<String>('profil-login-apple'),
            label: 'Lanjutkan dengan Apple',
            leading: Image.asset(
              'assets/brand/apple_logo.png',
              height: 20,
              cacheWidth: 96,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              color: colors.onPrimary,
              colorBlendMode: BlendMode.srcIn,
              excludeFromSemantics: true,
            ),
            onPressed: enabled ? onApple : null,
          ),
        ],
      ],
    );
  }
}

/// Daftar menu Profil Open Canvas tanpa border/tonal surface:
/// Hiqeo Plus, Akun, Riwayat, Daftar Teman dipisahkan hairline tipis & padding lega.
class _PlusAndSettingsSection extends StatelessWidget {
  const _PlusAndSettingsSection({
    required this.onOpenHistory,
    required this.showAccountRow,
    this.onOpenFriends,
    this.onOpenAccount,
  });

  final VoidCallback onOpenHistory;
  final VoidCallback? onOpenFriends;
  final bool showAccountRow;
  final VoidCallback? onOpenAccount;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final divider = Divider(
      height: 1,
      thickness: 0.75,
      color: prism.cardBorderSubtle,
    );

    return Column(
      key: const ValueKey<String>('profil-menu-card'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        divider,
        const _HiqeoPlusRow(),
        if (showAccountRow && onOpenAccount != null) ...<Widget>[
          divider,
          _MinimalProfileMenuRow(
            key: const ValueKey<String>('profil-row-akun'),
            icon: LucideIcons.user,
            title: 'Akun',
            subtitle: 'Informasi akun',
            onTap: onOpenAccount!,
          ),
        ],
        divider,
        _MinimalProfileMenuRow(
          key: const ValueKey<String>('profil-row-riwayat'),
          icon: LucideIcons.history,
          title: 'Riwayat',
          subtitle: 'Catatan & detail',
          onTap: onOpenHistory,
        ),
        if (showAccountRow && onOpenFriends != null) ...<Widget>[
          divider,
          _MinimalProfileMenuRow(
            key: const ValueKey<String>('profil-row-teman'),
            icon: LucideIcons.users,
            title: 'Daftar Teman',
            subtitle: 'Teman dan permintaan pertemanan',
            onTap: onOpenFriends!,
          ),
        ],
        divider,
      ],
    );
  }
}

class _HiqeoPlusRow extends StatelessWidget {
  const _HiqeoPlusRow();

  @override
  Widget build(BuildContext context) {
    final plus = PlusScope.maybeOf(context);
    final hasPlus = plus?.hasPlus ?? false;
    final access = plus?.access;
    final lifetime = access?.lifetime ?? false;
    final grace = access?.isGrace ?? false;
    final everPurchased = access?.planId != null;
    final planTitle = plus?.currentPlan?.title ?? 'Plus';
    final String subtitle;
    if (lifetime) {
      subtitle = '$planTitle · berlaku selamanya';
    } else if (hasPlus && grace) {
      subtitle = '$planTitle · masa tenggang';
    } else if (hasPlus) {
      subtitle = '$planTitle · aktif';
    } else if (everPurchased) {
      subtitle = '$planTitle · berakhir';
    } else {
      subtitle = 'Cuaca rute, estimasi, analitik, dan rekap';
    }
    return _MinimalProfileMenuRow(
      key: const ValueKey<String>('profil-row-plus'),
      icon: LucideIcons.crown,
      title: 'Hiqeo Plus',
      subtitle: subtitle,
      onTap: () => openPlusPaywall(context),
    );
  }
}

class _MinimalProfileMenuRow extends StatelessWidget {
  const _MinimalProfileMenuRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);

    return Semantics(
      button: true,
      label: '$title, $subtitle',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 28,
                    child: Icon(
                      icon,
                      size: 20,
                      color: prism.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: prism.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: prism.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: prism.textSecondary,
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

/// Seksi Open Canvas Ritme & Lencana Pilihan pada profil sendiri.
class _OwnAchievementsShowcase extends StatelessWidget {
  const _OwnAchievementsShowcase({
    required this.streak,
    required this.pinnedBadges,
    required this.onTapOpen,
  });

  final DualLayerStreakSummary streak;
  final List<EvaluatedBadge> pinnedBadges;
  final VoidCallback onTapOpen;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return Semantics(
      button: true,
      label:
          'Buka Pencapaian dan Streak, ${streak.weeklyCurrent} minggu beruntun, ${streak.monthlyCurrent} bulan puncak',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey<String>('profil-achievements-showcase'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTapOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Ritme & Lencana Pilihan',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: prism.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      'Lihat semua',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: prism.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 15,
                      color: prism.textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 20,
                  runSpacing: 6,
                  children: <Widget>[
                    Text(
                      '${streak.weeklyCurrent} Minggu Beruntun',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: prism.textPrimary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                    Text(
                      '${streak.monthlyCurrent} Bulan Puncak',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: prism.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ],
                ),
                if (pinnedBadges.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (var i = 0; i < pinnedBadges.length && i < 3; i++) ...<Widget>[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            children: <Widget>[
                              EtchedHexagonBadge(
                                badgeId: pinnedBadges[i].definition.id,
                                pillar: pinnedBadges[i].definition.pillar,
                                tier: pinnedBadges[i].definition.tier,
                                unlocked: true,
                                size: 48,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                pinnedBadges[i].definition.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.2,
                                  fontWeight: FontWeight.w700,
                                  color: prism.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
