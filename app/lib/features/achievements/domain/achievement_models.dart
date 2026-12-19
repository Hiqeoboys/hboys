import 'package:flutter/foundation.dart';

/// Pilar utama pencapaian Hiqeo (5 pilar, masing-masing 5 lencana).
enum BadgePillar {
  eksplorasi('Eksplorasi'),
  vertikal('Vertikal'),
  keselamatan('Keselamatan'),
  atmosfer('Atmosfer'),
  fisik('Fisik');

  const BadgePillar(this.label);
  final String label;
}

/// Tingkat kelangkaan lencana.
enum BadgeTier {
  umum('Umum'),
  langka('Langka'),
  epik('Epik'),
  legendaris('Legendaris');

  const BadgeTier(this.label);
  final String label;
}

/// Definisi statis satu lencana di katalog Hiqeo.
@immutable
class BadgeDefinition {
  const BadgeDefinition({
    required this.id,
    required this.pillar,
    required this.name,
    required this.tier,
    required this.requirementText,
    required this.storyCardCaption,
  });

  final String id;
  final BadgePillar pillar;
  final String name;
  final BadgeTier tier;
  final String requirementText;

  /// Teks singkat yang hanya tampil di Kartu Story 9:16, bukan di bottom sheet detail.
  final String storyCardCaption;
}

enum WeeklyStreakStatus {
  active('ACTIVE', 'Aktif'),
  atRisk('AT_RISK', 'Rawan Putus'),
  shielded('SHIELDED', 'Dilindungi Shield'),
  inactive('INACTIVE', 'Belum Dimulai'),
  broken('BROKEN', 'Terputus');

  const WeeklyStreakStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static WeeklyStreakStatus fromApi(String? raw) {
    final upper = raw?.trim().toUpperCase();
    for (final v in values) {
      if (v.apiValue == upper) return v;
    }
    return WeeklyStreakStatus.inactive;
  }
}

enum MonthlyStreakStatus {
  active('ACTIVE', 'Aktif'),
  atRisk('AT_RISK', 'Rawan Putus'),
  inactive('INACTIVE', 'Belum Dimulai'),
  broken('BROKEN', 'Terputus');

  const MonthlyStreakStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static MonthlyStreakStatus fromApi(String? raw) {
    final upper = raw?.trim().toUpperCase();
    for (final v in values) {
      if (v.apiValue == upper) return v;
    }
    return MonthlyStreakStatus.inactive;
  }
}

enum WeeklyHexState {
  active,
  shielded,
  atRisk,
  pending,
  missed,
}

@immutable
class WeeklyRhythmSlot {
  const WeeklyRhythmSlot({
    required this.weekStartLocal,
    required this.weekEndLocal,
    required this.state,
    required this.sessionCount,
    required this.hikingCount,
    required this.joggingCount,
    required this.earnedShield,
    required this.isCurrentWeek,
  });

  final DateTime weekStartLocal;
  final DateTime weekEndLocal;
  final WeeklyHexState state;
  final int sessionCount;
  final int hikingCount;
  final int joggingCount;
  final bool earnedShield;
  final bool isCurrentWeek;

  Map<String, Object?> toJson() => <String, Object?>{
        'week_start': weekStartLocal.toIso8601String(),
        'week_end': weekEndLocal.toIso8601String(),
        'state': state.name,
        'session_count': sessionCount,
        'hiking_count': hikingCount,
        'jogging_count': joggingCount,
        'earned_shield': earnedShield,
        'is_current_week': isCurrentWeek,
      };

  static WeeklyRhythmSlot? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final start = DateTime.tryParse(raw['week_start']?.toString() ?? '');
    final end = DateTime.tryParse(raw['week_end']?.toString() ?? '');
    if (start == null || end == null) return null;
    final rawState = raw['state']?.toString();
    final state = WeeklyHexState.values.firstWhere(
      (s) => s.name == rawState,
      orElse: () => WeeklyHexState.missed,
    );
    return WeeklyRhythmSlot(
      weekStartLocal: start,
      weekEndLocal: end,
      state: state,
      sessionCount: (raw['session_count'] as num?)?.toInt() ?? 0,
      hikingCount: (raw['hiking_count'] as num?)?.toInt() ?? 0,
      joggingCount: (raw['jogging_count'] as num?)?.toInt() ?? 0,
      earnedShield: raw['earned_shield'] == true,
      isCurrentWeek: raw['is_current_week'] == true,
    );
  }
}

@immutable
class DualLayerStreakSummary {
  const DualLayerStreakSummary({
    required this.weeklyCurrent,
    required this.weeklyLongest,
    required this.weeklyStatus,
    required this.hasRecoveryShield,
    this.shieldEarnedSessionId,
    required this.monthlyCurrent,
    required this.monthlyLongest,
    required this.monthlyStatus,
    required this.recentWeeks,
    required this.computedAtUtc,
  });

