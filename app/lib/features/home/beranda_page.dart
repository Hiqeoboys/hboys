import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/ui/prism/dot_matrix_text.dart';
import '../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../core/ui/prism/hiqeo_user_avatar.dart';
import '../../design/layout.dart';
import '../../design/tokens.dart';
import '../../design/widgets/account_badges.dart';
import '../../design/widgets/line_icons.dart';
import '../../infrastructure/auth/active_account_scope.dart';
import '../../infrastructure/cache/public_profile_cache_service.dart';
import '../../infrastructure/database/app_database.dart';
import '../../infrastructure/database/database_connection.dart';
import '../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../infrastructure/api/hiqeo_backend_services.dart';
import '../achievements/application/achievement_controller.dart';
import '../auth/application/account_controller.dart';
import '../kartu/domain/kartu_data.dart';
import '../notifications/data/user_notifications_service.dart';
import '../plus/application/plus_navigation.dart';
import '../plus/application/plus_scope.dart';
import '../plus/domain/plus_remote_config.dart';
import '../plus/presentation/widgets/plus_grace_warning_card.dart';
import '../preparation/application/packing_list_store.dart';
import '../profile/domain/profile_summary.dart';
import '../safety/domain/safety_repository.dart';
import '../safety/presentation/emergency_contacts_sheet.dart';
import '../shell/hiqeo_shell.dart';
import '../tracking/domain/tracking_repository.dart';
import '../tracking/domain/tracking_session.dart';
import 'beginner_guide_home_card.dart';
import 'expandable_features_card.dart';
import 'home_route_weather_card.dart';
import 'last_trip_summary_card.dart';

/// Pilihan set fitur untuk grid 2x2 "Fitur Utama" di Beranda.
enum HomeFeatureSet { standard, withPreparation }

/// Konstanta tunggal pemilih set fitur utama Beranda.
const HomeFeatureSet kHomeFeatureSet = HomeFeatureSet.standard;

/// Aturan sapaan menurut jam lokal perangkat:
/// - 18:00 s.d. 02:59 -> Selamat malam (tidak berganti saat tengah malam 00:00)
/// - 03:00 s.d. 10:59 -> Selamat pagi
/// - 11:00 s.d. 14:59 -> Selamat siang
/// - 15:00 s.d. 17:59 -> Selamat sore
String greetingForHour(int hour) {
  final h = hour % 24;
  if (h >= 18 || h < 3) return 'Selamat malam';
  if (h < 11) return 'Selamat pagi';
  if (h < 15) return 'Selamat siang';
  return 'Selamat sore';
}

class BerandaPage extends StatefulWidget {
  const BerandaPage({
    super.key,
    this.accountController,
    this.repository,
    this.safetyRepository,
    this.groupHikePlanStore,
    this.notificationsService,
    this.now,
    this.featureSet = kHomeFeatureSet,
  });

  /// Disuntikkan untuk uji; produksi memakai layanan backend Hiqeo yang tersedia.
  final AccountController? accountController;

  /// Disuntikkan untuk uji; produksi membuka basis data perangkat.
  final TrackingRepository? repository;

  /// Disuntikkan untuk uji sheet Kontak darurat langsung dari Beranda.
  final SafetyRepository? safetyRepository;

  /// Disuntikkan untuk uji; produksi memakai [GroupHikePlanStore.instance].
  final GroupHikePlanStore? groupHikePlanStore;

  /// Disuntikkan untuk uji; produksi memakai [UserNotificationsService.instance].
  final UserNotificationsService? notificationsService;

  final DateTime Function()? now;
  final HomeFeatureSet featureSet;

  static ({TrackingSession? session, KartuData? data})? _preloadedLastTrip;

