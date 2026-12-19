import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/monitoring/sentry_service.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/hiqeo_user_avatar.dart';
import '../../../design/layout.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/account_badges.dart';
import '../../../design/widgets/hiqeo_state_view.dart';
import '../../../core/utils/connectivity_utils.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../auth/presentation/account_page.dart';
import '../../plus/application/plus_navigation.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/domain/plus_remote_config.dart';
import '../../plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import '../../plus/presentation/widgets/plus_grace_warning_card.dart';
import '../../profile/presentation/other_user_profile_page.dart';
import '../../tracking/application/hike_sync_outbox_worker.dart';

enum LeaderboardCategory {
  mountains('mountains', 'Gunung Terbanyak'),
  distance('distance', 'Jarak Terjauh'),
  elevation('elevation', 'Elevasi Tertinggi');

  const LeaderboardCategory(this.rpcKey, this.label);
  final String rpcKey;
  final String label;
}

enum LeaderboardPeriod {
  allTime('all_time', 'Semua waktu'),
  monthly('monthly', 'Bulanan'),
  yearly('yearly', 'Tahunan');

  const LeaderboardPeriod(this.rpcKey, this.label);
  final String rpcKey;
  final String label;
}

enum _LeaderboardLoadState {
  loading,
  ready,
  offline,
  unauthenticated,
  error,
}