  factory DualLayerStreakSummary.empty([DateTime? nowUtc]) =>
      DualLayerStreakSummary(
        weeklyCurrent: 0,
        weeklyLongest: 0,
        weeklyStatus: WeeklyStreakStatus.inactive,
        hasRecoveryShield: false,
        shieldEarnedSessionId: null,
        monthlyCurrent: 0,
        monthlyLongest: 0,
        monthlyStatus: MonthlyStreakStatus.inactive,
        recentWeeks: const <WeeklyRhythmSlot>[],
        computedAtUtc: (nowUtc ?? DateTime.now().toUtc()).toUtc(),
      );

  final int weeklyCurrent;
  final int weeklyLongest;
  final WeeklyStreakStatus weeklyStatus;
  final bool hasRecoveryShield;
  final String? shieldEarnedSessionId;
  final int monthlyCurrent;
  final int monthlyLongest;
  final MonthlyStreakStatus monthlyStatus;
  final List<WeeklyRhythmSlot> recentWeeks;
  final DateTime computedAtUtc;

  Map<String, Object?> toApiJson() => <String, Object?>{
        'weekly_current': weeklyCurrent,
        'weekly_longest': weeklyLongest,
        'weekly_status': weeklyStatus.apiValue,
        'has_recovery_shield': hasRecoveryShield,
        'shield_earned_session_id': shieldEarnedSessionId,
        'monthly_current': monthlyCurrent,
        'monthly_longest': monthlyLongest,
        'monthly_status': monthlyStatus.apiValue,
        'computed_at': computedAtUtc.toUtc().toIso8601String(),
      };

  Map<String, Object?> toLocalCacheJson() => <String, Object?>{
        ...toApiJson(),
        'recent_weeks': <Map<String, Object?>>[
          for (final w in recentWeeks) w.toJson(),
        ],
      };

  static DualLayerStreakSummary fromJson(Map<String, dynamic> map) {
    final weeksRaw = map['recent_weeks'];
    final weeks = <WeeklyRhythmSlot>[];
    if (weeksRaw is List) {
      for (final item in weeksRaw) {
        final parsed = WeeklyRhythmSlot.fromJson(item);
        if (parsed != null) weeks.add(parsed);
      }
    }
    return DualLayerStreakSummary(
      weeklyCurrent: (map['weekly_current'] as num?)?.toInt() ?? 0,
      weeklyLongest: (map['weekly_longest'] as num?)?.toInt() ?? 0,
      weeklyStatus: WeeklyStreakStatus.fromApi(map['weekly_status']?.toString()),
      hasRecoveryShield: map['has_recovery_shield'] == true,
      shieldEarnedSessionId: map['shield_earned_session_id']?.toString(),
      monthlyCurrent: (map['monthly_current'] as num?)?.toInt() ?? 0,
      monthlyLongest: (map['monthly_longest'] as num?)?.toInt() ?? 0,
      monthlyStatus:
          MonthlyStreakStatus.fromApi(map['monthly_status']?.toString()),
      recentWeeks: List<WeeklyRhythmSlot>.unmodifiable(weeks),
      computedAtUtc:
          DateTime.tryParse(map['computed_at']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
    );
  }
}

@immutable
class EvaluatedBadge {
  const EvaluatedBadge({
    required this.definition,
    required this.isUnlocked,
    this.unlockedAtUtc,
    this.sessionId,
    this.mountainName,
    required this.progressCurrent,
    required this.progressTarget,
    required this.progressLabel,
    this.isPinned = false,
  });

  final BadgeDefinition definition;
  final bool isUnlocked;
  final DateTime? unlockedAtUtc;
  final String? sessionId;
  final String? mountainName;
  final double progressCurrent;
  final double progressTarget;
  final String progressLabel;
  final bool isPinned;

  double get progressRatio {
    if (isUnlocked) return 1.0;
    if (progressTarget <= 0) return 0.0;
    return (progressCurrent / progressTarget).clamp(0.0, 1.0);
  }

  EvaluatedBadge copyWith({bool? isPinned}) => EvaluatedBadge(
        definition: definition,
        isUnlocked: isUnlocked,
        unlockedAtUtc: unlockedAtUtc,
        sessionId: sessionId,
        mountainName: mountainName,
        progressCurrent: progressCurrent,
        progressTarget: progressTarget,
        progressLabel: progressLabel,
        isPinned: isPinned ?? this.isPinned,
      );

