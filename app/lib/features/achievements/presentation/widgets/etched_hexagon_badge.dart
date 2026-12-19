import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../domain/achievement_models.dart';

/// Warna aksen terukir tiap tingkat lencana (kontras terjaga di Obsidian & Alpine Frost).
Color badgeTierAccentColor(BadgeTier tier, {required bool isDark}) {
  return switch (tier) {
    BadgeTier.umum =>
      isDark ? const Color(0xFF9BA6B8) : const Color(0xFF475569),
    BadgeTier.langka =>
      isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
    BadgeTier.epik =>
      isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
    BadgeTier.legendaris =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
  };
}

/// Ikon tematik khusus tiap lencana (tanpa ikon AI generik).
IconData badgeGlyphForId(String badgeId, BadgePillar pillar) {
  return switch (badgeId) {
    'hobbit_adventure' => LucideIcons.footprints,
    'high_ground' => LucideIcons.mountainSnow,
    'limgrave_caelid' => LucideIcons.map,
    'no_waypoint' => LucideIcons.route,
    'climb_em_all' => LucideIcons.compass,
    'lima_cm' => LucideIcons.trendingUp,
    'erdtree_height' => LucideIcons.mountain,
    'foolish_ambitions' => LucideIcons.arrowUpRight,
    'porter_bridges' => LucideIcons.backpack,
    'walk_mordor' => LucideIcons.milestone,
    'marauder_map' => LucideIcons.mapPinOff,
    'spawn_point' => LucideIcons.undo2,
    'balanced_thanos' => LucideIcons.scale,
    'vibranium_knees' => LucideIcons.shieldCheck,
    'bonfire_lit' => LucideIcons.flame,
    'bravo_six' => LucideIcons.moonStar,
    'chihiro_lantern' => LucideIcons.sunset,
    'yuru_camp' => LucideIcons.tent,
    'miller_planet' => LucideIcons.hourglass,
    'carl_balloons' => LucideIcons.calendarCheck,
    'run_forrest' => LucideIcons.wind,
    'saitama_steps' => LucideIcons.activity,
    'training_arc' => LucideIcons.dumbbell,
    'cj_stamina' => LucideIcons.gauge,
    'arrow_knee' => LucideIcons.award,
    _ => switch (pillar) {
        BadgePillar.eksplorasi => LucideIcons.compass,
        BadgePillar.vertikal => LucideIcons.mountain,
        BadgePillar.keselamatan => LucideIcons.shieldCheck,
        BadgePillar.atmosfer => LucideIcons.moon,
        BadgePillar.fisik => LucideIcons.activity,
      },
  };
}

/// Lencana Heksagon Terukir (Etched Hexagon) sebagai motif identitas Hiqeo.
class EtchedHexagonBadge extends StatelessWidget {
  const EtchedHexagonBadge({
    super.key,
    required this.badgeId,
    required this.pillar,
    required this.tier,
    required this.unlocked,
    this.size = 56,
    this.progress = 0,
    this.forceDarkOnPhoto = false,
  });

  final String badgeId;
  final BadgePillar pillar;
  final BadgeTier tier;
  final bool unlocked;
  final double size;
  final double progress;
  final bool forceDarkOnPhoto;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final useDarkStyle = forceDarkOnPhoto || prism.isDark;
    final accent = badgeTierAccentColor(tier, isDark: useDarkStyle);
    final borderColor = unlocked
        ? accent
        : (useDarkStyle
            ? const Color(0xFF9BA6B8).withValues(alpha: 0.36)
            : const Color(0xFF182032).withValues(alpha: 0.24));
    final innerEtchColor = unlocked
        ? accent.withValues(alpha: useDarkStyle ? 0.50 : 0.38)
        : borderColor.withValues(alpha: 0.45);
    final fillColor = unlocked
        ? (forceDarkOnPhoto
            ? const Color(0xCC080B12)
            : accent.withValues(alpha: useDarkStyle ? 0.14 : 0.10))
        : Colors.transparent;
    final glyphColor = unlocked
        ? (forceDarkOnPhoto ? const Color(0xFFF4F1EA) : accent)
        : (useDarkStyle
            ? const Color(0xFF9BA6B8).withValues(alpha: 0.55)
            : const Color(0xFF475569).withValues(alpha: 0.55));

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _EtchedHexagonPainter(
          outerStroke: borderColor,
          innerStroke: innerEtchColor,
          fillColor: fillColor,
          unlocked: unlocked,
          progress: progress.clamp(0.0, 1.0),
          progressColor: accent,
          showDiagonalEtch: unlocked && tier != BadgeTier.umum,
        ),
        child: Center(
          child: Icon(
            badgeGlyphForId(badgeId, pillar),
            size: size * 0.39,
            color: glyphColor,
          ),
        ),
      ),
    );
  }
}

/// Slot kosong berbentuk heksagon terukir tipis untuk Pinned Showcase.
class EmptyEtchedHexagonSlot extends StatelessWidget {
  const EmptyEtchedHexagonSlot({
    super.key,
    this.size = 54,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final stroke = prism.textSecondary.withValues(alpha: 0.28);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _EtchedHexagonPainter(
          outerStroke: stroke,
          innerStroke: stroke.withValues(alpha: 0.55),
          fillColor: Colors.transparent,
          unlocked: false,
          progress: 0,
          progressColor: stroke,
          showDiagonalEtch: false,
        ),
        child: Center(
          child: Icon(
            LucideIcons.plus,
            size: size * 0.30,
            color: prism.textSecondary.withValues(alpha: 0.55),
          ),
        ),
      ),
    );
  }
}

