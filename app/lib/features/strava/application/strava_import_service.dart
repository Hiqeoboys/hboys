import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/api/hiqeo_api_client.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../../infrastructure/location/pedometer_step_counter.dart';
import '../../tracking/domain/calorie_estimator.dart';
import '../../tracking/domain/motion_estimators.dart';
import '../../tracking/domain/session_distance_validator.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_session.dart';
import '../domain/strava_file_parser.dart';

class StravaQuotaStatus {
  const StravaQuotaStatus({
    required this.isUnlimited,
    required this.usedCount,
    required this.limit,
    required this.remaining,
    this.oauthConfigured = false,
    this.oauthConnected = false,
    this.athleteName,
  });

  static const int freeLimit = 3;

  final bool isUnlimited;
  final int usedCount;
  final int? limit;
  final int? remaining;
  final bool oauthConfigured;
  final bool oauthConnected;
  final String? athleteName;

  bool get isLimitReached => !isUnlimited && usedCount >= freeLimit;
}

class StravaRemoteActivitySummary {
  const StravaRemoteActivitySummary({
    required this.activityId,
    required this.externalKey,
    required this.name,
    required this.activityType,
    required this.distanceM,
    required this.movingSeconds,
    required this.elevationGainM,
    required this.startedAtUtc,
  });

  final String activityId;
  final String externalKey;
  final String name;
  final String activityType;
  final double distanceM;
  final int movingSeconds;
  final double elevationGainM;
  final DateTime startedAtUtc;
}

sealed class StravaImportOutcome {
  const StravaImportOutcome();
}

final class StravaImportSuccess extends StravaImportOutcome {
  const StravaImportSuccess({
    required this.session,
    required this.quota,
    this.duplicate = false,
  });

  final TrackingSession session;
  final StravaQuotaStatus quota;
  final bool duplicate;
}

final class StravaImportQuotaExceeded extends StravaImportOutcome {
  const StravaImportQuotaExceeded(this.quota, [this.message]);

  final StravaQuotaStatus quota;
  final String? message;
}

final class StravaImportCancelled extends StravaImportOutcome {
  const StravaImportCancelled();
}

final class StravaImportError extends StravaImportOutcome {
  const StravaImportError(this.message);

  final String message;
}

class StravaImportService {
  StravaImportService._();

  static final StravaImportService instance = StravaImportService._();

  static const MethodChannel _mediaChannel = MethodChannel('id.nama.nama_app/media');
  static const String _localUsedKeyPrefix = 'hiqeo_strava_import_used_v1_';
  static const String _localKeysListPrefix = 'hiqeo_strava_local_keys_v1_';

