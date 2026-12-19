import 'dart:math' as math;

import 'package:geo_utils/geo_utils.dart';

import '../../analytics/domain/sport_science_analytics.dart';
import '../../map/domain/generated_gpx_catalog.g.dart';
import '../../map/domain/indonesia_region_resolver.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../plus/domain/hike_analytics.dart';
import '../../tracking/domain/session_distance_validator.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_session.dart';
import 'achievement_models.dart';
import 'badge_catalog.dart';

/// Metadata gunung katalog yang dipakai mesin lencana secara offline.
class CatalogMountainInfo {
  const CatalogMountainInfo({
    required this.mountainId,
    required this.mountainName,
    required this.province,
    required this.maxElevationM,
  });

  final String mountainId;
  final String mountainName;
  final String province;
  final int maxElevationM;
}

/// Indeks cepat katalog gunung dari [kGeneratedGpxCatalog].
class AchievementCatalogLookup {
  AchievementCatalogLookup._({
    required Map<String, CatalogMountainInfo> byMountainId,
    required Map<String, CatalogMountainInfo> byTrailId,
    required Map<String, CatalogMountainInfo> byCanonicalName,
  })  : _byMountainId = byMountainId,
        _byTrailId = byTrailId,
        _byCanonicalName = byCanonicalName;

  factory AchievementCatalogLookup.fromDefaultCatalog() {
    return _cachedDefault ??= AchievementCatalogLookup.fromEntries(
      kGeneratedGpxCatalog,
    );
  }

  factory AchievementCatalogLookup.fromEntries(
    List<GeneratedGpxTrailEntry> entries,
  ) {
    final byId = <String, CatalogMountainInfo>{};
    final byTrail = <String, CatalogMountainInfo>{};
    final byName = <String, CatalogMountainInfo>{};

    for (final e in entries) {
      final idKey = e.mountainId.trim().toLowerCase();
      final existing = byId[idKey];
      final resolvedProvince = (existing != null &&
              existing.province.isNotEmpty &&
              existing.province != 'Indonesia')
          ? existing.province
          : e.province.trim();
      final info = CatalogMountainInfo(
        mountainId: idKey,
        mountainName: e.mountainName.trim(),
        province: resolvedProvince,
        maxElevationM: math.max(existing?.maxElevationM ?? 0, e.maxElevationM),
      );
      byId[idKey] = info;
      byTrail[e.trailId.trim().toLowerCase()] = info;
      byName[MountainPackData.canonicalMountainKey(e.mountainName)] = info;
    }

    return AchievementCatalogLookup._(
      byMountainId: byId,
      byTrailId: byTrail,
      byCanonicalName: byName,
    );
  }

  static AchievementCatalogLookup? _cachedDefault;

  final Map<String, CatalogMountainInfo> _byMountainId;
  final Map<String, CatalogMountainInfo> _byTrailId;
  final Map<String, CatalogMountainInfo> _byCanonicalName;

  CatalogMountainInfo? resolve(TrackingSession session) {
    final mId = session.mountainId?.trim().toLowerCase();
    if (mId != null && mId.isNotEmpty) {
      final hit = _byMountainId[mId];
      if (hit != null) return hit;
    }
    final tId = session.trailId?.trim().toLowerCase();
    if (tId != null && tId.isNotEmpty) {
      final hit = _byTrailId[tId];
      if (hit != null) return hit;
    }
    final mName = session.mountainName?.trim();
    if (mName != null && mName.isNotEmpty) {
      final canonical = MountainPackData.canonicalMountainKey(mName);
      final hit = _byCanonicalName[canonical];
      if (hit != null) return hit;
    }
    return null;
  }
}

/// Mesin deterministik (event-sourced) offline-first untuk Dual-Layer Streak,
/// Recovery Shield otomatis, anti-curang, dan 25 lencana Hiqeo.
class AchievementEngine {
  const AchievementEngine._();

  static const double hikingMaxSpeedKmh = 12.0;
  static const double joggingMaxSpeedKmh = 18.0;
  static const double speedFlagMinSustainedSec = 60.0;
  static const int backdateMaxDays = 14;
  static const double safeDownhillSpeedMPerHour = 520.0;

