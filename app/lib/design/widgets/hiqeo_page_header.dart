import 'package:flutter/material.dart';

import '../../core/ui/prism/hiqeo_prism_theme.dart';
import '../tokens.dart';
import 'hiqeo_back_button.dart';

/// Header seragam untuk tab utama aplikasi (`Peta Gunung`, `Sosial`, `Profil`).
/// Mengambil referensi ukuran, weight, letter-spacing, dan padding tepat dari
/// judul halaman `Peta Gunung`.
class HiqeoTabHeader extends StatelessWidget {
  const HiqeoTabHeader({
    super.key,
    required this.title,
    this.trailing,
    this.includeSafeTop = false,
    this.padding,
    this.titleKey,
  });

  final String title;
  final Widget? trailing;
  final bool includeSafeTop;
  final EdgeInsetsGeometry? padding;
  final Key? titleKey;

  static const double _minRowHeight = 42.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final safeTop = includeSafeTop ? MediaQuery.paddingOf(context).top : 0.0;
    final resolvedPadding = padding ??
        EdgeInsets.fromLTRB(
          20,
          safeTop + 14,
          20,
          14,
        );

    final titleStyle =
        (theme.textTheme.headlineMedium ?? const TextStyle()).copyWith(
      fontSize: 30,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
      height: 1.2,
      color: prism.textPrimary,
    );

    final titleWidget = Text(
      title,
      key: titleKey,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: titleStyle,
    );

    return Padding(
      padding: resolvedPadding,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _minRowHeight),
        child: trailing == null
            ? Align(
                alignment: Alignment.centerLeft,
                child: titleWidget,
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(child: titleWidget),
                  const SizedBox(width: 12),
                  trailing!,
                ],
              ),
      ),
    );
  }
}

/// Header sub-halaman seragam dengan tombol kembali `<` mengikuti presisi
/// `PlusTopBar` / `PlusScrollPage` (`Hiqeo Plus`): padding atas 8 px di bawah
/// `SafeArea`, tombol kembali 44 px di x=16, jarak 12 px, judul mulai x=72,
/// ukuran font 18 px `w700` tinggi baris 1.35.
class HiqeoSubpageHeader extends StatelessWidget
    implements PreferredSizeWidget {
  const HiqeoSubpageHeader({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
    this.titleKey,
    this.brightness,
  });

  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;
  final Key? titleKey;
  final Brightness? brightness;

  static const double barHeight =
      HiqeoSpacing.sm + HiqeoBackButton.size + HiqeoSpacing.sm;

  @override
  Size get preferredSize => const Size.fromHeight(barHeight);

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final titleColor = brightness == Brightness.dark
        ? HiqeoColors.dark.textPrimary
        : (brightness == Brightness.light
            ? HiqeoColors.light.textPrimary
            : colors.textPrimary);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HiqeoSpacing.lg,
          HiqeoSpacing.sm,
          HiqeoSpacing.lg,
          HiqeoSpacing.sm,
        ),
        child: SizedBox(
          height: HiqeoBackButton.size,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              HiqeoBackButton(
                onTap: onBack,
                brightness: brightness,
              ),
              const SizedBox(width: HiqeoSpacing.md),
              Expanded(
                child: Text(
                  title,
                  key: titleKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (theme.textTheme.titleLarge ?? const TextStyle())
                      .copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: titleColor,
                  ),
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: HiqeoSpacing.sm),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
