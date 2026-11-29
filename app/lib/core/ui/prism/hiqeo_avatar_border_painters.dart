import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Avatar border tier resolved from a user's active Hiqeo Plus membership.
enum HiqeoAvatarBorderTier {
  none,
  starter,
  student,
  annual,
  ultima,
}

const Set<String> _ultimaPlanIds = <String>{
  'lifetime',
  'founding',
  'founder',
  'ultima',
  'plus_ultima',
  'plus_founding',
};

const Set<String> _annualPlanIds = <String>{
  'annual',
  'tahunan',
  'yearly',
  'plus_annual',
};

const Set<String> _studentPlanIds = <String>{
  'student_annual',
  'mahasiswa',
  'student',
  'pelajar',
  'plus_student',
};

const Set<String> _starterPlanIds = <String>{
  'trip_pass_3d',
  'starter',
  'plus_starter',
};

const Set<String> _nonCustomPlanIds = <String>{
  ..._starterPlanIds,
  'single',
  'single_hike',
  'one_time',
  'ticket',
  '1x',
  'monthly',
  'monthly_starter',
};

/// Resolves [HiqeoAvatarBorderTier] from active entitlement / profile metadata.
/// Single source of truth used across Community Chat, Leaderboard, Profile, and Friends.
HiqeoAvatarBorderTier resolveAvatarBorderTier({
  required bool isPlus,
  String? planId,
  bool isLifetime = false,
  bool isFounder = false,
  DateTime? expiresAtUtc,
  DateTime? nowUtc,
}) {
  if (!isPlus && !isLifetime && !isFounder) {
    return HiqeoAvatarBorderTier.none;
  }
  if (expiresAtUtc != null) {
    final currentUtc = (nowUtc ?? DateTime.now()).toUtc();
    if (!currentUtc.isBefore(expiresAtUtc.toUtc())) {
      return HiqeoAvatarBorderTier.none;
    }
  }
  final normalized = planId?.trim().toLowerCase() ?? '';
  if (normalized == 'free') {
    return HiqeoAvatarBorderTier.none;
  }
  if (_nonCustomPlanIds.contains(normalized)) {
    return HiqeoAvatarBorderTier.starter;
  }
  if (isFounder || isLifetime || _ultimaPlanIds.contains(normalized)) {
    return HiqeoAvatarBorderTier.ultima;
  }
  if (_annualPlanIds.contains(normalized)) {
    return HiqeoAvatarBorderTier.annual;
  }
  if (_studentPlanIds.contains(normalized)) {
    return HiqeoAvatarBorderTier.student;
  }
  return normalized.isEmpty
      ? HiqeoAvatarBorderTier.starter
      : HiqeoAvatarBorderTier.none;
}

/// Canonical plan ID stored in caches for custom animated avatar borders.
String? canonicalPlanIdForTier(HiqeoAvatarBorderTier tier) => switch (tier) {
      HiqeoAvatarBorderTier.ultima => 'ultima',
      HiqeoAvatarBorderTier.annual => 'annual',
      HiqeoAvatarBorderTier.student => 'student_annual',
      HiqeoAvatarBorderTier.starter || HiqeoAvatarBorderTier.none => null,
    };

String? _pickTrimmedString(Object? value) {
  final trimmed = value?.toString().trim();
  return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
}

/// Resolves normalized avatar tier metadata from any Supabase profile/RPC row.
({HiqeoAvatarBorderTier tier, bool hasPlusRim, String? canonicalPlanId})
    resolveAvatarTierFromRemoteRow(
  Map<String, dynamic> row, {
  String planKey = 'plus_plan_id',
  String rimKey = 'has_plus_rim',
  String isPlusKey = 'is_plus',
  String expiresKey = 'plus_expires_at',
  String isUltimaKey = 'is_ultima',
  String isFounderKey = 'is_founder',
  DateTime? nowUtc,
}) {
  final rawPlan = _pickTrimmedString(row[planKey]) ??
      _pickTrimmedString(row['subscription_tier']) ??
      _pickTrimmedString(row['border_tier']);
  final normalizedPlan = rawPlan?.toLowerCase() ?? '';
  final expiresAtUtc = DateTime.tryParse(
    row[expiresKey]?.toString() ?? '',
  )?.toUtc();
  final isFounder = row[isFounderKey] == true ||
      row['is_founding'] == true ||
      row[isUltimaKey] == true;
  final hasExplicitRim = row.containsKey(rimKey) && row[rimKey] is bool;
  final explicitRim = hasExplicitRim ? (row[rimKey] as bool) : null;

  if (explicitRim == false && rawPlan == null && !isFounder) {
    return (
      tier: HiqeoAvatarBorderTier.none,
      hasPlusRim: false,
      canonicalPlanId: null,
    );
  }

  final hasIsPlusColumn =
      row.containsKey(isPlusKey) || row.containsKey('has_plus_badge');
  final isPlus = hasIsPlusColumn
      ? (row[isPlusKey] == true ||
          row['has_plus_badge'] == true ||
          explicitRim == true ||
          isFounder)
      : (explicitRim == false && !isFounder
          ? false
          : (explicitRim == true || isFounder || rawPlan != null));

  final isLifetime = isFounder ||
      (row[isPlusKey] == true &&
          row.containsKey(expiresKey) &&
          expiresAtUtc == null &&
          !_nonCustomPlanIds.contains(normalizedPlan) &&
          normalizedPlan != 'free');

  final tier = resolveAvatarBorderTier(
    isPlus: isPlus,
    planId: rawPlan,
    isLifetime: isLifetime,
    isFounder: isFounder,
    expiresAtUtc: expiresAtUtc,
    nowUtc: nowUtc,
  );
  final canonical = canonicalPlanIdForTier(tier);
  final hasPlusRim = canonical != null ? true : (explicitRim ?? false);
  return (
    tier: tier,
    hasPlusRim: hasPlusRim,
    canonicalPlanId: canonical,
  );
}

