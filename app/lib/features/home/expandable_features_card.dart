import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../design/motion/visual_effect_policy.dart';
import '../../design/widgets/line_icons.dart';

/// Satu kartu fitur di grid "Fitur Utama". Aksi diserahkan pemanggil supaya
/// kartu lipat ini tidak perlu tahu apa-apa tentang rute.
class FeatureEntry {
  const FeatureEntry({
    required this.icon,
    this.lucideIcon,
    required this.title,
    this.subtitle = '',
    this.badgeText,
    required this.onTap,
    this.emphasis = false,
    this.centered = false,
    this.tileKey,
  });

  final HiqeoIconData icon;
  final IconData? lucideIcon;
  final String title;
  final String subtitle;
  final String? badgeText;
  final VoidCallback onTap;
  final bool emphasis;
  final bool centered;
  final Key? tileKey;
}

const Cubic kExpandCurve = Cubic(0.2, 0.8, 0.2, 1.0);
const Cubic kCollapseCurve = Cubic(0.4, 0.0, 0.2, 1.0);

/// Panel "Fitur Utama" yang awalnya tertutup rapi ("Fitur Utama" + ikon grid
/// minimalis + chevron) lalu membuka dropdown grid 2x2 dengan animasi halus,
/// ikon monokrom tanpa lingkaran pembungkus, serta memakai [HiqeoTelemetrySurface]
/// tanpa [BackdropFilter] di dalam daftar gulir.
class ExpandableFeaturesCard extends StatefulWidget {
  const ExpandableFeaturesCard({
    super.key,
    required this.features,
    this.title = 'Fitur Lainnya',
    this.initiallyExpanded = false,
  });

  final List<FeatureEntry> features;
  final String title;
  final bool initiallyExpanded;

  static const double collapsedHeight = 56.0;
  static const double cellHeight = 104.0;
  static const double cellRadius = 18.0;
  static const double cellGap = 10.0;
  static const double toggleSize = 36.0;

  @override
  State<ExpandableFeaturesCard> createState() => _ExpandableFeaturesCardState();
}

class _ExpandableFeaturesCardState extends State<ExpandableFeaturesCard>
    with SingleTickerProviderStateMixin {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  bool _isReducedMotion(BuildContext context) {
    return VisualEffectPolicyScope.of(context).reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
  }

  void _toggle() {
    final next = !_expanded;
    setState(() => _expanded = next);
    if (next) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(
          context,
          duration: _isReducedMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          curve: kExpandCurve,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final duration = _isReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    final labelTarget = widget.title.toLowerCase();

    return HiqeoTelemetrySurface(
      key: const ValueKey<String>('fitur-utama-panel'),
      borderRadius: 26,
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            key: const ValueKey<String>('semua-fitur-toggle'),
            container: true,
            button: true,
            expanded: _expanded,
            label: _expanded
                ? 'Sembunyikan $labelTarget'
                : 'Tampilkan $labelTarget',
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(26),
                onTap: _toggle,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: ExpandableFeaturesCard.collapsedHeight,
                  ),
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 16.5,
                                color: prism.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Icon(
                            LucideIcons.layoutGrid,
                            size: 19,
                            color: prism.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          AnimatedRotation(
                            turns: _expanded ? 0.5 : 0.0,
                            duration: duration,
                            curve: Curves.easeInOutCubic,
                            child: Icon(
                              LucideIcons.chevronDown,
                              size: 18,
                              color: prism.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ClipRect(
            child: AnimatedSize(
              duration: duration,
              curve: kExpandCurve,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                      child: _buildGrid(),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid() {
    final rows = <Widget>[];
    for (var i = 0; i < widget.features.length; i += 2) {
      final first = widget.features[i];
      final second =
          i + 1 < widget.features.length ? widget.features[i + 1] : null;
      if (rows.isNotEmpty) {
        rows.add(const SizedBox(height: ExpandableFeaturesCard.cellGap));
      }
      if (second == null) {
        rows.add(
          FeatureTile(
            key: first.tileKey,
            feature: first,
          ),
        );
      } else {
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: FeatureTile(
                    key: first.tileKey,
                    feature: first,
                  ),
                ),
                const SizedBox(width: ExpandableFeaturesCard.cellGap),
                Expanded(
                  child: FeatureTile(
                    key: second.tileKey,
                    feature: second,
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}

/// Kartu fitur tunggal pada grid 2x2 Fitur Utama.
///
/// Memakai ikon monokrom (putih pada Obsidian gelap, gelap pada Alpine Frost)
/// tanpa lingkaran pembungkus.
class FeatureTile extends StatelessWidget {
  const FeatureTile({
    super.key,
    required this.feature,
  });

  final FeatureEntry feature;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final tileFill =
        prism.isDark ? const Color(0xFF1E2534) : const Color(0xFFF3F6FA);

    final iconWidget = feature.lucideIcon != null
        ? Icon(
            feature.lucideIcon,
            size: 21,
            color: prism.textPrimary,
          )
        : HiqeoIcon(
            feature.icon,
            size: 21,
            color: prism.textPrimary,
          );

    final surface = Material(
      color: tileFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpandableFeaturesCard.cellRadius),
        side: BorderSide(color: prism.cardBorderSubtle, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: feature.onTap,
        child: feature.centered
            ? ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        iconWidget,
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            feature.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 15,
                              height: 1.2,
                              color: prism.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: ExpandableFeaturesCard.cellHeight,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          iconWidget,
                          if (feature.badgeText != null &&
                              feature.badgeText!.trim().isNotEmpty) ...<Widget>[
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: prism.cardBorderSubtle,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                feature.badgeText!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: prism.textPrimary,
                                  fontFeatures: kHiqeoTabularFigures,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        feature.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 14.5,
                          height: 1.2,
                          color: prism.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );

    return Semantics(
      button: true,
      label: feature.title,
      child: ExcludeSemantics(
        child: surface,
      ),
    );
  }
}