  /// Memuat sesi selesai terakhir dari DB lokal saat startup agar kartu
  /// "Pendakian Terakhir" langsung terisi pada frame pertama tanpa layout shift.
  static Future<void> preloadLastTrip({TrackingRepository? repository}) async {
    AppDatabase? ownedDb;
    try {
      var repo = repository;
      if (repo == null) {
        final file = await defaultAppDatabaseFile();
        ownedDb = openAppDatabase(file);
        repo = DriftTrackingRepository(ownedDb);
      }
      final sessions = await repo.watchSessions().first;
      final completed = sessions
          .where(isMeaningfulCompletedSession)
          .toList()
        ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
      if (completed.isEmpty) {
        _preloadedLastTrip = (session: null, data: null);
        return;
      }
      final latest = completed.first;
      final points = await repo.points(latest.id);
      _preloadedLastTrip = (
        session: latest,
        data: KartuData.fromSession(latest, points),
      );
    } catch (_) {
      // Biarkan _watchSummary() di Beranda menangani fallback saat DB belum siap.
    } finally {
      if (ownedDb != null) {
        DriftTrackingRepository.unregisterDatabase(ownedDb);
        await ownedDb.close();
      }
    }
  }

  static void clearAccountCaches() {
    _preloadedLastTrip = null;
  }

  @visibleForTesting
  static void setPreloadedLastTripForTesting({
    TrackingSession? session,
    KartuData? data,
  }) {
    _preloadedLastTrip =
        session == null && data == null ? null : (session: session, data: data);
  }

  @override
  State<BerandaPage> createState() => _BerandaPageState();
}

class _BerandaPageState extends State<BerandaPage> {
  late final AccountController _account;
  late final bool _ownsAccount;
  late final GroupHikePlanStore _planStore;
  late final UserNotificationsService _notifications;
  late final AchievementController _achievements;
  late final DateTime Function() _now;