num? _parseNum(dynamic value) {
  if (value is num) return value.isFinite ? value : null;
  if (value is String) {
    final parsed = num.tryParse(value.trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

@immutable
class LeaderboardRowEntry {
  const LeaderboardRowEntry({
    required this.rank,
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarUrl,
    required this.mountainsCount,
    required this.distanceM,
    this.maxElevationM = 0,
    this.isOfficial = false,
    this.hasPlusRim,
    this.plusPlanId,
  });

  final int rank;
  final String userId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final int mountainsCount;
  final double distanceM;
  final double maxElevationM;
  final bool isOfficial;
  final bool? hasPlusRim;
  final String? plusPlanId;

  String get name => (displayName != null && displayName!.trim().isNotEmpty)
      ? displayName!.trim()
      : '@$username';

  Map<String, Object?> toJson() => <String, Object?>{
        'rank_pos': rank,
        'user_id': userId,
        'username': username,
        if (displayName != null) 'display_name': displayName,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
        'mountains_count': mountainsCount,
        'total_distance_m': distanceM,
        'max_elevation_m': maxElevationM,
        'is_official': isOfficial,
        if (hasPlusRim != null) 'has_plus_rim': hasPlusRim,
        if (plusPlanId != null) 'plus_plan_id': plusPlanId,
      };

  static LeaderboardRowEntry? fromJson(
    Map<dynamic, dynamic> raw, {
    LeaderboardCategory? fallbackCategory,
    int fallbackRank = 1,
  }) {
    final scoreValue = _parseNum(raw['score_value'])?.toDouble();
    final mountainsCount = _parseNum(raw['mountains_count'])?.toInt() ??
        (fallbackCategory == LeaderboardCategory.mountains && scoreValue != null
            ? scoreValue.round()
            : 0);
    final distanceM = _parseNum(raw['total_distance_m'])?.toDouble() ??
        _parseNum(raw['distance_m'])?.toDouble() ??
        (fallbackCategory == LeaderboardCategory.distance && scoreValue != null
            ? scoreValue
            : 0);
    final maxElevationM = _parseNum(raw['max_elevation_m'])?.toDouble() ??
        _parseNum(raw['elevation_m'])?.toDouble() ??
        _parseNum(raw['highest_elevation_m'])?.toDouble() ??
        (fallbackCategory == LeaderboardCategory.elevation && scoreValue != null
            ? scoreValue
            : 0);

    final rawMap = raw is Map<String, dynamic>
        ? raw
        : Map<String, dynamic>.from(raw);
    final hasTierCols = rawMap.containsKey('has_plus_rim') ||
        rawMap.containsKey('is_plus') ||
        rawMap.containsKey('plus_plan_id') ||
        rawMap.containsKey('subscription_tier') ||
        rawMap.containsKey('border_tier') ||
        rawMap.containsKey('is_ultima') ||
        rawMap.containsKey('is_founder') ||
        rawMap.containsKey('is_founding');
    final tierInfo = hasTierCols ? resolveAvatarTierFromRemoteRow(rawMap) : null;

    final displayName = raw['display_name']?.toString();
    final rawUsername = raw['username']?.toString().trim();
    final username = (rawUsername != null && rawUsername.isNotEmpty)
        ? rawUsername
        : (displayName != null && displayName.trim().isNotEmpty
            ? displayName.trim().toLowerCase().replaceAll(' ', '')
            : 'pendaki');

    return LeaderboardRowEntry(
      rank: _parseNum(raw['rank_pos'])?.toInt() ??
          _parseNum(raw['rank_no'])?.toInt() ??
          fallbackRank,
      userId: raw['user_id']?.toString() ?? '',
      username: username,
      displayName: displayName,
      avatarUrl: raw['avatar_url']?.toString(),
      mountainsCount: mountainsCount,
      distanceM: distanceM,
      maxElevationM: maxElevationM,
      isOfficial: raw['is_official'] == true,
      hasPlusRim: tierInfo?.hasPlusRim,
      plusPlanId: tierInfo?.canonicalPlanId,
    );
  }
}

/// Tab Leaderboard di halaman Sosial (juga dipakai ulang oleh LeaderboardPage).
///
/// - 2 kategori: "Gunung paling banyak didaki" & "Jarak paling jauh ditempuh"
/// - 2 periode per kategori: "Bulanan" & "Tahunan"
/// - Hanya pengguna Paket Mahasiswa & Paket Tahunan yang masuk peringkat;
///   pengguna Gratis & Tiket 1x Naik tetap bisa melihat papan peringkat.
/// - TIDAK PERNAH menampilkan teks "Plus Tahunan" atau "Plus Mahasiswa".
class SocialLeaderboardTab extends StatefulWidget {
  const SocialLeaderboardTab({
    super.key,
    this.isOnlineChecker,
    this.fetchRankingsOverride,
    this.pendingHikingCountOverride,
    this.retrySyncOverride,
  });

  final Future<bool> Function()? isOnlineChecker;
  final Future<List<LeaderboardRowEntry>> Function(
    LeaderboardCategory category,
    LeaderboardPeriod period,
  )? fetchRankingsOverride;
  final Future<int> Function()? pendingHikingCountOverride;
  final Future<void> Function()? retrySyncOverride;

  @override
  State<SocialLeaderboardTab> createState() => _SocialLeaderboardTabState();
}

class _SocialLeaderboardTabState extends State<SocialLeaderboardTab> {
  static const String _cachePrefix = 'hiqeo_leaderboard_cache_v1_';
  static const Duration _swrTtl = Duration(minutes: 20);
  static int _cacheHistoryRevision = -1;
  static final Map<String, ({DateTime fetchedAtUtc, List<LeaderboardRowEntry> entries})>
      _memorySwrCache =
      <String, ({DateTime fetchedAtUtc, List<LeaderboardRowEntry> entries})>{};

  LeaderboardCategory _category = LeaderboardCategory.mountains;
  final LeaderboardPeriod _period = LeaderboardPeriod.yearly;
  List<LeaderboardRowEntry> _entries = const <LeaderboardRowEntry>[];
  _LeaderboardLoadState _loadState = _LeaderboardLoadState.loading;
  int _loadGeneration = 0;
  int _suppressHistoryReloadDepth = 0;
  int _pendingHikingCount = 0;
  bool _retryingPendingSync = false;
  String? _pendingSyncError;
  bool _showingCachedData = false;
  String? _cacheNoticeMessage;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  String? get _currentUserId => HiqeoBackendServices.currentUserIdOrNull;

  @override
  void initState() {
    super.initState();
    DriftTrackingRepository.historyRevision.addListener(_onHistoryRevision);
    ActiveAccountScope.activeUserId.addListener(_onAccountChanged);
    if (widget.isOnlineChecker == null &&
        widget.fetchRankingsOverride == null) {
      try {
        _connectivitySub = Connectivity().onConnectivityChanged.listen(
          (results) {
            if (mounted &&
                hasInternetTransport(results) &&
                _loadState != _LeaderboardLoadState.ready) {
              unawaited(_load());
            }
          },
          onError: (_) {},
        );
      } catch (_) {}
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    DriftTrackingRepository.historyRevision.removeListener(_onHistoryRevision);
    ActiveAccountScope.activeUserId.removeListener(_onAccountChanged);
    unawaited(_connectivitySub?.cancel());
    super.dispose();
  }

  void _onHistoryRevision() {
    if (_suppressHistoryReloadDepth > 0) {
      return;
    }
    if (!mounted || widget.fetchRankingsOverride != null) return;
    _memorySwrCache.clear();
    _cacheHistoryRevision = DriftTrackingRepository.historyRevision.value;
    unawaited(_load(forceRefresh: true));
  }

  void _onAccountChanged() {
    if (!mounted) return;
    _memorySwrCache.clear();
    unawaited(_load());
  }

  Future<bool> _isOnline() async {
    final override = widget.isOnlineChecker;
    if (override != null) {
      try {
        return await override();
      } catch (_) {
        return false;
      }
    }
    try {
      final results = await Connectivity().checkConnectivity();
      return hasInternetTransport(results);
    } catch (_) {
      return true;
    }
  }

  String _cacheKey(
    LeaderboardCategory category,
    LeaderboardPeriod period,
  ) =>
      '$_cachePrefix${category.rpcKey}_${period.rpcKey}';

  List<LeaderboardRowEntry> _parseRows(
    dynamic rows,
    LeaderboardCategory category,
  ) {
    final parsed = <LeaderboardRowEntry>[];
    if (rows is! List) return parsed;
    for (final raw in rows) {
      if (raw is! Map) continue;
      final entry = LeaderboardRowEntry.fromJson(
        raw,
        fallbackCategory: category,
        fallbackRank: parsed.length + 1,
      );
      if (entry != null) {
        parsed.add(entry);
      }
    }
    return parsed;
  }

  Future<List<LeaderboardRowEntry>> _readCache(
    LeaderboardCategory category,
    LeaderboardPeriod period,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey(category, period));
      if (raw == null || raw.isEmpty) return const <LeaderboardRowEntry>[];
      final decoded = jsonDecode(raw);
      return _parseRows(decoded, category);
    } catch (_) {
      return const <LeaderboardRowEntry>[];
    }
  }

  Future<void> _writeCache(
    LeaderboardCategory category,
    LeaderboardPeriod period,
    List<LeaderboardRowEntry> entries,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey(category, period),
        jsonEncode(
          entries.map((e) => e.toJson()).toList(growable: false),
        ),
      );
    } catch (_) {}
  }

  Future<dynamic> _fetchLeaderboardFromApi(
    LeaderboardCategory category,
    LeaderboardPeriod period,
  ) async {
    final res = await HiqeoBackendServices.apiClient.getJson(
      '/v1/leaderboard',
      query: <String, String>{
        'category': category.rpcKey,
        'period': period.rpcKey,
      },
    );
    return res['entries'] ?? res['data'] ?? const <dynamic>[];
  }

  Future<void> _openAccount() async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push('/akun');
    } else {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => AccountPage()),
      );
    }
    if (mounted) {
      unawaited(_load());
    }
  }

  Future<void> _refreshPendingHikingCount() async {
    int count = 0;
    final override = widget.pendingHikingCountOverride;
    if (override != null) {
      try {
        count = await override();
      } catch (_) {
        count = 0;
      }
    } else if (widget.fetchRankingsOverride == null && _currentUserId != null) {
      try {
        count = await HikeSyncOutboxWorker.instance
            .pendingHikingCount()
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        count = 0;
      }
    }
    if (!mounted) return;
    final nextError = count > 0 && widget.pendingHikingCountOverride == null
        ? HikeSyncOutboxWorker.instance.lastSyncError
        : null;
    if (_pendingHikingCount == count && _pendingSyncError == nextError) return;
    setState(() {
      _pendingHikingCount = count;
      _pendingSyncError = nextError;
    });
  }

  Future<void> _retryPendingSync() async {
    if (_retryingPendingSync) return;
    setState(() {
      _retryingPendingSync = true;
      _pendingSyncError = null;
    });
    String? syncError;
    try {
      final retryOverride = widget.retrySyncOverride;
      if (retryOverride != null) {
        await retryOverride();
      } else {
        final result = await HikeSyncOutboxWorker.instance
            .retryAllPendingAndFailed()
            .timeout(const Duration(seconds: 25));
        syncError = result.errorMessage;
      }
    } on TimeoutException {
      syncError =
          'Sinkronisasi melewati batas waktu. Periksa koneksi lalu coba lagi.';
    } catch (e) {
      syncError = 'Gagal menyinkronkan pendakian: $e';
    } finally {
      await _refreshPendingHikingCount();
      if (mounted) {
        setState(() {
          _retryingPendingSync = false;
          if (syncError != null && syncError.isNotEmpty) {
            _pendingSyncError = syncError;
          }
        });
      }
    }
    if (mounted && syncError != null && syncError.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(syncError)),
      );
    }
    if (mounted) {
      await _load(forceRefresh: true);
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final gen = ++_loadGeneration;
    final category = _category;
    final period = _period;
    final overrideFetcher = widget.fetchRankingsOverride;
    final swrKey = '${_currentUserId ?? 'anon'}_${category.rpcKey}_${period.rpcKey}';

    final currentRevision = DriftTrackingRepository.historyRevision.value;
    if (_cacheHistoryRevision != currentRevision) {
      _memorySwrCache.clear();
      _cacheHistoryRevision = currentRevision;
    }

    if (!forceRefresh && overrideFetcher == null) {
      final swrHit = _memorySwrCache[swrKey];
      if (swrHit != null &&
          DateTime.now().toUtc().difference(swrHit.fetchedAtUtc).abs() <
              _swrTtl) {
        if (mounted) {
          setState(() {
            _entries = swrHit.entries;
            _loadState = _LeaderboardLoadState.ready;
            _showingCachedData = false;
            _cacheNoticeMessage = null;
          });
        }
        unawaited(_refreshPendingHikingCount());
        return;
      }
    }

    if (mounted) {
      setState(() {
        _loadState = _LeaderboardLoadState.loading;
        _showingCachedData = false;
        _cacheNoticeMessage = null;
      });
    }

    final online = await _isOnline();
    if (!mounted || gen != _loadGeneration) return;
    if (!online) {
      await _refreshPendingHikingCount();
      if (!mounted || gen != _loadGeneration) return;
      if (overrideFetcher == null) {
        final cached = await _readCache(category, period);
        if (!mounted || gen != _loadGeneration) return;
        if (cached.isNotEmpty) {
          setState(() {
            _entries = cached;
            _loadState = _LeaderboardLoadState.ready;
            _showingCachedData = true;
            _cacheNoticeMessage = 'Menampilkan data tersimpan (mode offline).';
          });
          return;
        }
      }
      setState(() {
        _entries = const <LeaderboardRowEntry>[];
        _loadState = _LeaderboardLoadState.offline;
      });
      return;
    }

    if (overrideFetcher != null) {
      try {
        final parsed = await overrideFetcher(category, period);
        await _refreshPendingHikingCount();
        if (!mounted || gen != _loadGeneration) return;
        setState(() {
          _entries = parsed;
          _loadState = _LeaderboardLoadState.ready;
        });
      } catch (e) {
        if (kDebugMode) {
          debugPrint('SocialLeaderboardTab override load failed: $e');
        }
        final stillOnline = await _isOnline();
        if (!mounted || gen != _loadGeneration) return;
        setState(() {
          _entries = const <LeaderboardRowEntry>[];
          _loadState = stillOnline
              ? _LeaderboardLoadState.error
              : _LeaderboardLoadState.offline;
        });
      }
      return;
    }

    if (!HiqeoBackendServices.isAvailable) {
      final cached = await _readCache(category, period);
      if (!mounted || gen != _loadGeneration) return;
      if (cached.isNotEmpty) {
        setState(() {
          _entries = cached;
          _loadState = _LeaderboardLoadState.ready;
          _showingCachedData = true;
          _cacheNoticeMessage = 'Menampilkan data terakhir tersimpan.';
        });
        return;
      }
      setState(() {
        _entries = const <LeaderboardRowEntry>[];
        _loadState = _LeaderboardLoadState.error;
      });
      return;
    }

    if (!HiqeoBackendServices.isSignedIn) {
      final cached = await _readCache(category, period);
      if (!mounted || gen != _loadGeneration) return;
      if (cached.isNotEmpty) {
        setState(() {
          _entries = cached;
          _loadState = _LeaderboardLoadState.ready;
          _showingCachedData = true;
          _cacheNoticeMessage = 'Masuk akun untuk memperbarui papan peringkat.';
        });
        return;
      }
      setState(() {
        _entries = const <LeaderboardRowEntry>[];
        _loadState = _LeaderboardLoadState.unauthenticated;
      });
      return;
    }

    try {
      // Pastikan pendakian puncak yang tercatat saat offline sudah terdorong dulu.
      _suppressHistoryReloadDepth++;
      try {
        await HikeSyncOutboxWorker.instance
            .flushPendingDetailed()
            .timeout(const Duration(seconds: 15));
      } catch (_) {
      } finally {
        if (_suppressHistoryReloadDepth > 0) {
          _suppressHistoryReloadDepth--;
        }
      }
      await _refreshPendingHikingCount();

      final rows = await _fetchLeaderboardFromApi(category, period);
      final parsed = _parseRows(rows, category);
      if (parsed.isNotEmpty) {
        _memorySwrCache[swrKey] = (
          fetchedAtUtc: DateTime.now().toUtc(),
          entries: parsed,
        );
      } else {
        // Jangan meng-cache hasil kosong agar pembukaan tab berikutnya langsung memeriksa ulang server.
        _memorySwrCache.remove(swrKey);
      }
      await _writeCache(category, period, parsed);
      unawaited(
        PublicProfileCacheService.instance.putAll(
          parsed
              .where((e) => e.userId.isNotEmpty)
              .map(
                (e) => PublicProfile(
                  userId: e.userId,
                  username: e.username,
                  fullName: e.displayName,
                  avatarUrl: e.avatarUrl,
                  isOfficial: e.isOfficial,
                  hasPlusRim: e.hasPlusRim,
                  plusPlanId: e.plusPlanId,
                ),
              ),
          persistToDisk: true,
        ),
      );
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _entries = parsed;
        _loadState = _LeaderboardLoadState.ready;
        _showingCachedData = false;
        _cacheNoticeMessage = null;
      });
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('SocialLeaderboardTab load failed: $e');
      }
      final cached = await _readCache(category, period);
      final stillOnline = await _isOnline();
      if (stillOnline) {
        unawaited(
          HiqeoMonitoring.captureException(
            e,
            st,
            context: 'leaderboard.load',
            extras: <String, Object?>{
              'category': category.rpcKey,
              'period': period.rpcKey,
            },
          ),
        );
      }
      if (!mounted || gen != _loadGeneration) return;
      if (cached.isNotEmpty) {
        setState(() {
          _entries = cached;
          _loadState = _LeaderboardLoadState.ready;
          _showingCachedData = true;
          _cacheNoticeMessage = stillOnline
              ? 'Gagal memperbarui. Menampilkan data terakhir tersimpan.'
              : 'Menampilkan data tersimpan (mode offline).';
        });
        return;
      }
      setState(() {
        _entries = const <LeaderboardRowEntry>[];
        _loadState = stillOnline
            ? _LeaderboardLoadState.error
            : _LeaderboardLoadState.offline;
      });
    }
  }

  String _formatMetric(LeaderboardRowEntry entry) {
    if (_category == LeaderboardCategory.mountains) {
      return '${entry.mountainsCount} gunung';
    }
    if (_category == LeaderboardCategory.elevation) {
      return '${entry.maxElevationM.round()} mdpl';
    }
    return '${(entry.distanceM / 1000).toStringAsFixed(1)} km';
  }

  Widget _buildPendingSyncBanner(BuildContext context, HiqeoColors colors) =>
      Semantics(
        liveRegion: true,
        container: true,
        child: HiqeoTelemetrySurface(
          key: const ValueKey<String>('lb-pending-sync-banner'),
          borderRadius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: <Widget>[
              Icon(
                LucideIcons.cloud,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '$_pendingHikingCount pendakian offline menunggu sinkronisasi',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (_pendingSyncError != null &&
                        _pendingSyncError!.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        _pendingSyncError!,
                        key: const ValueKey<String>('lb-pending-sync-error'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                key: const ValueKey<String>('lb-pending-sync-retry'),
                onPressed: _retryingPendingSync
                    ? null
                    : () => unawaited(_retryPendingSync()),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  foregroundColor: colors.primary,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: _retryingPendingSync
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.primary,
                        ),
                      )
                    : const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final plus = PlusScope.maybeOf(context);
    final isRankedEligible = plus?.hasFullSocialAccess ?? false;
    final bottomInset = AppLayout.bottomInset(context);

    return RefreshIndicator(
      onRefresh: () => _load(forceRefresh: true),
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset + 24),
        children: <Widget>[
          if (_pendingHikingCount > 0) ...<Widget>[
            _buildPendingSyncBanner(context, colors),
            const SizedBox(height: 10),
          ],
          // 1. Kategori Leaderboard (Reset Tahunan)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final cat in LeaderboardCategory.values) ...<Widget>[
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: _category == cat,
                      label: cat.label,
                      child: GestureDetector(
                        key: ValueKey('lb-cat-${cat.rpcKey}'),
                        onTap: () {
                          if (_category == cat) return;
                          setState(() => _category = cat);
                          unawaited(_load());
                        },
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 54),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: _category == cat
                                ? colors.primary
                                : colors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _category == cat
                                  ? colors.primary
                                  : colors.hairline,
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              cat.label,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _category == cat
                                    ? colors.onPrimary
                                    : colors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (cat != LeaderboardCategory.values.last)
                    const SizedBox(width: 6),
                ],
              ],
            ),
          ),

          if (!isRankedEligible) ...<Widget>[
            const SizedBox(height: 10),
            if (plus != null && plus.access.isGrace)
              PlusGraceWarningCard(
                access: plus.access,
                graceDays: plus.config?.effectiveGraceDays ??
                    PlusRemoteConfig.fallbackGraceDays,
                onSubscribeAgain: () => openPlusPaywall(
                  context,
                  requireFullSocialPlan: true,
                ),
              )
            else
              HiqeoTelemetrySurface(
                key: const ValueKey<String>('leaderboard-upgrade-banner'),
                borderRadius: 16,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () => unawaited(
                  showPikoPlusFeatureGateway(
                    context,
                    featureName: 'Peringkat Leaderboard',
                    requireFullPlan: true,
                    featureSummary:
                        'Masuk ke papan peringkat pendaki bersama pelanggan Hiqeo Plus Mahasiswa atau Tahunan.',
                  ),
                ),
                child: Text(
                  'Kamu dapat melihat papan peringkat. Tingkatkan langganan untuk ikut masuk peringkat pendaki.',
                  style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
                ),
              ),
          ],

          const SizedBox(height: 14),

          if (_showingCachedData && _cacheNoticeMessage != null) ...<Widget>[
            HiqeoTelemetrySurface(
              key: const ValueKey<String>('lb-cache-notice-banner'),
              borderRadius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.database,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _cacheNoticeMessage!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(_load(forceRefresh: true)),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      foregroundColor: colors.primary,
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Muat ulang'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_loadState == _LeaderboardLoadState.loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadState == _LeaderboardLoadState.offline)
            HiqeoStateView(
              icon: LucideIcons.wifiOff,
              title: 'Papan peringkat belum bisa dimuat',
              message: 'Papan peringkat hanya tersedia saat online.',
              isError: true,
              actionLabel: 'Coba lagi',
              onAction: () => unawaited(_load(forceRefresh: true)),
            )
          else if (_loadState == _LeaderboardLoadState.unauthenticated)
            HiqeoStateView(
              icon: LucideIcons.logIn,
              title: 'Masuk akun diperlukan',
              message:
                  'Masuk dengan akunmu untuk melihat dan memperbarui papan peringkat.',
              actionLabel: 'Masuk',
              onAction: () => unawaited(_openAccount()),
            )
          else if (_loadState == _LeaderboardLoadState.error)
            HiqeoStateView(
              icon: LucideIcons.cloud,
              title: 'Gagal memuat papan peringkat',
              message:
                  'Gagal memuat papan peringkat. Periksa sinyal lalu coba lagi.',
              isError: true,
              actionLabel: 'Coba lagi',
              onAction: () => unawaited(_load(forceRefresh: true)),
            )
          else if (_entries.isEmpty)
            const HiqeoStateView(
              icon: LucideIcons.trophy,
              title: 'Belum ada data peringkat',
              message:
                  'Belum ada data peringkat. Selesaikan pendakian pertamamu untuk masuk papan peringkat!',
            )
          else
            for (var idx = 0; idx < _entries.length; idx++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildLeaderboardEntryCard(
                  context,
                  _entries[idx],
                  colors,
                  isTopCrown: idx == 0 && _entries[idx].rank == 1,
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildLeaderboardEntryCard(
    BuildContext context,
    LeaderboardRowEntry entry,
    HiqeoColors colors, {
    required bool isTopCrown,
  }) {
    final VoidCallback? onTap = entry.userId.isEmpty
        ? null
        : () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(
                builder: (_) => OtherUserProfilePage(
                  userId: entry.userId,
                  initialName: entry.displayName,
                  initialUsername: entry.username,
                  initialAvatarUrl: entry.avatarUrl,
                ),
              ),
            );
    final isOfficial = entry.isOfficial ||
        PublicProfileCacheService.instance.resolveIsOfficial(
          entry.userId,
          usernameFallback: entry.username,
        );

    if (isTopCrown) {
      return HiqeoGradientCard(
        key: const ValueKey<String>('leaderboard-rank-1-card'),
        palette: HiqeoMeshPaletteId.leaderboardCrown,
        borderRadius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        onTap: onTap,
        semanticLabel: 'Peringkat 1 ${entry.name}, ${_formatMetric(entry)}',
        child: Builder(
          builder: (cardCtx) {
            final fg = HiqeoGradientCard.foregroundFor(cardCtx);
            final chipFill = HiqeoGradientCard.chipFillFor(cardCtx);
            final chipBorder = HiqeoGradientCard.chipBorderFor(cardCtx);
            final isSelf = entry.userId == _currentUserId;
            return Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: chipFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: chipBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(LucideIcons.crown, size: 13, color: fg),
                      const SizedBox(width: 4),
                      Text(
                        '#1',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                HiqeoUserAvatar(
                  key: ValueKey<String>(
                    'leaderboard-avatar-${entry.userId}',
                  ),
                  userId: entry.userId,
                  avatarUrl: entry.avatarUrl,
                  displayName: entry.name,
                  size: 38,
                  hasPlusRimOverride: entry.hasPlusRim,
                  plusPlanIdOverride: entry.plusPlanId,
                  backgroundColor: chipFill,
                  textColor: fg,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Wrap(
                        spacing: 5,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            entry.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: fg,
                            ),
                          ),
                          if (isOfficial) const OfficialVerifiedBadge(size: 15),
                          if (isSelf)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: chipFill,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: chipBorder),
                              ),
                              child: Text(
                                'Kamu',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: fg,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  fit: FlexFit.loose,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: chipFill,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: chipBorder),
                    ),
                    child: Text(
                      _formatMetric(entry),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    }

    return HiqeoTelemetrySurface(
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 12,
      ),
      backgroundColor: entry.userId == _currentUserId
          ? colors.primary.withValues(alpha: 0.10)
          : null,
      borderColor: entry.userId == _currentUserId ? colors.primary : null,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text(
              '#${entry.rank}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: entry.rank <= 3 ? colors.primary : colors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          HiqeoUserAvatar(
            key: ValueKey<String>(
              'leaderboard-avatar-${entry.userId}',
            ),
            userId: entry.userId,
            avatarUrl: entry.avatarUrl,
            displayName: entry.name,
            size: 38,
            hasPlusRimOverride: entry.hasPlusRim,
            plusPlanIdOverride: entry.plusPlanId,
            backgroundColor: colors.hairline,
            textColor: colors.textPrimary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (isOfficial) ...<Widget>[
                  const SizedBox(width: 4),
                  const OfficialVerifiedBadge(size: 15),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            fit: FlexFit.loose,
            child: Text(
              _formatMetric(entry),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: colors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
