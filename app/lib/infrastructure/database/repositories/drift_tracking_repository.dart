import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../../features/tracking/domain/session_distance_validator.dart';
import '../../../features/tracking/domain/track_point.dart';
import '../../../features/tracking/domain/tracking_repository.dart';
import '../../../features/tracking/domain/tracking_session.dart';
import '../../auth/active_account_scope.dart';
import '../app_database.dart';
import '../daos/tracking_dao.dart';

class DriftTrackingRepository implements TrackingRepository {
  DriftTrackingRepository(
    AppDatabase db, {
    String? Function()? ownerUserIdProvider,
    bool enforceAccountScope = true,
  })  : _db = db,
        _dao = TrackingDao(db),
        _ownerUserIdProvider =
            ownerUserIdProvider ?? ActiveAccountScope.currentUserId,
        _enforceAccountScope = enforceAccountScope {
    _openDatabases.add(db);
  }

  final AppDatabase _db;
  final TrackingDao _dao;
  final String? Function() _ownerUserIdProvider;
  final bool _enforceAccountScope;

  static final Set<AppDatabase> _openDatabases = <AppDatabase>{};

  /// Notifier reaktif lintas instance database/halaman yang bertambah setiap
  /// kali sesi disimpan, diselesaikan, atau dihapus.
  static final ValueNotifier<int> historyRevision = ValueNotifier<int>(0);

  /// Dipanggil saat sesi selesai/diubah (termasuk dari isolate foreground
  /// service Android) agar seluruh halaman seperti Beranda dan Profil langsung
  /// memuat ulang data terbaru tanpa perlu menutup aplikasi.
  static void notifyExternalChange() {
    historyRevision.value++;
    final stale = <AppDatabase>[];
    for (final db in _openDatabases) {
      try {
        db.notifyUpdates(<TableUpdate>{
          TableUpdate.onTable(db.sessions),
          TableUpdate.onTable(db.trackPoints),
        });
      } catch (_) {
        stale.add(db);
      }
    }
    _openDatabases.removeAll(stale);
  }

  /// Melepaskan referensi database saat halaman ditutup.
  static void unregisterDatabase(AppDatabase db) {
    _openDatabases.remove(db);
  }

  @override
  Future<void> saveSession(TrackingSession session) async {
    await _dao.upsertSession(
      SessionsCompanion.insert(
        id: session.id,
        startedAtUtc: session.startedAtUtc.toUtc(),
        endedAtUtc: Value(session.endedAtUtc?.toUtc()),
        groupId: Value(session.groupId),
        trailId: Value(session.trailId),
        distanceM: Value(session.distanceM),
        movingSeconds: Value(session.movingSeconds),
        elevationGainM: Value(session.elevationGainM),
        elevationLossM: Value(session.elevationLossM),
        status: Value(session.status.name),
      ),
    );
    await _upsertMetadata(session);
    notifyExternalChange();
  }