  /// Menghitung seluruh status streak dan 25 lencana secara deterministik dari
  /// daftar sesi lokal selesai.
  static AchievementSnapshot evaluate({
    required List<HikeSample> samples,
    DateTime? nowLocal,
    DateTime? lastSyncedServerAtUtc,
    List<String> pinnedBadgeIds = const <String>[],
    double heightCm = 170.0,
    AchievementCatalogLookup? catalogLookup,
  }) {
    final refLocal = nowLocal ?? DateTime.now();
    final refUtc = refLocal.toUtc();
    final catalog =
        catalogLookup ?? AchievementCatalogLookup.fromDefaultCatalog();

    final completed = samples
        .where(
          (s) =>
              s.session.status == TrackingSessionStatus.completed &&
              isSessionValidForPersistence(s.session),
        )
        .toList()
      ..sort(
        (a, b) => a.session.startedAtUtc.compareTo(b.session.startedAtUtc),
      );

    final analyzed = <_AnalyzedSession>[];
    var flaggedSpeedCount = 0;

    for (final sample in completed) {
      final flagged = isFlaggedSpeed(sample.session, sample.points);
      if (flagged) {
        flaggedSpeedCount++;
        continue;
      }
      final movingSec = effectiveMovingSeconds(sample.session);
      final wallSec = _effectiveWallSeconds(sample.session, movingSec);
      final backdated = isBackdatedForStreak(
        sample.session,
        lastSyncedServerAtUtc: lastSyncedServerAtUtc,
      );
      final gapDrift = computeSessionFatigueDriftGapPct(sample.points);
      final catalogInfo =
          sample.session.isJogging ? null : catalog.resolve(sample.session);
      final maxAlt = _resolveMaxAltitudeM(sample.session, sample.points);
      final startToEndM = sample.points.length >= 2
          ? distanceMeters(
              sample.points.first.position,
              sample.points.last.position,
            )
          : null;
      final province = _resolveProvince(
        sample.session,
        sample.points,
        catalogInfo,
      );
      final steps = sample.session.steps != null && sample.session.steps! > 0
          ? sample.session.steps!
          : HikeAnalytics.estimateStepsForSession(
              sample.session,
              heightCm: heightCm,
            );
      final downhillSpeed = _computeSustainedDownhillSpeedMPerHour(
        sample.session,
        sample.points,
        movingSec,
      );

      analyzed.add(
        _AnalyzedSession(
          sample: sample,
          startedLocal: sample.session.startedAtUtc.toLocal(),
          endedLocal: (sample.session.endedAtUtc ??
                  sample.session.startedAtUtc.add(Duration(seconds: wallSec)))
              .toLocal(),
          movingSeconds: movingSec,
          wallSeconds: wallSec,
          isBackdatedForStreak: backdated,
          gapDriftPct: gapDrift,
          catalogInfo: catalogInfo,
          maxAltitudeM: maxAlt,
          startToEndDistanceM: startToEndM,
          province: province,
          steps: steps,
          downhillSpeedMPerHour: downhillSpeed,
        ),
      );
    }

    final streakSessions = analyzed
        .where((s) => !s.isBackdatedForStreak)
        .toList(growable: false);

    final weeklyEval = _evaluateWeeklyLayer(
      sessions: streakSessions,
      allNonFlaggedSessions: analyzed,
      nowLocal: refLocal,
    );

    final monthlyEval = _evaluateMonthlyLayer(
      sessions: streakSessions,
      nowLocal: refLocal,
    );

    final streak = DualLayerStreakSummary(
      weeklyCurrent: weeklyEval.current,
      weeklyLongest: weeklyEval.longest,
      weeklyStatus: weeklyEval.status,
      hasRecoveryShield: weeklyEval.hasRecoveryShield,
      shieldEarnedSessionId: weeklyEval.shieldEarnedSessionId,
      monthlyCurrent: monthlyEval.current,
      monthlyLongest: monthlyEval.longest,
      monthlyStatus: monthlyEval.status,
      recentWeeks: weeklyEval.recentWeeks8,
      computedAtUtc: refUtc,
    );

    final evaluatedBadges = _evaluateAll25Badges(
      sessions: analyzed,
      weeklyEval: weeklyEval,
      monthlyEval: monthlyEval,
      nowLocal: refLocal,
    );

    return AchievementSnapshot(
      streak: streak,
      badges: evaluatedBadges,
      pinnedBadgeIds: const <String>[],
      evaluatedAtUtc: refUtc,
      validSessionCount: analyzed.length,
      flaggedSpeedCount: flaggedSpeedCount,
    ).withPinnedIds(pinnedBadgeIds);
  }

  /// Deteksi anti-kendaraan: kecepatan bergulir > 12 km/jam (hiking) atau
  /// > 18 km/jam (jogging) selama > 60 detik berturut-turut.
  static bool isFlaggedSpeed(
    TrackingSession session,
    List<TrackPoint> points,
  ) {
    final limitKmh =
        session.isJogging ? joggingMaxSpeedKmh : hikingMaxSpeedKmh;
    final limitMps = limitKmh / 3.6;

    if (points.length >= 2) {
      var sustainedFastSec = 0.0;
      for (var i = 1; i < points.length; i++) {
        final prev = points[i - 1];
        final curr = points[i];
        final dt =
            curr.timestampUtc.difference(prev.timestampUtc).inMilliseconds /
                1000.0;
        if (dt <= 0) continue;
        if (dt > 120) {
          sustainedFastSec = 0.0;
          continue;
        }
        final distM = distanceMeters(prev.position, curr.position);
        var speedMps = distM / dt;
        if (speedMps <= 0 && curr.speedMps != null && curr.speedMps!.isFinite) {
          speedMps = curr.speedMps!;
        }
        if (speedMps > limitMps) {
          sustainedFastSec += dt;
          if (sustainedFastSec > speedFlagMinSustainedSec) {
            return true;
          }
        } else {
          sustainedFastSec = 0.0;
        }
      }
      return false;
    }

    final moving = effectiveMovingSeconds(session);
    if (moving > speedFlagMinSustainedSec && session.distanceM > 0) {
      final avgMps = session.distanceM / moving;
      if (avgMps > limitMps) return true;
    }
    return false;
  }

  /// Durasi gerak monotonic jika tersedia, untuk mencegah manipulasi jam perangkat.
  static int effectiveMovingSeconds(TrackingSession session) {
    final mono = session.monotonicMovingSeconds;
    if (mono != null && mono > 0) return mono;
    return math.max(0, session.movingSeconds);
  }

  /// Sesi lokal yang belum pernah tersinkron dan tanggalnya > 14 hari sebelum
  /// [lastSyncedServerAtUtc] tidak boleh menambal streak yang sudah putus.
  static bool isBackdatedForStreak(
    TrackingSession session, {
    DateTime? lastSyncedServerAtUtc,
  }) {
    if (lastSyncedServerAtUtc == null) return false;
    if (session.syncStatus == TrackingSession.syncStatusSynced) return false;
    final cutoff =
        lastSyncedServerAtUtc.toUtc().subtract(const Duration(days: backdateMaxDays));
    return session.startedAtUtc.toUtc().isBefore(cutoff);
  }

