enum TrackingSessionStatus { active, completed }

class TrackingSession {
  static const String activityHiking = 'hiking';
  static const String activityJogging = 'jogging';
  static const String sourceHiqeo = 'hiqeo';
  static const String sourceStrava = 'strava';
  static const String syncStatusPending = 'pending';
  static const String syncStatusSynced = 'synced';
  static const String syncStatusFailed = 'failed';

  static String normalizeActivityType(String? value) =>
      value == activityJogging ? activityJogging : activityHiking;

  static String normalizeSource(String? value) =>
      value?.trim().toLowerCase() == sourceStrava ? sourceStrava : sourceHiqeo;

  const TrackingSession({
    required this.id,
    required this.startedAtUtc,
    this.endedAtUtc,
    this.groupId,
    this.trailId,
    this.distanceM = 0,
    this.movingSeconds = 0,
    this.elevationGainM = 0,
    this.elevationLossM = 0,
    this.status = TrackingSessionStatus.active,
    this.reachedSummit = false,
    this.mountainName,
    this.trailName,
    this.activityType = activityHiking,
    this.source = sourceHiqeo,
    this.ownerUserId,
    this.localUuid,
    this.syncStatus = syncStatusPending,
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

  final String id;
  final DateTime startedAtUtc;
  final DateTime? endedAtUtc;
  final String? groupId;
  final String? trailId;
  final double distanceM;
  final int movingSeconds;
  final double elevationGainM;
  final double elevationLossM;
  final TrackingSessionStatus status;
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

  bool get isJogging => activityType == activityJogging;
  bool get isStravaImport => source == sourceStrava;

  String get effectiveLocalUuid {
    final trimmed = localUuid?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : id;
  }

  TrackingSession copyWith({
    DateTime? endedAtUtc,
    String? trailId,
    double? distanceM,
    int? movingSeconds,
    double? elevationGainM,
    double? elevationLossM,
    TrackingSessionStatus? status,
    bool? reachedSummit,
    String? mountainName,
    String? trailName,
    String? activityType,
    String? source,
    String? ownerUserId,
    String? localUuid,
    String? syncStatus,
    String? mountainId,
    double? maxElevationM,
    double? caloriesKcal,
    int? steps,
    double? trailDistanceM,
    double? startDistanceM,
    double? summitDistanceM,
    double? startToleranceM,
    double? summitToleranceM,
    bool? leaderboardEligible,
    bool? offlineMapDownloaded,
    int? offlineDurationSeconds,
    int? backtrackingSeconds,
    int? monotonicMovingSeconds,
  }) =>
      TrackingSession(
        id: id,
        startedAtUtc: startedAtUtc,
        endedAtUtc: endedAtUtc ?? this.endedAtUtc,
        groupId: groupId,
        trailId: trailId ?? this.trailId,
        distanceM: distanceM ?? this.distanceM,
        movingSeconds: movingSeconds ?? this.movingSeconds,
        elevationGainM: elevationGainM ?? this.elevationGainM,
        elevationLossM: elevationLossM ?? this.elevationLossM,
        status: status ?? this.status,
        reachedSummit: reachedSummit ?? this.reachedSummit,
        mountainName: mountainName ?? this.mountainName,
        trailName: trailName ?? this.trailName,
        activityType: activityType ?? this.activityType,
        source: source ?? this.source,
        ownerUserId: ownerUserId ?? this.ownerUserId,
        localUuid: localUuid ?? this.localUuid,
        syncStatus: syncStatus ?? this.syncStatus,
        mountainId: mountainId ?? this.mountainId,
        maxElevationM: maxElevationM ?? this.maxElevationM,
        caloriesKcal: caloriesKcal ?? this.caloriesKcal,
        steps: steps ?? this.steps,
        trailDistanceM: trailDistanceM ?? this.trailDistanceM,
        startDistanceM: startDistanceM ?? this.startDistanceM,
        summitDistanceM: summitDistanceM ?? this.summitDistanceM,
        startToleranceM: startToleranceM ?? this.startToleranceM,
        summitToleranceM: summitToleranceM ?? this.summitToleranceM,
        leaderboardEligible: leaderboardEligible ?? this.leaderboardEligible,
        offlineMapDownloaded: offlineMapDownloaded ?? this.offlineMapDownloaded,
        offlineDurationSeconds:
            offlineDurationSeconds ?? this.offlineDurationSeconds,
        backtrackingSeconds: backtrackingSeconds ?? this.backtrackingSeconds,
        monotonicMovingSeconds:
            monotonicMovingSeconds ?? this.monotonicMovingSeconds,
      );
}
