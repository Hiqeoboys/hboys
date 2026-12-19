import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/hiqeo_state_view.dart';
import '../application/achievement_controller.dart';
import '../domain/achievement_models.dart';
import 'story_card_editor_page.dart';
import 'widgets/etched_hexagon_badge.dart';

enum _BadgeStatusFilter {
  all('Semua'),
  unlocked('Terbuka'),
  locked('Terkunci');

  const _BadgeStatusFilter(this.label);
  final String label;
}

/// Halaman Pencapaian (25 Lencana) & Dual-Layer Streak bergaya Open Canvas.
class AchievementsPage extends StatefulWidget {
  const AchievementsPage({
    super.key,
    this.controller,
  });

  final AchievementController? controller;

  @override
  State<AchievementsPage> createState() => _AchievementsPageState();
}

class _AchievementsPageState extends State<AchievementsPage> {
  late final AchievementController _controller;
  BadgePillar? _selectedPillar;
  _BadgeStatusFilter _statusFilter = _BadgeStatusFilter.all;
  int _selectedWeekIndex = 7;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? AchievementController.instance;
    unawaited(_controller.initialize(syncIfOnline: true));
  }

  List<EvaluatedBadge> _filteredBadges(List<EvaluatedBadge> all) {
    return all.where((b) {
      if (_selectedPillar != null && b.definition.pillar != _selectedPillar) {
        return false;
      }
      if (_statusFilter == _BadgeStatusFilter.unlocked && !b.isUnlocked) {
        return false;
      }
      if (_statusFilter == _BadgeStatusFilter.locked && b.isUnlocked) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  void _openStoryForStreak(DualLayerStreakSummary streak) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => StoryCardEditorPage.streak(streak: streak),
      ),
    );
  }

  void _openStoryForBadge(EvaluatedBadge badge) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => StoryCardEditorPage.badge(badge: badge),
      ),
    );
  }

  Future<void> _showBadgeDetailSheet(EvaluatedBadge initialBadge) async {
    final badgeId = initialBadge.definition.id;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: HiqeoPrismTheme.of(context).canvasColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: _controller,
          builder: (ctx, _) {
            final prism = HiqeoPrismTheme.of(ctx);
            final current = _controller.badges.firstWhere(
              (b) => b.definition.id == badgeId,
              orElse: () => initialBadge,
            );
            final def = current.definition;
            final tierColor =
                badgeTierAccentColor(def.tier, isDark: prism.isDark);
            final safeBottom = MediaQuery.paddingOf(ctx).bottom;

            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24, 14, 24, 20 + safeBottom),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: prism.textSecondary.withValues(alpha: 0.30),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Center(
                      child: EtchedHexagonBadge(
                        badgeId: def.id,
                        pillar: def.pillar,
                        tier: def.tier,
                        unlocked: current.isUnlocked,
                        progress: current.progressRatio,
                        size: 84,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      def.tier.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        color: tierColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      def.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 21,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.35,
                        color: prism.textPrimary,
                      ),
                    ),
                    const HiqeoOpenCanvasDivider(verticalSpacing: 20),
                    Text(
                      'Syarat',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: prism.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      def.requirementText,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.45,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      current.isUnlocked ? 'Status' : 'Progres saat ini',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: prism.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (current.isUnlocked)
                      Text(
                        _formatUnlockedStatus(current),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: prism.textPrimary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      )
                    else ...<Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: current.progressRatio,
                          minHeight: 6,
                          backgroundColor: prism.cardBorderSubtle,
                          valueColor: AlwaysStoppedAnimation<Color>(tierColor),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        current.progressLabel,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: prism.textPrimary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ],
                    if (current.isUnlocked) ...<Widget>[
                      const SizedBox(height: 24),
                      _SheetActionButton(
                        key: ValueKey<String>('badge-pin-btn-${def.id}'),
                        label: current.isPinned
                            ? 'Lepas dari Profil'
                            : 'Sematkan ke Profil',
                        icon: current.isPinned
                            ? LucideIcons.pinOff
                            : LucideIcons.pin,
                        filled: false,
                        onTap: () async {
                          unawaited(HapticFeedback.selectionClick());
                          final err = await _controller.togglePin(def.id);
                          if (!mounted) return;
                          if (err != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(err)),
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      _SheetActionButton(
                        key: ValueKey<String>('badge-story-btn-${def.id}'),
                        label: 'Buat Kartu Story',
                        icon: LucideIcons.share2,
                        filled: true,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _openStoryForBadge(current);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatUnlockedStatus(EvaluatedBadge badge) {
    final parts = <String>['Terbuka'];
    if (badge.unlockedAtUtc != null) {
      parts.add(_formatShortDate(badge.unlockedAtUtc!.toLocal()));
    }
    if (badge.mountainName != null && badge.mountainName!.trim().isNotEmpty) {
      parts.add(badge.mountainName!.trim());
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: prism.canvasColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Row(
                    children: <Widget>[
                      const HiqeoBackButton(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Pencapaian & Streak',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: prism.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: _controller,
                    builder: (context, _) {
                      if (_controller.loading) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const CircularProgressIndicator(),
                              const SizedBox(height: 12),
                              Text(
                                'Menghitung ritme dan lencana lokal…',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: prism.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      if (_controller.error != null &&
                          _controller.snapshot == null) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: HiqeoStateView(
                              icon: LucideIcons.triangleAlert,
                              title: 'Pencapaian belum bisa dimuat',
                              message: _controller.error!,
                              isError: true,
                              actionLabel: 'Coba lagi',
                              onAction: () => unawaited(
                                _controller.recompute(syncIfOnline: true),
                              ),
                            ),
                          ),
                        );
                      }

                      final streak = _controller.streak;
                      final allBadges = _controller.badges;
                      final pinnedBadges =
                          _controller.snapshot?.pinnedBadges ??
                              const <EvaluatedBadge>[];
                      final filtered = _filteredBadges(allBadges);

                      return ListView(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          4,
                          20,
                          28 + safeBottom,
                        ),
                        children: <Widget>[
                          _DualLayerStreakHeroCard(
                            streak: streak,
                            selectedWeekIndex: _selectedWeekIndex,
                            onSelectWeek: (idx) {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() => _selectedWeekIndex = idx);
                            },
                            onShareStreak: () => _openStoryForStreak(streak),
                          ),
                          const HiqeoOpenCanvasDivider(verticalSpacing: 26),
                          _PinnedShowcaseSection(
                            pinnedBadges: pinnedBadges,
                            onTapBadge: (b) =>
                                unawaited(_showBadgeDetailSheet(b)),
                          ),
                          const HiqeoOpenCanvasDivider(verticalSpacing: 26),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  'Koleksi Lencana',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.25,
                                    color: prism.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                '${_controller.snapshot?.unlockedCount ?? 0} / ${allBadges.length}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: prism.textSecondary,
                                  fontFeatures: kHiqeoTabularFigures,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _PillarUnderlineTabs(
                            selected: _selectedPillar,
                            onChanged: (pillar) {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() => _selectedPillar = pillar);
                            },
                          ),
                          const SizedBox(height: 12),
                          _BadgeStatusBar(
                            count: filtered.length,
                            selected: _statusFilter,
                            onChanged: (status) {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() => _statusFilter = status);
                            },
                          ),
                          const SizedBox(height: 10),
                          if (filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Column(
                                children: <Widget>[
                                  Text(
                                    'Tidak ada lencana pada filter ini.',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: prism.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: () => setState(() {
                                      _selectedPillar = null;
                                      _statusFilter = _BadgeStatusFilter.all;
                                    }),
                                    child: Text(
                                      'Tampilkan semua lencana',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: prism.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            for (var i = 0; i < filtered.length; i++) ...<Widget>[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  thickness: 0.75,
                                  color: prism.cardBorderSubtle,
                                ),
                              _BadgeListItem(
                                badge: filtered[i],
                                onTap: () =>
                                    unawaited(_showBadgeDetailSheet(filtered[i])),
                              ),
                            ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DualLayerStreakHeroCard extends StatelessWidget {
  const _DualLayerStreakHeroCard({
    required this.streak,
    required this.selectedWeekIndex,
    required this.onSelectWeek,
    required this.onShareStreak,
  });

  final DualLayerStreakSummary streak;
  final int selectedWeekIndex;
  final ValueChanged<int> onSelectWeek;
  final VoidCallback onShareStreak;

  @override
  Widget build(BuildContext context) {
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    final chipFill = HiqeoGradientCard.chipFillFor(context);
    final chipBorder = HiqeoGradientCard.chipBorderFor(context);
    final weeks = streak.recentWeeks;
    final safeIdx = weeks.isEmpty
        ? 0
        : selectedWeekIndex.clamp(0, weeks.length - 1);
    final selectedSlot = weeks.isEmpty ? null : weeks[safeIdx];

    return HiqeoGradientCard(
      key: const ValueKey<String>('achievements-streak-hero'),
      palette: HiqeoMeshPaletteId.streakPrismAurora,
      borderRadius: 28,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: chipFill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: chipBorder),
                ),
                child: Text(
                  streak.weeklyStatus.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
              if (streak.hasRecoveryShield)
                Container(
                  key: const ValueKey<String>('streak-shield-ready-chip'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: chipFill,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: chipBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(LucideIcons.shield, size: 13, color: fg),
                      const SizedBox(width: 5),
                      Text(
                        'Recovery Shield',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          IntrinsicHeight(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _HeroCounterColumn(
                    digits: '${streak.weeklyCurrent}',
                    title: 'Minggu Beruntun',
                    subtitle: 'Terpanjang ${streak.weeklyLongest}',
                    fg: fg,
                    fgSub: fgSub,
                  ),
                ),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  color: fg.withValues(alpha: 0.16),
                ),
                Expanded(
                  child: _HeroCounterColumn(
                    digits: '${streak.monthlyCurrent}',
                    title: 'Bulan Puncak',
                    subtitle: streak.monthlyStatus == MonthlyStreakStatus.atRisk
                        ? 'Rawan putus bulan ini'
                        : 'Terpanjang ${streak.monthlyLongest}',
                    fg: fg,
                    fgSub: fgSub,
                  ),
                ),
              ],
            ),
          ),
          if (weeks.isNotEmpty) ...<Widget>[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                for (var i = 0; i < weeks.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == safeIdx,
                      label: _weekSlotDescription(weeks[i]),
                      child: InkWell(
                        key: ValueKey<String>('weekly-hex-$i'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onSelectWeek(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              WeeklyRhythmHexagon(
                                state: weeks[i].state,
                                selected: i == safeIdx,
                                inkColor: fg,
                                secondaryInkColor: fgSub,
                                size: 32,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                weeks[i].isCurrentWeek ? 'Kini' : 'M-${7 - i}',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: i == safeIdx
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: i == safeIdx ? fg : fgSub,
                                  fontFeatures: kHiqeoTabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (selectedSlot != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _weekSlotDescription(selectedSlot),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fgSub,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ],
          ],
          const SizedBox(height: 18),
          Material(
            color: fg,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey<String>('achievements-share-streak-btn'),
              onTap: onShareStreak,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        LucideIcons.share2,
                        size: 16,
                        color: Color(0xFFF8FAFC),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Bagikan Streak',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF8FAFC),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCounterColumn extends StatelessWidget {
  const _HeroCounterColumn({
    required this.digits,
    required this.title,
    required this.subtitle,
    required this.fg,
    required this.fgSub,
  });

  final String digits;
  final String title;
  final String subtitle;
  final Color fg;
  final Color fgSub;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: 36,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: DotMatrixText(
                digits,
                dotSize: 3.0,
                dotGap: 1.0,
                letterSpacing: 2.5,
                color: fg,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: fgSub,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
      ],
    );
  }
}

class _PinnedShowcaseSection extends StatelessWidget {
  const _PinnedShowcaseSection({
    required this.pinnedBadges,
    required this.onTapBadge,
  });

  final List<EvaluatedBadge> pinnedBadges;
  final ValueChanged<EvaluatedBadge> onTapBadge;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Lencana Pilihan',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.25,
                  color: prism.textPrimary,
                ),
              ),
            ),
            Text(
              '${pinnedBadges.length} / 3 di profil',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: prism.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (var slot = 0; slot < 3; slot++) ...<Widget>[
              if (slot > 0) const SizedBox(width: 12),
              Expanded(
                child: slot < pinnedBadges.length
                    ? InkWell(
                        key: ValueKey<String>(
                          'pinned-slot-${pinnedBadges[slot].definition.id}',
                        ),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => onTapBadge(pinnedBadges[slot]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            children: <Widget>[
                              EtchedHexagonBadge(
                                badgeId: pinnedBadges[slot].definition.id,
                                pillar: pinnedBadges[slot].definition.pillar,
                                tier: pinnedBadges[slot].definition.tier,
                                unlocked: true,
                                size: 58,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                pinnedBadges[slot].definition.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.25,
                                  fontWeight: FontWeight.w700,
                                  color: prism.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: <Widget>[
                            const EmptyEtchedHexagonSlot(size: 58),
                            const SizedBox(height: 8),
                            Text(
                              'Slot kosong',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: prism.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Baris daftar lencana Open Canvas.
/// Hanya menampilkan: ikon heksagon terukir, tingkat lencana, nama lencana, & progres.
class _BadgeListItem extends StatelessWidget {
  const _BadgeListItem({
    required this.badge,
    required this.onTap,
  });

  final EvaluatedBadge badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final def = badge.definition;
    final tierColor = badgeTierAccentColor(def.tier, isDark: prism.isDark);

    return Semantics(
      button: true,
      label: '${def.name}, ${def.tier.label}, ${badge.progressLabel}',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey<String>('badge-row-${def.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                EtchedHexagonBadge(
                  badgeId: def.id,
                  pillar: def.pillar,
                  tier: def.tier,
                  unlocked: badge.isUnlocked,
                  progress: badge.progressRatio,
                  size: 54,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        def.tier.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: tierColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        def.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          color: badge.isUnlocked
                              ? prism.textPrimary
                              : prism.textPrimary.withValues(alpha: 0.72),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: badge.progressRatio,
                                minHeight: 4,
                                backgroundColor: prism.cardBorderSubtle,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  badge.isUnlocked
                                      ? prism.accentTeal
                                      : tierColor,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            badge.progressLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: badge.isUnlocked
                                  ? prism.textPrimary
                                  : prism.textSecondary,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tab kategori horizontal bergaya underline bersih (hierarki primer).
class _PillarUnderlineTabs extends StatelessWidget {
  const _PillarUnderlineTabs({
    required this.selected,
    required this.onChanged,
  });

  final BadgePillar? selected;
  final ValueChanged<BadgePillar?> onChanged;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final entries = <({BadgePillar? pillar, String label, String keyName})>[
      (pillar: null, label: 'Semua', keyName: 'badge-pillar-all'),
      for (final p in BadgePillar.values)
        (pillar: p, label: p.label, keyName: 'badge-pillar-${p.name}'),
    ];

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: prism.cardBorderSubtle, width: 0.75),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            for (var i = 0; i < entries.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 18),
              _PillarUnderlineTabItem(
                key: ValueKey<String>(entries[i].keyName),
                label: entries[i].label,
                selected: selected == entries[i].pillar,
                prism: prism,
                onTap: () => onChanged(entries[i].pillar),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PillarUnderlineTabItem extends StatelessWidget {
  const _PillarUnderlineTabItem({
    super.key,
    required this.label,
    required this.selected,
    required this.prism,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final HiqeoPrismTheme prism;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 10,
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                      color: selected ? prism.textPrimary : prism.textSecondary,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  height: 2,
                  color: selected ? prism.textPrimary : Colors.transparent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Baris filter status kompak (hierarki sekunder): jumlah hasil + segmented toggle mini.
class _BadgeStatusBar extends StatelessWidget {
  const _BadgeStatusBar({
    required this.count,
    required this.selected,
    required this.onChanged,
  });

  final int count;
  final _BadgeStatusFilter selected;
  final ValueChanged<_BadgeStatusFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final trackColor = prism.isDark
        ? Colors.white.withValues(alpha: 0.05)
        : prism.textPrimary.withValues(alpha: 0.05);
    final thumbColor = prism.isDark
        ? const Color(0xFF161B27)
        : const Color(0xFFFFFFFF);

    return Row(
      children: <Widget>[
        Text(
          '$count lencana',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: prism.textSecondary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 236),
              child: Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  color: trackColor,
                  borderRadius: BorderRadius.circular(9.5),
                  border: Border.all(color: prism.cardBorderSubtle, width: 0.75),
                ),
                child: Row(
                  children: <Widget>[
                    for (final st in _BadgeStatusFilter.values)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: selected == st,
                          label: st.label,
                          child: Material(
                            color: selected == st
                                ? thumbColor
                                : Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                              side: selected == st
                                  ? BorderSide(
                                      color: prism.cardBorderSubtle,
                                      width: 0.75,
                                    )
                                  : BorderSide.none,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: ValueKey<String>('badge-status-${st.name}'),
                              onTap: () => onChanged(st),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 39,
                                ),
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Text(
                                      st.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: selected == st
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                        color: selected == st
                                            ? prism.textPrimary
                                            : prism.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SheetActionButton extends StatelessWidget {
  const _SheetActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final bg = filled ? prism.ctaBackground : Colors.transparent;
    final fg = filled ? prism.ctaForeground : prism.textPrimary;
    return Material(
      color: bg,
      shape: StadiumBorder(
        side: BorderSide(
          color: filled ? prism.ctaBackground : prism.cardBorderSubtle,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _weekSlotDescription(WeeklyRhythmSlot slot) {
  final range =
      '${_formatDayMonth(slot.weekStartLocal)} s.d. ${_formatDayMonth(slot.weekEndLocal)}';
  return switch (slot.state) {
    WeeklyHexState.active =>
      '$range · ${slot.sessionCount} aktivitas sah${slot.earnedShield ? ' · Shield didapat' : ''}',
    WeeklyHexState.shielded => '$range · Dilindungi Recovery Shield',
    WeeklyHexState.atRisk => '$range · Rawan putus, catat 1 sesi sebelum Minggu malam',
    WeeklyHexState.pending => '$range · Minggu berjalan',
    WeeklyHexState.missed => '$range · Belum ada aktivitas sah',
  };
}

String _formatDayMonth(DateTime local) {
  const months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  return '${local.day} ${months[local.month - 1]}';
}

String _formatShortDate(DateTime local) {
  return '${_formatDayMonth(local)} ${local.year}';
}
