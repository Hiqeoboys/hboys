import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/tracking_session.dart';

/// Rentang jeda manual dalam satu sesi untuk memutus segmen GPS saat pemulihan.
@immutable
class TrackingPauseInterval {
  const TrackingPauseInterval({
    required this.pausedAtMs,
    this.resumedAtMs,
  });

  final int pausedAtMs;
  final int? resumedAtMs;

  DateTime get pausedAtUtc =>
      DateTime.fromMillisecondsSinceEpoch(pausedAtMs, isUtc: true);

  DateTime? get resumedAtUtc => resumedAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(resumedAtMs!, isUtc: true);

  TrackingPauseInterval copyWith({
    int? pausedAtMs,
    int? resumedAtMs,
  }) =>
      TrackingPauseInterval(
        pausedAtMs: pausedAtMs ?? this.pausedAtMs,
        resumedAtMs: resumedAtMs ?? this.resumedAtMs,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'pausedAtMs': pausedAtMs,
        'resumedAtMs': resumedAtMs,
      };

  static TrackingPauseInterval? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final paused = (raw['pausedAtMs'] as num?)?.toInt();
    if (paused == null || paused < 0) return null;
    final resumed = (raw['resumedAtMs'] as num?)?.toInt();
    return TrackingPauseInterval(
      pausedAtMs: paused,
      resumedAtMs: resumed != null && resumed >= paused ? resumed : null,
    );
  }
}

/// Sumber kebenaran tunggal untuk status berjalan/jeda dan durasi aktif sesi.
///
/// Rumus durasi aktif:
/// - `status == 'paused'`: `activeDurationMs` (membeku total).
/// - `status == 'running'`: `activeDurationMs + (nowMs - lastResumedAtMs)`.
@immutable
class TrackingSessionCheckpoint {
  static const String statusRunning = 'running';
  static const String statusPaused = 'paused';

  const TrackingSessionCheckpoint({
    required this.sessionId,
    required this.activityType,
    required this.status,
    required this.startedAtMs,
    required this.activeDurationMs,
    required this.lastResumedAtMs,
    required this.pausedAtMs,
    required this.totalPausedDurationMs,
    this.pauseIntervals = const <TrackingPauseInterval>[],
    this.ownerUserId,
  });

  factory TrackingSessionCheckpoint.start({
    required String sessionId,
    required String activityType,
    required int startedAtMs,
    String? ownerUserId,
  }) =>
      TrackingSessionCheckpoint(
        sessionId: sessionId,
        activityType: TrackingSession.normalizeActivityType(activityType),
        status: statusRunning,
        startedAtMs: startedAtMs,
        activeDurationMs: 0,
        lastResumedAtMs: startedAtMs,
        pausedAtMs: null,
        totalPausedDurationMs: 0,
        pauseIntervals: const <TrackingPauseInterval>[],
        ownerUserId: ownerUserId,
      );

  final String sessionId;
  final String activityType;
  final String status;
  final int startedAtMs;
  final int activeDurationMs;
  final int? lastResumedAtMs;
  final int? pausedAtMs;
  final int totalPausedDurationMs;
  final List<TrackingPauseInterval> pauseIntervals;
  final String? ownerUserId;

  bool get isPaused => status == statusPaused;
  bool get isRunning => status == statusRunning;

  DateTime get startedAtUtc =>
      DateTime.fromMillisecondsSinceEpoch(startedAtMs, isUtc: true);

  DateTime? get lastResumedAtUtc => lastResumedAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(lastResumedAtMs!, isUtc: true);

  DateTime? get pausedAtUtc => pausedAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(pausedAtMs!, isUtc: true);

  /// Durasi aktif dalam milidetik pada waktu [nowMs].
  int currentActiveDurationMs(int nowMs) {
    if (isPaused) {
      return activeDurationMs;
    }
    final resumed = lastResumedAtMs;
    if (resumed == null) {
      return activeDurationMs;
    }
    final delta = math.max(0, nowMs - resumed);
    return activeDurationMs + delta;
  }

