import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/utils/clock.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/supabase/supabase_services.dart';
import '../../trails/domain/track_route.dart';
import '../domain/map_package.dart';
import '../domain/mountain_trail_guide.dart';

typedef TrailGuideRemoteFetcher = Future<MountainTrailGuide?> Function(
  String trailId,
);

typedef TrailGuideDeltaFetcher = Future<List<MountainTrailGuide>> Function(
  DateTime? sinceUtc,
);

/// Repository informasi jalur gunung berbasis cache offline-first:
/// memori reaktif -> SQLite (`cached_mountain_trail_guides`) -> Supabase.
class MountainTrailGuideRepository {
  MountainTrailGuideRepository({
    AppDatabase? database,
    TrailGuideRemoteFetcher? remoteFetcher,
    TrailGuideDeltaFetcher? deltaFetcher,
    Clock clock = const SystemClock(),
  })  : _injectedDb = database,
        _remoteFetcher = remoteFetcher ?? _defaultRemoteFetcher,
        _deltaFetcher = deltaFetcher ?? _defaultDeltaFetcher,
        _clock = clock;

  static final MountainTrailGuideRepository instance =
      MountainTrailGuideRepository();

  static const Duration _unverifiedRemoteTtl = Duration(seconds: 45);
  static const Duration _deltaThrottle = Duration(seconds: 45);
  static const String _syncedAtPrefKey = 'hiqeo_trail_guides_synced_at_v1';
  static const String _deltaCursorPrefKey =
      'hiqeo_trail_guides_delta_cursor_v1';
  static const String _remoteSelectColumns =
      'trail_id, mountain_name, route_name, gpx_filename, distance_km, '
      'max_elevation_m, elevation_gain_m, estimated_ascent_minutes, '
      'estimated_descent_minutes, waypoint_names, gpx_synced_at, '
      'trail_status, trail_status_note, difficulty_level, beginner_friendly, '
      'htm_estimate, htm_note, booking_type, booking_url, booking_label, '
      'guide_policy, requirements, water_source_info, facilities_info, '
      'safety_notes, verified_at, updated_at';

  final AppDatabase? _injectedDb;
  final TrailGuideRemoteFetcher _remoteFetcher;
  final TrailGuideDeltaFetcher _deltaFetcher;
  final Clock _clock;

  final Map<String, MountainTrailGuide> _memory = <String, MountainTrailGuide>{};
  final Map<String, DateTime> _lastSyncedAtMemory = <String, DateTime>{};
  final Map<String, DateTime> _lastUnverifiedAttemptMemory =
      <String, DateTime>{};
  DateTime? _deltaCursorUtc;
  DateTime? _lastDeltaAttemptAtUtc;
  Future<int>? _inFlightDeltaSync;
  final StreamController<MountainTrailGuide> _updatesController =
      StreamController<MountainTrailGuide>.broadcast();
  AppDatabase? _openedDb;
  Completer<AppDatabase?>? _openCompleter;

  Stream<MountainTrailGuide> get updates => _updatesController.stream;

  @visibleForTesting
  void clearMemoryForTesting() {
    _memory.clear();
    _lastSyncedAtMemory.clear();
    _lastUnverifiedAttemptMemory.clear();
    _deltaCursorUtc = null;
    _lastDeltaAttemptAtUtc = null;
    _inFlightDeltaSync = null;
  }

  static bool isCuratedGuide(MountainTrailGuide? guide) {
    if (guide == null) return false;
    return guide.verifiedAtUtc != null ||
        guide.htmEstimate != null ||
        guide.hasAdminCuration;
  }

  Future<AppDatabase?> _db() async {
    if (_injectedDb != null) return _injectedDb;
    if (_openedDb != null) return _openedDb;
    if (_openCompleter != null) return _openCompleter!.future;

    final completer = Completer<AppDatabase?>();
    _openCompleter = completer;
    try {
      final file = await defaultAppDatabaseFile();
      final db = openAppDatabase(file);
      _openedDb = db;
      completer.complete(db);
      return db;
    } catch (_) {
      completer.complete(null);
      _openCompleter = null;
      return null;
    }
  }