  static String? _normalizeOwner(String? owner) {
    final trimmed = owner?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  String? _activeOwner() => _normalizeOwner(_ownerUserIdProvider());

  bool _matchesActiveOwner(String? rowOwner) {
    if (!_enforceAccountScope) return true;
    final active = _activeOwner();
    final normalizedRowOwner = _normalizeOwner(rowOwner);
    if (active != null) {
      return normalizedRowOwner == active;
    }
    return normalizedRowOwner == null || normalizedRowOwner == 'guest';
  }

  Future<void> _upsertMetadata(TrackingSession session) async {
    final activityType = TrackingSession.normalizeActivityType(session.activityType);
    final source = TrackingSession.normalizeSource(session.source);
    final isStrava = source == TrackingSession.sourceStrava;
    final preserveTitle = !session.isJogging || isStrava;
    final owner = _normalizeOwner(session.ownerUserId) ?? _activeOwner();
    final localUuid = session.localUuid?.trim().isNotEmpty == true
        ? session.localUuid!.trim()
        : null;
    final syncStatus = switch (session.syncStatus) {
      TrackingSession.syncStatusSynced => TrackingSession.syncStatusSynced,
      TrackingSession.syncStatusFailed => TrackingSession.syncStatusFailed,
      _ => TrackingSession.syncStatusPending,
    };
    final mountainId = session.mountainId?.trim().isNotEmpty == true
        ? session.mountainId!.trim()
        : null;
    final rawMaxEle = session.maxElevationM;
    final maxElevationM = !session.isJogging &&
            rawMaxEle != null &&
            rawMaxEle.isFinite &&
            rawMaxEle > 0
        ? rawMaxEle
        : null;
    final rawCalories = session.caloriesKcal;
    final caloriesKcal =
        rawCalories != null && rawCalories.isFinite && rawCalories >= 0
            ? rawCalories
            : null;
    final rawSteps = session.steps;
    final steps = rawSteps != null && rawSteps >= 0 ? rawSteps : null;
    double? finitePositive(double? v) =>
        !session.isJogging && v != null && v.isFinite && v >= 0 ? v : null;
    final trailDistanceM = finitePositive(session.trailDistanceM);
    final startDistanceM = finitePositive(session.startDistanceM);
    final summitDistanceM = finitePositive(session.summitDistanceM);
    final startToleranceM = finitePositive(session.startToleranceM);
    final summitToleranceM = finitePositive(session.summitToleranceM);
    final leaderboardEligible =
        (!session.isJogging && !isStrava && session.leaderboardEligible) ? 1 : 0;
    final offlineMapDownloaded =
        (!session.isJogging && session.offlineMapDownloaded) ? 1 : 0;
    final offlineDurationSeconds =
        session.offlineDurationSeconds > 0 ? session.offlineDurationSeconds : 0;
    final backtrackingSeconds =
        (!session.isJogging && session.backtrackingSeconds > 0)
            ? session.backtrackingSeconds
            : 0;
    final monotonicMovingSeconds =
        (session.monotonicMovingSeconds != null &&
                session.monotonicMovingSeconds! > 0)
            ? session.monotonicMovingSeconds
            : null;
    try {
      await _db.customStatement(
        '''
        INSERT INTO session_metadata (
          session_id, reached_summit, mountain_name, trail_name, activity_type,
          source, owner_user_id, local_uuid, sync_status, mountain_id,
          max_elevation_m, calories_kcal, steps, trail_distance_m,
          start_distance_m, summit_distance_m, start_tolerance_m,
          summit_tolerance_m, leaderboard_eligible, offline_map_downloaded,
          offline_duration_seconds, backtracking_seconds, monotonic_moving_seconds
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(session_id) DO UPDATE SET
          reached_summit = CASE WHEN excluded.activity_type = 'jogging' OR excluded.source = 'strava' THEN 0 WHEN excluded.reached_summit = 1 THEN 1 ELSE session_metadata.reached_summit END,
          mountain_name = CASE WHEN excluded.activity_type = 'jogging' THEN NULL ELSE COALESCE(excluded.mountain_name, session_metadata.mountain_name) END,
          trail_name = CASE WHEN excluded.activity_type = 'jogging' AND excluded.source != 'strava' THEN NULL ELSE COALESCE(excluded.trail_name, session_metadata.trail_name) END,
          activity_type = CASE WHEN excluded.activity_type = 'jogging' THEN 'jogging' ELSE session_metadata.activity_type END,
          source = COALESCE(NULLIF(excluded.source, ''), session_metadata.source),
          owner_user_id = COALESCE(excluded.owner_user_id, session_metadata.owner_user_id),
          local_uuid = COALESCE(session_metadata.local_uuid, excluded.local_uuid),
          sync_status = CASE
            WHEN excluded.sync_status = 'synced' THEN 'synced'
            WHEN excluded.sync_status IN ('pending', 'failed') THEN excluded.sync_status
            ELSE COALESCE(session_metadata.sync_status, 'pending')
          END,
          mountain_id = COALESCE(excluded.mountain_id, session_metadata.mountain_id),
          max_elevation_m = CASE
            WHEN excluded.activity_type = 'jogging' THEN NULL
            WHEN excluded.max_elevation_m IS NOT NULL AND (
              session_metadata.max_elevation_m IS NULL OR
              excluded.max_elevation_m > session_metadata.max_elevation_m
            ) THEN excluded.max_elevation_m
            ELSE session_metadata.max_elevation_m
          END,
          calories_kcal = COALESCE(excluded.calories_kcal, session_metadata.calories_kcal),
          steps = COALESCE(excluded.steps, session_metadata.steps),
          trail_distance_m = CASE WHEN excluded.activity_type = 'jogging' THEN NULL ELSE COALESCE(excluded.trail_distance_m, session_metadata.trail_distance_m) END,
          start_distance_m = CASE WHEN excluded.activity_type = 'jogging' THEN NULL ELSE COALESCE(excluded.start_distance_m, session_metadata.start_distance_m) END,
          summit_distance_m = CASE WHEN excluded.activity_type = 'jogging' THEN NULL ELSE COALESCE(excluded.summit_distance_m, session_metadata.summit_distance_m) END,
          start_tolerance_m = CASE WHEN excluded.activity_type = 'jogging' THEN NULL ELSE COALESCE(excluded.start_tolerance_m, session_metadata.start_tolerance_m) END,
          summit_tolerance_m = CASE WHEN excluded.activity_type = 'jogging' THEN NULL ELSE COALESCE(excluded.summit_tolerance_m, session_metadata.summit_tolerance_m) END,
          leaderboard_eligible = CASE WHEN excluded.activity_type = 'jogging' OR excluded.source = 'strava' THEN 0 WHEN excluded.leaderboard_eligible = 1 THEN 1 ELSE session_metadata.leaderboard_eligible END,
          offline_map_downloaded = CASE WHEN excluded.offline_map_downloaded = 1 THEN 1 ELSE session_metadata.offline_map_downloaded END,
          offline_duration_seconds = MAX(COALESCE(session_metadata.offline_duration_seconds, 0), excluded.offline_duration_seconds),
          backtracking_seconds = MAX(COALESCE(session_metadata.backtracking_seconds, 0), excluded.backtracking_seconds),
          monotonic_moving_seconds = COALESCE(excluded.monotonic_moving_seconds, session_metadata.monotonic_moving_seconds)
        ''',
        <Object?>[
          session.id,
          (session.isJogging || isStrava) ? 0 : (session.reachedSummit ? 1 : 0),
          session.isJogging ? null : session.mountainName,
          preserveTitle ? session.trailName : null,
          activityType,
          source,
          owner,
          localUuid,
          syncStatus,
          mountainId,
          maxElevationM,
          caloriesKcal,
          steps,
          trailDistanceM,
          startDistanceM,
          summitDistanceM,
          startToleranceM,
          summitToleranceM,
          leaderboardEligible,
          offlineMapDownloaded,
          offlineDurationSeconds,
          backtrackingSeconds,
          monotonicMovingSeconds,
        ],
      );
    } catch (_) {
      // Tabel metadata mungkin belum tersedia di skema uji khusus.
    }
  }

  Future<Map<String, _SessionMeta>> _loadAllMetadata() async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT session_id, reached_summit, mountain_name, trail_name, '
            'activity_type, source, owner_user_id, local_uuid, sync_status, '
            'mountain_id, max_elevation_m, calories_kcal, steps, '
            'trail_distance_m, start_distance_m, summit_distance_m, '
            'start_tolerance_m, summit_tolerance_m, leaderboard_eligible, '
            'offline_map_downloaded, offline_duration_seconds, '
            'backtracking_seconds, monotonic_moving_seconds '
            'FROM session_metadata',
          )
          .get();
      return <String, _SessionMeta>{
        for (final row in rows)
          row.read<String>('session_id'): _SessionMeta(
            reachedSummit: row.read<int>('reached_summit') == 1,
            mountainName: row.readNullable<String>('mountain_name'),
            trailName: row.readNullable<String>('trail_name'),
            activityType: TrackingSession.normalizeActivityType(
              row.readNullable<String>('activity_type'),
            ),
            source: TrackingSession.normalizeSource(
              row.readNullable<String>('source'),
            ),
            ownerUserId: _normalizeOwner(row.readNullable<String>('owner_user_id')),
            localUuid: row.readNullable<String>('local_uuid'),
            syncStatus: row.readNullable<String>('sync_status') ??
                TrackingSession.syncStatusPending,
            mountainId: row.readNullable<String>('mountain_id'),
            maxElevationM: row.readNullable<double>('max_elevation_m'),
            caloriesKcal: row.readNullable<double>('calories_kcal'),
            steps: row.readNullable<int>('steps'),
            trailDistanceM: row.readNullable<double>('trail_distance_m'),
            startDistanceM: row.readNullable<double>('start_distance_m'),
            summitDistanceM: row.readNullable<double>('summit_distance_m'),
            startToleranceM: row.readNullable<double>('start_tolerance_m'),
            summitToleranceM: row.readNullable<double>('summit_tolerance_m'),
            leaderboardEligible:
                (row.readNullable<int>('leaderboard_eligible') ?? 0) == 1,
            offlineMapDownloaded:
                (row.readNullable<int>('offline_map_downloaded') ?? 0) == 1,
            offlineDurationSeconds:
                row.readNullable<int>('offline_duration_seconds') ?? 0,
            backtrackingSeconds:
                row.readNullable<int>('backtracking_seconds') ?? 0,
            monotonicMovingSeconds:
                row.readNullable<int>('monotonic_moving_seconds'),
          ),
      };
    } catch (_) {
      return const <String, _SessionMeta>{};
    }
  }

  Future<_SessionMeta?> _loadMetadata(String sessionId) async {
    try {
      final row = await _db
          .customSelect(
            'SELECT reached_summit, mountain_name, trail_name, activity_type, '
            'source, owner_user_id, local_uuid, sync_status, mountain_id, '
            'max_elevation_m, calories_kcal, steps, trail_distance_m, '
            'start_distance_m, summit_distance_m, start_tolerance_m, '
            'summit_tolerance_m, leaderboard_eligible, offline_map_downloaded, '
            'offline_duration_seconds, backtracking_seconds, monotonic_moving_seconds '
            'FROM session_metadata WHERE session_id = ?',
            variables: <Variable<Object>>[Variable.withString(sessionId)],
          )
          .getSingleOrNull();
      if (row == null) return null;
      return _SessionMeta(
        reachedSummit: row.read<int>('reached_summit') == 1,
        mountainName: row.readNullable<String>('mountain_name'),
        trailName: row.readNullable<String>('trail_name'),
        activityType: TrackingSession.normalizeActivityType(
          row.readNullable<String>('activity_type'),
        ),
        source: TrackingSession.normalizeSource(
          row.readNullable<String>('source'),
        ),
        ownerUserId: _normalizeOwner(row.readNullable<String>('owner_user_id')),
        localUuid: row.readNullable<String>('local_uuid'),
        syncStatus: row.readNullable<String>('sync_status') ??
            TrackingSession.syncStatusPending,
        mountainId: row.readNullable<String>('mountain_id'),
        maxElevationM: row.readNullable<double>('max_elevation_m'),
        caloriesKcal: row.readNullable<double>('calories_kcal'),
        steps: row.readNullable<int>('steps'),
        trailDistanceM: row.readNullable<double>('trail_distance_m'),
        startDistanceM: row.readNullable<double>('start_distance_m'),
        summitDistanceM: row.readNullable<double>('summit_distance_m'),
        startToleranceM: row.readNullable<double>('start_tolerance_m'),
        summitToleranceM: row.readNullable<double>('summit_tolerance_m'),
        leaderboardEligible:
            (row.readNullable<int>('leaderboard_eligible') ?? 0) == 1,
        offlineMapDownloaded:
            (row.readNullable<int>('offline_map_downloaded') ?? 0) == 1,
        offlineDurationSeconds:
            row.readNullable<int>('offline_duration_seconds') ?? 0,
        backtrackingSeconds:
            row.readNullable<int>('backtracking_seconds') ?? 0,
        monotonicMovingSeconds:
            row.readNullable<int>('monotonic_moving_seconds'),
      );
    } catch (_) {
      return null;
    }
  }

  /// Mengembalikan sesi selesai yang masih menunggu atau gagal sinkronisasi.
  ///
  /// Sesi impor Strava disinkronkan melalui endpoint `/v1/strava/import`,
  /// sehingga tidak pernah ikut antrean `/v1/hikes/sync`.
  Future<List<TrackingSession>> pendingSyncSessions({
    bool includeFailed = false,
  }) async {
    final all = await watchSessions().first;
    final pending = all
        .where(
          (s) =>
              s.status == TrackingSessionStatus.completed &&
              !s.isStravaImport &&
              isSessionValidForPersistence(s) &&
              s.syncStatus != TrackingSession.syncStatusSynced &&
              (includeFailed || s.syncStatus != TrackingSession.syncStatusFailed),
        )
        .toList(growable: false)
      ..sort((a, b) => a.startedAtUtc.compareTo(b.startedAtUtc));
    return pending;
  }

  /// Menyimpan sesi hasil impor Strava beserta titik rutenya secara atomik.
  Future<void> saveImportedSession(
    TrackingSession session,
    List<TrackPoint> points,
  ) async {
    await _db.transaction(() async {
      await _dao.upsertSession(
        SessionsCompanion.insert(
          id: session.id,
          startedAtUtc: session.startedAtUtc.toUtc(),
          endedAtUtc: Value(session.endedAtUtc?.toUtc()),
          groupId: Value(session.groupId),
          trailId: Value(session.trailId),
          distanceM: Value(session.distanceM),
          movingSeconds: Value(session.movingSeconds),
          elevationGainM: Value(session.elevationGainM),
          elevationLossM: Value(session.elevationLossM),
          status: Value(session.status.name),
        ),
      );
      await _upsertMetadata(session);
      await clearPoints(session.id);
      for (final point in points) {
        await addPoint(session.id, point);
      }
    });
    notifyExternalChange();
  }

  /// Mengaitkan sesi selesai tanpa pemilik (`NULL` / `'guest'`) atau tanpa baris
  /// `session_metadata` ke akun aktif saat sinkronisasi berjalan.
  Future<void> claimUnownedCompletedSessions() async {
    final active = _activeOwner();
    if (active == null) return;
    try {
      await _db.customStatement(
        '''
        INSERT OR IGNORE INTO session_metadata (
          session_id, reached_summit, activity_type, source,
          owner_user_id, local_uuid, sync_status, leaderboard_eligible
        )
        SELECT s.id, 0, 'hiking', 'hiqeo', ?, s.id, 'pending', 0
        FROM sessions s
        LEFT JOIN session_metadata m ON m.session_id = s.id
        WHERE s.status = 'completed' AND m.session_id IS NULL
        ''',
        <Object?>[active],
      );
      await _db.customStatement(
        '''
        UPDATE session_metadata
        SET owner_user_id = ?
        WHERE (owner_user_id IS NULL OR TRIM(owner_user_id) = '' OR LOWER(TRIM(owner_user_id)) = 'guest')
          AND source != 'strava'
        ''',
        <Object?>[active],
      );
    } catch (_) {}
  }

  /// Mengembalikan sesi `failed` milik akun aktif ke status `pending` untuk retry manual.
  Future<void> resetFailedToPending() async {
    final active = _activeOwner();
    if (active == null) return;
    try {
      await _db.customStatement(
        '''
        UPDATE session_metadata
        SET sync_status = 'pending'
        WHERE owner_user_id = ?
          AND sync_status = 'failed'
        ''',
        <Object?>[active],
      );
      notifyExternalChange();
    } catch (_) {}
  }

  /// Menandai sesi gagal permanen agar tidak menghambat sesi valid berikutnya,
  /// namun tetap terlihat di banner Retry hingga dicoba ulang user.
  Future<void> markSessionFailed(
    String sessionId, {
    String? localUuid,
  }) async {
    try {
      await _db.customStatement(
        '''
        UPDATE session_metadata
        SET sync_status = 'failed',
            local_uuid = COALESCE(local_uuid, ?)
        WHERE session_id = ?
        ''',
        <Object?>[localUuid, sessionId],
      );
      notifyExternalChange();
    } catch (_) {}
  }

  /// Menandai sesi sudah tersinkron ke server TANPA menghapus salinan lokal.
  Future<void> markSessionSynced(
    String sessionId, {
    DateTime? syncedAtUtc,
    String? localUuid,
  }) async {
    final nowMs =
        (syncedAtUtc ?? DateTime.now().toUtc()).millisecondsSinceEpoch;
    try {
      await _db.customStatement(
        '''
        UPDATE session_metadata
        SET sync_status = 'synced',
            synced_at_utc = ?,
            local_uuid = COALESCE(local_uuid, ?)
        WHERE session_id = ?
        ''',
        <Object?>[nowMs, localUuid, sessionId],
      );
      notifyExternalChange();
    } catch (_) {}
  }

  /// Memastikan sesi tercatat sebagai `pending` dengan [localUuid] unik.
  Future<void> markSessionPending(
    String sessionId, {
    required String localUuid,
  }) async {
    try {
      await _db.customStatement(
        '''
        UPDATE session_metadata
        SET sync_status = 'pending',
            local_uuid = COALESCE(local_uuid, ?)
        WHERE session_id = ?
        ''',
        <Object?>[localUuid, sessionId],
      );
    } catch (_) {}
  }

  @override
  Future<TrackingSession?> findSession(String id) async {
    final row = await _dao.sessionById(id);
    if (row == null) return null;
    final meta = await _loadMetadata(id);
    if (!_matchesActiveOwner(meta?.ownerUserId)) return null;
    return _toSession(row, meta);
  }

  @override
  Future<TrackingSession?> findActiveSession() async {
    final row = await _dao.activeSession();
    if (row == null) return null;
    final meta = await _loadMetadata(row.id);
    if (_matchesActiveOwner(meta?.ownerUserId)) {
      return _toSession(row, meta);
    }
    // Cek bila ada sesi aktif lain yang memang milik akun aktif.
    final all = await watchSessions().first;
    for (final s in all) {
      if (s.status == TrackingSessionStatus.active) return s;
    }
    return null;
  }

  @override
  Stream<List<TrackingSession>> watchSessions() =>
      _dao.watchSessions().asyncMap((rows) async {
        final metas = await _loadAllMetadata();
        return rows
            .where((row) => _matchesActiveOwner(metas[row.id]?.ownerUserId))
            .map((row) => _toSession(row, metas[row.id]))
            .toList(growable: false);
      });

  @override
  Future<void> deleteSession(String id) async {
    await _dao.deleteSession(id);
    try {
      await _db.customStatement(
        'DELETE FROM session_metadata WHERE session_id = ?',
        <Object?>[id],
      );
    } catch (_) {}
    notifyExternalChange();
  }

  /// Menghapus sesi aktif/tidak valid secara bersih tanpa memicu `historyRevision`
  /// agar Streak, Lencana, Analitik, dan kartu Ringkasan Terakhir tidak terpicu.
  Future<void> discardSession(String id) async {
    await _dao.deletePoints(id);
    await _dao.deleteSession(id);
    try {
      await _db.customStatement(
        'DELETE FROM session_metadata WHERE session_id = ?',
        <Object?>[id],
      );
    } catch (_) {}
  }

  void disposeDatabaseRegistration() {
    unregisterDatabase(_db);
  }

  @override
  Future<void> addPoint(String sessionId, TrackPoint point) => _dao.insertPoint(
        TrackPointsCompanion.insert(
          sessionId: sessionId,
          lat: point.lat,
          lon: point.lon,
          altitudeM: Value(point.altitudeM),
          accuracyM: point.accuracyM,
          speedMps: Value(point.speedMps),
          recordedAtUtc: point.timestampUtc.toUtc(),
        ),
      );

  @override
  Future<void> clearPoints(String sessionId) async {
    await _dao.deletePoints(sessionId);
    notifyExternalChange();
  }

  @override
  Future<List<TrackPoint>> points(String sessionId) async {
    final rows = await _dao.points(sessionId);
    return rows.map(_toPoint).toList(growable: false);
  }

  @override
  Future<TrackPoint?> latestPoint(String sessionId) async {
    final row = await _dao.latestPoint(sessionId);
    return row == null ? null : _toPoint(row);
  }

  TrackingSession _toSession(SessionRow row, [_SessionMeta? meta]) =>
      TrackingSession(
        id: row.id,
        startedAtUtc: row.startedAtUtc,
        endedAtUtc: row.endedAtUtc,
        groupId: row.groupId,
        trailId: row.trailId,
        distanceM: row.distanceM,
        movingSeconds: row.movingSeconds,
        elevationGainM: row.elevationGainM,
        elevationLossM: row.elevationLossM,
        status: _statusFromDb(row.status),
        reachedSummit: meta?.reachedSummit ?? false,
        mountainName: meta?.mountainName,
        trailName: meta?.trailName,
        activityType: meta?.activityType ?? TrackingSession.activityHiking,
        source: meta?.source ?? TrackingSession.sourceHiqeo,
        ownerUserId: meta?.ownerUserId,
        localUuid: meta?.localUuid,
        syncStatus: meta?.syncStatus ?? TrackingSession.syncStatusPending,
        mountainId: meta?.mountainId,
        maxElevationM: meta?.maxElevationM,
        caloriesKcal: meta?.caloriesKcal,
        steps: meta?.steps,
        trailDistanceM: meta?.trailDistanceM,
        startDistanceM: meta?.startDistanceM,
        summitDistanceM: meta?.summitDistanceM,
        startToleranceM: meta?.startToleranceM,
        summitToleranceM: meta?.summitToleranceM,
        leaderboardEligible: meta?.leaderboardEligible ?? false,
        offlineMapDownloaded: meta?.offlineMapDownloaded ?? false,
        offlineDurationSeconds: meta?.offlineDurationSeconds ?? 0,
        backtrackingSeconds: meta?.backtrackingSeconds ?? 0,
        monotonicMovingSeconds: meta?.monotonicMovingSeconds,
      );

  TrackPoint _toPoint(TrackPointRow row) => TrackPoint(
        lat: row.lat,
        lon: row.lon,
        timestampUtc: row.recordedAtUtc,
        accuracyM: row.accuracyM,
        altitudeM: row.altitudeM,
        speedMps: row.speedMps,
      );

  TrackingSessionStatus _statusFromDb(String value) => switch (value) {
        'active' => TrackingSessionStatus.active,
        'completed' => TrackingSessionStatus.completed,
        _ => throw StateError('Status sesi tidak dikenal: $value'),
      };
}

