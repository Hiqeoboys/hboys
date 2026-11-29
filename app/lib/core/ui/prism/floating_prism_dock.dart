import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/motion/visual_effect_policy.dart';
import '../../../design/tokens.dart';
import '../../../design/typography.dart';
import 'hiqeo_prism_theme.dart';

@immutable
class FloatingPrismDockTab {
  const FloatingPrismDockTab({
    required this.label,
    required this.icon,
    required this.route,
  });

  final String label;
  final IconData icon;
  final String route;

  static const List<FloatingPrismDockTab> defaults = <FloatingPrismDockTab>[
    FloatingPrismDockTab(
      label: 'Beranda',
      icon: LucideIcons.house,
      route: '/beranda',
    ),
    FloatingPrismDockTab(
      label: 'Peta',
      icon: LucideIcons.map,
      route: '/peta',
    ),
    FloatingPrismDockTab(
      label: 'Track',
      icon: LucideIcons.activity,
      route: '/lacak',
    ),
    FloatingPrismDockTab(
      label: 'Sosial',
      icon: LucideIcons.users,
      route: '/grup',
    ),
    FloatingPrismDockTab(
      label: 'Profil',
      icon: LucideIcons.user,
      route: '/profil',
    ),
  ];
}

/// Dock navigasi melayang Prism 5 tab dengan `BackdropFilter` statis khusus
/// elemen melayang atas/bawah, ikon garis tipis Lucide, dan tepi spekular 1px.
class FloatingPrismDock extends StatelessWidget {
  const FloatingPrismDock({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.tabs = FloatingPrismDockTab.defaults,
    this.badgeCounts = const <int, int>{},
    this.overMap = false,
    this.blurEnabledOverride,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingPrismDockTab> tabs;
  final Map<int, int> badgeCounts;
  final bool overMap;
  final bool? blurEnabledOverride;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final policy = VisualEffectPolicyScope.of(context);
    final blurAllowed = blurEnabledOverride ?? policy.glassBlur;

    final radius = BorderRadius.circular(HiqeoRadius.navbar);
    final fillColor = overMap
        ? colors.glassFillMap
        : (prism.isDark
            ? const Color(0xCC161B27)
            : const Color(0xDBFFFFFF));

    Widget bar = Container(
      height: HiqeoMetrics.navbarHeight,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: radius,
        border: Border.all(color: prism.cardSpecularTop, width: 1.0),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: prism.isDark
                ? const Color(0x52000000)
                : const Color(0x1C0F172A),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < tabs.length; i++)
            _DockTabItem(
              tab: tabs[i],
              index: i,
              selected: i == currentIndex,
              badgeCount: badgeCounts[i] ?? 0,
              prism: prism,
              badgeColor: colors.notificationBadge,
              onTap: () => onTap(i),
            ),
        ],
      ),
    );

    if (blurAllowed) {
      bar = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: HiqeoGlass.blurSigma,
            sigmaY: HiqeoGlass.blurSigma,
          ),
          child: bar,
        ),
      );
    } else {
      bar = ClipRRect(borderRadius: radius, child: bar);
    }

    return bar;
  }
}

class _DockTabItem extends StatelessWidget {
  const _DockTabItem({
    required this.tab,
    required this.index,
    required this.selected,
    required this.badgeCount,
    required this.prism,
    required this.badgeColor,
    required this.onTap,
  });

  final FloatingPrismDockTab tab;
  final int index;
  final bool selected;
  final int badgeCount;
  final HiqeoPrismTheme prism;
  final Color badgeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeBg = prism.isDark
        ? const Color(0x26FFFFFF)
        : const Color(0x14182032);

    return Expanded(
      flex: selected ? 14 : 10,
      child: Semantics(
        button: true,
        selected: selected,
        label: badgeCount > 0 ? '${tab.label}, $badgeCount undangan baru' : tab.label,
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(26),
            ),
            child: ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Icon(
                        tab.icon,
                        size: 21,
                        color: selected
                            ? prism.textPrimary
                            : prism.textSecondary,
                      ),
                      if (badgeCount > 0)
                        Positioned(
                          right: -7,
                          top: -5,
                          child: Container(
                            key: ValueKey<String>('dock-badge-$index'),
                            constraints: const BoxConstraints(
                              minWidth: 15,
                              minHeight: 15,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: badgeColor,
                              borderRadius:
                                  BorderRadius.circular(HiqeoRadius.pill),
                            ),
                            child: Center(
                              child: Text(
                                badgeCount > 9 ? '9+' : '$badgeCount',
                                style: const TextStyle(
                                  fontFamily: HiqeoTypography.family,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFF8FAFC),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (selected) ...<Widget>[
                    const SizedBox(width: 5),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          tab.label,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: HiqeoTypography.family,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: prism.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
