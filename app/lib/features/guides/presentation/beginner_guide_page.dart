import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/tokens.dart';
import '../../../design/typography.dart';
import '../../../design/widgets/hiqeo_page_header.dart';
import '../domain/beginner_guide_data.dart';
import '../domain/field_sketch_spec.dart';
import 'widgets/field_sketch_stepper.dart';

/// Halaman Panduan Pemula (100% offline & gratis, 3 Bab, 9 Topik, bergaya Open Canvas).
class BeginnerGuidePage extends StatefulWidget {
  const BeginnerGuidePage({super.key, this.initialTopicId});

  final String? initialTopicId;

  @override
  State<BeginnerGuidePage> createState() => _BeginnerGuidePageState();
}

class _BeginnerGuidePageState extends State<BeginnerGuidePage> {
  String _selectedChapterId = 'semua';
  TentType _selectedTentType = TentType.domeCross;
  TentSizeCategory _selectedTentSize = TentSizeCategory.soloDuo1to2;
  String? _expandedTopicId;
  final Map<String, GlobalKey> _topicKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    for (final topic in kBeginnerGuideTopics) {
      _topicKeys[topic.id] = GlobalKey();
    }
    final initial = widget.initialTopicId?.trim();
    if (initial != null &&
        kBeginnerGuideTopics.any((topic) => topic.id == initial)) {
      _expandedTopicId = initial;
    }

    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _topicKeys[initial]?.currentContext;
        if (ctx != null) {
          unawaited(
            Scrollable.ensureVisible(
              ctx,
              duration: HiqeoMotion.screenFade,
              curve: HiqeoMotion.standard,
              alignment: 0.08,
            ),
          );
        }
      });
    }
  }

  List<BeginnerGuideChapter> get _visibleChapters {
    if (_selectedChapterId == 'semua') return kBeginnerChapters;
    return kBeginnerChapters
        .where((c) => c.id == _selectedChapterId)
        .toList(growable: false);
  }

  void _toggleTopic(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      _expandedTopicId = _expandedTopicId == id ? null : id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final chapters = _visibleChapters;

    return Scaffold(
      backgroundColor: prism.canvasColor,
      appBar: const HiqeoSubpageHeader(title: 'Panduan Pemula'),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          Column(
            children: <Widget>[
              // Filter bab ramping
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: <Widget>[
                    _ChapterChip(
                      chipKey: const ValueKey<String>('guide-filter-semua'),
                      label: 'Semua (9 Topik)',
                      active: _selectedChapterId == 'semua',
                      onTap: () => setState(() => _selectedChapterId = 'semua'),
                    ),
                    for (final ch in kBeginnerChapters) ...<Widget>[
                      const SizedBox(width: 8),
                      _ChapterChip(
                        chipKey: ValueKey<String>('guide-filter-${ch.id}'),
                        label: ch.filterLabel,
                        active: _selectedChapterId == ch.id,
                        onTap: () => setState(() => _selectedChapterId = ch.id),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Divider(height: 1, thickness: 0.75, color: colors.hairline),
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    16,
                    20,
                    32 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var cIdx = 0; cIdx < chapters.length; cIdx++) ...<Widget>[
                        if (cIdx > 0) const SizedBox(height: 24),
                        _ChapterHeading(chapter: chapters[cIdx]),
                        const SizedBox(height: 6),
                        for (final entry in kBeginnerGuideTopics
                            .where((t) => t.chapterId == chapters[cIdx].id)
                            .toList(growable: false)
                            .asMap()
                            .entries) ...<Widget>[
                          if (entry.key > 0)
                            Divider(
                              height: 1,
                              thickness: 0.75,
                              color: colors.hairline,
                            ),
                          _BeginnerTopicSection(
                            key: _topicKeys[entry.value.id],
                            topic: entry.value,
                            expanded: _expandedTopicId == entry.value.id,
                            onToggle: () => _toggleTopic(entry.value.id),
                            selectedTentType: _selectedTentType,
                            selectedTentSize: _selectedTentSize,
                            onTentTypeChanged: (t) =>
                                setState(() => _selectedTentType = t),
                            onTentSizeChanged: (s) =>
                                setState(() => _selectedTentSize = s),
                          ),
                        ],
                      ],
                      const HiqeoOpenCanvasDivider(verticalSpacing: 28),
                      Text(
                        'LANGKAH BERIKUTNYA SEBELUM BERANGKAT',
                        style: HiqeoTypography.overline(colors.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      _BottomShortcutRow(
                        rowKey: const ValueKey<String>(
                          'beginner-shortcut-siap-naik',
                        ),
                        icon: LucideIcons.listChecks,
                        title: 'Siapkan Pendakian',
                        subtitle:
                            'Cek daftar perlengkapan, gunung tujuan, dan kesiapan rombongan.',
                        onTap: () => context.push('/siap-naik'),
                      ),
                      Divider(
                        height: 1,
                        thickness: 0.75,
                        color: colors.hairline,
                      ),
                      _BottomShortcutRow(
                        rowKey: const ValueKey<String>(
                          'beginner-shortcut-safety',
                        ),
                        icon: LucideIcons.shieldAlert,
                        title: 'Panduan Keselamatan & Survival',
                        subtitle:
                            'Pelajari P3K gunung, hipotermia, petir, dan protokol tersesat.',
                        onTap: () => context.push('/p3k'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChapterHeading extends StatelessWidget {
  const _ChapterHeading({required this.chapter});

  final BeginnerGuideChapter chapter;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          chapter.title,
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          chapter.subtitle,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: colors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _ChapterChip extends StatelessWidget {
  const _ChapterChip({
    this.chipKey,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final Key? chipKey;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        key: chipKey,
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            child: AnimatedContainer(
              duration: HiqeoMotion.fast,
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? colors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(17),
                border: Border.all(
                  color: active ? colors.primary : colors.hairline,
                  width: 0.9,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: active ? colors.onPrimary : colors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BeginnerTopicSection extends StatelessWidget {
  const _BeginnerTopicSection({
    super.key,
    required this.topic,
    required this.expanded,
    required this.onToggle,
    required this.selectedTentType,
    required this.selectedTentSize,
    required this.onTentTypeChanged,
    required this.onTentSizeChanged,
  });

  final BeginnerGuideTopic topic;
  final bool expanded;
  final VoidCallback onToggle;
  final TentType selectedTentType;
  final TentSizeCategory selectedTentSize;
  final ValueChanged<TentType> onTentTypeChanged;
  final ValueChanged<TentSizeCategory> onTentSizeChanged;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    final steps = topic.isInteractiveTent
        ? buildTentPitchingSteps(selectedTentType, selectedTentSize)
        : topic.steps;
    final tentSummary = topic.isInteractiveTent
        ? tentSetupSummary(selectedTentType, selectedTentSize)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: expanded,
          label: topic.title,
          child: InkWell(
            key: ValueKey<String>('beginner-topic-toggle-${topic.id}'),
            borderRadius: BorderRadius.circular(12),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          topic.title,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.15,
                            color: prism.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          topic.summary,
                          maxLines: expanded ? 4 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.4,
                            color: prism.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (!expanded)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        '${steps.length} langkah',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ),
                  AnimatedRotation(
                    key: ValueKey<String>(
                      'beginner-topic-chevron-${topic.id}',
                    ),
                    turns: expanded ? 0.5 : 0.0,
                    duration: duration,
                    curve: Curves.easeInOutCubic,
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: 20,
                      color: prism.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ClipRect(
          child: AnimatedSize(
            duration: duration,
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (topic.isInteractiveTent &&
                            tentSummary != null) ...<Widget>[
                          _TentConfigSelector(
                            selectedType: selectedTentType,
                            selectedSize: selectedTentSize,
                            summary: tentSummary,
                            onTypeChanged: onTentTypeChanged,
                            onSizeChanged: onTentSizeChanged,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Divider(
                              height: 1,
                              thickness: 0.75,
                              color: colors.hairline,
                            ),
                          ),
                        ],
                        IllustratedStepDeck(
                          key: ValueKey<String>(
                            topic.isInteractiveTent
                                ? 'deck-${topic.id}-${selectedTentType.name}'
                                : 'deck-${topic.id}',
                          ),
                          deckKeyPrefix: 'beginner-${topic.id}',
                          sectionTitle: 'Langkah Teknis Bergambar',
                          sectionIcon: LucideIcons.compass,
                          steps: steps,
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

class _TentConfigSelector extends StatelessWidget {
  const _TentConfigSelector({
    required this.selectedType,
    required this.selectedSize,
    required this.summary,
    required this.onTypeChanged,
    required this.onSizeChanged,
  });

  final TentType selectedType;
  final TentSizeCategory selectedSize;
  final TentSetupSummary summary;
  final ValueChanged<TentType> onTypeChanged;
  final ValueChanged<TentSizeCategory> onSizeChanged;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Pilih Jenis Tenda',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            for (final type in TentType.values)
              _ChoicePill(
                pillKey: ValueKey<String>('tent-type-${type.name}'),
                label: type.label,
                selected: type == selectedType,
                onTap: () => onTypeChanged(type),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Ukuran / Kapasitas Tenda',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            for (final size in TentSizeCategory.values)
              _ChoicePill(
                pillKey: ValueKey<String>('tent-size-${size.name}'),
                label: size.label,
                selected: size == selectedSize,
                onTap: () => onSizeChanged(size),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: <Widget>[
            _SpecItem(icon: LucideIcons.users, label: summary.crewLabel),
            _SpecItem(
              icon: LucideIcons.mapPin,
              label: 'Min. ${summary.stakesLabel}',
            ),
            _SpecItem(icon: LucideIcons.ruler, label: summary.guylineLabel),
            if (summary.ridgePoleNote != null)
              _SpecItem(
                icon: LucideIcons.compass,
                label: summary.ridgePoleNote!,
                accent: colors.textPrimary,
              ),
          ],
        ),
      ],
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    this.pillKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key? pillKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        key: pillKey,
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? colors.primary : colors.hairline,
                width: 0.9,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? colors.onPrimary : colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpecItem extends StatelessWidget {
  const _SpecItem({
    required this.icon,
    required this.label,
    this.accent,
  });

  final IconData icon;
  final String label;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final fg = accent ?? colors.textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: fg),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomShortcutRow extends StatelessWidget {
  const _BottomShortcutRow({
    this.rowKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final Key? rowKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return Semantics(
      button: true,
      label: title,
      child: InkWell(
        key: rowKey,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: prism.textPrimary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12.2,
                        height: 1.38,
                        color: prism.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: prism.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