  Duration currentActiveDuration(DateTime nowUtc) => Duration(
        milliseconds: currentActiveDurationMs(
          nowUtc.toUtc().millisecondsSinceEpoch,
        ),
      );

  int currentTotalPausedDurationMs(int nowMs) {
    if (isPaused && pausedAtMs != null) {
      return totalPausedDurationMs + math.max(0, nowMs - pausedAtMs!);
    }
    return totalPausedDurationMs;
  }

  /// Mengunci durasi aktif, menandai status `paused`, dan mencatat titik jeda.
  TrackingSessionCheckpoint pauseAt(int nowMs) {
    if (isPaused) return this;
    final lockedDelta =
        lastResumedAtMs != null ? math.max(0, nowMs - lastResumedAtMs!) : 0;
    final intervals = <TrackingPauseInterval>[
      ...pauseIntervals,
      TrackingPauseInterval(pausedAtMs: nowMs),
    ];
    return TrackingSessionCheckpoint(
      sessionId: sessionId,
      activityType: activityType,
      status: statusPaused,
      startedAtMs: startedAtMs,
      activeDurationMs: activeDurationMs + lockedDelta,
      lastResumedAtMs: null,
      pausedAtMs: nowMs,
      totalPausedDurationMs: totalPausedDurationMs,
      pauseIntervals: List<TrackingPauseInterval>.unmodifiable(intervals),
      ownerUserId: ownerUserId,
    );
  }

  /// Melanjutkan sesi dari jeda, menambah total durasi jeda, dan membuka segmen baru.
  TrackingSessionCheckpoint resumeAt(int nowMs) {
    if (isRunning) return this;
    final pauseDelta =
        pausedAtMs != null ? math.max(0, nowMs - pausedAtMs!) : 0;
    final intervals = <TrackingPauseInterval>[...pauseIntervals];
    if (intervals.isNotEmpty && intervals.last.resumedAtMs == null) {
      intervals[intervals.length - 1] =
          intervals.last.copyWith(resumedAtMs: nowMs);
    } else if (pausedAtMs != null) {
      intervals.add(
        TrackingPauseInterval(pausedAtMs: pausedAtMs!, resumedAtMs: nowMs),
      );
    }
    return TrackingSessionCheckpoint(
      sessionId: sessionId,
      activityType: activityType,
      status: statusRunning,
      startedAtMs: startedAtMs,
      activeDurationMs: activeDurationMs,
      lastResumedAtMs: nowMs,
      pausedAtMs: null,
      totalPausedDurationMs: totalPausedDurationMs + pauseDelta,
      pauseIntervals: List<TrackingPauseInterval>.unmodifiable(intervals),
      ownerUserId: ownerUserId,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'sessionId': sessionId,
        'activityType': activityType,
        'status': status,
        'startedAtMs': startedAtMs,
        'activeDurationMs': activeDurationMs,
        'lastResumedAtMs': lastResumedAtMs,
        'pausedAtMs': pausedAtMs,
        'totalPausedDurationMs': totalPausedDurationMs,
        'pauseIntervals': <Map<String, Object?>>[
          for (final iv in pauseIntervals) iv.toJson(),
        ],
        'ownerUserId': ownerUserId,
      };

  static TrackingSessionCheckpoint? fromJson(Map<Object?, Object?> map) {
    final sessionId = (map['sessionId'] as String?)?.trim();
    if (sessionId == null || sessionId.isEmpty) return null;
    final startedAtMs = (map['startedAtMs'] as num?)?.toInt();
    if (startedAtMs == null || startedAtMs < 0) return null;

    final rawStatus = (map['status'] as String?)?.trim();
    final status =
        rawStatus == statusPaused ? statusPaused : statusRunning;
    final activeDurationMs =
        math.max(0, (map['activeDurationMs'] as num?)?.toInt() ?? 0);
    final totalPausedDurationMs =
        math.max(0, (map['totalPausedDurationMs'] as num?)?.toInt() ?? 0);

    final rawResumed = (map['lastResumedAtMs'] as num?)?.toInt();
    final rawPaused = (map['pausedAtMs'] as num?)?.toInt();

    final int? lastResumedAtMs;
    final int? pausedAtMs;
    if (status == statusPaused) {
      lastResumedAtMs = null;
      pausedAtMs = rawPaused ?? (startedAtMs + activeDurationMs);
    } else {
      pausedAtMs = null;
      lastResumedAtMs = rawResumed ?? startedAtMs;
    }

    final intervals = <TrackingPauseInterval>[];
    final rawIntervals = map['pauseIntervals'];
    if (rawIntervals is List) {
      for (final item in rawIntervals) {
        final parsed = TrackingPauseInterval.fromJson(item);
        if (parsed != null) intervals.add(parsed);
      }
    }
    if (status == statusPaused &&
        pausedAtMs != null &&
        (intervals.isEmpty || intervals.last.resumedAtMs != null)) {
      intervals.add(TrackingPauseInterval(pausedAtMs: pausedAtMs));
    }

    return TrackingSessionCheckpoint(
      sessionId: sessionId,
      activityType: TrackingSession.normalizeActivityType(
        map['activityType'] as String?,
      ),
      status: status,
      startedAtMs: startedAtMs,
      activeDurationMs: activeDurationMs,
      lastResumedAtMs: lastResumedAtMs,
      pausedAtMs: pausedAtMs,
      totalPausedDurationMs: totalPausedDurationMs,
      pauseIntervals: List<TrackingPauseInterval>.unmodifiable(intervals),
      ownerUserId: (map['ownerUserId'] as String?)?.trim(),
    );
  }
}

/// Penyimpanan atomik checkpoint sesi aktif ke `SharedPreferences`.
class TrackingSessionCheckpointStore {
  TrackingSessionCheckpointStore({
    Future<SharedPreferences> Function()? prefsLoader,
  }) : _prefsLoader = prefsLoader ?? SharedPreferences.getInstance;