  AppDatabase? _database;
  TrackingRepository? _activeRepository;
  StreamSubscription<List<TrackingSession>>? _sessions;
  TrackingSession? _summarySession;
  KartuData? _summary;
  double? _highestElevationM;
  String? _summaryError;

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
    _planStore = widget.groupHikePlanStore ?? GroupHikePlanStore.instance;
    unawaited(_planStore.load());
    _notifications =
        widget.notificationsService ?? UserNotificationsService.instance;
    unawaited(_notifications.loadBadgeSeenState());
    _achievements = AchievementController.instance;
    if (widget.repository == null) {
      unawaited(_achievements.initialize(syncIfOnline: false));
    }
    _now = widget.now ?? DateTime.now;
    if (widget.repository == null) {
      final preloaded = BerandaPage._preloadedLastTrip;
      if (preloaded != null) {
        _summarySession = preloaded.session;
        _summary = preloaded.data;
        _highestElevationM = preloaded.data?.maxElevationM ??
            preloaded.session?.maxElevationM;
      }
    }
    DriftTrackingRepository.historyRevision.addListener(_onHistoryRevisionChanged);
    ActiveAccountScope.activeUserId.addListener(_onActiveAccountChanged);
    unawaited(_watchSummary());
  }

  @override
  void dispose() {
    ActiveAccountScope.activeUserId.removeListener(_onActiveAccountChanged);
    DriftTrackingRepository.historyRevision
        .removeListener(_onHistoryRevisionChanged);
    unawaited(_sessions?.cancel());
    final database = _database;
    if (database != null) {
      DriftTrackingRepository.unregisterDatabase(database);
      unawaited(database.close());
    }
    if (_ownsAccount) _account.dispose();
    super.dispose();
  }

  void _onActiveAccountChanged() {
    if (!mounted) return;
    setState(() {
      _summarySession = null;
      _summary = null;
      _highestElevationM = null;
      _summaryError = null;
    });
    _onHistoryRevisionChanged();
  }

  void _onHistoryRevisionChanged() {
    final repo = _activeRepository;
    if (repo == null || !mounted) return;
    unawaited(() async {
      try {
        final sessions = await repo.watchSessions().first;
        if (!mounted) return;
        await _applySessions(repo, sessions);
      } catch (_) {}
    }());
  }

  Future<TrackingRepository?> _repository() async {
    final injected = widget.repository;
    if (injected != null) return injected;
    try {
      final file = await defaultAppDatabaseFile();
      final database = openAppDatabase(file);
      if (!mounted) {
        await database.close();
        return null;
      }
      _database = database;
      return DriftTrackingRepository(database);
    } catch (_) {
      return null;
    }
  }

  /// Mengikuti sesi di HP supaya ringkasan terisi setelah pendakian selesai
  /// tanpa perlu memuat ulang layar.
  Future<void> _watchSummary() async {
    final repository = await _repository();
    if (!mounted) return;
    if (repository == null) {
      setState(
        () => _summaryError = 'Data pendakian lokal belum dapat dibuka.',
      );
      return;
    }
    _activeRepository = repository;
    _sessions = repository.watchSessions().listen(
      (sessions) => unawaited(_applySessions(repository, sessions)),
      onError: (Object _) {
        if (!mounted) return;
        setState(
          () => _summaryError = 'Data pendakian gagal dibaca dari HP ini.',
        );
      },
    );
  }

  Future<void> _applySessions(
    TrackingRepository repository,
    List<TrackingSession> sessions,
  ) async {
    final completed = sessions
        .where(isMeaningfulCompletedSession)
        .toList()
      ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
    if (completed.isEmpty) {
      if (!mounted) return;
      setState(() {
        _summarySession = null;
        _summary = null;
        _highestElevationM = null;
        _summaryError = null;
      });
      return;
    }

    double? peakM;
    for (final s in completed) {
      final ele = s.maxElevationM;
      if (ele != null && ele.isFinite && ele > 0) {
        if (peakM == null || ele > peakM) {
          peakM = ele;
        }
      }
    }

    final session = completed.first;
    if (session.id == _summarySession?.id &&
        session.endedAtUtc == _summarySession?.endedAtUtc &&
        session.distanceM == _summarySession?.distanceM &&
        session.movingSeconds == _summarySession?.movingSeconds &&
        session.elevationGainM == _summarySession?.elevationGainM &&
        _summary != null) {
      if (peakM != null && peakM != _highestElevationM && mounted) {
        setState(() => _highestElevationM = peakM);
      }
      return;
    }
    try {
      final points = await repository.points(session.id);
      final data = KartuData.fromSession(session, points);
      final latestPeak = data?.maxElevationM;
      if (latestPeak != null &&
          latestPeak.isFinite &&
          (peakM == null || latestPeak > peakM)) {
        peakM = latestPeak;
      }
      if (!mounted) return;
      setState(() {
        _summarySession = session;
        _summary = data;
        _highestElevationM = peakM;
        _summaryError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _summaryError = 'Data pendakian gagal dibaca dari HP ini.',
      );
    }
  }

  /// Nama gunung dari metadata sesi lokal.
  String? _mountainOf(TrackingSession? session) {
    if (session == null || session.isJogging) return null;
    final direct = session.mountainName?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    return null;
  }

  List<FeatureEntry> _features(BuildContext context) {
    final fourthTile = widget.featureSet == HomeFeatureSet.withPreparation
        ? FeatureEntry(
            tileKey: const ValueKey<String>('home-feature-persiapan'),
            icon: HiqeoIcons.compass,
            lucideIcon: LucideIcons.compass,
            title: 'Persiapan pendakian',
            onTap: () => context.push('/siap-naik'),
          )
        : FeatureEntry(
            tileKey: const ValueKey<String>('home-feature-sos'),
            icon: HiqeoIcons.warning,
            lucideIcon: LucideIcons.siren,
            title: 'SOS Darurat',
            centered: true,
            onTap: () => context.push('/sos'),
          );

    final streak = _achievements.streak;
    final streakBadge = streak.weeklyCurrent > 0
        ? '${streak.weeklyCurrent} mgg'
        : null;

    return <FeatureEntry>[
      FeatureEntry(
        tileKey: const ValueKey<String>('home-feature-pencapaian'),
        icon: HiqeoIcons.mountain,
        lucideIcon: LucideIcons.award,
        title: 'Pencapaian & Streak',
        badgeText: streakBadge,
        onTap: () => context.push('/pencapaian'),
      ),
      FeatureEntry(
        tileKey: const ValueKey<String>('home-feature-plus'),
        icon: HiqeoIcons.mountain,
        lucideIcon: LucideIcons.crown,
        title: 'Hiqeo Plus',
        onTap: () => openPlusPaywall(context),
      ),
      FeatureEntry(
        tileKey: const ValueKey<String>('home-feature-kontak-darurat'),
        icon: HiqeoIcons.phone,
        lucideIcon: LucideIcons.phone,
        title: 'Kontak Darurat',
        onTap: () => unawaited(
          openDeviceEmergencyContactsSheet(
            context,
            userId: _account.user?.id,
            safetyRepository: widget.safetyRepository,
          ),
        ),
      ),
      FeatureEntry(
        tileKey: const ValueKey<String>('home-feature-p3k'),
        icon: HiqeoIcons.firstAid,
        lucideIcon: LucideIcons.shieldAlert,
        title: 'Panduan Keselamatan',
        onTap: () => context.push('/p3k'),
      ),
      fourthTile,
    ];
  }

  String? _formatLastDistanceKm(KartuData? summary) {
    if (summary == null || summary.distanceM <= 0) return null;
    final km = summary.distanceM / 1000.0;
    return km >= 100 ? km.round().toString() : km.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final sessionId = _summarySession?.id;
    return HiqeoSurfaceStyleScope(
      framedCards: true,
      child: SafeArea(
        bottom: false,
        child: ListenableBuilder(
        listenable: Listenable.merge(
          <Listenable>[
            _account,
            _planStore,
            _notifications,
            _achievements,
            PublicProfileCacheService.instance,
            HiqeoShell.activeBranchIndex,
          ],
        ),
        builder: (context, _) {
          final soloPlan = _planStore.soloPlan;
          final preparedMountain = soloPlan?.mountainName;
          final preparedTrail = soloPlan?.trailName;

          final profile = _account.profile;
          final plus = PlusScope.maybeOf(context);
          final plusAccess = plus?.access;
          final showPlusWarning = plusAccess != null && plusAccess.isGrace;
          final plusGraceDays =
              plus?.config?.effectiveGraceDays ?? PlusRemoteConfig.fallbackGraceDays;
          final selfUid = _account.user?.id;
          final cachedSelf = (selfUid != null && selfUid.isNotEmpty)
              ? PublicProfileCacheService.instance.getCached(selfUid)
              : null;
          final isOfficial = OfficialVerifiedBadge.shouldShow(
            isOfficial: profile?.isOfficial,
            role: profile?.role,
            username: profile?.username,
            cachedIsOfficial: cachedSelf?.isOfficial,
            cachedUsername: cachedSelf?.username,
            authUserIsOfficial: _account.user?.isOfficial,
            authUserRole: _account.user?.role,
          );
          final greetingName = profile?.fullName?.trim().isNotEmpty == true
              ? profile!.fullName!.trim()
              : (profile?.username?.trim().isNotEmpty == true
                  ? profile!.username!.trim()
                  : (_account.user?.displayName?.trim().isNotEmpty == true
                      ? _account.user!.displayName!.trim()
                      : 'Pendaki'));
          final greetingLabel = greetingForHour(_now().hour);
          final isHomeActive = HiqeoShell.activeBranchIndex.value == 0;

          final maxEleInt =
              (_highestElevationM ?? _summary?.maxElevationM)?.round();
          final maxEleText =
              (maxEleInt != null && maxEleInt > 0) ? '$maxEleInt' : '-';
          final lastDistanceText = _formatLastDistanceKm(_summary) ?? '-';

          return ListView(
            padding: EdgeInsets.fromLTRB(
              HiqeoSpacing.lg,
              14,
              HiqeoSpacing.lg,
              AppLayout.bottomInset(context),
            ),
            children: <Widget>[
              // Header: Avatar (kiri) + Sapaan jam & Nama + Notifikasi (kanan), tanpa tombol SOS
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  HiqeoUserAvatar(
                    key: const ValueKey<String>('beranda-user-avatar'),
                    userId: _account.user?.id,
                    avatarUrl: profile?.avatarUrl ?? _account.user?.avatarUrl,
                    localAvatarPath:
                        profile?.localAvatarPath ?? _account.localAvatarPath,
                    displayName: greetingName,
                    size: 44,
                    resolveFromCurrentUser: true,
                    hasPlusRimOverride:
                        profile?.hasPlusRim == true ? true : null,
                    plusPlanIdOverride: profile?.effectiveBorderPlanId,
                    backgroundColor: prism.cardSurface,
                    textColor: prism.textPrimary,
                    semanticLabel: 'Buka profil',
                    onTap: () => context.go('/profil'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          greetingLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: prism.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                greetingName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: prism.textPrimary,
                                ),
                              ),
                            ),
                            if (isOfficial) ...<Widget>[
                              const SizedBox(width: 6),
                              const OfficialVerifiedBadge(size: 18),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: HiqeoSpacing.sm),
                  _BerandaNotificationButton(
                    hasUnread: _notifications.hasUnreadNotifications,
                    onTap: () {
                      unawaited(_notifications.markBadgeSeen());
                      context.push('/notifikasi');
                    },
                  ),
                ],
              ),
              if (showPlusWarning) ...<Widget>[
                const SizedBox(height: HiqeoSpacing.md),
                PlusGraceWarningCard(
                  access: plusAccess,
                  graceDays: plusGraceDays,
                  onSubscribeAgain: () => context.push(PlusRoutes.paywall),
                ),
              ],
              const SizedBox(height: 20),

              // Judul Utama langsung tanpa eyebrow
              Text(
                'Siap Menuju\nPuncak Berikutnya',
                style: theme.textTheme.displaySmall?.copyWith(
                  fontSize: 27,
                  height: 1.14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: prism.textPrimary,
                ),
              ),
              const SizedBox(height: 20),

              // Baris 1: Pendakian Berikutnya + Elevasi Maks
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _NextHikeCard(
                        mountainName: preparedMountain,
                        trailName: preparedTrail,
                        onTap: () => context.push('/siap-naik'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MaxElevationCard(
                        elevationDigits: maxEleText,
                        hasValue: maxEleInt != null && maxEleInt > 0,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Baris 2: Hiking Terakhir + Lihat Kartu
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _LastHikeCard(
                        distanceDigits: lastDistanceText,
                        hasValue: _summary != null && _summary!.distanceM > 0,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: HomeViewKartuCard(
                        data: _summary,
                        mountain: _mountainOf(_summarySession),
                        unavailableReason: _summaryError,
                        isActive: isHomeActive,
                        onViewKartu: sessionId == null
                            ? null
                            : () => context.push(
                                  '/kartu?sesi=${Uri.encodeQueryComponent(sessionId)}',
                                ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Fitur Lainnya (dropdown tertutup awal)
              ExpandableFeaturesCard(
                title: 'Fitur Lainnya',
                features: _features(context),
              ),
              const SizedBox(height: 16),

              // Panduan Pemula
              RepaintBoundary(
                child: BeginnerGuideHomeCard(
                  onOpenAll: () => context.push('/panduan-pemula'),
                ),
              ),
              const SizedBox(height: 16),

              // Kartu Cuaca Rute paling bawah (loop antar gunung)
              HomeRouteWeatherCard(
                key: const ValueKey<String>('beranda-route-weather'),
                isActive: isHomeActive,
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}

class _NextHikeCard extends StatelessWidget {
  const _NextHikeCard({
    this.mountainName,
    this.trailName,
    required this.onTap,
  });

  final String? mountainName;
  final String? trailName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final cleanMountain = mountainName?.trim();
    final hasMountain = cleanMountain != null && cleanMountain.isNotEmpty;
    final cleanTrail = trailName
        ?.trim()
        .replaceFirst(RegExp(r'^via\s+', caseSensitive: false), '')
        .trim();
    final shortMountain = hasMountain
        ? cleanMountain
            .replaceFirst(
              RegExp(r'^(?:Gunung|Gn\.?|Mt\.?)\s+', caseSensitive: false),
              '',
            )
            .trim()
        : null;

    return HiqeoTelemetrySurface(
      key: const ValueKey<String>('beranda-next-hike-card'),
      borderRadius: 26,
      padding: const EdgeInsets.all(15),
      semanticLabel: hasMountain
          ? 'Pendakian berikutnya $cleanMountain, Siapkan pendakian'
          : 'Pendakian berikutnya, Siapkan pendakian',
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 150),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: prism.cardBorderSubtle.withValues(
                        alpha: prism.isDark ? 0.35 : 0.25,
                      ),
                      width: 1.0,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: prism.textPrimary,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'BERIKUTNYA',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: prism.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            hasMountain
                ? Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.38,
                        color: prism.textSecondary,
                      ),
                      children: <InlineSpan>[
                        TextSpan(
                          text: shortMountain?.isNotEmpty == true
                              ? shortMountain
                              : cleanMountain,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: prism.textPrimary,
                          ),
                        ),
                        TextSpan(
                          text: cleanTrail != null && cleanTrail.isNotEmpty
                              ? ' via $cleanTrail siap dimulai.'
                              : ' siap dimulai.',
                        ),
                      ],
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  )
                : Text(
                    'Atur gunung, jalur, dan perlengkapanmu.',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.38,
                      color: prism.textSecondary,
                    ),
                  ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Siapkan pendakian',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.15,
                    color: prism.textPrimary,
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

/// Kartu Elevasi Maks (`alpenglowDawn` + blooming glow). TIDAK DAPAT DIKLIK.
class _MaxElevationCard extends StatelessWidget {
  const _MaxElevationCard({
    required this.elevationDigits,
    required this.hasValue,
  });

  final String elevationDigits;
  final bool hasValue;

  @override
  Widget build(BuildContext context) {
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    return HiqeoGradientCard(
      key: const ValueKey<String>('beranda-max-elevation-card'),
      palette: HiqeoMeshPaletteId.sunburstSummit,
      borderRadius: 26,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      semanticLabel: hasValue
          ? 'Elevasi Maks $elevationDigits mdpl'
          : 'Elevasi Maks belum tercatat',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 146),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              LucideIcons.mountain,
              size: 23,
              color: fg,
            ),
            const SizedBox(height: 8),
            Text(
              'Elevasi Maks',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: DotMatrixText(
                elevationDigits,
                dotSize: 2.9,
                dotGap: 0.9,
                letterSpacing: 2.6,
                color: fg,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'MDPL',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: fgSub,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kartu Hiking Terakhir (`mintGlacier` + blooming glow, tanpa lingkaran radial,
/// ikon jejak kaki `footprints` di atas judul). TIDAK DAPAT DIKLIK.
class _LastHikeCard extends StatelessWidget {
  const _LastHikeCard({
    required this.distanceDigits,
    required this.hasValue,
  });

  final String distanceDigits;
  final bool hasValue;

  @override
  Widget build(BuildContext context) {
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    return HiqeoGradientCard(
      key: const ValueKey<String>('beranda-last-hike-card'),
      palette: HiqeoMeshPaletteId.mintGlacier,
      borderRadius: 26,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      semanticLabel: hasValue
          ? 'Hiking Terakhir $distanceDigits kilometer'
          : 'Hiking Terakhir belum ada riwayat',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 146),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              LucideIcons.footprints,
              size: 23,
              color: fg,
            ),
            const SizedBox(height: 8),
            Text(
              'Hiking Terakhir',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: DotMatrixText(
                distanceDigits,
                dotSize: 2.9,
                dotGap: 0.9,
                letterSpacing: 2.6,
                color: fg,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'KILOMETER',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: fgSub,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BerandaNotificationButton extends StatelessWidget {
  const _BerandaNotificationButton({
    required this.hasUnread,
    required this.onTap,
  });

  final bool hasUnread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    return SizedBox(
      width: 48,
      height: 48,
      child: Center(
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Semantics(
              key: const ValueKey<String>('beranda-notif-button'),
              button: true,
              label: hasUnread
                  ? 'Notifikasi, ada pemberitahuan baru'
                  : 'Notifikasi',
              child: Material(
                color: prism.cardSurface,
                shape: CircleBorder(
                  side: BorderSide(color: prism.cardBorderSubtle),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Icon(
                        LucideIcons.bell,
                        size: 20,
                        color: prism.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (hasUnread)
              Positioned(
                top: 2,
                right: 2,
                child: IgnorePointer(
                  child: Container(
                    key: const ValueKey<String>('beranda-notif-red-dot'),
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: colors.notificationBadge,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: prism.canvasColor,
                        width: 1.5,
                      ),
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
