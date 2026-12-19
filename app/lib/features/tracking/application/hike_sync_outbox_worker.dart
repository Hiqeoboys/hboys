import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/utils/connectivity_utils.dart';
import '../../../infrastructure/api/hiqeo_api_client.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../../infrastructure/location/pedometer_step_counter.dart';
import '../../achievements/application/achievement_controller.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../plus/domain/cloud_backup_bundle.dart';
import '../../plus/infrastructure/hiqeo_cloud_backup_service.dart';
import '../../trails/data/gpx_loader.dart';
import '../domain/calorie_estimator.dart';
import '../domain/leaderboard_eligibility.dart';
import '../domain/motion_estimators.dart';
import '../domain/session_distance_validator.dart';
import '../domain/track_point.dart';
import '../domain/tracking_session.dart';
import 'active_hike_session_store.dart';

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

/// Ringkasan hasil sinkronisasi outbox untuk umpan balik UI yang akurat.
class HikeSyncFlushResult {
  const HikeSyncFlushResult({
    required this.syncedCount,
    required this.pendingCount,
    required this.failedCount,
    this.errorMessage,
  });

  final int syncedCount;
  final int pendingCount;
  final int failedCount;
  final String? errorMessage;

  bool get hasFailure => errorMessage != null && errorMessage!.isNotEmpty;
}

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
  Future<HikeSyncFlushResult>? _activeFlushFuture;
  bool _pulling = false;
  bool _needsAnotherPass = false;
  int _consecutiveFailures = 0;

  /// Pesan galat sinkronisasi terakhir agar bisa didiagnosis tanpa crash UI.
  String? lastSyncError;

  /// Mendengarkan perubahan jaringan untuk menyinkronkan antrean `pending` & menarik riwayat cloud.
  void startConnectivityAutoSync() {
    if (_connectivitySub != null) return;
    try {
      final stream =
          _connectivityStream ?? Connectivity().onConnectivityChanged;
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
    unawaited(
      AchievementController.instance.syncWhenOnline(
        repositoryOverride: repositoryOverride,
      ),
    );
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
        ownerUserIdProvider: () => HiqeoBackendServices.currentUserIdOrNull,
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
      final pending = await repo.pendingSyncSessions(includeFailed: true);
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

  /// Mendorong seluruh sesi `pending` ke API Hiqeo secara idempoten.
  Future<int> flushPending({
    DriftTrackingRepository? repositoryOverride,
  }) async {
    final result = await flushPendingDetailed(
      repositoryOverride: repositoryOverride,
    );
    return result.syncedCount;
  }

  /// Mengulang sinkronisasi secara paksa termasuk sesi berstatus `failed`
  /// (dipicu saat user mengetuk tombol Coba Lagi pada banner).
  Future<HikeSyncFlushResult> retryAllPendingAndFailed({
    DriftTrackingRepository? repositoryOverride,
  }) =>
      flushPendingDetailed(
        repositoryOverride: repositoryOverride,
        includeFailed: true,
      );

  /// Menjalankan push outbox dan mengembalikan ringkasan status sinkronisasi.
  Future<HikeSyncFlushResult> flushPendingDetailed({
    DriftTrackingRepository? repositoryOverride,
    bool includeFailed = false,
  }) async {
    final existing = _activeFlushFuture;
    if (existing != null) {
      _needsAnotherPass = true;
      final prev = await existing;
      if (!includeFailed) {
        return prev;
      }
      final activeAfter = _activeFlushFuture;
      if (activeAfter != null) {
        return await activeAfter;
      }
    }

    final future = _runFlushPass(
      repositoryOverride: repositoryOverride,
      includeFailed: includeFailed,
    );
    _activeFlushFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_activeFlushFuture, future)) {
        _activeFlushFuture = null;
      }
    }
  }

  Future<HikeSyncFlushResult> _runFlushPass({
    DriftTrackingRepository? repositoryOverride,
    required bool includeFailed,
  }) async {
    var syncedTotal = 0;
    var pendingRemaining = 0;
    var failedRemaining = 0;
    String? latestError;
    var shouldIncludeFailed = includeFailed;

    do {
      _needsAnotherPass = false;
      if (!await _isOnline()) {
        latestError = 'Perangkat sedang offline. Sinkronisasi akan berjalan otomatis saat terhubung.';
        break;
      }
      if (_remoteUpsert == null) {
        await HiqeoBackendServices.apiClient.initializeFromStorage();
        if (!HiqeoBackendServices.isSignedIn) {
          break;
        }
        final fresh = await HiqeoBackendServices.apiClient
            .ensureFreshAccessToken(minRemaining: const Duration(seconds: 90));
        if (!fresh) {
          latestError = HiqeoBackendServices.isSignedIn
              ? 'Token akses gagal diperbarui. Periksa koneksi lalu coba lagi.'
              : 'Sesi masuk berakhir. Silakan masuk kembali untuk sinkronisasi.';
          lastSyncError = latestError;
          if (HiqeoBackendServices.isSignedIn) {
            _consecutiveFailures++;
            _scheduleRetry();
          }
          break;
        }
      }

      AppDatabase? ownedDb;
      var repo = repositoryOverride ?? _repository;
      var hadRetryableFailure = false;
      try {
        if (repo == null) {
          final file = await defaultAppDatabaseFile();
          ownedDb = openAppDatabase(file);
          repo = _openDefaultRepo(ownedDb);
        }

        if (_remoteUpsert == null && HiqeoBackendServices.isSignedIn) {
          await repo.claimUnownedCompletedSessions();
        }
        if (shouldIncludeFailed) {
          await repo.resetFailedToPending();
          shouldIncludeFailed = false;
        }

        final pending = await repo.pendingSyncSessions();
        if (pending.isEmpty) {
          final allUnfinished =
              await repo.pendingSyncSessions(includeFailed: true);
          failedRemaining = allUnfinished
              .where((s) => s.syncStatus == TrackingSession.syncStatusFailed)
              .length;
          pendingRemaining = allUnfinished.length - failedRemaining;
          if (allUnfinished.isEmpty) {
            _consecutiveFailures = 0;
            _retryTimer?.cancel();
            _retryTimer = null;
            lastSyncError = null;
          }
          continue;
        }

        final upsert = _remoteUpsert ??
            (TrackingSession s, List<TrackPoint> pts) =>
                _defaultRemoteUpsert(s, pts, repo!);

        for (final session in pending) {
          if (!isSessionValidForPersistence(session)) {
            await repo.discardSession(session.id);
            continue;
          }
          try {
            final pts = await repo.points(session.id);
            final hydrated = await _backfillEligibilityIfNeeded(
              session,
              pts,
              repo,
            );
            if (!isSessionValidForPersistence(hydrated)) {
              await repo.discardSession(hydrated.id);
              continue;
            }
            await upsert(hydrated, pts);
            await repo.markSessionSynced(
              hydrated.id,
              localUuid: hydrated.effectiveLocalUuid,
            );
            syncedTotal++;
            lastSyncError = null;
          } catch (error, stackTrace) {
            if (error is HiqeoApiException &&
                error.code == kSessionDistanceTooShortCode) {
              // Penolakan permanen jarak minimum: buang dari antrean agar tidak
              // pernah memicu retry loop permanen di offline outbox.
              await repo.discardSession(session.id);
              continue;
            }
            if (error is HiqeoApiException) {
              latestError = error.message.isNotEmpty
                  ? error.message
                  : 'Gagal mengirim sesi (${error.statusCode}).';
              final isPermanentValidation = error.statusCode >= 400 &&
                  error.statusCode < 500 &&
                  error.statusCode != 401 &&
                  error.statusCode != 403 &&
                  error.statusCode != 408 &&
                  error.statusCode != 429;
              if (isPermanentValidation) {
                await repo.markSessionFailed(
                  session.id,
                  localUuid: session.effectiveLocalUuid,
                );
              } else {
                hadRetryableFailure = true;
              }
            } else {
              hadRetryableFailure = true;
              latestError = error.toString();
            }
            lastSyncError = latestError;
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

        final allAfter = await repo.pendingSyncSessions(includeFailed: true);
        failedRemaining = allAfter
            .where((s) => s.syncStatus == TrackingSession.syncStatusFailed)
            .length;
        pendingRemaining = allAfter.length - failedRemaining;

        if (hadRetryableFailure) {
          _consecutiveFailures++;
          _scheduleRetry();
        } else {
          _consecutiveFailures = 0;
          _retryTimer?.cancel();
          _retryTimer = null;
          if (failedRemaining == 0) {
            lastSyncError = null;
            latestError = null;
          }
        }
      } catch (error, stackTrace) {
        latestError = error is HiqeoApiException && error.message.isNotEmpty
            ? error.message
            : error.toString();
        lastSyncError = latestError;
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

    return HikeSyncFlushResult(
      syncedCount: syncedTotal,
      pendingCount: pendingRemaining,
      failedCount: failedRemaining,
      errorMessage: latestError,
    );
  }

  Future<TrackingSession> _backfillEligibilityIfNeeded(
    TrackingSession session,
    List<TrackPoint> points,
    DriftTrackingRepository repo,
  ) async {
    if (session.isJogging ||
        session.isStravaImport ||
        session.leaderboardEligible ||
        session.trailDistanceM != null ||
        points.length < 2) {
      return session;
    }
    final hasMountainContext =
        (session.mountainId?.trim().isNotEmpty ?? false) ||
            (session.mountainName?.trim().isNotEmpty ?? false) ||
            (session.trailId?.trim().isNotEmpty ?? false);
    if (!hasMountainContext) return session;
    try {
      final candidate = ActiveHikeSession(
        isActiveHike: false,
        mountainId: session.mountainId ?? '',
        mountainName: session.mountainName ?? '',
        routeId: session.trailId,
        trailName: session.trailName,
        mode: ActiveHikeMode.ascent,
        startedAtUtc: session.startedAtUtc,
        isRecording: false,
      );
      final target = await resolveActiveHikeTarget(candidate);
      final gpxPath = target?.trail?.gpxAssetPath ?? target?.package.gpxAssetPath;
      if (gpxPath == null || gpxPath.trim().isEmpty) return session;
      final route = await GpxLoader.loadAsset(
        gpxPath.trim(),
        id: target?.trail?.id ?? session.trailId ?? '',
        defaultName: target?.trail?.name ?? session.trailName ?? session.mountainName ?? '',
      );
      if (route.isEmpty) return session;
      final eligibility = evaluateLeaderboardEligibility(
        route: route,
        recordedPoints: points,
        trackedDistanceM: session.distanceM,
      );
      final updated = session.copyWith(
        mountainId: session.mountainId ?? target?.package.id,
        mountainName: session.mountainName ?? target?.package.name,
        trailId: session.trailId ?? target?.trail?.id,
        trailName: session.trailName ?? target?.trail?.name,
        reachedSummit: session.reachedSummit || eligibility.reachedFinalSummit,
        trailDistanceM: eligibility.trailDistanceM,
        startDistanceM: eligibility.startDistanceM,
        summitDistanceM: eligibility.summitDistanceM,
        startToleranceM: eligibility.startToleranceM,
        summitToleranceM: eligibility.summitToleranceM,
        leaderboardEligible: eligibility.isEligible,
      );
      await repo.saveSession(updated);
      return updated;
    } catch (_) {
      return session;
    }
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

    final userId =
        userIdOverride ?? HiqeoBackendServices.currentUserIdOrNull;
    if (userId == null || userId.trim().isEmpty) return 0;
    if (_remoteFetch == null && !HiqeoBackendServices.isAvailable) {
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
          : await _defaultRemoteFetch();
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
        if (session == null || !isSessionValidForPersistence(session)) continue;

        final existing = byId[session.id] ??
            byId[session.effectiveLocalUuid] ??
            _findMatchingSession(localSessions, session);

        if (existing == null) {
          await repo.saveSession(session);
          final encodedPoly = raw['route_polyline_b64']?.toString();
          var hydratedPoints = const <TrackPoint>[];
          if (encodedPoly != null && encodedPoly.trim().isNotEmpty) {
            hydratedPoints = decodeSimplifiedRoutePolyline(
              encodedPoly,
              startedAtUtc: session.startedAtUtc,
            );
          }
          if (hydratedPoints.length < 2) {
            hydratedPoints = _parseRoutePoints(
              raw['route_points'],
              session.startedAtUtc,
            );
          }
          for (final pt in hydratedPoints) {
            await repo.addPoint(session.id, pt);
          }
          importedOrUpdated++;
          continue;
        }

        // Lengkapi metadata lokal bila cloud memiliki detail gunung / puncak lebih lengkap.
        final mergedReached = existing.isJogging
            ? false
            : (existing.reachedSummit || session.reachedSummit);
        final mergedMountainName =
            existing.mountainName?.trim().isNotEmpty == true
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
        final mergedCalories = existing.caloriesKcal ?? session.caloriesKcal;
        final mergedSteps = existing.steps ?? session.steps;
        final needsUpdate = mergedReached != existing.reachedSummit ||
            mergedMountainName != existing.mountainName ||
            mergedMountainId != existing.mountainId ||
            mergedTrailName != existing.trailName ||
            mergedMaxEle != existing.maxElevationM ||
            mergedCalories != existing.caloriesKcal ||
            mergedSteps != existing.steps ||
            existing.syncStatus != TrackingSession.syncStatusSynced;
        if (needsUpdate) {
          await repo.saveSession(
            existing.copyWith(
              reachedSummit: mergedReached,
              mountainId: mergedMountainId,
              mountainName: mergedMountainName,
              trailName: mergedTrailName,
              maxElevationM: mergedMaxEle,
              caloriesKcal: mergedCalories,
              steps: mergedSteps,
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

  static String? _resolveMountainName(TrackingSession session) {
    if (session.isJogging) return null;
    final clean = session.mountainName?.trim();
    final isGeneric = clean == null ||
        clean.isEmpty ||
        clean.toLowerCase() == 'pendakian' ||
        clean.toLowerCase() == 'pendakian gunung';
    if (!isGeneric) return clean;
    final catalogName = MountainPackData.resolveMountainDisplayName(
      mountainId: session.mountainId,
      trailId: session.trailId,
    )?.trim();
    if (catalogName != null && catalogName.isNotEmpty) return catalogName;
    if (clean != null && clean.isNotEmpty) return clean;
    return 'Pendakian Gunung';
  }

  static List<List<double>>? _buildCompactRoutePoints(List<TrackPoint> points) {
    final valid = <TrackPoint>[
      for (final pt in points)
        if (pt.lat.isFinite &&
            pt.lon.isFinite &&
            pt.lat >= -90 &&
            pt.lat <= 90 &&
            pt.lon >= -180 &&
            pt.lon <= 180 &&
            !(pt.lat.abs() < 1e-6 && pt.lon.abs() < 1e-6))
          pt,
    ];
    if (valid.length < 2) return null;
    final simplified = simplifyTrackPoints(
      valid,
      epsilonMeters: 12.0,
      maxPoints: 80,
    );
    if (simplified.length < 2) return null;
    return <List<double>>[
      for (final pt in simplified)
        <double>[
          double.parse(pt.lat.toStringAsFixed(5)),
          double.parse(pt.lon.toStringAsFixed(5)),
        ],
    ];
  }

  static List<TrackPoint> _parseRoutePoints(
    Object? raw,
    DateTime startedAtUtc,
  ) {
    Object? decoded = raw;
    if (decoded is String) {
      final trimmed = decoded.trim();
      if (trimmed.isEmpty) return const <TrackPoint>[];
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return const <TrackPoint>[];
      }
    }
    if (decoded is! List) return const <TrackPoint>[];
    final parsed = <TrackPoint>[];
    for (var i = 0; i < decoded.length; i++) {
      final entry = decoded[i];
      double? lat;
      double? lon;
      double? alt;
      if (entry is List && entry.length >= 2) {
        lat = (entry[0] as num?)?.toDouble();
        lon = (entry[1] as num?)?.toDouble();
        if (entry.length >= 3) {
          alt = (entry[2] as num?)?.toDouble();
        }
      } else if (entry is Map) {
        lat = (entry['lat'] as num?)?.toDouble();
        lon = ((entry['lng'] ?? entry['lon']) as num?)?.toDouble();
        alt = (entry['alt'] as num?)?.toDouble();
      }
      if (lat == null ||
          lon == null ||
          !lat.isFinite ||
          !lon.isFinite ||
          lat < -90 ||
          lat > 90 ||
          lon < -180 ||
          lon > 180 ||
          (lat.abs() < 1e-6 && lon.abs() < 1e-6)) {
        continue;
      }
      parsed.add(
        TrackPoint(
          lat: lat,
          lon: lon,
          accuracyM: 8.0,
          altitudeM: (alt != null && alt.isFinite) ? alt : null,
          timestampUtc: startedAtUtc.add(Duration(seconds: i * 10)),
        ),
      );
    }
    return parsed;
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
    final rawCalories =
        ((raw['calories'] ?? raw['calories_kcal']) as num?)?.toDouble();
    final rawSteps = (raw['steps'] as num?)?.toInt();
    final rawMountainId = isJogging ? null : raw['mountain_id']?.toString();
    final rawTrailId = isJogging ? null : raw['trail_id']?.toString();
    var resolvedMountainName =
        isJogging ? null : raw['mountain_name']?.toString();
    if (!isJogging) {
      final clean = resolvedMountainName?.trim();
      final isGeneric = clean == null ||
          clean.isEmpty ||
          clean.toLowerCase() == 'pendakian' ||
          clean.toLowerCase() == 'pendakian gunung';
      if (isGeneric) {
        resolvedMountainName = MountainPackData.resolveMountainDisplayName(
              mountainId: rawMountainId,
              trailId: rawTrailId,
            ) ??
            resolvedMountainName;
      }
    }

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
      mountainId: rawMountainId,
      mountainName: resolvedMountainName,
      trailName: (isJogging && raw['source']?.toString() != TrackingSession.sourceStrava)
          ? null
          : raw['trail_name']?.toString(),
      activityType: activity,
      source: TrackingSession.normalizeSource(raw['source']?.toString()),
      ownerUserId: ownerUserId,
      localUuid:
          (localUuid != null && localUuid.isNotEmpty) ? localUuid : effectiveId,
      syncStatus: TrackingSession.syncStatusSynced,
      maxElevationM: (!isJogging &&
              rawMaxEle != null &&
              rawMaxEle.isFinite &&
              rawMaxEle > 0)
          ? rawMaxEle
          : null,
      caloriesKcal:
          (rawCalories != null && rawCalories.isFinite && rawCalories >= 0)
              ? rawCalories
              : null,
      steps: (rawSteps != null && rawSteps >= 0) ? rawSteps : null,
      trailDistanceM:
          isJogging ? null : (raw['trail_distance_m'] as num?)?.toDouble(),
      startDistanceM:
          isJogging ? null : (raw['start_distance_m'] as num?)?.toDouble(),
      summitDistanceM:
          isJogging ? null : (raw['summit_distance_m'] as num?)?.toDouble(),
      startToleranceM:
          isJogging ? null : (raw['start_tolerance_m'] as num?)?.toDouble(),
      summitToleranceM:
          isJogging ? null : (raw['summit_tolerance_m'] as num?)?.toDouble(),
      leaderboardEligible: !isJogging &&
          raw['source']?.toString() != TrackingSession.sourceStrava &&
          raw['leaderboard_eligible'] == true &&
          isValidSessionDistance(
            activityType: activity,
            distanceM: (raw['distance_m'] as num?)?.toDouble() ?? 0,
          ),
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

  Future<List<Map<String, dynamic>>> _defaultRemoteFetch() async {
    if (!HiqeoBackendServices.isSignedIn) return const <Map<String, dynamic>>[];
    final res = await HiqeoBackendServices.apiClient.getJson(
      '/v1/hikes',
      cacheKey: 'hike_sessions_history',
    );
    final rows = res['items'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final item in rows)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<void> _defaultRemoteUpsert(
    TrackingSession session,
    List<TrackPoint> points,
    DriftTrackingRepository repo,
  ) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Sesi akun belum aktif.');
    }

    final routePolylineB64 = encodeSimplifiedRoutePolyline(points)?.gzipBase64;
    final compactRoutePoints = _buildCompactRoutePoints(points);
    final avgPaceSecPerKm = PaceEstimator.computeAveragePaceSecPerKm(
      distanceM: session.distanceM,
      movingSeconds: session.movingSeconds,
    );

    double? resolvedCalories;
    if (session.caloriesKcal != null &&
        session.caloriesKcal!.isFinite &&
        session.caloriesKcal! > 0) {
      resolvedCalories = double.parse(session.caloriesKcal!.toStringAsFixed(1));
    } else if (session.movingSeconds > 0) {
      final avgGrade = session.distanceM > 0
          ? (session.elevationGainM / session.distanceM * 100)
              .clamp(0.0, 25.0)
              .toDouble()
          : 0.0;
      final estimated = estimateKcal(
        weightKg: kDefaultWeightKg,
        movingTime: Duration(seconds: session.movingSeconds),
        avgGradePercent: avgGrade,
      );
      if (estimated.isFinite && estimated > 0) {
        resolvedCalories = double.parse(estimated.toStringAsFixed(1));
      }
    }

    int? resolvedSteps;
    if (session.steps != null && session.steps! > 0) {
      resolvedSteps = session.steps;
    } else if (session.distanceM > 0) {
      final estimated = estimateStepsFromDistance(distanceM: session.distanceM);
      if (estimated > 0) resolvedSteps = estimated;
    }

    final localId = session.effectiveLocalUuid;
    var maxEle = session.maxElevationM;
    for (final pt in points) {
      final alt = pt.altitudeM;
      if (alt == null || !alt.isFinite || alt <= 0) continue;
      if (maxEle == null || alt > maxEle) maxEle = alt;
    }

    final payload = <String, Object?>{
      'id': localId,
      'local_uuid': localId,
      'mountain_name': _resolveMountainName(session),
      'trail_name': session.isJogging ? null : session.trailName,
      'started_at': session.startedAtUtc.toUtc().toIso8601String(),
      'ended_at': (session.endedAtUtc ?? session.startedAtUtc)
          .toUtc()
          .toIso8601String(),
      'distance_m': session.distanceM,
      'elevation_gain_m': session.elevationGainM,
      'elevation_loss_m': session.elevationLossM,
      'moving_seconds': session.movingSeconds,
      'reached_summit': (session.isJogging || session.isStravaImport)
          ? false
          : session.reachedSummit,
      'activity_type': session.activityType,
      'source': session.source,
      if (!session.isJogging && session.mountainId?.trim().isNotEmpty == true)
        'mountain_id': session.mountainId!.trim(),
      if (!session.isJogging && session.trailId?.trim().isNotEmpty == true)
        'trail_id': session.trailId!.trim(),
      if (!session.isJogging && maxEle != null && maxEle > 0)
        'max_elevation_m': maxEle,
      if (avgPaceSecPerKm != null &&
          avgPaceSecPerKm.isFinite &&
          avgPaceSecPerKm > 0)
        'avg_pace_sec_per_km': double.parse(avgPaceSecPerKm.toStringAsFixed(2)),
      if (resolvedCalories != null) 'calories': resolvedCalories,
      if (resolvedSteps != null) 'steps': resolvedSteps,
      if (!session.isJogging && session.trailDistanceM != null)
        'trail_distance_m': session.trailDistanceM,
      if (!session.isJogging && session.startDistanceM != null)
        'start_distance_m': session.startDistanceM,
      if (!session.isJogging && session.summitDistanceM != null)
        'summit_distance_m': session.summitDistanceM,
      if (!session.isJogging && session.startToleranceM != null)
        'start_tolerance_m': session.startToleranceM,
      if (!session.isJogging && session.summitToleranceM != null)
        'summit_tolerance_m': session.summitToleranceM,
      if (!session.isJogging && !session.isStravaImport)
        'leaderboard_eligible':
            session.leaderboardEligible && isSessionValidForPersistence(session),
      if (compactRoutePoints != null) 'route_points': compactRoutePoints,
      if (routePolylineB64 != null) 'route_polyline_b64': routePolylineB64,
    };

    await HiqeoBackendServices.apiClient.postJson(
      '/v1/hikes/sync',
      body: payload,
    );

    unawaited(
      HiqeoCloudBackupService.instance.backupSingleSessionIfAllowed(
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