  static final TrackingSessionCheckpointStore instance =
      TrackingSessionCheckpointStore();

  static const String storageKey = 'hiqeo_tracking_session_checkpoint_v1';

  final Future<SharedPreferences> Function() _prefsLoader;
  TrackingSessionCheckpoint? _cached;

  TrackingSessionCheckpoint? get cached => _cached;

  Future<TrackingSessionCheckpoint?> load({String? expectedSessionId}) async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) {
        _cached = null;
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _cached = null;
        return null;
      }
      final checkpoint = TrackingSessionCheckpoint.fromJson(decoded);
      if (checkpoint == null) {
        _cached = null;
        return null;
      }
      if (expectedSessionId != null &&
          checkpoint.sessionId != expectedSessionId) {
        return null;
      }
      _cached = checkpoint;
      return checkpoint;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(TrackingSessionCheckpoint checkpoint) async {
    _cached = checkpoint;
    try {
      final prefs = await _prefsLoader();
      await prefs.setString(storageKey, jsonEncode(checkpoint.toJson()));
    } catch (_) {}
  }

  Future<void> clear({String? onlyIfSessionId}) async {
    if (onlyIfSessionId != null &&
        _cached != null &&
        _cached!.sessionId != onlyIfSessionId) {
      return;
    }
    try {
      final prefs = await _prefsLoader();
      if (onlyIfSessionId != null) {
        final raw = prefs.getString(storageKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map && decoded['sessionId'] != onlyIfSessionId) {
            return;
          }
        }
      }
      _cached = null;
      await prefs.remove(storageKey);
    } catch (_) {
      _cached = null;
    }
  }

  void clearCacheOnly() {
    _cached = null;
  }
}