class _SessionMeta {
  const _SessionMeta({
    required this.reachedSummit,
    this.mountainName,
    this.trailName,
    this.activityType = TrackingSession.activityHiking,
    this.source = TrackingSession.sourceHiqeo,
    this.ownerUserId,
    this.localUuid,
    this.syncStatus = TrackingSession.syncStatusPending,
    this.mountainId,
    this.maxElevationM,
    this.caloriesKcal,
    this.steps,
    this.trailDistanceM,
    this.startDistanceM,
    this.summitDistanceM,
    this.startToleranceM,
    this.summitToleranceM,
    this.leaderboardEligible = false,
    this.offlineMapDownloaded = false,
    this.offlineDurationSeconds = 0,
    this.backtrackingSeconds = 0,
    this.monotonicMovingSeconds,
  });

  final bool reachedSummit;
  final String? mountainName;
  final String? trailName;
  final String activityType;
  final String source;
  final String? ownerUserId;
  final String? localUuid;
  final String syncStatus;
  final String? mountainId;
  final double? maxElevationM;
  final double? caloriesKcal;
  final int? steps;
  final double? trailDistanceM;
  final double? startDistanceM;
  final double? summitDistanceM;
  final double? startToleranceM;
  final double? summitToleranceM;
  final bool leaderboardEligible;
  final bool offlineMapDownloaded;
  final int offlineDurationSeconds;
  final int backtrackingSeconds;
  final int? monotonicMovingSeconds;
}