  Future<Set<String>> _readLocalImportedKeys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = ActiveAccountScope.currentUserId() ?? 'local';
      return (prefs.getStringList('$_localKeysListPrefix$uid') ?? const <String>[])
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _recordLocalImportedKey(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = ActiveAccountScope.currentUserId() ?? 'local';
      final list =
          (prefs.getStringList('$_localKeysListPrefix$uid') ?? const <String>[])
              .toSet();
      if (list.add(key)) {
        await prefs.setStringList('$_localKeysListPrefix$uid', list.toList());
      }
    } catch (_) {}
  }

  Future<int> _readLocalUsedCount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = ActiveAccountScope.currentUserId() ?? 'local';
      return prefs.getInt('$_localUsedKeyPrefix$uid') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _saveLocalUsedCount(int count) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = ActiveAccountScope.currentUserId() ?? 'local';
      await prefs.setInt('$_localUsedKeyPrefix$uid', count);
    } catch (_) {}
  }

  Future<StravaQuotaStatus> fetchStatus({required bool hasPlus}) async {
    final localUsed = await _readLocalUsedCount();
    final client = HiqeoBackendServices.apiClient;
    if (HiqeoBackendServices.isAvailable && HiqeoBackendServices.isSignedIn) {
      try {
        await client.ensureFreshAccessToken();
        final resp = await client.getJson('/v1/strava/status', retry: true);
        final used = (resp['usedCount'] as num?)?.toInt() ?? localUsed;
        await _saveLocalUsedCount(used);
        final unlimited = hasPlus || resp['isUnlimited'] == true;
        return StravaQuotaStatus(
          isUnlimited: unlimited,
          usedCount: used,
          limit: unlimited ? null : StravaQuotaStatus.freeLimit,
          remaining: unlimited ? null : (StravaQuotaStatus.freeLimit - used).clamp(0, 3),
          oauthConfigured: resp['oauthConfigured'] == true,
          oauthConnected: resp['oauthConnected'] == true,
          athleteName: resp['athleteName'] as String?,
        );
      } catch (_) {
        // Fallback ke hitungan cache lokal bila sedang offline.
      }
    }
    return StravaQuotaStatus(
      isUnlimited: hasPlus,
      usedCount: localUsed,
      limit: hasPlus ? null : StravaQuotaStatus.freeLimit,
      remaining: hasPlus ? null : (StravaQuotaStatus.freeLimit - localUsed).clamp(0, 3),
    );
  }

  Future<StravaImportOutcome> pickAndImportFile({
    required bool hasPlus,
    DriftTrackingRepository? repositoryOverride,
  }) async {
    final currentStatus = await fetchStatus(hasPlus: hasPlus);
    if (currentStatus.isLimitReached) {
      return StravaImportQuotaExceeded(currentStatus);
    }

    Map<Object?, Object?>? picked;
    try {
      picked = await _mediaChannel.invokeMapMethod<Object?, Object?>('pickActivityFile');
    } on MissingPluginException {
      return const StravaImportError(
        'Pemilih file aktivitas hanya tersedia di Android dan iOS.',
      );
    } catch (_) {
      return const StravaImportError('Gagal membuka pemilih file dari perangkat.');
    }

    if (picked == null) {
      return const StravaImportCancelled();
    }

    final fileName = (picked['name'] as String?) ?? 'aktivitas.gpx';
    final rawBytes = picked['bytes'];
    if (rawBytes is! Uint8List || rawBytes.isEmpty) {
      return const StravaImportError('File yang dipilih kosong atau tidak dapat dibaca.');
    }

    return importParsedBytes(
      fileName: fileName,
      bytes: rawBytes,
      hasPlus: hasPlus,
      repositoryOverride: repositoryOverride,
    );
  }

  Future<StravaImportOutcome> importParsedBytes({
    required String fileName,
    required Uint8List bytes,
    required bool hasPlus,
    DriftTrackingRepository? repositoryOverride,
  }) async {
    final statusBefore = await fetchStatus(hasPlus: hasPlus);
    if (statusBefore.isLimitReached) {
      return StravaImportQuotaExceeded(statusBefore);
    }

    final StravaParsedActivity parsed;
    try {
      parsed = StravaFileParser.parseBytes(
        fileName: fileName,
        bytes: bytes,
        ownerUserId: ActiveAccountScope.currentUserId(),
      );
    } on StravaParseException catch (e) {
      return StravaImportError(e.message);
    } catch (_) {
      return const StravaImportError(
        'File aktivitas Strava rusak atau tidak dapat diproses.',
      );
    }

    if (!isValidSessionDistance(
      activityType: parsed.session.activityType,
      distanceM: parsed.session.distanceM,
    )) {
      return StravaImportError(
        importDistanceRejectionMessage(
          activityType: parsed.session.activityType,
          distanceM: parsed.session.distanceM,
        ),
      );
    }

    return _persistAndSyncImported(
      parsed: parsed,
      hasPlus: hasPlus,
      statusBefore: statusBefore,
      repositoryOverride: repositoryOverride,
    );
  }

  Future<StravaImportOutcome> _persistAndSyncImported({
    required StravaParsedActivity parsed,
    required bool hasPlus,
    required StravaQuotaStatus statusBefore,
    DriftTrackingRepository? repositoryOverride,
  }) async {
    final client = HiqeoBackendServices.apiClient;
    var finalSession = parsed.session.copyWith(
      ownerUserId: ActiveAccountScope.currentUserId(),
    );
    var nextQuota = statusBefore;
    var duplicate = false;

    if (HiqeoBackendServices.isAvailable && HiqeoBackendServices.isSignedIn) {
      try {
        await client.ensureFreshAccessToken();
        final sampled = _downsampleRoutePoints(parsed.points, maxPoints: 1200);
        final avgPace = PaceEstimator.computeAveragePaceSecPerKm(
          distanceM: finalSession.distanceM,
          movingSeconds: finalSession.movingSeconds,
        );
        final payload = <String, Object?>{
          'id': finalSession.id,
          'local_uuid': finalSession.effectiveLocalUuid,
          'external_key': parsed.externalKey,
          'source_format': parsed.sourceFormat.name,
          'activity_type': finalSession.activityType,
          'trail_name': parsed.title,
          'distance_m': finalSession.distanceM,
          'moving_seconds': finalSession.movingSeconds,
          'elevation_gain_m': finalSession.elevationGainM,
          'elevation_loss_m': finalSession.elevationLossM,
          'max_elevation_m': finalSession.maxElevationM ?? 0.0,
          'calories': finalSession.caloriesKcal,
          'avg_pace_sec_per_km': avgPace,
          'route_points': <Map<String, Object?>>[
            for (final pt in sampled)
              <String, Object?>{
                'lat': pt.lat,
                'lon': pt.lon,
                'altitudeM': pt.altitudeM,
                'timestampUtc': pt.timestampUtc.toUtc().toIso8601String(),
              },
          ],
          'route_polyline_b64': base64Encode(
            utf8.encode(
              jsonEncode(
                <Map<String, double>>[
                  for (final pt in sampled)
                    <String, double>{'lat': pt.lat, 'lon': pt.lon},
                ],
              ),
            ),
          ),
          'started_at': finalSession.startedAtUtc.toUtc().toIso8601String(),
          'ended_at': (finalSession.endedAtUtc ?? finalSession.startedAtUtc)
              .toUtc()
              .toIso8601String(),
        };

        final resp = await client.postJson('/v1/strava/import', body: payload);
        final used = (resp['usedCount'] as num?)?.toInt() ?? statusBefore.usedCount + 1;
        await _saveLocalUsedCount(used);
        duplicate = resp['duplicate'] == true;
        final unlimited = hasPlus || resp['isUnlimited'] == true;
        nextQuota = StravaQuotaStatus(
          isUnlimited: unlimited,
          usedCount: used,
          limit: unlimited ? null : StravaQuotaStatus.freeLimit,
          remaining: unlimited ? null : (StravaQuotaStatus.freeLimit - used).clamp(0, 3),
          oauthConfigured: statusBefore.oauthConfigured,
          oauthConnected: statusBefore.oauthConnected,
          athleteName: statusBefore.athleteName,
        );
        final remoteId = resp['id']?.toString();
        if (remoteId != null && remoteId.isNotEmpty) {
          finalSession = TrackingSession(
            id: remoteId,
            startedAtUtc: finalSession.startedAtUtc,
            endedAtUtc: finalSession.endedAtUtc,
            distanceM: finalSession.distanceM,
            movingSeconds: finalSession.movingSeconds,
            elevationGainM: finalSession.elevationGainM,
            elevationLossM: finalSession.elevationLossM,
            status: TrackingSessionStatus.completed,
            reachedSummit: false,
            trailName: parsed.title,
            activityType: finalSession.activityType,
            source: TrackingSession.sourceStrava,
            ownerUserId: ActiveAccountScope.currentUserId(),
            localUuid: parsed.externalKey,
            syncStatus: TrackingSession.syncStatusSynced,
            maxElevationM: finalSession.maxElevationM,
            caloriesKcal: finalSession.caloriesKcal,
            steps: finalSession.steps,
            leaderboardEligible: false,
          );
        }
      } on HiqeoApiException catch (e) {
        if (e.statusCode == 403 && e.code == 'STRAVA_IMPORT_LIMIT_REACHED') {
          await _saveLocalUsedCount(StravaQuotaStatus.freeLimit);
          return StravaImportQuotaExceeded(
            const StravaQuotaStatus(
              isUnlimited: false,
              usedCount: StravaQuotaStatus.freeLimit,
              limit: StravaQuotaStatus.freeLimit,
              remaining: 0,
            ),
            e.message,
          );
        }
        return StravaImportError(
          e.message.isNotEmpty ? e.message : 'Gagal mengirim impor Strava ke server.',
        );
      } catch (_) {
        return const StravaImportError(
          'Tidak dapat terhubung ke server untuk validasi kuota impor Strava.',
        );
      }
    } else {
      // Mode lokal offline (belum masuk akun): cegah kuota berkurang pada duplikat lokal.
      final existingKeys = await _readLocalImportedKeys();
      duplicate = existingKeys.contains(parsed.externalKey);
      var nextUsed = statusBefore.usedCount;
      if (!duplicate) {
        nextUsed = statusBefore.usedCount + 1;
        await _saveLocalUsedCount(nextUsed);
        await _recordLocalImportedKey(parsed.externalKey);
      }
      nextQuota = StravaQuotaStatus(
        isUnlimited: hasPlus,
        usedCount: nextUsed,
        limit: hasPlus ? null : StravaQuotaStatus.freeLimit,
        remaining: hasPlus ? null : (StravaQuotaStatus.freeLimit - nextUsed).clamp(0, 3),
      );
    }

    await _saveToLocalDb(finalSession, parsed.points, repositoryOverride: repositoryOverride);
    return StravaImportSuccess(
      session: finalSession,
      quota: nextQuota,
      duplicate: duplicate,
    );
  }

  Future<String?> getOAuthAuthorizeUrl() async {
    final client = HiqeoBackendServices.apiClient;
    await client.ensureFreshAccessToken();
    final resp = await client.getJson('/v1/strava/oauth/start', retry: false);
    return resp['authorizeUrl'] as String?;
  }

  Future<List<StravaRemoteActivitySummary>> fetchRemoteActivities() async {
    final client = HiqeoBackendServices.apiClient;
    await client.ensureFreshAccessToken();
    final resp = await client.getJson('/v1/strava/activities', retry: true);
    final raw = resp['items'] as List<dynamic>? ?? const <dynamic>[];
    return raw.whereType<Map<String, dynamic>>().map((m) {
      return StravaRemoteActivitySummary(
        activityId: m['activityId']?.toString() ?? '',
        externalKey: m['externalKey']?.toString() ?? '',
        name: m['name']?.toString() ?? 'Aktivitas Strava',
        activityType: TrackingSession.normalizeActivityType(m['activityType'] as String?),
        distanceM: (m['distanceM'] as num?)?.toDouble() ?? 0.0,
        movingSeconds: (m['movingSeconds'] as num?)?.toInt() ?? 0,
        elevationGainM: (m['elevationGainM'] as num?)?.toDouble() ?? 0.0,
        startedAtUtc:
            DateTime.tryParse(m['startedAt']?.toString() ?? '')?.toUtc() ??
                DateTime.now().toUtc(),
      );
    }).toList(growable: false);
  }

  Future<StravaImportOutcome> importRemoteActivity({
    required String activityId,
    required bool hasPlus,
    DriftTrackingRepository? repositoryOverride,
  }) async {
    final statusBefore = await fetchStatus(hasPlus: hasPlus);
    if (statusBefore.isLimitReached) {
      return StravaImportQuotaExceeded(statusBefore);
    }

    final client = HiqeoBackendServices.apiClient;
    try {
      await client.ensureFreshAccessToken();
      final resp = await client.postJson('/v1/strava/activities/$activityId/import');
      final sMap = resp['session'] as Map<String, dynamic>?;
      if (sMap == null) {
        return const StravaImportError('Data aktivitas Strava tidak lengkap.');
      }

      final rawPts = sMap['route_points'] as List<dynamic>? ?? const <dynamic>[];
      final points = <TrackPoint>[
        for (final item in rawPts.whereType<Map<String, dynamic>>())
          if (item['lat'] is num && item['lon'] is num)
            TrackPoint(
              lat: (item['lat'] as num).toDouble(),
              lon: (item['lon'] as num).toDouble(),
              timestampUtc:
                  DateTime.tryParse(item['timestampUtc']?.toString() ?? '')
                          ?.toUtc() ??
                      DateTime.now().toUtc(),
              accuracyM: 5.0,
              altitudeM: (item['altitudeM'] as num?)?.toDouble(),
            ),
      ];

      final startedAt =
          DateTime.tryParse(sMap['started_at']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc();
      final endedAt =
          DateTime.tryParse(sMap['ended_at']?.toString() ?? '')?.toUtc() ??
              startedAt;
      final session = TrackingSession(
        id: sMap['id']?.toString() ?? resp['id']?.toString() ?? 'strava_api_$activityId',
        startedAtUtc: startedAt,
        endedAtUtc: endedAt,
        distanceM: (sMap['distance_m'] as num?)?.toDouble() ?? 0.0,
        movingSeconds: (sMap['moving_seconds'] as num?)?.toInt() ?? 0,
        elevationGainM: (sMap['elevation_gain_m'] as num?)?.toDouble() ?? 0.0,
        elevationLossM: (sMap['elevation_loss_m'] as num?)?.toDouble() ?? 0.0,
        status: TrackingSessionStatus.completed,
        reachedSummit: false,
        trailName: sMap['trail_name']?.toString() ?? 'Aktivitas Strava',
        activityType: TrackingSession.normalizeActivityType(sMap['activity_type'] as String?),
        source: TrackingSession.sourceStrava,
        ownerUserId: ActiveAccountScope.currentUserId(),
        localUuid: sMap['external_key']?.toString(),
        syncStatus: TrackingSession.syncStatusSynced,
        maxElevationM: (sMap['max_elevation_m'] as num?)?.toDouble(),
        caloriesKcal: (sMap['calories'] as num?)?.toDouble() ??
            estimateKcal(
              weightKg: kDefaultWeightKg,
              movingTime: Duration(
                seconds: (sMap['moving_seconds'] as num?)?.toInt() ?? 0,
              ),
            ),
        steps: estimateStepsFromDistance(
          distanceM: (sMap['distance_m'] as num?)?.toDouble() ?? 0.0,
        ),
        leaderboardEligible: false,
      );

      if (!isSessionValidForPersistence(session)) {
        return StravaImportError(
          importDistanceRejectionMessage(
            activityType: session.activityType,
            distanceM: session.distanceM,
          ),
        );
      }

      await _saveToLocalDb(session, points, repositoryOverride: repositoryOverride);

      final used = (resp['usedCount'] as num?)?.toInt() ?? statusBefore.usedCount + 1;
      await _saveLocalUsedCount(used);
      final unlimited = hasPlus || resp['isUnlimited'] == true;
      final nextQuota = StravaQuotaStatus(
        isUnlimited: unlimited,
        usedCount: used,
        limit: unlimited ? null : StravaQuotaStatus.freeLimit,
        remaining: unlimited ? null : (StravaQuotaStatus.freeLimit - used).clamp(0, 3),
        oauthConfigured: true,
        oauthConnected: true,
        athleteName: statusBefore.athleteName,
      );
      return StravaImportSuccess(
        session: session,
        quota: nextQuota,
        duplicate: resp['duplicate'] == true,
      );
    } on HiqeoApiException catch (e) {
      if (e.statusCode == 403 && e.code == 'STRAVA_IMPORT_LIMIT_REACHED') {
        await _saveLocalUsedCount(StravaQuotaStatus.freeLimit);
        return StravaImportQuotaExceeded(
          const StravaQuotaStatus(
            isUnlimited: false,
            usedCount: StravaQuotaStatus.freeLimit,
            limit: StravaQuotaStatus.freeLimit,
            remaining: 0,
          ),
          e.message,
        );
      }
      return StravaImportError(e.message);
    } catch (_) {
      return const StravaImportError('Gagal mengimpor aktivitas dari Strava.');
    }
  }

  Future<void> _saveToLocalDb(
    TrackingSession session,
    List<TrackPoint> points, {
    DriftTrackingRepository? repositoryOverride,
  }) async {
    AppDatabase? ownedDb;
    try {
      final DriftTrackingRepository repo;
      if (repositoryOverride != null) {
        repo = repositoryOverride;
      } else {
        final file = await defaultAppDatabaseFile();
        ownedDb = openAppDatabase(file);
        repo = DriftTrackingRepository(ownedDb);
      }
      await repo.saveImportedSession(session, points);
    } finally {
      if (ownedDb != null) {
        DriftTrackingRepository.unregisterDatabase(ownedDb);
        await ownedDb.close();
      }
    }
  }

  List<TrackPoint> _downsampleRoutePoints(
    List<TrackPoint> raw, {
    required int maxPoints,
  }) {
    if (raw.length <= maxPoints) return raw;
    final step = (raw.length - 1) / (maxPoints - 1);
    return <TrackPoint>[
      for (var i = 0; i < maxPoints; i++) raw[(i * step).round().clamp(0, raw.length - 1)],
    ];
  }
}