/// Starter keeps its original simple hairline avatar border untouched.
bool tierHasCustomBorder(HiqeoAvatarBorderTier tier) =>
    tier == HiqeoAvatarBorderTier.student ||
    tier == HiqeoAvatarBorderTier.annual ||
    tier == HiqeoAvatarBorderTier.ultima;

/// Annual, Ultima (Founder), and Student borders run subtle shared-clock effects.
bool tierIsAnimated(HiqeoAvatarBorderTier tier) =>
    tier == HiqeoAvatarBorderTier.student ||
    tier == HiqeoAvatarBorderTier.annual ||
    tier == HiqeoAvatarBorderTier.ultima;

/// Transparent asset path and calibrated scale relative to photo circle diameter.
extension HiqeoAvatarBorderAssetX on HiqeoAvatarBorderTier {
  String? get assetPath => switch (this) {
        HiqeoAvatarBorderTier.annual => 'assets/borders/border_annual.png',
        HiqeoAvatarBorderTier.ultima => 'assets/borders/border_ultima.png',
        HiqeoAvatarBorderTier.student => 'assets/borders/border_student.png',
        HiqeoAvatarBorderTier.starter || HiqeoAvatarBorderTier.none => null,
      };

  double get borderScale => switch (this) {
        HiqeoAvatarBorderTier.annual => 1.58,
        HiqeoAvatarBorderTier.ultima => 1.46,
        HiqeoAvatarBorderTier.student => 1.36,
        HiqeoAvatarBorderTier.starter || HiqeoAvatarBorderTier.none => 1.0,
      };
}

/// Lightweight crimson-orange luminous energy sweep overlay for Annual tier.
/// Zero MaskFilter.blur inside paint() for 60 fps low-spec GPU safety.
class AnnualEnergySweepPainter extends CustomPainter {
  AnnualEnergySweepPainter({
    required this.isDark,
    required this.photoDiameter,
    this.clock,
  }) : super(repaint: clock);

  final bool isDark;
  final double photoDiameter;
  final ValueListenable<double>? clock;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = (Offset.zero & size).center;
    final t = clock?.value ?? 1.1;
    final ringR = photoDiameter * 0.56;
    final breath = 0.5 + 0.5 * math.sin(t * math.pi * 2.0 / 3.8);

    // Subtle soft contrast ring backing (no MaskFilter.blur).
    canvas.drawCircle(
      center,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (photoDiameter * 0.14).clamp(2.4, 7.0)
        ..color = const Color(0xFFEF4444).withValues(
          alpha: (isDark ? 0.14 : 0.08) + 0.06 * breath,
        ),
    );