  Variable<Object> _nullableText(String? value) =>
      value == null ? const Variable<String>(null) : Variable<String>(value);

  Variable<Object> _nullableInt(int? value) =>
      value == null ? const Variable<int>(null) : Variable<int>(value);

  Variable<Object> _nullableReal(double? value) =>
      value == null ? const Variable<double>(null) : Variable<double>(value);

  Future<MountainTrailGuide?> getCached(String trailId) async {
    final clean = trailId.trim();
    if (clean.isEmpty) return null;
    final inMemory = _memory[clean];
    if (inMemory != null) return inMemory;

    final db = await _db();
    if (db == null) return null;
    try {
      final row = await db.customSelect(
        'SELECT * FROM cached_mountain_trail_guides WHERE trail_id = ? LIMIT 1',
        variables: <Variable<Object>>[Variable<String>(clean)],
      ).getSingleOrNull();
      if (row == null) return null;
      final parsed = MountainTrailGuide.fromSqliteRow(row.data);
      if (parsed.trailId.isNotEmpty) {
        _memory[parsed.trailId] = parsed;
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  Future<void> put(MountainTrailGuide guide) async {
    final cleanId = guide.trailId.trim();
    if (cleanId.isEmpty) return;
    _memory[cleanId] = guide;
    if (!_updatesController.isClosed) {
      _updatesController.add(guide);
    }

    final db = await _db();
    if (db == null) return;
    final cachedMs =
        (guide.cachedAtUtc ?? _clock.nowUtc()).millisecondsSinceEpoch;
    try {
      await db.customInsert(
        '''
        INSERT INTO cached_mountain_trail_guides (
          trail_id,
          mountain_name,
          route_name,
          gpx_filename,
          distance_km,
          max_elevation_m,
          elevation_gain_m,
          estimated_ascent_minutes,
          estimated_descent_minutes,
          waypoint_names_json,
          gpx_synced_at,
          trail_status,
          trail_status_note,
          difficulty_level,
          beginner_friendly,
          htm_estimate,
          htm_note,
          booking_type,
          booking_url,
          booking_label,
          guide_policy,
          requirements_json,
          water_source_info,
          facilities_info,
          safety_notes,
          verified_at,
          updated_at,
          cached_at,
          is_from_server
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(trail_id) DO UPDATE SET
          mountain_name = excluded.mountain_name,
          route_name = excluded.route_name,
          gpx_filename = excluded.gpx_filename,
          distance_km = excluded.distance_km,
          max_elevation_m = excluded.max_elevation_m,
          elevation_gain_m = excluded.elevation_gain_m,
          estimated_ascent_minutes = excluded.estimated_ascent_minutes,
          estimated_descent_minutes = excluded.estimated_descent_minutes,
          waypoint_names_json = excluded.waypoint_names_json,
          gpx_synced_at = excluded.gpx_synced_at,
          trail_status = excluded.trail_status,
          trail_status_note = excluded.trail_status_note,
          difficulty_level = excluded.difficulty_level,
          beginner_friendly = excluded.beginner_friendly,
          htm_estimate = excluded.htm_estimate,
          htm_note = excluded.htm_note,
          booking_type = excluded.booking_type,
          booking_url = excluded.booking_url,
          booking_label = excluded.booking_label,
          guide_policy = excluded.guide_policy,
          requirements_json = excluded.requirements_json,
          water_source_info = excluded.water_source_info,
          facilities_info = excluded.facilities_info,
          safety_notes = excluded.safety_notes,
          verified_at = excluded.verified_at,
          updated_at = excluded.updated_at,
          cached_at = excluded.cached_at,
          is_from_server = excluded.is_from_server
        ''',
        variables: <Variable<Object>>[
          Variable<String>(cleanId),
          Variable<String>(guide.mountainName),
          Variable<String>(guide.routeName),
          Variable<String>(guide.gpxFilename),
          _nullableReal(guide.distanceKm),
          _nullableInt(guide.maxElevationM),
          _nullableInt(guide.elevationGainM),
          _nullableInt(guide.estimatedAscentMinutes),
          _nullableInt(guide.estimatedDescentMinutes),
          Variable<String>(jsonEncode(guide.waypointNames)),
          _nullableText(guide.gpxSyncedAtUtc?.toUtc().toIso8601String()),
          Variable<String>(guide.trailStatus),
          _nullableText(guide.trailStatusNote),
          _nullableText(guide.difficultyLevel),
          _nullableInt(
            guide.beginnerFriendly == null
                ? null
                : (guide.beginnerFriendly! ? 1 : 0),
          ),
          _nullableText(guide.htmEstimate),
          _nullableText(guide.htmNote),
          _nullableText(guide.bookingType),
          _nullableText(guide.bookingUrl),
          _nullableText(guide.bookingLabel),
          _nullableText(guide.guidePolicy),
          Variable<String>(jsonEncode(guide.requirements)),
          _nullableText(guide.waterSourceInfo),
          _nullableText(guide.facilitiesInfo),
          _nullableText(guide.safetyNotes),
          _nullableText(guide.verifiedAtUtc?.toUtc().toIso8601String()),
          _nullableText(guide.updatedAtUtc?.toUtc().toIso8601String()),
          Variable<int>(cachedMs),
          Variable<int>(guide.isFromServer ? 1 : 0),
        ],
      );
    } catch (_) {}
  }

  MountainTrailGuide? getCachedSync(String trailId) {
    final clean = trailId.trim();
    if (clean.isEmpty) return null;
    return _memory[clean];
  }

  Future<bool> _isUnverifiedThrottleActive(
    String trailId,
    MountainTrailGuide? cached,
  ) async {
    if (isCuratedGuide(cached)) return false;
    final nowUtc = _clock.nowUtc();
    final lastUnverifiedAttempt = _lastUnverifiedAttemptMemory[trailId];
    return lastUnverifiedAttempt != null &&
        nowUtc.difference(lastUnverifiedAttempt).abs() < _unverifiedRemoteTtl;
  }

  Future<DateTime?> _resolveLastSyncedAtUtc() async {
    DateTime? best = _deltaCursorUtc;
    void consider(DateTime? candidate) {
      if (candidate == null) return;
      final utc = candidate.toUtc();
      if (best == null || utc.isAfter(best!)) {
        best = utc;
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final rawPref = prefs.getString(_deltaCursorPrefKey);
      if (rawPref != null && rawPref.isNotEmpty) {
        consider(DateTime.tryParse(rawPref));
      }
    } catch (_) {}

    final db = await _db();
    if (db != null) {
      try {
        final rows = await db
            .customSelect(
              'SELECT updated_at FROM cached_mountain_trail_guides '
              'WHERE is_from_server = 1 AND updated_at IS NOT NULL',
            )
            .get();
        for (final row in rows) {
          final raw = row.data['updated_at']?.toString();
          if (raw != null && raw.isNotEmpty) {
            consider(DateTime.tryParse(raw));
          }
        }
      } catch (_) {}
    }

    for (final cached in _memory.values) {
      if (cached.isFromServer) {
        consider(cached.updatedAtUtc);
      }
    }

    _deltaCursorUtc = best;
    return best;
  }

  Future<void> _saveDeltaCursorUtc(DateTime cursorUtc) async {
    final utc = cursorUtc.toUtc();
    if (_deltaCursorUtc != null && !utc.isAfter(_deltaCursorUtc!)) {
      return;
    }
    _deltaCursorUtc = utc;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_deltaCursorPrefKey, utc.toIso8601String());
    } catch (_) {}
  }

  Future<void> _recordRemoteSync(String trailId) async {
    final nowUtc = _clock.nowUtc();
    _lastSyncedAtMemory[trailId] = nowUtc;
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = <String, int>{};
      final raw = prefs.getString(_syncedAtPrefKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final v = (entry.value as num?)?.toInt();
            if (v != null && v > 0) {
              map[entry.key.toString()] = v;
            }
          }
        }
      }
      map[trailId] = nowUtc.millisecondsSinceEpoch;
      await prefs.setString(_syncedAtPrefKey, jsonEncode(map));
    } catch (_) {}
  }

  /// Sinkronisasi delta ringan berbasis `updated_at > last_synced_at`.
  /// Mengembalikan jumlah jalur yang diperbarui ke Drift & dipancarkan ke UI.
  Future<int> syncDelta({bool force = false}) async {
    if (!force && _inFlightDeltaSync != null) {
      return _inFlightDeltaSync!;
    }
    if (force && _inFlightDeltaSync != null) {
      await _inFlightDeltaSync;
    }
    final nowUtc = _clock.nowUtc();
    if (!force &&
        _lastDeltaAttemptAtUtc != null &&
        nowUtc.difference(_lastDeltaAttemptAtUtc!).abs() < _deltaThrottle) {
      return 0;
    }
    final future = _runDeltaSync();
    _inFlightDeltaSync = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightDeltaSync, future)) {
        _inFlightDeltaSync = null;
      }
    }
  }

  Future<int> _runDeltaSync() async {
    try {
      final sinceUtc = await _resolveLastSyncedAtUtc();
      final rows = await _deltaFetcher(sinceUtc);
      final nowUtc = _clock.nowUtc();
      _lastDeltaAttemptAtUtc = nowUtc;

      var updatedCount = 0;
      var maxUpdatedAt = sinceUtc;
      for (final remote in rows) {
        final id = remote.trailId.trim();
        if (id.isEmpty) continue;
        final existing = await getCached(id);
        final fallback = existing ??
            MountainTrailGuide(
              trailId: id,
              mountainName: remote.mountainName,
              routeName: remote.routeName,
              gpxFilename: remote.gpxFilename,
            );
        final merged = remote.mergeWithLocalGpx(fallback, cachedAtUtc: nowUtc);
        await put(merged);
        if (isCuratedGuide(merged)) {
          _lastUnverifiedAttemptMemory.remove(id);
          await _recordRemoteSync(id);
        }
        final rowUpdatedAt = remote.updatedAtUtc;
        if (rowUpdatedAt != null &&
            (maxUpdatedAt == null || rowUpdatedAt.isAfter(maxUpdatedAt))) {
          maxUpdatedAt = rowUpdatedAt;
        }
        updatedCount++;
      }
      if (maxUpdatedAt != null &&
          (sinceUtc == null || maxUpdatedAt.isAfter(sinceUtc))) {
        await _saveDeltaCursorUtc(maxUpdatedAt);
      }
      return updatedCount;
    } catch (error, stackTrace) {
      if (!_isOfflineOrTimeoutError(error)) {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'trail_guide.sync_delta',
          ),
        );
      }
      return 0;
    }
  }

  /// Memuat info jalur:
  /// 1) kembalikan cache lokal SQLite seketika (offline-first);
  /// 2) saat [forceRefresh] atau data belum terverifikasi, fetch 1 jalur langsung;
  /// 3) saat online normal, jalankan incremental delta sync (`updated_at > last_synced_at`)
  ///    dan pancarkan pembaruan via [updates] / [onRevalidated].
  Future<MountainTrailGuide> loadForTrail({
    required String trailId,
    required String mountainName,
    required String routeName,
    String? gpxFilename,
    TrackRoute? route,
    MapTrail? fallbackTrail,
    bool allowRemote = true,
    bool forceRefresh = false,
    void Function(MountainTrailGuide fresh)? onRevalidated,
  }) async {
    final localFallback = MountainTrailGuide.fromLocalGpx(
      trailId: trailId,
      mountainName: mountainName,
      routeName: routeName,
      gpxFilename: gpxFilename,
      route: route,
      fallbackTrail: fallbackTrail,
    );

    final cached = await getCached(localFallback.trailId);
    final unverifiedThrottled = !forceRefresh &&
        allowRemote &&
        await _isUnverifiedThrottleActive(localFallback.trailId, cached);

    Future<MountainTrailGuide?> fetchAndPersistRemote() async {
      try {
        final remote = await _remoteFetcher(localFallback.trailId);
        final nowUtc = _clock.nowUtc();
        if (remote != null && remote.trailId.isNotEmpty) {
          final merged = remote.mergeWithLocalGpx(
            localFallback,
            cachedAtUtc: nowUtc,
          );
          await put(merged);
          if (merged.updatedAtUtc != null) {
            await _saveDeltaCursorUtc(merged.updatedAtUtc!);
          }
          if (isCuratedGuide(merged)) {
            _lastUnverifiedAttemptMemory.remove(localFallback.trailId);
            await _recordRemoteSync(localFallback.trailId);
          } else {
            _lastUnverifiedAttemptMemory[localFallback.trailId] = nowUtc;
          }
          onRevalidated?.call(merged);
          return merged;
        }
        _lastUnverifiedAttemptMemory[localFallback.trailId] = nowUtc;
      } catch (error, stackTrace) {
        if (!_isOfflineOrTimeoutError(error)) {
          unawaited(
            HiqeoMonitoring.captureException(
              error,
              stackTrace,
              context: 'trail_guide.fetch',
              extras: <String, Object?>{'trail_id': localFallback.trailId},
            ),
          );
        }
      }
      return null;
    }

    if (allowRemote) {
      if (forceRefresh || (!isCuratedGuide(cached) && !unverifiedThrottled)) {
        final fetched = await fetchAndPersistRemote();
        if (fetched != null) return fetched;
      } else if (isCuratedGuide(cached)) {
        unawaited(() async {
          final beforeUpdatedAt = cached?.updatedAtUtc;
          await syncDelta();
          final after = _memory[localFallback.trailId];
          if (after != null && after.updatedAtUtc != beforeUpdatedAt) {
            onRevalidated?.call(after.mergeWithLocalGpx(localFallback));
          }
        }());
      }
    }

    if (cached != null) {
      return cached.mergeWithLocalGpx(localFallback);
    }
    return localFallback;
  }

  static bool _isOfflineOrTimeoutError(Object error) {
    if (error is TimeoutException || error is SocketException) return true;
    final lower = error.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection closed') ||
        lower.contains('connection refused');
  }

  static Future<MountainTrailGuide?> _defaultRemoteFetcher(
    String trailId,
  ) async {
    final cleanId = trailId.trim();
    if (cleanId.isEmpty) return null;
    final client = SupabaseServices.clientOrNull;
    if (client == null) return null;

    final row = await client
        .from('mountain_trail_guides')
        .select(_remoteSelectColumns)
        .eq('trail_id', cleanId)
        .maybeSingle()
        .timeout(const Duration(seconds: 6));
    if (row == null) return null;
    return MountainTrailGuide.fromRemoteJson(Map<String, dynamic>.from(row));
  }

  static Future<List<MountainTrailGuide>> _defaultDeltaFetcher(
    DateTime? sinceUtc,
  ) async {
    final client = SupabaseServices.clientOrNull;
    if (client == null) return const <MountainTrailGuide>[];

    var query =
        client.from('mountain_trail_guides').select(_remoteSelectColumns);
    if (sinceUtc != null) {
      query = query.gt('updated_at', sinceUtc.toUtc().toIso8601String());
    }
    final rows = await query
        .order('updated_at', ascending: true)
        .timeout(const Duration(seconds: 6));
    return <MountainTrailGuide>[
      for (final row in rows)
        MountainTrailGuide.fromRemoteJson(Map<String, dynamic>.from(row)),
    ];
  }
}