  Map<String, Object?> toUnlockedApiJson() => <String, Object?>{
        'badge_id': definition.id,
        'unlocked_at': (unlockedAtUtc ?? DateTime.now().toUtc())
            .toUtc()
            .toIso8601String(),
        if (sessionId != null && sessionId!.isNotEmpty) 'session_id': sessionId,
        if (mountainName != null && mountainName!.isNotEmpty)
          'mountain_name': mountainName,
        'is_pinned': isPinned,
      };
}

@immutable
class AchievementSnapshot {
  const AchievementSnapshot({
    required this.streak,
    required this.badges,
    required this.pinnedBadgeIds,
    required this.evaluatedAtUtc,
    this.validSessionCount = 0,
    this.flaggedSpeedCount = 0,
  });

  final DualLayerStreakSummary streak;
  final List<EvaluatedBadge> badges;
  final List<String> pinnedBadgeIds;
  final DateTime evaluatedAtUtc;
  final int validSessionCount;
  final int flaggedSpeedCount;

  int get unlockedCount => badges.where((b) => b.isUnlocked).length;

  List<EvaluatedBadge> get pinnedBadges {
    final byId = <String, EvaluatedBadge>{
      for (final b in badges) b.definition.id: b,
    };
    return <EvaluatedBadge>[
      for (final id in pinnedBadgeIds)
        if (byId[id] != null && byId[id]!.isUnlocked) byId[id]!,
    ];
  }

  AchievementSnapshot withPinnedIds(List<String> nextPinned) {
    final unlockedSet = <String>{
      for (final b in badges)
        if (b.isUnlocked) b.definition.id,
    };
    final clean = <String>[];
    for (final id in nextPinned) {
      if (unlockedSet.contains(id) && !clean.contains(id)) {
        clean.add(id);
        if (clean.length >= 3) break;
      }
    }
    final pinSet = clean.toSet();
    return AchievementSnapshot(
      streak: streak,
      badges: <EvaluatedBadge>[
        for (final b in badges) b.copyWith(isPinned: pinSet.contains(b.definition.id)),
      ],
      pinnedBadgeIds: List<String>.unmodifiable(clean),
      evaluatedAtUtc: evaluatedAtUtc,
      validSessionCount: validSessionCount,
      flaggedSpeedCount: flaggedSpeedCount,
    );
  }
}

@immutable
class RemoteUnlockedBadge {
  const RemoteUnlockedBadge({
    required this.badgeId,
    required this.unlockedAtUtc,
    this.sessionId,
    this.mountainName,
    this.isPinned = false,
  });

  final String badgeId;
  final DateTime unlockedAtUtc;
  final String? sessionId;
  final String? mountainName;
  final bool isPinned;

  static RemoteUnlockedBadge? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['badge_id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    return RemoteUnlockedBadge(
      badgeId: id,
      unlockedAtUtc:
          DateTime.tryParse(raw['unlocked_at']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      sessionId: raw['session_id']?.toString(),
      mountainName: raw['mountain_name']?.toString(),
      isPinned: raw['is_pinned'] == true,
    );
  }
}

@immutable
class RemoteUserAchievements {
  const RemoteUserAchievements({
    required this.canView,
    this.streak,
    this.pinnedBadges = const <RemoteUnlockedBadge>[],
    this.unlockedBadges = const <RemoteUnlockedBadge>[],
    this.unlockedCount = 0,
    this.totalBadges = 25,
    this.serverTimeUtc,
  });

  final bool canView;
  final DualLayerStreakSummary? streak;
  final List<RemoteUnlockedBadge> pinnedBadges;
  final List<RemoteUnlockedBadge> unlockedBadges;
  final int unlockedCount;
  final int totalBadges;
  final DateTime? serverTimeUtc;

  static RemoteUserAchievements fromJson(Map<String, dynamic> map) {
    final canView = map['can_view'] != false;
    final streakMap = map['streak'];
    final streak = streakMap is Map
        ? DualLayerStreakSummary.fromJson(Map<String, dynamic>.from(streakMap))
        : null;

    List<RemoteUnlockedBadge> parseList(Object? raw) {
      if (raw is! List) return const <RemoteUnlockedBadge>[];
      return <RemoteUnlockedBadge>[
        for (final item in raw)
          if (RemoteUnlockedBadge.fromJson(item) case final b?) b,
      ];
    }

    final pinned = parseList(map['pinned_badges']);
    final unlocked = parseList(map['unlocked_badges']);
    return RemoteUserAchievements(
      canView: canView,
      streak: streak,
      pinnedBadges: List<RemoteUnlockedBadge>.unmodifiable(pinned.take(3)),
      unlockedBadges: List<RemoteUnlockedBadge>.unmodifiable(unlocked),
      unlockedCount: (map['unlocked_count'] as num?)?.toInt() ?? unlocked.length,
      totalBadges: (map['total_badges'] as num?)?.toInt() ?? 25,
      serverTimeUtc: DateTime.tryParse(map['server_time']?.toString() ?? '')?.toUtc(),
    );
  }
}