    // Crisp rotating crimson-orange energy highlight sweep along the compass ring.
    final angle = (t / 4.2) * math.pi * 2.0;
    final rect = Rect.fromCircle(center: center, radius: ringR);
    final sweep = SweepGradient(
      transform: GradientRotation(angle),
      colors: const <Color>[
        Color(0x00F97316),
        Color(0x66FB923C),
        Color(0xCCFFF7ED),
        Color(0x66EF4444),
        Color(0x00EF4444),
        Color(0x00EF4444),
      ],
      stops: const <double>[0.0, 0.09, 0.15, 0.22, 0.34, 1.0],
    );
    canvas.drawCircle(
      center,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (photoDiameter * 0.055).clamp(1.2, 3.0)
        ..shader = sweep.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(AnnualEnergySweepPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.photoDiameter != photoDiameter ||
      oldDelegate.clock != clock;
}

/// Pale gold line sweep + subtle ink/gold splash particles for Ultima (Founder).
/// Simplified when compact (photoDiameter <= 36 / outer <= 42 dp). Zero MaskFilter.blur.
class UltimaGoldAuraPainter extends CustomPainter {
  UltimaGoldAuraPainter({
    required this.isDark,
    required this.photoDiameter,
    required this.isCompact,
    this.clock,
  }) : super(repaint: clock);

  static const Color _goldPale = Color(0xFFE5C47A);
  static const Color _goldBright = Color(0xFFFFF4D2);

  final bool isDark;
  final double photoDiameter;
  final bool isCompact;
  final ValueListenable<double>? clock;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = (Offset.zero & size).center;
    final t = clock?.value ?? 1.4;
    final breath = 0.5 + 0.5 * math.sin(t * math.pi * 2.0 / 6.0);
    final ringR = photoDiameter * 0.56;

    // Theme-adaptive subtle aura around the calligraphy dragon silhouette.
    canvas.drawCircle(
      center,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (photoDiameter * 0.15).clamp(2.4, 7.5)
        ..color = (isDark ? const Color(0xFFE2E8F0) : _goldPale).withValues(
          alpha: (isDark ? 0.09 : 0.07) + 0.05 * breath,
        ),
    );

    // Pale gold luminous sweep circling gently around the dragon's spine (~6.0s loop).
    final sweepAngle = (t / 6.0) * math.pi * 2.0 - 2.3;
    final rect = Rect.fromCircle(center: center, radius: ringR);
    final sweep = SweepGradient(
      transform: GradientRotation(sweepAngle),
      colors: <Color>[
        _goldPale.withValues(alpha: 0.0),
        _goldPale.withValues(alpha: 0.42),
        _goldBright.withValues(alpha: 0.86),
        _goldPale.withValues(alpha: 0.38),
        _goldPale.withValues(alpha: 0.0),
        _goldPale.withValues(alpha: 0.0),
      ],
      stops: const <double>[0.0, 0.08, 0.14, 0.21, 0.34, 1.0],
    );
    canvas.drawCircle(
      center,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (photoDiameter * 0.045).clamp(1.1, 2.5)
        ..shader = sweep.createShader(rect),
    );

    // Gentle drifting ink / pale-gold splash particles at outer edge.
    final count = isCompact ? 2 : 5;
    const baseAngles = <double>[0.75, -0.35, 1.85, -1.05, 2.70];
    final twoPi = math.pi * 2.0;
    final baseR = size.shortestSide * 0.45;
    final inkColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);

    for (var i = 0; i < count; i++) {
      final p = (t / 6.0) * twoPi + i * 1.35;
      final angle = baseAngles[i] + 0.05 * math.sin(p);
      final r = baseR + (photoDiameter * 0.025) * math.cos(p * 0.9);
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      final isGold = i.isEven;
      final dotR = ((isCompact ? 0.030 : 0.026) * photoDiameter).clamp(0.75, 1.9);
      final alpha = (0.45 + 0.35 * math.sin(p + 0.4)).clamp(0.18, 0.88);
      canvas.drawCircle(
        pt,
        dotR,
        Paint()..color = (isGold ? _goldPale : inkColor).withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(UltimaGoldAuraPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.photoDiameter != photoDiameter ||
      oldDelegate.isCompact != isCompact ||
      oldDelegate.clock != clock;
}

/// Calm metallic gold diagonal sheen glint across the Student circular frame
/// every ~6.5s. Clipped cleanly to the gold ring annulus, zero MaskFilter.blur.
class StudentGoldSheenPainter extends CustomPainter {
  StudentGoldSheenPainter({
    required this.isDark,
    required this.photoDiameter,
    this.clock,
  }) : super(repaint: clock);

  static const double _cycleSeconds = 6.5;
  final bool isDark;
  final double photoDiameter;
  final ValueListenable<double>? clock;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = (Offset.zero & size).center;
    final t = clock?.value ?? 0.85;
    final ringR = size.shortestSide * 0.436;
    final ringWidth = (size.shortestSide * 0.050).clamp(1.3, 3.8);

    // Soft outer ambient contrast halo around the gold wreath.
    canvas.drawCircle(
      center,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ringWidth * 1.9
        ..color = const Color(0xFF34D399).withValues(alpha: isDark ? 0.14 : 0.09),
    );

    // Metallic diagonal sheen wave passing calmly once every ~6.5s (no spin).
    final phase = (t % _cycleSeconds) / _cycleSeconds;
    // Glint active cleanly across phase [0.0..0.30], calm rest on [0.30..1.0].
    if (phase > 0.30) return;

    final u = phase / 0.30;
    final bandCenter = -0.6 + u * 2.2;
    final rect = Offset.zero & size;
    final glintGradient = LinearGradient(
      begin: Alignment(bandCenter - 0.35, -1.0),
      end: Alignment(bandCenter + 0.35, 1.0),
      colors: const <Color>[
        Color(0x00FFFBEB),
        Color(0x55FDE68A),
        Color(0xDDFFFFFF),
        Color(0x55FDE68A),
        Color(0x00FFFBEB),
      ],
      stops: const <double>[0.0, 0.25, 0.50, 0.75, 1.0],
    );

    final envelope = math.sin(u * math.pi).clamp(0.0, 1.0);
    canvas.drawCircle(
      center,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ringWidth * (0.8 + 0.2 * envelope)
        ..shader = glintGradient.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(StudentGoldSheenPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.photoDiameter != photoDiameter ||
      oldDelegate.clock != clock;
}
