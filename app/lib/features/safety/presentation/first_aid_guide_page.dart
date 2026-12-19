import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_page_header.dart';
import '../../../design/widgets/hiqeo_state_view.dart';
import '../../guides/domain/field_sketch_spec.dart';
import '../../guides/presentation/widgets/field_sketch_stepper.dart';
import '../domain/first_aid_data.dart';

/// Halaman Panduan Keselamatan, P3K Gunung, & Wilderness Survival (100% offline,
/// bergaya Open Canvas dengan 1 instruksi aktif tersinkronisasi per ilustrasi).
class FirstAidGuidePage extends StatefulWidget {
  const FirstAidGuidePage({super.key});

  @override
  State<FirstAidGuidePage> createState() => _FirstAidGuidePageState();
}

class _FirstAidGuidePageState extends State<FirstAidGuidePage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String _category = 'Semua';
  String? _expandedTopicId;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggleTopic(String topicId) {
    HapticFeedback.selectionClick();
    setState(() {
      _expandedTopicId = _expandedTopicId == topicId ? null : topicId;
    });
  }

  List<FirstAidTopic> get _filteredTopics {
    final q = _query.trim().toLowerCase();
    return kAllSafetyTopics.where((topic) {
      if (_category != 'Semua' && topic.category != _category) return false;
      if (q.isEmpty) return true;
      return topic.title.toLowerCase().contains(q) ||
          topic.summary.toLowerCase().contains(q) ||
          topic.category.toLowerCase().contains(q) ||
          topic.dangerSigns.any((s) => s.toLowerCase().contains(q)) ||
          topic.firstAidSteps.any((s) => s.toLowerCase().contains(q)) ||
          topic.prohibitionsAndMyths.any((s) => s.toLowerCase().contains(q));
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final topics = _filteredTopics;
    final showSectionHeaders = _category == 'Semua' && _query.trim().isEmpty;

    final p3kTopics = topics
        .where((t) => !t.isSurvivalChapter)
        .toList(growable: false);
    final survivalTopics = topics
        .where((t) => t.isSurvivalChapter)
        .toList(growable: false);

    return Scaffold(
      backgroundColor: prism.canvasColor,
      appBar: HiqeoSubpageHeader(
        title: 'Panduan Keselamatan',
        trailing: TextButton(
          key: const ValueKey<String>('p3k-sos-button'),
          onPressed: () => context.push('/sos'),
          style: TextButton.styleFrom(
            foregroundColor: colors.warningText,
            backgroundColor: colors.warning.withValues(alpha: 0.12),
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 6,
            ),
            minimumSize: const Size(56, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const StadiumBorder(),
          ),
          child: const Text(
            'SOS',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          Column(
            children: <Widget>[
              // Pencarian ramping
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                child: Container(
                  height: 44,
                  padding: EdgeInsets.only(
                    left: 14,
                    right: _query.isNotEmpty ? 4 : 14,
                  ),
                  decoration: BoxDecoration(
                    color: prism.isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.white.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: colors.hairline, width: 0.9),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        LucideIcons.search,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('p3k-search-field'),
                          controller: _searchCtrl,
                          maxLength: 80,
                          onChanged: (v) => setState(() => _query = v),
                          style: TextStyle(
                            fontSize: 13.5,
                            color: colors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            counterText: '',
                            isDense: true,
                            hintText:
                                'Cari gejala, tindakan P3K, atau survival...',
                            hintStyle: TextStyle(
                              fontSize: 13.2,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      if (_query.isNotEmpty)
                        Semantics(
                          button: true,
                          label: 'Hapus pencarian',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: Icon(
                                  LucideIcons.x,
                                  size: 17,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Filter kategori ramping
              SizedBox(
                height: 44,
                child: ListView.separated(
                  key: const ValueKey<String>('p3k-category-list'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: kFirstAidCategories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final cat = kFirstAidCategories[index];
                    final active = cat == _category;
                    return Semantics(
                      button: true,
                      selected: active,
                      label: cat,
                      child: GestureDetector(
                        key: ValueKey<String>('p3k-category-$cat'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _category = cat;
                            _expandedTopicId = null;
                          });
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          child: Center(
                            child: AnimatedContainer(
                              duration: HiqeoMotion.fast,
                              height: 34,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color:
                                    active ? colors.primary : Colors.transparent,
                                borderRadius: BorderRadius.circular(17),
                                border: Border.all(
                                  color:
                                      active ? colors.primary : colors.hairline,
                                  width: 0.9,
                                ),
                              ),
                              child: Text(
                                cat,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: active
                                      ? colors.onPrimary
                                      : colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 6),
              Divider(height: 1, thickness: 0.75, color: colors.hairline),

              Expanded(
                child: topics.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: HiqeoStateView(
                            icon: LucideIcons.search,
                            title: 'Panduan tidak ditemukan',
                            message:
                                'Tidak ada panduan keselamatan atau survival yang cocok dengan pencarian ini.',
                            actionLabel: 'Hapus pencarian',
                            onAction: () {
                              _searchCtrl.clear();
                              setState(() {
                                _query = '';
                                _category = kFirstAidCategories.first;
                                _expandedTopicId = null;
                              });
                            },
                          ),
                        ),
                      )
                    : ListView(
                        physics: const ClampingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          20,
                          16,
                          20,
                          32 + MediaQuery.paddingOf(context).bottom,
                        ),
                        children: <Widget>[
                          if (showSectionHeaders) ...<Widget>[
                            const _ChapterHeading(
                              icon: LucideIcons.cross,
                              title: 'Keselamatan & P3K Lapangan',
                              subtitle:
                                  '10 topik kegawatdaruratan medis gunung dengan sketsa tindakan.',
                            ),
                            const SizedBox(height: 6),
                            for (var i = 0; i < p3kTopics.length; i++) ...<Widget>[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  thickness: 0.75,
                                  color: colors.hairline,
                                ),
                              _FirstAidTopicSection(
                                topic: p3kTopics[i],
                                colors: colors,
                                expanded: _expandedTopicId == p3kTopics[i].id,
                                onToggle: () => _toggleTopic(p3kTopics[i].id),
                              ),
                            ],
                            const HiqeoOpenCanvasDivider(verticalSpacing: 28),
                            _ChapterHeading(
                              icon: LucideIcons.compass,
                              title:
                                  'Protokol Tersesat & Bertahan Hidup Multi-Hari',
                              subtitle:
                                  'Wilderness Survival: STOP, Rule of 3, bivak darurat, air, api, & pangan.',
                              accent: prism.textPrimary,
                            ),
                            const SizedBox(height: 6),
                            for (var i = 0;
                                i < survivalTopics.length;
                                i++) ...<Widget>[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  thickness: 0.75,
                                  color: colors.hairline,
                                ),
                              _FirstAidTopicSection(
                                topic: survivalTopics[i],
                                colors: colors,
                                expanded:
                                    _expandedTopicId == survivalTopics[i].id,
                                onToggle: () =>
                                    _toggleTopic(survivalTopics[i].id),
                              ),
                            ],
                          ] else ...<Widget>[
                            for (var i = 0; i < topics.length; i++) ...<Widget>[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  thickness: 0.75,
                                  color: colors.hairline,
                                ),
                              _FirstAidTopicSection(
                                topic: topics[i],
                                colors: colors,
                                expanded: _expandedTopicId == topics[i].id,
                                onToggle: () => _toggleTopic(topics[i].id),
                              ),
                            ],
                          ],
                        ],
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
  const _ChapterHeading({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.accent,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 18, color: accent ?? colors.textPrimary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12.4,
                  height: 1.4,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FirstAidTopicSection extends StatelessWidget {
  const _FirstAidTopicSection({
    required this.topic,
    required this.colors,
    required this.expanded,
    required this.onToggle,
  });

  final FirstAidTopic topic;
  final HiqeoColors colors;
  final bool expanded;
  final VoidCallback onToggle;

  List<GuideStep> _buildIllustratedSteps() {
    final steps = topic.firstAidSteps;
    final sketches = topic.stepSketches;
    return <GuideStep>[
      for (var i = 0; i < steps.length; i++)
        GuideStep(
          title: 'Langkah ${i + 1}',
          instruction: steps[i],
          sketchId: i < sketches.length
              ? sketches[i]
              : FieldSketchId.p3kStopPlanStayPut,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    final hasSketches =
        topic.stepSketches.length == topic.firstAidSteps.length &&
            topic.firstAidSteps.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: expanded,
          label: topic.title,
          child: InkWell(
            key: ValueKey<String>('p3k-topic-${topic.id}'),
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
                          topic.category.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: prism.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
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
                  AnimatedRotation(
                    key: ValueKey<String>('p3k-topic-chevron-${topic.id}'),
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
                        if (hasSketches)
                          IllustratedStepDeck(
                            deckKeyPrefix: 'safety-${topic.id}',
                            sectionTitle: topic.isSurvivalChapter
                                ? 'Protokol Bertahan Hidup'
                                : 'Langkah Pertolongan Pertama',
                            sectionIcon: topic.isSurvivalChapter
                                ? LucideIcons.compass
                                : LucideIcons.heartPulse,
                            accentColor: prism.accentTeal,
                            steps: _buildIllustratedSteps(),
                          )
                        else
                          _OpenNoteList(
                            title: 'Langkah Pertolongan Pertama',
                            icon: LucideIcons.heartPulse,
                            accent: prism.textPrimary,
                            items: topic.firstAidSteps,
                            itemIcon: LucideIcons.check,
                            colors: colors,
                          ),
                        const HiqeoOpenCanvasDivider(verticalSpacing: 20),
                        _OpenNoteList(
                          title: 'Tanda Bahaya (SOS / Evakuasi Segera)',
                          icon: LucideIcons.triangleAlert,
                          accent: colors.warningText,
                          items: topic.dangerSigns,
                          itemIcon: LucideIcons.triangleAlert,
                          colors: colors,
                        ),
                        const HiqeoOpenCanvasDivider(verticalSpacing: 20),
                        _OpenNoteList(
                          title: 'Larangan & Mitos Berbahaya',
                          icon: LucideIcons.circleX,
                          accent: colors.warningText,
                          items: topic.prohibitionsAndMyths,
                          itemIcon: LucideIcons.x,
                          colors: colors,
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

class _OpenNoteList extends StatelessWidget {
  const _OpenNoteList({
    required this.title,
    required this.icon,
    required this.accent,
    required this.items,
    required this.itemIcon,
    required this.colors,
  });

  final String title;
  final IconData icon;
  final Color accent;
  final List<String> items;
  final IconData itemIcon;
  final HiqeoColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i < items.length - 1 ? 9 : 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Icon(itemIcon, size: 14, color: accent),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    items[i],
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.48,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