  /// Senin 00:00 waktu lokal dari tanggal [local].
  static DateTime isoWeekStartLocal(DateTime local) {
    final d = DateTime(local.year, local.month, local.day);
    return DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));
  }

  static DateTime _addDays(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);

  static DateTime _monthStartLocal(DateTime local) =>
      DateTime(local.year, local.month, 1);

  static DateTime _nextMonthLocal(DateTime m) =>
      DateTime(m.year, m.month + 1, 1);

  static bool _isValidWeeklySession(_AnalyzedSession s) {
    final km = s.session.distanceM / 1000.0;
    final min = s.movingSeconds / 60.0;
    if (s.session.isJogging) {
      return km >= 1.5 || min >= 15.0;
    }
    return km >= 1.0 || min >= 20.0;
  }

  static bool _isValidMonthlySummitSession(_AnalyzedSession s) {
    if (s.session.isJogging) return false;
    final km = s.session.distanceM / 1000.0;
    final min = s.movingSeconds / 60.0;
    return km >= 1.5 && (s.session.elevationGainM >= 100.0 || min >= 30.0);
  }

  /// Menghitung Fatigue Drift GAP (%) untuk satu sesi.
  static double? computeSessionFatigueDriftGapPct(List<TrackPoint> pts) {
    if (pts.length < 10) return null;
    final cumulative = <double>[0.0];
    for (var i = 1; i < pts.length; i++) {
      cumulative.add(
        cumulative.last + distanceMeters(pts[i - 1].position, pts[i].position),
      );
    }
    final totalDist = cumulative.last;
    if (totalDist < 500) return null;
    final mid = totalDist / 2.0;

    var h1Dist = 0.0;
    var h1Sec = 0.0;
    var h2Dist = 0.0;
    var h2Sec = 0.0;

    for (var i = 1; i < pts.length; i++) {
      final dt = pts[i]
              .timestampUtc
              .difference(pts[i - 1].timestampUtc)
              .inMilliseconds /
          1000.0;
      if (dt <= 0 || dt > 120) continue;
      final seg = cumulative[i] - cumulative[i - 1];
      if (seg < 0.5) continue;

      final eleA = pts[i - 1].altitudeM;
      final eleB = pts[i].altitudeM;
      final grade = (eleA != null && eleB != null) ? (eleB - eleA) / seg : 0.0;
      final eqSec = dt / gradeAdjustedCostRatio(grade);
      final segMid = (cumulative[i] + cumulative[i - 1]) / 2.0;
      if (segMid <= mid) {
        h1Dist += seg;
        h1Sec += eqSec;
      } else {
        h2Dist += seg;
        h2Sec += eqSec;
      }
    }

    if (h1Dist < 200 || h2Dist < 200 || h1Sec <= 0 || h2Sec <= 0) return null;
    final firstGap = h1Sec / (h1Dist / 1000.0);
    final secondGap = h2Sec / (h2Dist / 1000.0);
    if (firstGap <= 0) return null;
    return ((secondGap - firstGap) / firstGap) * 100.0;
  }

  /// Menghitung rasio ACWR (7 hari / rata-rata 28 hari) tepat pada tanggal lokal tertentu.
  static double? _computeAcwrOnDay(
    List<_AnalyzedSession> sessions,
    DateTime referenceDayLocal,
  ) {
    final refDay = DateTime(
      referenceDayLocal.year,
      referenceDayLocal.month,
      referenceDayLocal.day,
    );
    var acute = 0.0;
    var total28 = 0.0;
    for (final s in sessions) {
      final sessionDay = DateTime(
        s.startedLocal.year,
        s.startedLocal.month,
        s.startedLocal.day,
      );
      final ageDays = refDay.difference(sessionDay).inDays;
      if (ageDays < 0 || ageDays >= 28) continue;
      final load = CrossSessionSportScienceReport.sessionTrainingLoad(s.session);
      total28 += load;
      if (ageDays < 7) acute += load;
    }
    final chronic = total28 / 4.0;
    if (chronic < 0.5) return null;
    return acute / chronic;
  }

  static _WeeklyLayerEvaluation _evaluateWeeklyLayer({
    required List<_AnalyzedSession> sessions,
    required List<_AnalyzedSession> allNonFlaggedSessions,
    required DateTime nowLocal,
  }) {
    final currentWeek = isoWeekStartLocal(nowLocal);
    final validByWeek = <DateTime, List<_AnalyzedSession>>{};

    for (final s in sessions) {
      if (!_isValidWeeklySession(s)) continue;
      final week = isoWeekStartLocal(s.startedLocal);
      if (week.isAfter(currentWeek)) continue;
      validByWeek.putIfAbsent(week, () => <_AnalyzedSession>[]).add(s);
    }

    final weekStates = <DateTime, WeeklyHexState>{};
    final weekEarnedShield = <DateTime, bool>{};

    var current = 0;
    var longest = 0;
    var hasShield = false;
    String? shieldSessionId;
    var consecutiveShielded = 0;
    var contiguousWithShield = 0;
    var longestContiguousWithShield = 0;
    DateTime? arrowKneeUnlockedAt;

    var bonfireRun = 0;
    var longestBonfireRun = 0;
    DateTime? bonfireUnlockedAt;

    if (validByWeek.isNotEmpty) {
      final sortedWeeks = validByWeek.keys.toList()..sort();
      var cursor = sortedWeeks.first;
      while (!cursor.isAfter(currentWeek)) {
        final weekItems = validByWeek[cursor];
        final isCurr = cursor == currentWeek;

        if (weekItems != null && weekItems.isNotEmpty) {
          weekStates[cursor] = WeeklyHexState.active;
          current += 1;
          if (current > longest) longest = current;
          consecutiveShielded = 0;
          contiguousWithShield += 1;
          if (contiguousWithShield > longestContiguousWithShield) {
            longestContiguousWithShield = contiguousWithShield;
          }
          if (contiguousWithShield >= 12 && arrowKneeUnlockedAt == null) {
            arrowKneeUnlockedAt = weekItems.first.endedLocal.toUtc();
          }

          String? earnedId;
          for (final item in weekItems) {
            if (_earnsRecoveryShield(item, allNonFlaggedSessions)) {
              earnedId = item.session.id;
            }
          }
          if (earnedId != null) {
            hasShield = true;
            shieldSessionId = earnedId;
            weekEarnedShield[cursor] = true;
          }

          // Evaluasi Bonfire Lit (#15): ACWR di zona aman 0.8..1.3 pada akhir minggu
          final weekEndDay = _addDays(cursor, 6);
          final evalDay = weekEndDay.isAfter(nowLocal) ? nowLocal : weekEndDay;
          final acwr = _computeAcwrOnDay(allNonFlaggedSessions, evalDay);
          if (acwr != null && acwr >= 0.8 && acwr <= 1.3) {
            bonfireRun += 1;
            if (bonfireRun > longestBonfireRun) longestBonfireRun = bonfireRun;
            if (bonfireRun >= 4 && bonfireUnlockedAt == null) {
              bonfireUnlockedAt = weekItems.last.endedLocal.toUtc();
            }
          } else {
            bonfireRun = 0;
          }
        } else if (isCurr) {
          final isRiskTime = (nowLocal.weekday == DateTime.saturday &&
                  nowLocal.hour >= 8) ||
              nowLocal.weekday == DateTime.sunday;
          weekStates[cursor] = (current > 0 && isRiskTime)
              ? WeeklyHexState.atRisk
              : WeeklyHexState.pending;
        } else {
          // Minggu lampau berakhir tanpa sesi sah
          if (current > 0 && hasShield && consecutiveShielded == 0) {
            weekStates[cursor] = WeeklyHexState.shielded;
            hasShield = false;
            shieldSessionId = null;
            consecutiveShielded = 1;
            // weeklyCurrent tetap utuh (tidak hangus, tidak +1)
            contiguousWithShield += 1;
            if (contiguousWithShield > longestContiguousWithShield) {
              longestContiguousWithShield = contiguousWithShield;
            }
            if (contiguousWithShield >= 12 && arrowKneeUnlockedAt == null) {
              arrowKneeUnlockedAt = _addDays(cursor, 6).toUtc();
            }
            // Minggu SHIELDED ikut menyambung untuk lencana #15 (Bonfire Lit)
            bonfireRun += 1;
            if (bonfireRun > longestBonfireRun) longestBonfireRun = bonfireRun;
            if (bonfireRun >= 4 && bonfireUnlockedAt == null) {
              bonfireUnlockedAt = _addDays(cursor, 6).toUtc();
            }
          } else {
            weekStates[cursor] = WeeklyHexState.missed;
            current = 0;
            consecutiveShielded = 0;
            contiguousWithShield = 0;
            bonfireRun = 0;
          }
        }

        cursor = _addDays(cursor, 7);
      }
    }

    final hasSessionThisWeek = (validByWeek[currentWeek]?.isNotEmpty ?? false);
    final prevWeek = _addDays(currentWeek, -7);
    final prevWasShielded = weekStates[prevWeek] == WeeklyHexState.shielded;
    final isAtRiskWindow =
        (nowLocal.weekday == DateTime.saturday && nowLocal.hour >= 8) ||
            nowLocal.weekday == DateTime.sunday;

    final WeeklyStreakStatus status;
    if (hasSessionThisWeek) {
      status = WeeklyStreakStatus.active;
    } else if (current > 0) {
      if (isAtRiskWindow) {
        status = WeeklyStreakStatus.atRisk;
      } else if (prevWasShielded) {
        status = WeeklyStreakStatus.shielded;
      } else {
        status = WeeklyStreakStatus.active;
      }
    } else if (longest > 0) {
      status = WeeklyStreakStatus.broken;
    } else {
      status = WeeklyStreakStatus.inactive;
    }

    // Bangun strip 8 heksagon ritme mingguan (W-7 s.d. W0)
    final recent8 = <WeeklyRhythmSlot>[];
    for (var offset = -7; offset <= 0; offset++) {
      final wStart = _addDays(currentWeek, offset * 7);
      final wEnd = _addDays(wStart, 6);
      final list = validByWeek[wStart] ?? const <_AnalyzedSession>[];
      final isCurr = offset == 0;
      final state = weekStates[wStart] ??
          (isCurr ? WeeklyHexState.pending : WeeklyHexState.missed);
      recent8.add(
        WeeklyRhythmSlot(
          weekStartLocal: wStart,
          weekEndLocal: wEnd,
          state: state,
          sessionCount: list.length,
          hikingCount: list.where((s) => !s.session.isJogging).length,
          joggingCount: list.where((s) => s.session.isJogging).length,
          earnedShield: weekEarnedShield[wStart] == true,
          isCurrentWeek: isCurr,
        ),
      );
    }

    return _WeeklyLayerEvaluation(
      current: current,
      longest: longest,
      status: status,
      hasRecoveryShield: hasShield,
      shieldEarnedSessionId: shieldSessionId,
      recentWeeks8: List<WeeklyRhythmSlot>.unmodifiable(recent8),
      longestContiguousWithShield: longestContiguousWithShield,
      arrowKneeUnlockedAtUtc: arrowKneeUnlockedAt,
      longestBonfireRun: longestBonfireRun,
      bonfireUnlockedAtUtc: bonfireUnlockedAt,
    );
  }

  static bool _earnsRecoveryShield(
    _AnalyzedSession item,
    List<_AnalyzedSession> allNonFlaggedSessions,
  ) {
    final s = item.session;
    final km = s.distanceM / 1000.0;
    if (!s.isJogging &&
        (s.elevationGainM >= 800.0 ||
            s.elevationLossM >= 800.0 ||
            km >= 12.0)) {
      return true;
    }
    if (km >= 5.0 && item.gapDriftPct != null && item.gapDriftPct! > 25.0) {
      return true;
    }
    final acwr = _computeAcwrOnDay(allNonFlaggedSessions, item.startedLocal);
    if (acwr != null && acwr > 1.3) {
      return true;
    }
    return false;
  }

  static _MonthlyLayerEvaluation _evaluateMonthlyLayer({
    required List<_AnalyzedSession> sessions,
    required DateTime nowLocal,
  }) {
    final currentMonth = _monthStartLocal(nowLocal);
    final validByMonth = <DateTime, List<_AnalyzedSession>>{};

    for (final s in sessions) {
      if (!_isValidMonthlySummitSession(s)) continue;
      final month = _monthStartLocal(s.startedLocal);
      if (month.isAfter(currentMonth)) continue;
      validByMonth.putIfAbsent(month, () => <_AnalyzedSession>[]).add(s);
    }

    var current = 0;
    var longest = 0;
    DateTime? carlUnlockedAt;
    String? carlSessionId;
    String? carlMountain;

    if (validByMonth.isNotEmpty) {
      final sortedMonths = validByMonth.keys.toList()..sort();
      var cursor = sortedMonths.first;
      while (!cursor.isAfter(currentMonth)) {
        final items = validByMonth[cursor];
        final isCurr = cursor == currentMonth;
        if (items != null && items.isNotEmpty) {
          current += 1;
          if (current > longest) longest = current;
          if (current >= 3 && carlUnlockedAt == null) {
            carlUnlockedAt = items.first.endedLocal.toUtc();
            carlSessionId = items.first.session.id;
            carlMountain = items.first.displayMountainName;
          }
        } else if (!isCurr) {
          current = 0;
        }
        cursor = _nextMonthLocal(cursor);
      }
    }

    final hasHikeThisMonth = (validByMonth[currentMonth]?.isNotEmpty ?? false);
    final daysInMonth = DateTime(nowLocal.year, nowLocal.month + 1, 0).day;
    final isLast7Days = (daysInMonth - nowLocal.day) < 7;

    final MonthlyStreakStatus status;
    if (hasHikeThisMonth) {
      status = MonthlyStreakStatus.active;
    } else if (current > 0) {
      status = isLast7Days
          ? MonthlyStreakStatus.atRisk
          : MonthlyStreakStatus.active;
    } else if (longest > 0) {
      status = MonthlyStreakStatus.broken;
    } else {
      status = MonthlyStreakStatus.inactive;
    }

    return _MonthlyLayerEvaluation(
      current: current,
      longest: longest,
      status: status,
      carlUnlockedAtUtc: carlUnlockedAt,
      carlSessionId: carlSessionId,
      carlMountain: carlMountain,
    );
  }

  static List<EvaluatedBadge> _evaluateAll25Badges({
    required List<_AnalyzedSession> sessions,
    required _WeeklyLayerEvaluation weeklyEval,
    required _MonthlyLayerEvaluation monthlyEval,
    required DateTime nowLocal,
  }) {
    final hikes =
        sessions.where((s) => !s.session.isJogging).toList(growable: false);
    final jogs =
        sessions.where((s) => s.session.isJogging).toList(growable: false);

    EvaluatedBadge evalOne(BadgeDefinition def) {
      switch (def.id) {
        // 1. hobbit_adventure
        case 'hobbit_adventure':
          _AnalyzedSession? hit;
          var bestRatio = 0.0;
          for (final h in hikes) {
            final km = h.session.distanceM / 1000.0;
            final gain = h.session.elevationGainM;
            final ratio = math.min(km / 1.0, gain / 50.0).clamp(0.0, 1.0);
            if (ratio > bestRatio) bestRatio = ratio;
            if (km >= 1.0 && gain >= 50.0) {
              hit = h;
              break;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: hit != null ? 1 : bestRatio,
            progressTarget: 1,
            progressLabel: hit != null ? 'Terbuka' : '0 / 1 sesi',
          );

        // 2. high_ground
        case 'high_ground':
          _AnalyzedSession? hit;
          var maxCatalogAlt = 0.0;
          for (final h in hikes) {
            if (h.catalogInfo == null) continue;
            final alt = h.maxAltitudeM ?? 0.0;
            if (alt > maxCatalogAlt) maxCatalogAlt = alt;
            if (alt >= 3000.0) {
              hit = h;
              break;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(maxCatalogAlt, 3000.0),
            progressTarget: 3000.0,
            progressLabel: hit != null
                ? '${_fmtInt(hit.maxAltitudeM?.round() ?? 3000)} mdpl'
                : '${_fmtInt(maxCatalogAlt.round())} / 3.000 mdpl',
          );

        // 3. limgrave_caelid
        case 'limgrave_caelid':
          final provinces = <String>{};
          _AnalyzedSession? hit;
          for (final h in hikes) {
            final p = h.province;
            if (p != null && p.isNotEmpty) {
              provinces.add(p);
              if (provinces.length >= 3 && hit == null) {
                hit = h;
              }
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(provinces.length, 3).toDouble(),
            progressTarget: 3,
            progressLabel: '${provinces.length} / 3 provinsi',
          );

        // 4. no_waypoint
        case 'no_waypoint':
          _AnalyzedSession? hit;
          var bestStraightKm = 0.0;
          for (final h in hikes) {
            final km = h.session.distanceM / 1000.0;
            final straightKm = (h.startToEndDistanceM ?? 0.0) / 1000.0;
            if (straightKm > bestStraightKm) bestStraightKm = straightKm;
            if (km >= 8.0 && straightKm >= 2.0) {
              hit = h;
              break;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestStraightKm, 2.0),
            progressTarget: 2.0,
            progressLabel: hit != null
                ? '${((hit.startToEndDistanceM ?? 2000) / 1000).toStringAsFixed(1).replaceAll('.', ',')} km lintas jalur'
                : '${bestStraightKm.toStringAsFixed(1).replaceAll('.', ',')} / 2,0 km lurus',
          );

        // 5. climb_em_all
        case 'climb_em_all':
          final mountains = <String>{};
          _AnalyzedSession? hit;
          for (final h in hikes) {
            final info = h.catalogInfo;
            if (info != null) {
              mountains.add(info.mountainId);
              if (mountains.length >= 10 && hit == null) {
                hit = h;
              }
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(mountains.length, 10).toDouble(),
            progressTarget: 10,
            progressLabel: '${mountains.length} / 10 gunung',
          );

        // 6. lima_cm
        case 'lima_cm':
          var totalGain = 0.0;
          _AnalyzedSession? hit;
          for (final s in sessions) {
            totalGain += s.session.elevationGainM;
            if (totalGain >= 3676.0 && hit == null) hit = s;
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(totalGain, 3676.0),
            progressTarget: 3676.0,
            progressLabel: '${_fmtInt(totalGain.round())} / 3.676 m',
          );

        // 7. erdtree_height
        case 'erdtree_height':
          var totalGain = 0.0;
          _AnalyzedSession? hit;
          for (final s in sessions) {
            totalGain += s.session.elevationGainM;
            if (totalGain >= 8848.0 && hit == null) hit = s;
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(totalGain, 8848.0),
            progressTarget: 8848.0,
            progressLabel: '${_fmtInt(totalGain.round())} / 8.848 m',
          );

        // 8. foolish_ambitions
        case 'foolish_ambitions':
          _AnalyzedSession? hit;
          var bestGain = 0.0;
          for (final h in hikes) {
            if (h.session.elevationGainM > bestGain) {
              bestGain = h.session.elevationGainM;
            }
            if (h.session.elevationGainM >= 1500.0 && hit == null) {
              hit = h;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestGain, 1500.0),
            progressTarget: 1500.0,
            progressLabel: '${_fmtInt(bestGain.round())} / 1.500 m',
          );

        // 9. porter_bridges
        case 'porter_bridges':
          var totalKm = 0.0;
          _AnalyzedSession? hit;
          for (final s in sessions) {
            totalKm += s.session.distanceM / 1000.0;
            if (totalKm >= 100.0 && hit == null) hit = s;
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(totalKm, 100.0),
            progressTarget: 100.0,
            progressLabel:
                '${totalKm.toStringAsFixed(1).replaceAll('.', ',')} / 100 km',
          );

        // 10. walk_mordor
        case 'walk_mordor':
          _AnalyzedSession? hit;
          var bestKm = 0.0;
          for (final h in hikes) {
            final km = h.session.distanceM / 1000.0;
            if (km > bestKm) bestKm = km;
            if (km >= 20.0 && hit == null) hit = h;
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestKm, 20.0),
            progressTarget: 20.0,
            progressLabel:
                '${bestKm.toStringAsFixed(1).replaceAll('.', ',')} / 20,0 km',
          );

        // 11. marauder_map
        case 'marauder_map':
          _AnalyzedSession? hit;
          var bestOfflinePct = 0.0;
          for (final h in hikes) {
            if (!h.session.offlineMapDownloaded || h.wallSeconds <= 0) continue;
            final pct =
                (h.session.offlineDurationSeconds / h.wallSeconds) * 100.0;
            if (pct > bestOfflinePct) bestOfflinePct = pct;
            if (pct >= 50.0 && hit == null) hit = h;
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestOfflinePct, 50.0),
            progressTarget: 50.0,
            progressLabel: hit != null
                ? 'Terbuka'
                : '${bestOfflinePct.round()}% / 50% offline',
          );

        // 12. spawn_point
        case 'spawn_point':
          _AnalyzedSession? hit;
          var bestBacktrackMin = 0.0;
          for (final h in hikes) {
            final btMin = h.session.backtrackingSeconds / 60.0;
            if (btMin > bestBacktrackMin) bestBacktrackMin = btMin;
            final endDist = h.startToEndDistanceM;
            if (h.session.backtrackingSeconds >= 600 &&
                endDist != null &&
                endDist <= 150.0 &&
                hit == null) {
              hit = h;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestBacktrackMin, 10.0),
            progressTarget: 10.0,
            progressLabel: hit != null
                ? 'Terbuka'
                : '${bestBacktrackMin.floor()} / 10 mnt backtracking',
          );

        // 13. balanced_thanos
        case 'balanced_thanos':
          _AnalyzedSession? hit;
          double? closestDrift;
          for (final h in hikes) {
            final km = h.session.distanceM / 1000.0;
            final drift = h.gapDriftPct;
            if (km < 5.0 || drift == null) continue;
            final absDrift = drift.abs();
            if (closestDrift == null || absDrift < closestDrift) {
              closestDrift = absDrift;
            }
            if (absDrift <= 15.0 && hit == null) {
              hit = h;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: hit != null ? 1.0 : 0.0,
            progressTarget: 1.0,
            progressLabel: hit != null
                ? 'Drift ${hit.gapDriftPct!.abs().toStringAsFixed(1).replaceAll('.', ',')}%'
                : (closestDrift != null
                    ? 'Drift terbaik ${closestDrift.toStringAsFixed(1).replaceAll('.', ',')}%'
                    : '0 / 1 sesi >= 5 km'),
          );

        // 14. vibranium_knees
        case 'vibranium_knees':
          _AnalyzedSession? hit;
          var bestSafeLoss = 0.0;
          for (final h in hikes) {
            final safeSpeed = h.downhillSpeedMPerHour == null ||
                h.downhillSpeedMPerHour! < safeDownhillSpeedMPerHour;
            if (!safeSpeed) continue;
            if (h.session.elevationLossM > bestSafeLoss) {
              bestSafeLoss = h.session.elevationLossM;
            }
            if (h.session.elevationLossM >= 1000.0 && hit == null) {
              hit = h;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestSafeLoss, 1000.0),
            progressTarget: 1000.0,
            progressLabel: '${_fmtInt(bestSafeLoss.round())} / 1.000 m turun',
          );

        // 15. bonfire_lit
        case 'bonfire_lit':
          final unlocked = weeklyEval.longestBonfireRun >= 4;
          return EvaluatedBadge(
            definition: def,
            isUnlocked: unlocked,
            unlockedAtUtc: unlocked ? weeklyEval.bonfireUnlockedAtUtc : null,
            progressCurrent: math.min(weeklyEval.longestBonfireRun, 4).toDouble(),
            progressTarget: 4.0,
            progressLabel: '${math.min(weeklyEval.longestBonfireRun, 4)} / 4 minggu',
          );

        // 16. bravo_six
        case 'bravo_six':
          _AnalyzedSession? hit;
          for (final h in hikes) {
            final startMin = h.startedLocal.hour * 60 + h.startedLocal.minute;
            final inDawnWindow = startMin >= 60 && startMin <= 270; // 01:00..04:30
            if (inDawnWindow &&
                h.movingSeconds >= 90 * 60 &&
                h.session.elevationGainM >= 300.0) {
              hit = h;
              break;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: hit != null ? 1.0 : 0.0,
            progressTarget: 1.0,
            progressLabel: hit != null ? 'Terbuka' : '0 / 1 pendakian dini hari',
          );

        // 17. chihiro_lantern
        case 'chihiro_lantern':
          _AnalyzedSession? hit;
          for (final h in hikes) {
            final startMin = h.startedLocal.hour * 60 + h.startedLocal.minute;
            final endMin = h.endedLocal.hour * 60 + h.endedLocal.minute;
            final sameDay = h.startedLocal.year == h.endedLocal.year &&
                h.startedLocal.month == h.endedLocal.month &&
                h.startedLocal.day == h.endedLocal.day;
            final crossedDusk = !sameDay || startMin < 18 * 60 + 30;
            final endedEvening = endMin >= 18 * 60 + 30 && endMin <= 22 * 60;
            if (crossedDusk &&
                endedEvening &&
                _hasIntactGpsTrack(h.sample.points, h.wallSeconds)) {
              hit = h;
              break;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: hit != null ? 1.0 : 0.0,
            progressTarget: 1.0,
            progressLabel: hit != null ? 'Terbuka' : '0 / 1 pendakian senja',
          );

        // 18. yuru_camp
        case 'yuru_camp':
          _AnalyzedSession? hit;
          var bestHours = 0.0;
          for (final h in hikes) {
            final km = h.session.distanceM / 1000.0;
            final hrs = h.wallSeconds / 3600.0;
            if (km >= 3.0 && hrs > bestHours) bestHours = hrs;
            if (h.wallSeconds >= 3 * 3600 && km >= 3.0) {
              final restRatio =
                  (h.wallSeconds - h.movingSeconds) / h.wallSeconds;
              if (restRatio >= 0.30 && restRatio <= 0.55) {
                hit = h;
                break;
              }
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: hit != null ? 3.0 : math.min(bestHours, 3.0),
            progressTarget: 3.0,
            progressLabel: hit != null
                ? 'Terbuka'
                : '${bestHours.toStringAsFixed(1).replaceAll('.', ',')} / 3,0 jam',
          );

        // 19. miller_planet
        case 'miller_planet':
          _AnalyzedSession? hit;
          var bestWallHrs = 0.0;
          for (final h in hikes) {
            final hrs = h.wallSeconds / 3600.0;
            if (hrs > bestWallHrs) bestWallHrs = hrs;
            if (h.wallSeconds >= 8 * 3600 && h.movingSeconds >= 300 * 60) {
              hit = h;
              break;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestWallHrs, 8.0),
            progressTarget: 8.0,
            progressLabel:
                '${bestWallHrs.toStringAsFixed(1).replaceAll('.', ',')} / 8,0 jam',
          );

        // 20. carl_balloons
        case 'carl_balloons':
          final unlocked = monthlyEval.longest >= 3;
          return EvaluatedBadge(
            definition: def,
            isUnlocked: unlocked,
            unlockedAtUtc: unlocked ? monthlyEval.carlUnlockedAtUtc : null,
            sessionId: unlocked ? monthlyEval.carlSessionId : null,
            mountainName: unlocked ? monthlyEval.carlMountain : null,
            progressCurrent: math.min(monthlyEval.longest, 3).toDouble(),
            progressTarget: 3.0,
            progressLabel: '${math.min(monthlyEval.longest, 3)} / 3 bulan',
          );

        // 21. run_forrest
        case 'run_forrest':
          _AnalyzedSession? hit;
          var bestKm = 0.0;
          for (final j in jogs) {
            final km = j.session.distanceM / 1000.0;
            if (km > bestKm) bestKm = km;
            if (km >= 3.0 && j.movingSeconds >= 15 * 60) {
              hit = j;
              break;
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestKm, 3.0),
            progressTarget: 3.0,
            progressLabel: hit != null
                ? 'Terbuka'
                : '${bestKm.toStringAsFixed(1).replaceAll('.', ',')} / 3,0 km',
          );

        // 22. saitama_steps
        case 'saitama_steps':
          var totalSteps = 0;
          _AnalyzedSession? hit;
          for (final s in sessions) {
            totalSteps += s.steps;
            if (totalSteps >= 100000 && hit == null) hit = s;
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(totalSteps, 100000).toDouble(),
            progressTarget: 100000.0,
            progressLabel: '${_fmtInt(totalSteps)} / 100.000 langkah',
          );

        // 23. training_arc
        case 'training_arc':
          _AnalyzedSession? hit;
          var bestPriorJogs = 0;
          final qualifyingJogs = jogs
              .where((j) => j.session.distanceM >= 2000.0)
              .toList(growable: false);
          for (final h in hikes) {
            if (h.session.elevationGainM < 800.0) continue;
            final windowStart =
                h.session.startedAtUtc.subtract(const Duration(days: 14));
            var count = 0;
            for (final j in qualifyingJogs) {
              if (!j.session.startedAtUtc.isBefore(windowStart) &&
                  j.session.startedAtUtc.isBefore(h.session.startedAtUtc)) {
                count++;
              }
            }
            if (count > bestPriorJogs) bestPriorJogs = count;
            if (count >= 3 && hit == null) {
              hit = h;
            }
          }
          if (hit == null && bestPriorJogs == 0) {
            final recentCutoff =
                nowLocal.toUtc().subtract(const Duration(days: 14));
            bestPriorJogs = qualifyingJogs
                .where((j) => !j.session.startedAtUtc.isBefore(recentCutoff))
                .length;
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestPriorJogs, 3).toDouble(),
            progressTarget: 3.0,
            progressLabel: '${math.min(bestPriorJogs, 3)} / 3 sesi jogging',
          );

        // 24. cj_stamina
        case 'cj_stamina':
          _AnalyzedSession? hit;
          var bestWindowKm = 0.0;
          var left = 0;
          var rollingM = 0.0;
          for (var right = 0; right < jogs.length; right++) {
            final rightStart = jogs[right].session.startedAtUtc;
            rollingM += jogs[right].session.distanceM;
            while (left < right &&
                rightStart.difference(jogs[left].session.startedAtUtc) >
                    const Duration(days: 30)) {
              rollingM -= jogs[left].session.distanceM;
              left++;
            }
            final km = rollingM / 1000.0;
            if (km > bestWindowKm) bestWindowKm = km;
            if (km >= 42.2 && hit == null) {
              hit = jogs[right];
            }
          }
          return _buildBadge(
            def,
            hit: hit,
            progressCurrent: math.min(bestWindowKm, 42.2),
            progressTarget: 42.2,
            progressLabel:
                '${bestWindowKm.toStringAsFixed(1).replaceAll('.', ',')} / 42,2 km',
          );

        // 25. arrow_knee
        case 'arrow_knee':
          final unlocked = weeklyEval.longestContiguousWithShield >= 12;
          return EvaluatedBadge(
            definition: def,
            isUnlocked: unlocked,
            unlockedAtUtc: unlocked ? weeklyEval.arrowKneeUnlockedAtUtc : null,
            progressCurrent:
                math.min(weeklyEval.longestContiguousWithShield, 12).toDouble(),
            progressTarget: 12.0,
            progressLabel:
                '${math.min(weeklyEval.longestContiguousWithShield, 12)} / 12 minggu',
          );

        default:
          return EvaluatedBadge(
            definition: def,
            isUnlocked: false,
            progressCurrent: 0,
            progressTarget: 1,
            progressLabel: '0 / 1',
          );
      }
    }

    return List<EvaluatedBadge>.unmodifiable(<EvaluatedBadge>[
      for (final def in kHiqeoBadgeCatalog) evalOne(def),
    ]);
  }

  static EvaluatedBadge _buildBadge(
    BadgeDefinition def, {
    required _AnalyzedSession? hit,
    required double progressCurrent,
    required double progressTarget,
    required String progressLabel,
  }) {
    return EvaluatedBadge(
      definition: def,
      isUnlocked: hit != null,
      unlockedAtUtc: hit?.endedLocal.toUtc(),
      sessionId: hit?.session.id,
      mountainName: hit?.displayMountainName,
      progressCurrent: progressCurrent,
      progressTarget: progressTarget,
      progressLabel: progressLabel,
    );
  }

  static int _effectiveWallSeconds(TrackingSession session, int movingSec) {
    final ended = session.endedAtUtc;
    if (ended == null) return movingSec;
    final wall = ended.difference(session.startedAtUtc).inSeconds;
    return math.max(movingSec, wall);
  }

  static double? _resolveMaxAltitudeM(
    TrackingSession session,
    List<TrackPoint> points,
  ) {
    double? best =
        (session.maxElevationM != null &&
                session.maxElevationM!.isFinite &&
                session.maxElevationM! > 0)
            ? session.maxElevationM
            : null;
    for (final pt in points) {
      final alt = pt.altitudeM;
      if (alt != null && alt.isFinite && alt > 0) {
        if (best == null || alt > best) best = alt;
      }
    }
    return best;
  }

  static String? _resolveProvince(
    TrackingSession session,
    List<TrackPoint> points,
    CatalogMountainInfo? catalogInfo,
  ) {
    if (catalogInfo != null &&
        catalogInfo.province.isNotEmpty &&
        catalogInfo.province.toLowerCase() != 'indonesia') {
      return catalogInfo.province;
    }
    if (points.isNotEmpty) {
      final resolved = IndonesiaRegionResolver.resolve(
        lat: points.first.lat,
        lon: points.first.lon,
      );
      if (resolved.trim().isNotEmpty &&
          resolved.trim().toLowerCase() != 'indonesia') {
        return resolved.trim();
      }
    }
    return null;
  }

  static double? _computeSustainedDownhillSpeedMPerHour(
    TrackingSession session,
    List<TrackPoint> points,
    int movingSec,
  ) {
    if (points.length >= 2) {
      var verticalLoss = 0.0;
      var durationSec = 0.0;
      for (var i = 1; i < points.length; i++) {
        final prev = points[i - 1];
        final curr = points[i];
        final dt =
            curr.timestampUtc.difference(prev.timestampUtc).inMilliseconds /
                1000.0;
        if (dt <= 0 || dt > 60) continue;
        final eleA = prev.altitudeM;
        final eleB = curr.altitudeM;
        if (eleA == null || eleB == null) continue;
        final dist = distanceMeters(prev.position, curr.position);
        if (dist < 1.0) continue;
        final drop = eleA - eleB;
        if (drop > 0 && (drop / dist) >= 0.05) {
          verticalLoss += drop;
          durationSec += dt;
        }
      }
      if (verticalLoss >= 15.0 && durationSec >= 120.0) {
        return verticalLoss / (durationSec / 3600.0);
      }
    }
    if (session.elevationLossM > 0 && movingSec >= 120) {
      return session.elevationLossM / (movingSec / 3600.0);
    }
    return null;
  }

  static bool _hasIntactGpsTrack(List<TrackPoint> points, int wallSeconds) {
    if (points.length < 4) return false;
    var maxGapSec = 0.0;
    for (var i = 1; i < points.length; i++) {
      final dt = points[i]
              .timestampUtc
              .difference(points[i - 1].timestampUtc)
              .inMilliseconds /
          1000.0;
      if (dt > maxGapSec) maxGapSec = dt;
    }
    if (maxGapSec > 2700) return false; // Jeda > 45 menit berarti trek terputus
    final spanSec = points.last.timestampUtc
        .difference(points.first.timestampUtc)
        .inSeconds;
    return wallSeconds <= 0 || spanSec >= wallSeconds * 0.5;
  }

  static String _fmtInt(int value) {
    return value.toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (_) => '.',
        );
  }
}

class _AnalyzedSession {
  const _AnalyzedSession({
    required this.sample,
    required this.startedLocal,
    required this.endedLocal,
    required this.movingSeconds,
    required this.wallSeconds,
    required this.isBackdatedForStreak,
    required this.gapDriftPct,
    required this.catalogInfo,
    required this.maxAltitudeM,
    required this.startToEndDistanceM,
    required this.province,
    required this.steps,
    required this.downhillSpeedMPerHour,
  });

  final HikeSample sample;
  final DateTime startedLocal;
  final DateTime endedLocal;
  final int movingSeconds;
  final int wallSeconds;
  final bool isBackdatedForStreak;
  final double? gapDriftPct;
  final CatalogMountainInfo? catalogInfo;
  final double? maxAltitudeM;
  final double? startToEndDistanceM;
  final String? province;
  final int steps;
  final double? downhillSpeedMPerHour;

  TrackingSession get session => sample.session;

  String? get displayMountainName {
    final direct = session.mountainName?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    return catalogInfo?.mountainName;
  }
}

class _WeeklyLayerEvaluation {
  const _WeeklyLayerEvaluation({
    required this.current,
    required this.longest,
    required this.status,
    required this.hasRecoveryShield,
    required this.shieldEarnedSessionId,
    required this.recentWeeks8,
    required this.longestContiguousWithShield,
    required this.arrowKneeUnlockedAtUtc,
    required this.longestBonfireRun,
    required this.bonfireUnlockedAtUtc,
  });

  final int current;
  final int longest;
  final WeeklyStreakStatus status;
  final bool hasRecoveryShield;
  final String? shieldEarnedSessionId;
  final List<WeeklyRhythmSlot> recentWeeks8;
  final int longestContiguousWithShield;
  final DateTime? arrowKneeUnlockedAtUtc;
  final int longestBonfireRun;
  final DateTime? bonfireUnlockedAtUtc;
}

class _MonthlyLayerEvaluation {
  const _MonthlyLayerEvaluation({
    required this.current,
    required this.longest,
    required this.status,
    required this.carlUnlockedAtUtc,
    required this.carlSessionId,
    required this.carlMountain,
  });

  final int current;
  final int longest;
  final MonthlyStreakStatus status;
  final DateTime? carlUnlockedAtUtc;
  final String? carlSessionId;
  final String? carlMountain;
}