/// Heksagon kompak untuk strip 8 minggu ritme pada Hero Dual-Layer Streak.
class WeeklyRhythmHexagon extends StatelessWidget {
  const WeeklyRhythmHexagon({
    super.key,
    required this.state,
    required this.selected,
    required this.inkColor,
    required this.secondaryInkColor,
    this.size = 34,
  });

  final WeeklyHexState state;
  final bool selected;
  final Color inkColor;
  final Color secondaryInkColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bool filled =
        state == WeeklyHexState.active || state == WeeklyHexState.shielded;
    final Color fillColor = switch (state) {
      WeeklyHexState.active => inkColor.withValues(alpha: 0.90),
      WeeklyHexState.shielded => inkColor.withValues(alpha: 0.22),
      WeeklyHexState.atRisk => const Color(0xFFB82934).withValues(alpha: 0.20),
      WeeklyHexState.pending => Colors.transparent,
      WeeklyHexState.missed => Colors.transparent,
    };
    final Color strokeColor = switch (state) {
      WeeklyHexState.active => inkColor,
      WeeklyHexState.shielded => inkColor,
      WeeklyHexState.atRisk => const Color(0xFFB82934),
      WeeklyHexState.pending => inkColor.withValues(alpha: 0.55),
      WeeklyHexState.missed => secondaryInkColor.withValues(alpha: 0.30),
    };
    final IconData? icon = switch (state) {
      WeeklyHexState.active => LucideIcons.check,
      WeeklyHexState.shielded => LucideIcons.shield,
      WeeklyHexState.atRisk => LucideIcons.clock,
      WeeklyHexState.pending => null,
      WeeklyHexState.missed => null,
    };
    final Color iconColor = state == WeeklyHexState.active
        ? const Color(0xFFF8FAFC)
        : (state == WeeklyHexState.atRisk ? const Color(0xFF991B1B) : inkColor);

    return AnimatedScale(
      scale: selected ? 1.10 : 1.0,
      duration: const Duration(milliseconds: 160),
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _EtchedHexagonPainter(
            outerStroke: strokeColor,
            innerStroke: selected
                ? inkColor
                : strokeColor.withValues(alpha: filled ? 0.45 : 0.25),
            fillColor: fillColor,
            unlocked: filled,
            progress: 0,
            progressColor: strokeColor,
            showDiagonalEtch: false,
            strokeWidthOverride: selected ? 2.1 : 1.35,
          ),
          child: icon != null
              ? Center(
                  child: Icon(icon, size: size * 0.40, color: iconColor),
                )
              : null,
        ),
      ),
    );
  }
}

class _EtchedHexagonPainter extends CustomPainter {
  const _EtchedHexagonPainter({
    required this.outerStroke,
    required this.innerStroke,
    required this.fillColor,
    required this.unlocked,
    required this.progress,
    required this.progressColor,
    required this.showDiagonalEtch,
    this.strokeWidthOverride,
  });

  final Color outerStroke;
  final Color innerStroke;
  final Color fillColor;
  final bool unlocked;
  final double progress;
  final Color progressColor;
  final bool showDiagonalEtch;
  final double? strokeWidthOverride;

  static Path _hexPath(Offset center, double radius) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      // Pointy-top hexagon (-90 deg start)
      final angle = (-math.pi / 2) + (math.pi / 3) * i;
      final pt = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = math.min(size.width, size.height) * 0.46;
    final outerPath = _hexPath(center, baseR);
    final innerPath = _hexPath(center, baseR * 0.84);

    if (fillColor.a > 0) {
      canvas.drawPath(
        outerPath,
        Paint()
          ..style = PaintingStyle.fill
          ..color = fillColor,
      );
    }

    if (showDiagonalEtch) {
      canvas.save();
      canvas.clipPath(innerPath);
      final etchPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = innerStroke.withValues(alpha: 0.28);
      for (double offset = -baseR * 1.4; offset <= baseR * 1.4; offset += 7.5) {
        canvas.drawLine(
          Offset(center.dx + offset - baseR, center.dy + baseR),
          Offset(center.dx + offset + baseR, center.dy - baseR),
          etchPaint,
        );
      }
      canvas.restore();
    }

    final outerWidth = strokeWidthOverride ?? (unlocked ? 1.8 : 1.25);
    canvas.drawPath(
      outerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = outerWidth
        ..strokeJoin = StrokeJoin.round
        ..color = outerStroke,
    );

    canvas.drawPath(
      innerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..strokeJoin = StrokeJoin.round
        ..color = innerStroke,
    );

    // Progres tipis pada sisi heksagon luar saat lencana masih terkunci & punya progres > 0
    if (!unlocked && progress > 0.02) {
      final metrics = outerPath.computeMetrics();
      for (final metric in metrics) {
        final partial = metric.extractPath(0, metric.length * progress);
        canvas.drawPath(
          partial,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.9
            ..strokeCap = StrokeCap.round
            ..color = progressColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_EtchedHexagonPainter oldDelegate) =>
      oldDelegate.outerStroke != outerStroke ||
      oldDelegate.innerStroke != innerStroke ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.unlocked != unlocked ||
      oldDelegate.progress != progress ||
      oldDelegate.progressColor != progressColor ||
      oldDelegate.showDiagonalEtch != showDiagonalEtch ||
      oldDelegate.strokeWidthOverride != strokeWidthOverride;
}
