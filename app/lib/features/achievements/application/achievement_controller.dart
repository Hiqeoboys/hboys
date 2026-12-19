import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../plus/domain/hike_analytics.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../tracking/domain/session_distance_validator.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../data/achievement_sync_service.dart';
import '../domain/achievement_engine.dart';
import '../domain/achievement_models.dart';

/// Controller offline-first untuk evaluasi deterministik Dual-Layer Streak &
/// 25 Lencana Hiqeo serta sinkronisasi latar belakang saat online.
class AchievementController extends ChangeNotifier {
  AchievementController({
    TrackingRepository? repository,
    AchievementSyncService? syncService,
    DateTime Function()? nowProvider,
  })  : _injectedRepo = repository,
        _syncService = syncService ?? AchievementSyncService.instance,
        _nowProvider = nowProvider ?? DateTime.now;

  static final AchievementController instance = AchievementController();

  final TrackingRepository? _injectedRepo;
  final AchievementSyncService _syncService;
  final DateTime Function() _nowProvider;

  AchievementSnapshot? _snapshot;
  DualLayerStreakSummary? _cachedStreak;
  bool _loading = false;
  bool _initialized = false;
  bool _listenersAttached = false;
  bool _syncing = false;
  String? _error;
  Future<void>? _inFlightRecompute;

  AchievementSnapshot? get snapshot => _snapshot;
  DualLayerStreakSummary get streak =>
      _snapshot?.streak ?? _cachedStreak ?? DualLayerStreakSummary.empty();
  List<EvaluatedBadge> get badges =>
      _snapshot?.badges ?? const <EvaluatedBadge>[];
  List<String> get pinnedBadgeIds =>
      _snapshot?.pinnedBadgeIds ?? const <String>[];
  bool get loading => _loading && _snapshot == null;
  bool get isSyncing => _syncing;
  String? get error => _error;

  void attachReactiveListeners() {
    if (_listenersAttached) return;
    _listenersAttached = true;
    DriftTrackingRepository.historyRevision.addListener(_onHistoryChanged);
    ActiveAccountScope.activeUserId.addListener(_onAccountChanged);
  }

  void _onHistoryChanged() {
    unawaited(recompute(syncIfOnline: true));
  }

  void _onAccountChanged() {
    _snapshot = null;
    _cachedStreak = null;
    notifyListeners();
    unawaited(recompute(syncIfOnline: true));
  }

  Future<void> initialize({bool syncIfOnline = true}) async {
    attachReactiveListeners();
    if (!_initialized) {
      _initialized = true;
      _cachedStreak = await _syncService.loadCachedStreakSummary();
      if (_cachedStreak != null) {
        notifyListeners();
      }
    }
    await recompute(syncIfOnline: syncIfOnline);
  }

  Future<void> recompute({
    bool syncIfOnline = true,
    TrackingRepository? repositoryOverride,
  }) {
    final active = _inFlightRecompute;
    if (active != null) return active;
    final future = _runRecompute(
      syncIfOnline: syncIfOnline,
      repositoryOverride: repositoryOverride,
    );
    _inFlightRecompute = future;
    return future.whenComplete(() {
      if (identical(_inFlightRecompute, future)) {
        _inFlightRecompute = null;
      }
    });
  }

  Future<void> _runRecompute({
    required bool syncIfOnline,
    TrackingRepository? repositoryOverride,
  }) async {
    _loading = true;
    _error = null;
    if (_snapshot == null) notifyListeners();

    AppDatabase? ownedDb;
    try {
      var repo = repositoryOverride ?? _injectedRepo;
      if (repo == null) {
        final file = await defaultAppDatabaseFile();
        ownedDb = openAppDatabase(file);
        repo = DriftTrackingRepository(ownedDb);
      }

      final sessions = await repo.watchSessions().first;
      final completed = sessions
          .where(
            (s) =>
                s.status == TrackingSessionStatus.completed &&
                isSessionValidForPersistence(s),
          )
          .toList(growable: false);

      final samples = <HikeSample>[];
      for (final s in completed) {
        List<TrackPoint> pts;
        try {
          pts = await repo.points(s.id);
        } catch (_) {
          pts = const <TrackPoint>[];
        }
        samples.add(HikeSample(session: s, points: pts));
      }

      final pinned = await _syncService.loadPinnedBadgeIds();
      final lastSyncedServerAt = await _syncService.loadLastSyncedServerAtUtc();
      final evaluated = AchievementEngine.evaluate(
        samples: samples,
        nowLocal: _nowProvider(),
        lastSyncedServerAtUtc: lastSyncedServerAt,
        pinnedBadgeIds: pinned,
        heightCm: BodyMetricsStore.instance.effectiveHeightCm,
      );

      _snapshot = evaluated;
      _cachedStreak = evaluated.streak;
      _loading = false;
      _error = null;
      await _syncService.saveCachedStreakSummary(evaluated.streak);
      notifyListeners();

      if (syncIfOnline) {
        unawaited(_syncInBackground(evaluated));
      }
    } catch (err) {
      if (kDebugMode) {
        debugPrint('[AchievementController] recompute failed: $err');
      }
      _loading = false;
      _error = 'Pencapaian lokal belum bisa dihitung saat ini.';
      notifyListeners();
    } finally {
      if (ownedDb != null) {
        DriftTrackingRepository.unregisterDatabase(ownedDb);
        await ownedDb.close();
      }
    }
  }

  Future<void> _syncInBackground(AchievementSnapshot snap) async {
    if (_syncing) return;
    _syncing = true;
    try {
      await _syncService.syncSnapshot(snap);
    } finally {
      _syncing = false;
    }
  }

  /// Dipanggil worker sinkronisasi saat perangkat kembali online.
  Future<void> syncWhenOnline({TrackingRepository? repositoryOverride}) async {
    if (_snapshot == null) {
      await recompute(
        syncIfOnline: true,
        repositoryOverride: repositoryOverride,
      );
      return;
    }
    await _syncInBackground(_snapshot!);
  }

  /// Sematkan atau lepas sematan lencana ke profil (maksimal 3 lencana terbuka).
  /// Mengembalikan pesan galat jika batas 3 tercapai atau lencana belum terbuka.
  Future<String?> togglePin(String badgeId) async {
    final current = _snapshot;
    if (current == null) return 'Data pencapaian belum siap.';

    EvaluatedBadge? target;
    for (final b in current.badges) {
      if (b.definition.id == badgeId) {
        target = b;
        break;
      }
    }
    if (target == null || !target.isUnlocked) {
      return 'Hanya lencana yang sudah terbuka yang bisa disematkan.';
    }

    final nextPins = List<String>.from(current.pinnedBadgeIds);
    if (nextPins.contains(badgeId)) {
      nextPins.remove(badgeId);
    } else {
      if (nextPins.length >= 3) {
        return 'Maksimal 3 lencana tersemat di profil. Lepas salah satu lebih dulu.';
      }
      nextPins.add(badgeId);
    }

    final updated = current.withPinnedIds(nextPins);
    _snapshot = updated;
    notifyListeners();

    final ok = await _syncService.patchPinnedBadges(updated.pinnedBadgeIds);
    if (!ok) {
      // Coba dorong snapshot lengkap bila server belum punya baris lencana tersebut.
      unawaited(_syncInBackground(updated));
    }
    return null;
  }
}
