import 'dart:async';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/utils/connectivity_utils.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../../infrastructure/supabase/supabase_services.dart';
import '../../plus/domain/cloud_backup_bundle.dart';
import '../../plus/infrastructure/supabase_cloud_backup_service.dart';
import '../domain/track_point.dart';
import '../domain/tracking_session.dart';

/// Menghasilkan UUID v4 acak RFC 4122 menggunakan RNG kriptografis.
String generateLocalUuid([math.Random? random]) {
  final rng = random ?? math.Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) => bytes
      .sublist(start, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

typedef HikeRemoteUpsertFn = Future<void> Function(
  TrackingSession session,
  List<TrackPoint> points,
);

typedef HikeRemoteFetchFn = Future<List<Map<String, dynamic>>> Function(
  String userId,
);

/// Outbox & hydration worker untuk riwayat pendakian & jogging (offline-first).
///
/// Sesi selesai selalu disimpan lebih dulu ke SQLite lokal dengan status
/// `'pending'` dan `localUuid` unik. Saat jaringan online (startup, resume,
/// login, sebelum logout, atau transisi `connectivity_plus`), worker mendorong
/// entri `pending` dengan idempotent `upsert` ke `public.hike_sessions` dan
/// menarik riwayat cloud yang belum ada ke SQLite tanpa menghapus salinan lokal.
class HikeSyncOutboxWorker {
  HikeSyncOutboxWorker({
    DriftTrackingRepository? repository,
    HikeRemoteUpsertFn? remoteUpsert,
    HikeRemoteFetchFn? remoteFetch,
    Stream<List<ConnectivityResult>>? connectivityStream,
    Future<List<ConnectivityResult>> Function()? checkConnectivity,
  })  : _repository = repository,
        _remoteUpsert = remoteUpsert,
        _remoteFetch = remoteFetch,
        _connectivityStream = connectivityStream,
        _checkConnectivity = checkConnectivity;

  static final HikeSyncOutboxWorker instance = HikeSyncOutboxWorker();

  static const List<Duration> _retryDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  final DriftTrackingRepository? _repository;
  final HikeRemoteUpsertFn? _remoteUpsert;
  final HikeRemoteFetchFn? _remoteFetch;
  final Stream<List<ConnectivityResult>>? _connectivityStream;
  final Future<List<ConnectivityResult>> Function()? _checkConnectivity;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _retryTimer;
  bool _flushing = false;
  bool _pulling = false;
  bool _needsAnotherPass = false;
  int _consecutiveFailures = 0;

  /// Pesan galat sinkronisasi terakhir agar bisa didiagnosis tanpa crash UI.
  String? lastSyncError;

  /// Mendengarkan perubahan jaringan untuk menyinkronkan antrean `pending` & menarik riwayat cloud.
  void startConnectivityAutoSync() {
    if (_connectivitySub != null) return;
    try {
      final stream = _connectivityStream ?? Connectivity().onConnectivityChanged;
      _connectivitySub = stream.listen(
        (results) {
          if (hasInternetTransport(results)) {
            unawaited(syncBidirectional());
          }
        },
        onError: (_) {},
      );
    } catch (_) {
      // Abaikan bila plugin connectivity tidak aktif di lingkungan uji.
    }
  }

  /// Menjalankan push outbox `pending` diikuti pull cloud->lokal secara berurutan.
  Future<({int pushed, int pulled})> syncBidirectional({
    DriftTrackingRepository? repositoryOverride,
  }) async {
    final pushed = await flushPending(repositoryOverride: repositoryOverride);
    final pulled = await pullFromCloud(repositoryOverride: repositoryOverride);
    return (pushed: pushed, pulled: pulled);
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    final idx = math.min(_consecutiveFailures, _retryDelays.length - 1);
    _retryTimer = Timer(_retryDelays[idx], () {
      _retryTimer = null;
      unawaited(flushPending());
    });
  }

  DriftTrackingRepository _openDefaultRepo(AppDatabase db) =>
      DriftTrackingRepository(
        db,
        ownerUserIdProvider: () =>
            SupabaseServices.clientOrNull?.auth.currentUser?.id,
      );

  /// Mengembalikan jumlah sesi pendakian lokal yang masih berstatus `pending`.
  Future<int> pendingHikingCount({
    DriftTrackingRepository? repositoryOverride,
  }) async {
    AppDatabase? ownedDb;
    var repo = repositoryOverride ?? _repository;
    try {
      if (repo == null) {
        final file = await defaultAppDatabaseFile();
        ownedDb = openAppDatabase(file);
        repo = _openDefaultRepo(ownedDb);
      }
      final pending = await repo.pendingSyncSessions();
      return pending.where((s) => !s.isJogging).length;
    } catch (_) {
      return 0;
    } finally {
      if (ownedDb != null) {
        DriftTrackingRepository.unregisterDatabase(ownedDb);
        await ownedDb.close();
      }
    }
  }

  /// Mendorong seluruh sesi `pending` ke Supabase secara idempoten.
  Future<int> flushPending({
    DriftTrackingRepository? repositoryOverride,
  }) async {
    if (_flushing) {
      _needsAnotherPass = true;
      return 0;
    }
    _flushing = true;
    var syncedTotal = 0;

    try {
      do {
        _needsAnotherPass = false;
        if (!await _isOnline()) break;
        if (_remoteUpsert == null &&
            SupabaseServices.clientOrNull?.auth.currentUser == null) {
          break;
        }

        AppDatabase? ownedDb;
        var repo = repositoryOverride ?? _repository;
        var hadFailure = false;
        try {
          if (repo == null) {
            final file = await defaultAppDatabaseFile();
            ownedDb = openAppDatabase(file);
            repo = _openDefaultRepo(ownedDb);
          }

          final pending = await repo.pendingSyncSessions();
          if (pending.isEmpty) {
            _consecutiveFailures = 0;
            _retryTimer?.cancel();
            _retryTimer = null;
            lastSyncError = null;
            continue;
          }

          final upsert = _remoteUpsert ??
              (TrackingSession s, List<TrackPoint> pts) =>
                  _defaultSupabaseUpsert(s, pts, repo!);

          for (final session in pending) {
            try {
              final pts = await repo.points(session.id);
              await upsert(session, pts);
              await repo.markSessionSynced(
                session.id,
                localUuid: session.effectiveLocalUuid,
              );
              syncedTotal++;
              lastSyncError = null;
            } catch (error, stackTrace) {
              hadFailure = true;
              lastSyncError = error.toString();
              if (kDebugMode) {
                debugPrint('HikeSyncOutboxWorker flush failed: $error');
              }
              unawaited(
                HiqeoMonitoring.captureException(
                  error,
                  stackTrace,
                  context: 'tracking_outbox.flush_session',
                  extras: <String, Object?>{
                    'session_id': session.id,
                    'local_uuid': session.effectiveLocalUuid,
                  },
                ),
              );
            }
          }

          if (hadFailure) {
            _consecutiveFailures++;
            _scheduleRetry();
          } else {
            _consecutiveFailures = 0;
            _retryTimer?.cancel();
            _retryTimer = null;
          }
        } catch (error, stackTrace) {
          lastSyncError = error.toString();
          _consecutiveFailures++;
          _scheduleRetry();
          unawaited(
            HiqeoMonitoring.captureException(
              error,
              stackTrace,
              context: 'tracking_outbox.flush_pending',
            ),
          );
        } finally {
          if (ownedDb != null) {
            DriftTrackingRepository.unregisterDatabase(ownedDb);
            await ownedDb.close();
          }
        }
      } while (_needsAnotherPass);
    } finally {
      _flushing = false;
    }

    return syncedTotal;
  }

  /// Menarik seluruh riwayat pendakian & jogging milik akun aktif dari
  /// `public.hike_sessions` ke SQLite lokal secara idempoten (setelah login
  /// atau reinstall).
  Future<int> pullFromCloud({
    DriftTrackingRepository? repositoryOverride,
    String? userIdOverride,
  }) async {
    if (_pulling) return 0;
    if (!await _isOnline()) return 0;

    final userId = userIdOverride ??
        SupabaseServices.clientOrNull?.auth.currentUser?.id;
    if (userId == null || userId.trim().isEmpty) return 0;
    if (_remoteFetch == null && SupabaseServices.clientOrNull == null) {
      return 0;
    }

    _pulling = true;
    AppDatabase? ownedDb;
    var importedOrUpdated = 0;
    try {
      var repo = repositoryOverride ?? _repository;
      if (repo == null) {
        final file = await defaultAppDatabaseFile();
        ownedDb = openAppDatabase(file);
        repo = DriftTrackingRepository(
          ownedDb,
          ownerUserIdProvider: () => userId,
        );
      }

      final remoteRows = _remoteFetch != null
          ? await _remoteFetch(userId)
          : await _defaultSupabaseFetch(userId);
      if (remoteRows.isEmpty) return 0;

      final localSessions = await repo.watchSessions().first;
      final byId = <String, TrackingSession>{
        for (final s in localSessions) ...<String, TrackingSession>{
          s.id: s,
          s.effectiveLocalUuid: s,
        },
      };

      for (final raw in remoteRows) {
        final session = _sessionFromRemoteRow(raw, ownerUserId: userId);
        if (session == null) continue;

        final existing = byId[session.id] ??
            byId[session.effectiveLocalUuid] ??
            _findMatchingSession(localSessions, session);

        if (existing == null) {
          await repo.saveSession(session);
          final encodedPoly = raw['route_polyline_b64']?.toString();
          if (encodedPoly != null && encodedPoly.trim().isNotEmpty) {
            final points = decodeSimplifiedRoutePolyline(
              encodedPoly,
              startedAtUtc: session.startedAtUtc,
            );
            for (final pt in points) {
              await repo.addPoint(session.id, pt);
            }
          }
          importedOrUpdated++;
          continue;
        }

        // Lengkapi metadata lokal bila cloud memiliki detail gunung / puncak lebih lengkap.
        final mergedReached = existing.isJogging
            ? false
            : (existing.reachedSummit || session.reachedSummit);
        final mergedMountainName = existing.mountainName?.trim().isNotEmpty == true
            ? existing.mountainName
            : session.mountainName;
        final mergedMountainId = existing.mountainId?.trim().isNotEmpty == true
            ? existing.mountainId
            : session.mountainId;
        final mergedTrailName = existing.trailName?.trim().isNotEmpty == true
            ? existing.trailName
            : session.trailName;
        final mergedMaxEle = _maxNullable(
          existing.maxElevationM,
          session.maxElevationM,
        );
        final needsUpdate = mergedReached != existing.reachedSummit ||
            mergedMountainName != existing.mountainName ||
            mergedMountainId != existing.mountainId ||
            mergedTrailName != existing.trailName ||
            mergedMaxEle != existing.maxElevationM ||
            existing.syncStatus != TrackingSession.syncStatusSynced;
        if (needsUpdate) {
          await repo.saveSession(
            existing.copyWith(
              reachedSummit: mergedReached,
              mountainId: mergedMountainId,
              mountainName: mergedMountainName,
              trailName: mergedTrailName,
              maxElevationM: mergedMaxEle,
              ownerUserId: userId,
              localUuid: existing.effectiveLocalUuid,
              syncStatus: TrackingSession.syncStatusSynced,
            ),
          );
          importedOrUpdated++;
        }
      }

      if (importedOrUpdated > 0) {
        DriftTrackingRepository.notifyExternalChange();
      }
    } catch (error, stackTrace) {
      lastSyncError = error.toString();
      if (kDebugMode) {
        debugPrint('HikeSyncOutboxWorker pullFromCloud failed: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'tracking_outbox.pull_cloud',
        ),
      );
    } finally {
      _pulling = false;
      if (ownedDb != null) {
        DriftTrackingRepository.unregisterDatabase(ownedDb);
        await ownedDb.close();
      }
    }
    return importedOrUpdated;
  }

  static TrackingSession? _findMatchingSession(
    List<TrackingSession> local,
    TrackingSession remote,
  ) {
    for (final s in local) {
      final deltaSec = s.startedAtUtc
          .toUtc()
          .difference(remote.startedAtUtc.toUtc())
          .inSeconds
          .abs();
      if (deltaSec <= 5 &&
          (s.movingSeconds - remote.movingSeconds).abs() <= 5) {
        return s;
      }
    }
    return null;
  }

  static double? _maxNullable(double? a, double? b) {
    final validA = a != null && a.isFinite && a > 0 ? a : null;
    final validB = b != null && b.isFinite && b > 0 ? b : null;
    if (validA == null) return validB;
    if (validB == null) return validA;
    return math.max(validA, validB);
  }

  static TrackingSession? _sessionFromRemoteRow(
    Map<String, dynamic> raw, {
    required String ownerUserId,
  }) {
    final id = raw['id']?.toString().trim() ?? '';
    final localUuid = raw['local_uuid']?.toString().trim();
    final effectiveId = id.isNotEmpty ? id : (localUuid ?? '');
    if (effectiveId.isEmpty) return null;

    final startedAt =
        DateTime.tryParse(raw['started_at']?.toString() ?? '')?.toUtc();
    if (startedAt == null) return null;
    final endedAt =
        DateTime.tryParse(raw['ended_at']?.toString() ?? '')?.toUtc();
    final activity = TrackingSession.normalizeActivityType(
      raw['activity_type']?.toString(),
    );
    final isJogging = activity == TrackingSession.activityJogging;
    final rawMaxEle = (raw['max_elevation_m'] as num?)?.toDouble();

    return TrackingSession(
      id: effectiveId,
      startedAtUtc: startedAt,
      endedAtUtc: endedAt ?? startedAt,
      trailId: raw['trail_id']?.toString(),
      distanceM: (raw['distance_m'] as num?)?.toDouble() ?? 0,
      movingSeconds: (raw['moving_seconds'] as num?)?.toInt() ?? 0,
      elevationGainM: (raw['elevation_gain_m'] as num?)?.toDouble() ?? 0,
      elevationLossM: (raw['elevation_loss_m'] as num?)?.toDouble() ?? 0,
      status: TrackingSessionStatus.completed,
      reachedSummit: !isJogging && raw['reached_summit'] == true,
      mountainId: isJogging ? null : raw['mountain_id']?.toString(),
      mountainName: isJogging ? null : raw['mountain_name']?.toString(),
      trailName: isJogging ? null : raw['trail_name']?.toString(),
      activityType: activity,
      ownerUserId: ownerUserId,
      localUuid: (localUuid != null && localUuid.isNotEmpty)
          ? localUuid
          : effectiveId,
      syncStatus: TrackingSession.syncStatusSynced,
      maxElevationM:
          (!isJogging && rawMaxEle != null && rawMaxEle.isFinite && rawMaxEle > 0)
              ? rawMaxEle
              : null,
    );
  }

  Future<bool> _isOnline() async {
    try {
      final fn = _checkConnectivity ?? () => Connectivity().checkConnectivity();
      final results = await fn();
      return hasInternetTransport(results);
    } catch (_) {
      return true;
    }
  }

  Future<List<Map<String, dynamic>>> _defaultSupabaseFetch(String userId) async {
    final client = SupabaseServices.clientOrNull;
    if (client == null) return const <Map<String, dynamic>>[];
    const fullColumns =
        'id, local_uuid, user_id, activity_type, mountain_id, mountain_name, '
        'trail_id, trail_name, started_at, ended_at, distance_m, '
        'elevation_gain_m, elevation_loss_m, max_elevation_m, moving_seconds, '
        'reached_summit, route_polyline_b64';
    dynamic rows;
    try {
      rows = await client
          .from('hike_sessions')
          .select(fullColumns)
          .eq('user_id', userId)
          .order('started_at', ascending: false)
          .timeout(const Duration(seconds: 12));
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST204' && e.code != '42703') rethrow;
      rows = await client
          .from('hike_sessions')
          .select('*')
          .eq('user_id', userId)
          .order('started_at', ascending: false)
          .timeout(const Duration(seconds: 12));
    }
    if (rows is! List) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final item in rows)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<void> _defaultSupabaseUpsert(
    TrackingSession session,
    List<TrackPoint> points,
    DriftTrackingRepository repo,
  ) async {
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw StateError('Sesi akun Supabase tidak aktif.');
    }

    final routePolylineB64 = encodeSimplifiedRoutePolyline(points)?.gzipBase64;
    final localId = session.effectiveLocalUuid;
    var maxEle = session.maxElevationM;
    for (final pt in points) {
      final alt = pt.altitudeM;
      if (alt == null || !alt.isFinite || alt <= 0) continue;
      if (maxEle == null || alt > maxEle) maxEle = alt;
    }

    final corePayload = <String, dynamic>{
      'id': localId,
      'user_id': user.id,
      'mountain_name': session.isJogging
          ? null
          : (session.mountainName ?? session.trailId ?? 'Pendakian'),
      'trail_name': session.isJogging ? null : session.trailName,
      'started_at': session.startedAtUtc.toUtc().toIso8601String(),
      'ended_at': (session.endedAtUtc ?? session.startedAtUtc)
          .toUtc()
          .toIso8601String(),
      'distance_m': session.distanceM,
      'elevation_gain_m': session.elevationGainM,
      'elevation_loss_m': session.elevationLossM,
      'moving_seconds': session.movingSeconds,
      'reached_summit': session.isJogging ? false : session.reachedSummit,
    };

    final extendedPayload = <String, dynamic>{
      ...corePayload,
      'local_uuid': localId,
      'activity_type': session.activityType,
      if (!session.isJogging && session.mountainId?.trim().isNotEmpty == true)
        'mountain_id': session.mountainId!.trim(),
      if (!session.isJogging && session.trailId?.trim().isNotEmpty == true)
        'trail_id': session.trailId!.trim(),
      if (!session.isJogging && maxEle != null && maxEle > 0)
        'max_elevation_m': maxEle,
      if (routePolylineB64 != null) 'route_polyline_b64': routePolylineB64,
    };

    try {
      await client
          .from('hike_sessions')
          .upsert(extendedPayload, onConflict: 'id')
          .timeout(const Duration(seconds: 12));
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST204' && e.code != '42703') rethrow;
      // Fallback kompatibel bila tabel remote belum menjalankan migrasi kolom baru.
      await client
          .from('hike_sessions')
          .upsert(corePayload, onConflict: 'id')
          .timeout(const Duration(seconds: 12));
    }

    unawaited(
      SupabaseCloudBackupService.instance.backupSingleSessionIfAllowed(
        session,
        repo,
      ),
    );
  }

  void dispose() {
    _retryTimer?.cancel();
    _retryTimer = null;
    unawaited(_connectivitySub?.cancel());
    _connectivitySub = null;
  }
}
