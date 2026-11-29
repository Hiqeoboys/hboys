import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/hiqeo_user_avatar.dart';
import '../../../design/glass/hiqeo_liquid_glass.dart';
import '../../../design/widgets/account_badges.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/persistent_avatar_image.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';

/// Palet warna terpadu untuk Ruang Obrolan Komunitas Hiqeo.
abstract final class ChatRoomPalette {
  /// Dasar gelap Hiqeo (#242B40) di belakang kontur topografi.
  static const Color canvas = Color(0xFF242B40);

  /// Gelembung keluar (pengirim = pengguna sendiri): alabaster hangat.
  static const Color outgoingFill = Color(0xFFF2EFE9);
  static const Color outgoingText = Color(0xFF1D2436);
  static const Color outgoingMeta = Color(0xB31D2436);
  static const Color outgoingCheck = Color(0xFF2563EB);

  /// Gelembung masuk (anggota lain): dark slate semi-transparan + tepi 1 px.
  static const Color incomingFill = Color(0xD92E3752);
  static const Color incomingBorder = Color(0x1FFFFFFF);
  static const Color incomingText = Color(0xFFF8FAFC);
  static const Color incomingMeta = Color(0x94F8FAFC);

  /// Teks & indikator chrome ruang obrolan.
  static const Color textPrimary = Color(0xFFF6F3ED);
  static const Color textSecondary = Color(0xFFB3BCD2);
  static const Color statusOnline = Color(0xFF4ADE80);
  static const Color statusOffline = Color(0xFFF59E0B);
  static const Color statusOfflineText = Color(0xFFFCD34D);
  static const Color badgeE2eeText = Color(0xFFA7F3D0);
  static const Color badgeCommunityText = Color(0xFFBAE6FD);
  static const Color menuDivider = Color(0x1FFFFFFF);

  /// Merah lembut seragam untuk aksi keluar/hapus pada menu dropdown.
  static const Color destructiveRed = Color(0xFFF87171);

  /// Bayangan tipis teks di dalam pil header kaca agar tetap terbaca jelas
  /// saat media terang menggulir di belakang efek blur.
  static const List<Shadow> glassHeaderTextShadows = <Shadow>[
    Shadow(
      color: Color(0x73000000),
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];

  static const List<Color> _senderPastels = <Color>[
    Color(0xFF93C5FD), // sky
    Color(0xFF86EFAC), // mint
    Color(0xFFFDE68A), // sand
    Color(0xFFF9A8D4), // rose
    Color(0xFFC4B5FD), // lavender
    Color(0xFF67E8F9), // cyan
    Color(0xFFFDBA74), // peach
    Color(0xFFA7F3D0), // sage
  ];

  /// Warna pastel lembut yang konsisten per pengirim agar klaster mudah dipindai.
  static Color senderPastel(String senderId) {
    var hash = 2166136261;
    for (var i = 0; i < senderId.length; i++) {
      hash ^= senderId.codeUnitAt(i);
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return _senderPastels[hash % _senderPastels.length];
  }
}

/// Token warna adaptif (Alpine Frost Light & Obsidian Dark) untuk Ruang Obrolan Komunitas.
@immutable
class ChatRoomTheme {
  const ChatRoomTheme({
    required this.isDark,
    required this.canvas,
    required this.outgoingFill,
    required this.outgoingText,
    required this.outgoingMeta,
    required this.outgoingCheck,
    required this.incomingFill,
    required this.incomingBorder,
    required this.incomingText,
    required this.incomingMeta,
    required this.textPrimary,
    required this.textSecondary,
    required this.statusOnline,
    required this.statusOffline,
    required this.statusOfflineText,
    required this.badgeCommunityText,
    required this.badgeSurface,
    required this.badgeBorder,
    required this.unreadPillBg,
    required this.unreadPillBorder,
    required this.unreadPillText,
    required this.datePillBg,
    required this.datePillBorder,
    required this.menuDivider,
    required this.destructiveRed,
    required this.replyAccent,
    required this.mentionColorOutgoing,
    required this.mentionColorIncoming,
    required this.headerPillFill,
    required this.headerPillBorder,
    required this.headerTextShadows,
    required this.surfaceOverlayFill,
    required this.surfaceOverlayBorder,
    required this.composerFill,
    required this.composerBorder,
    required this.composerText,
    required this.composerHint,
    required this.composerIcon,
    required this.composerShadow,
    required this.sendFill,
    required this.sendActiveIcon,
    required this.sendDisabledIcon,
  });

  final bool isDark;
  final Color canvas;
  final Color outgoingFill;
  final Color outgoingText;
  final Color outgoingMeta;
  final Color outgoingCheck;
  final Color incomingFill;
  final Color incomingBorder;
  final Color incomingText;
  final Color incomingMeta;
  final Color textPrimary;
  final Color textSecondary;
  final Color statusOnline;
  final Color statusOffline;
  final Color statusOfflineText;
  final Color badgeCommunityText;
  final Color badgeSurface;
  final Color badgeBorder;
  final Color unreadPillBg;
  final Color unreadPillBorder;
  final Color unreadPillText;
  final Color datePillBg;
  final Color datePillBorder;
  final Color menuDivider;
  final Color destructiveRed;
  final Color replyAccent;
  final Color mentionColorOutgoing;
  final Color mentionColorIncoming;
  final Color headerPillFill;
  final Color headerPillBorder;
  final List<Shadow> headerTextShadows;
  final Color surfaceOverlayFill;
  final Color surfaceOverlayBorder;
  final Color composerFill;
  final Color composerBorder;
  final Color composerText;
  final Color composerHint;
  final Color composerIcon;
  final List<BoxShadow> composerShadow;
  final Color sendFill;
  final Color sendActiveIcon;
  final Color sendDisabledIcon;

  static const List<Color> _lightSenderHues = <Color>[
    Color(0xFF1D4ED8),
    Color(0xFF0F766E),
    Color(0xFFB45309),
    Color(0xFFBE185D),
    Color(0xFF6D28D9),
    Color(0xFF0E7490),
    Color(0xFFC2410C),
    Color(0xFF15803D),
  ];

  Color senderNameColor(String senderId) {
    if (isDark) return ChatRoomPalette.senderPastel(senderId);
    var hash = 2166136261;
    for (var i = 0; i < senderId.length; i++) {
      hash ^= senderId.codeUnitAt(i);
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return _lightSenderHues[hash % _lightSenderHues.length];
  }

  static ChatRoomTheme of(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    if (prism.isDark) {
      return ChatRoomTheme(
        isDark: true,
        canvas: prism.canvasColor,
        outgoingFill: const Color(0xFFF2EFE9),
        outgoingText: const Color(0xFF121622),
        outgoingMeta: const Color(0xB3121622),
        outgoingCheck: const Color(0xFF64748B),
        incomingFill: const Color(0xFF161D2B),
        incomingBorder: const Color(0x21FFFFFF),
        incomingText: const Color(0xFFF5F7FA),
        incomingMeta: const Color(0x99F5F7FA),
        textPrimary: prism.textPrimary,
        textSecondary: prism.textSecondary,
        statusOnline: prism.emerald,
        statusOffline: const Color(0xFFF59E0B),
        statusOfflineText: const Color(0xFFFCD34D),
        badgeCommunityText: const Color(0xFF7DD3FC),
        badgeSurface: const Color(0x14FFFFFF),
        badgeBorder: const Color(0x22FFFFFF),
        unreadPillBg: const Color(0x29A7F3D0),
        unreadPillBorder: const Color(0x73A7F3D0),
        unreadPillText: const Color(0xFFA7F3D0),
        datePillBg: const Color(0x17FFFFFF),
        datePillBorder: const Color(0x1FFFFFFF),
        menuDivider: const Color(0x1FFFFFFF),
        destructiveRed: const Color(0xFFF87171),
        replyAccent: const Color(0xFF7DD3FC),
        mentionColorOutgoing: const Color(0xFF1D4ED8),
        mentionColorIncoming: const Color(0xFF7DD3FC),
        headerPillFill: const Color(0xB8161D2B),
        headerPillBorder: const Color(0x28FFFFFF),
        headerTextShadows: ChatRoomPalette.glassHeaderTextShadows,
        surfaceOverlayFill: const Color(0xE0141B29),
        surfaceOverlayBorder: const Color(0x26FFFFFF),
        composerFill: const Color(0xFF161D2B),
        composerBorder: const Color(0x26FFFFFF),
        composerText: const Color(0xFFF5F7FA),
        composerHint: const Color(0xFF9BA6B8),
        composerIcon: const Color(0xFFF5F7FA),
        composerShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x52000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
        sendFill: const Color(0xFFF4F1EA),
        sendActiveIcon: const Color(0xFF121622),
        sendDisabledIcon: const Color(0x66121622),
      );
    }

    return ChatRoomTheme(
      isDark: false,
      canvas: prism.canvasColor,
      outgoingFill: const Color(0xFF182032),
      outgoingText: const Color(0xFFF8FAFC),
      outgoingMeta: const Color(0xB8F8FAFC),
      outgoingCheck: const Color(0xFF94A3B8),
      incomingFill: const Color(0xFFFFFFFF),
      incomingBorder: const Color(0x180F172A),
      incomingText: const Color(0xFF111827),
      incomingMeta: const Color(0xFF64748B),
      textPrimary: prism.textPrimary,
      textSecondary: prism.textSecondary,
      statusOnline: prism.emerald,
      statusOffline: const Color(0xFFD97706),
      statusOfflineText: const Color(0xFFB45309),
      badgeCommunityText: prism.accentTeal,
      badgeSurface: const Color(0x0F0F172A),
      badgeBorder: const Color(0x1A0F172A),
      unreadPillBg: const Color(0x140F766E),
      unreadPillBorder: const Color(0x470F766E),
      unreadPillText: const Color(0xFF0F766E),
      datePillBg: const Color(0xD9FFFFFF),
      datePillBorder: const Color(0x1A0F172A),
      menuDivider: const Color(0x1A0F172A),
      destructiveRed: const Color(0xFFDC2626),
      replyAccent: prism.accentTeal,
      mentionColorOutgoing: const Color(0xFF93C5FD),
      mentionColorIncoming: const Color(0xFF0F766E),
      headerPillFill: const Color(0xDBFFFFFF),
      headerPillBorder: const Color(0x220F172A),
      headerTextShadows: const <Shadow>[],
      surfaceOverlayFill: const Color(0xEBFFFFFF),
      surfaceOverlayBorder: const Color(0x1E0F172A),
      composerFill: const Color(0xFFFFFFFF),
      composerBorder: const Color(0x1E0F172A),
      composerText: const Color(0xFF111827),
      composerHint: const Color(0xFF64748B),
      composerIcon: const Color(0xFF182032),
      composerShadow: const <BoxShadow>[
        BoxShadow(
          color: Color(0x140F172A),
          blurRadius: 14,
          offset: Offset(0, 4),
        ),
      ],
      sendFill: const Color(0xFF182032),
      sendActiveIcon: const Color(0xFFF8FAFC),
      sendDisabledIcon: const Color(0x73F8FAFC),
    );
  }
}

/// Kanvas layar penuh ruang obrolan mengikuti tema aktif Hiqeo 2.0
/// (Alpine Frost `#EEF2F7` / Obsidian `#080B12`) + kisi mikro-titik halus.
class ChatRoomCanvas extends StatelessWidget {
  const ChatRoomCanvas({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          prism.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        key: const ValueKey<String>('chat-room-canvas'),
        color: prism.canvasColor,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const Positioned.fill(
              child: HiqeoMicroDotGrid(
                key: ValueKey<String>('chat-room-dot-grid-bg'),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Bilah header melayang seragam (tinggi 56 px) untuk Ruang Obrolan Komunitas:
/// `[<]  [Pil Kaca: ikon/avatar + judul + titik status + jumlah anggota + lencana]  [≡]`
class ChatRoomHeaderBar extends StatelessWidget {
  const ChatRoomHeaderBar({
    super.key,
    this.backKey,
    this.onBack,
    required this.headerPillKey,
    this.headerTapKey,
    this.headerSemanticsLabel,
    this.onHeaderTap,
    this.avatarUrl,
    this.avatarCacheKey,
    required this.fallbackIcon,
    required this.title,
    this.isOfficialTitle = false,
    required this.subtitle,
    this.isOnline = true,
    this.showPresenceDot = true,
    this.isMuted = false,
    required this.badgeLabel,
    required this.badgeIcon,
    required this.badgeColor,
    required this.menuButtonKey,
    required this.menuSemanticsLabel,
    required this.onMenuTap,
  });

  static const double topMargin = 8.0;
  static const double height = 56.0;
  static const double dropdownGap = 12.0;

  /// Jarak vertikal konsisten (tepat 12 px di bawah baris header) untuk menu dropdown.
  static double dropdownTop(double topPad) =>
      topPad + topMargin + height + dropdownGap;

  /// Padding atas `ListView` pesan agar konten mengalir bebas di belakang header kaca.
  static double listTopPadding(double topPad) =>
      topPad + topMargin + height + 16.0;

  final Key? backKey;
  final VoidCallback? onBack;
  final Key headerPillKey;
  final Key? headerTapKey;
  final String? headerSemanticsLabel;
  final VoidCallback? onHeaderTap;
  final String? avatarUrl;
  final String? avatarCacheKey;
  final IconData fallbackIcon;
  final String title;
  final bool isOfficialTitle;
  final String subtitle;
  final bool isOnline;
  final bool showPresenceDot;
  final bool isMuted;
  final String badgeLabel;
  final IconData badgeIcon;
  final Color badgeColor;
  final Key menuButtonKey;
  final String menuSemanticsLabel;
  final VoidCallback onMenuTap;

  @override
  Widget build(BuildContext context) {
    final chatTheme = ChatRoomTheme.of(context);
    final pill = HiqeoLiquidGlassSurface(
      key: headerPillKey,
      borderRadius: 28,
      blurSigma: 8.0,
      fillColor: chatTheme.headerPillFill,
      borderColor: chatTheme.headerPillBorder,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: <Widget>[
          PersistentAvatarImage(
            cacheKey: avatarCacheKey ?? 'room_${title.hashCode}',
            avatarUrl: avatarUrl,
            size: 34,
            resolveFromProfileCache: false,
            backgroundColor: chatTheme.badgeSurface,
            fallback: Center(
              child: Icon(
                fallbackIcon,
                size: 17,
                color: chatTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: chatTheme.textPrimary,
                          height: 1.2,
                          shadows: chatTheme.headerTextShadows,
                        ),
                      ),
                    ),
                    if (isOfficialTitle) ...<Widget>[
                      const SizedBox(width: 4),
                      const OfficialVerifiedBadge(size: 14),
                    ],
                    if (isMuted) ...<Widget>[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.notifications_off_outlined,
                        key: const ValueKey<String>('chat-header-muted-icon'),
                        size: 14,
                        color: chatTheme.textSecondary,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    if (showPresenceDot) ...<Widget>[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isOnline
                              ? chatTheme.statusOnline
                              : chatTheme.statusOffline,
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: (!showPresenceDot || isOnline)
                              ? chatTheme.textSecondary
                              : chatTheme.statusOfflineText,
                          height: 1.2,
                          shadows: chatTheme.headerTextShadows,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: chatTheme.badgeSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: chatTheme.badgeBorder,
                          width: 0.7,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(badgeIcon, size: 9.5, color: badgeColor),
                          const SizedBox(width: 3),
                          Text(
                            badgeLabel,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: badgeColor,
                              letterSpacing: 0.2,
                              height: 1.1,
                              shadows: chatTheme.headerTextShadows,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final Widget centerWidget = onHeaderTap == null
        ? pill
        : Semantics(
            button: true,
            label: headerSemanticsLabel ?? title,
            child: GestureDetector(
              key: headerTapKey,
              behavior: HitTestBehavior.opaque,
              onTap: onHeaderTap,
              child: pill,
            ),
          );

    return RepaintBoundary(
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            HiqeoBackButton(
              key: backKey,
              blurSigma: 8.0,
              onTap: onBack,
            ),
            const SizedBox(width: 10),
            Expanded(child: centerWidget),
            const SizedBox(width: 10),
            HiqeoGlassCircleButton(
              key: menuButtonKey,
              semanticsLabel: menuSemanticsLabel,
              blurSigma: 8.0,
              onTap: onMenuTap,
              child: Icon(
                Icons.menu_rounded,
                size: 20,
                color: chatTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Satu entri pada kartu menu dropdown melayang kanan-atas (item atau garis pemisah).
class ChatRoomMenuEntry {
  const ChatRoomMenuEntry.item({
    this.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.trailingIcon,
    this.enabled = true,
    this.onDisabledTap,
    this.destructive = false,
  }) : isDivider = false;

  const ChatRoomMenuEntry.divider()
      : key = null,
        icon = null,
        label = '',
        subtitle = null,
        trailingIcon = null,
        enabled = true,
        onTap = null,
        onDisabledTap = null,
        destructive = false,
        isDivider = true;

  final Key? key;
  final IconData? icon;
  final String label;
  final String? subtitle;
  final IconData? trailingIcon;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onDisabledTap;
  final bool destructive;
  final bool isDivider;
}

/// Kartu menu dropdown Liquid Glass melayang di kanan atas, 100% seragam
/// untuk Ruang Obrolan Komunitas.
class ChatRoomDropdownMenu extends StatelessWidget {
  const ChatRoomDropdownMenu({
    super.key,
    required this.menuKey,
    required this.entries,
  });

  static const double width = 236.0;
  static const double borderRadius = 20.0;

  final Key menuKey;
  final List<ChatRoomMenuEntry> entries;

  @override
  Widget build(BuildContext context) {
    final chatTheme = ChatRoomTheme.of(context);
    return SizedBox(
      width: width,
      child: HiqeoLiquidGlassSurface(
        key: menuKey,
        borderRadius: borderRadius,
        fillColor: chatTheme.surfaceOverlayFill,
        borderColor: chatTheme.surfaceOverlayBorder,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final entry in entries)
              if (entry.isDivider)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: SizedBox(
                    height: 1,
                    child: ColoredBox(color: chatTheme.menuDivider),
                  ),
                )
              else
                _ChatRoomDropdownRow(entry: entry),
          ],
        ),
      ),
    );
  }
}

class _ChatRoomDropdownRow extends StatelessWidget {
  const _ChatRoomDropdownRow({required this.entry});

  final ChatRoomMenuEntry entry;

  @override
  Widget build(BuildContext context) {
    final chatTheme = ChatRoomTheme.of(context);
    final baseFg =
        entry.destructive ? chatTheme.destructiveRed : chatTheme.textPrimary;
    final fg = entry.enabled ? baseFg : chatTheme.textSecondary;
    return InkWell(
      key: entry.key,
      onTap: entry.enabled ? entry.onTap : entry.onDisabledTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(entry.icon, size: 18, color: fg),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                    if (entry.subtitle != null &&
                        entry.subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 1.5),
                      Text(
                        entry.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: chatTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (entry.trailingIcon != null) ...<Widget>[
                const SizedBox(width: 6),
                Icon(entry.trailingIcon, size: 15, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Metadata pengelompokan pintar untuk pesan berurutan dari pengirim yang sama.
@immutable
class ChatBubbleCluster {
  const ChatBubbleCluster({
    required this.isFirstInGroup,
    required this.isLastInGroup,
  });

  final bool isFirstInGroup;
  final bool isLastInGroup;

  /// Jarak rapat (3,5 px) dalam satu klaster pengirim vs 11 px antar klaster.
  double get bottomGap => isLastInGroup ? 11.0 : 3.5;

  static ChatBubbleCluster compute({
    required bool sameSenderAsPrev,
    required bool sameSenderAsNext,
  }) {
    return ChatBubbleCluster(
      isFirstInGroup: !sameSenderAsPrev,
      isLastInGroup: !sameSenderAsNext,
    );
  }
}

/// Radius sudut modern: 18 px keliling + ekor 5 px pada pesan terbawah klaster,
/// dan sudut dalam 8 px agar klaster berurutan terasa menyatu.
BorderRadius chatBubbleBorderRadius({
  required bool outgoing,
  required ChatBubbleCluster cluster,
}) {
  if (outgoing) {
    return BorderRadius.only(
      topLeft: const Radius.circular(18),
      bottomLeft: const Radius.circular(18),
      topRight: Radius.circular(cluster.isFirstInGroup ? 18 : 8),
      bottomRight: Radius.circular(cluster.isLastInGroup ? 5 : 8),
    );
  }
  return BorderRadius.only(
    topRight: const Radius.circular(18),
    bottomRight: const Radius.circular(18),
    topLeft: Radius.circular(cluster.isFirstInGroup ? 18 : 8),
    bottomLeft: Radius.circular(cluster.isLastInGroup ? 5 : 8),
  );
}

BoxDecoration chatBubbleDecoration({
  required bool outgoing,
  required ChatBubbleCluster cluster,
  ChatRoomTheme? chatTheme,
}) {
  final fill = chatTheme != null
      ? (outgoing ? chatTheme.outgoingFill : chatTheme.incomingFill)
      : (outgoing
          ? ChatRoomPalette.outgoingFill
          : ChatRoomPalette.incomingFill);
  final borderColor =
      chatTheme?.incomingBorder ?? ChatRoomPalette.incomingBorder;
  return BoxDecoration(
    color: fill,
    border: outgoing ? null : Border.all(color: borderColor, width: 1),
    borderRadius: chatBubbleBorderRadius(outgoing: outgoing, cluster: cluster),
  );
}

/// Lebar tetap kolom avatar kiri di ruang obrolan agar pesan berurutan
/// (pertama, tengah, hingga terakhir) sejajar lurus tanpa pergeseran horizontal.
const double kAvatarColumnWidth = 44.0;

/// Celah tetap antara kolom avatar kiri dan gelembung pesan masuk.
const double kAvatarBubbleGap = 8.0;

/// Diameter foto lingkaran di dalam slot avatar obrolan.
const double kChatAvatarPhotoSize = 30.0;

/// Avatar pengirim di kiri bawah klaster; selalu menjaga slot selebar
/// [kAvatarColumnWidth] + [kAvatarBubbleGap] agar tepi kiri semua tipe gelembung
/// (teks, balasan, foto, video) sejajar sempurna.
class ChatSenderAvatarSlot extends StatelessWidget {
  const ChatSenderAvatarSlot({
    super.key,
    required this.visible,
    required this.senderId,
    required this.senderName,
    this.avatarUrl,
    this.avatarKey,
    this.onTap,
  });

  static const double radius = kChatAvatarPhotoSize / 2.0;
  static const double gutterWidth = kAvatarColumnWidth + kAvatarBubbleGap;

  final bool visible;
  final String senderId;
  final String senderName;
  final String? avatarUrl;
  final Key? avatarKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (!visible) {
      return const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(width: kAvatarColumnWidth),
          SizedBox(width: kAvatarBubbleGap),
        ],
      );
    }
    final chatTheme = ChatRoomTheme.of(context);
    return ListenableBuilder(
      listenable: PublicProfileCacheService.instance,
      builder: (context, _) {
        final cache = PublicProfileCacheService.instance;
        final resolvedName = cache.resolveDisplayName(
          senderId,
          fallback: senderName,
        );
        final resolvedAvatar = cache.resolveAvatarUrl(
          senderId,
          fallback: avatarUrl,
        );
        final accent = chatTheme.senderNameColor(senderId);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: kAvatarColumnWidth,
              height: kAvatarColumnWidth,
              child: Center(
                child: HiqeoUserAvatar(
                  key: avatarKey ??
                      ValueKey<String>('chat-slot-avatar-$senderId'),
                  userId: senderId,
                  avatarUrl: resolvedAvatar,
                  displayName: resolvedName,
                  size: kChatAvatarPhotoSize,
                  outerBoxSize: kAvatarColumnWidth,
                  gapColor: chatTheme.canvas,
                  backgroundColor: accent.withValues(alpha: 0.16),
                  textColor: accent,
                  onTap: onTap,
                ),
              ),
            ),
            const SizedBox(width: kAvatarBubbleGap),
          ],
        );
      },
    );
  }
}

/// Pil pemisah tanggal seragam mengikuti tema obrolan aktif.
class ChatDateDividerPill extends StatelessWidget {
  const ChatDateDividerPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final chatTheme = ChatRoomTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4.5),
      decoration: BoxDecoration(
        color: chatTheme.datePillBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: chatTheme.datePillBorder,
          width: 0.8,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: chatTheme.textSecondary,
        ),
      ),
    );
  }
}

/// Pil pemisah pesan belum dibaca saat membuka ruang obrolan (`X pesan belum dibaca`).
class ChatUnreadDividerPill extends StatelessWidget {
  const ChatUnreadDividerPill({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final chatTheme = ChatRoomTheme.of(context);
    final label =
        count <= 1 ? '1 pesan belum dibaca' : '$count pesan belum dibaca';
    return Container(
      key: const ValueKey<String>('chat-unread-divider-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: chatTheme.unreadPillBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: chatTheme.unreadPillBorder,
          width: 0.9,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: chatTheme.unreadPillText,
        ),
      ),
    );
  }
}

/// Label tanggal Indonesia seragam (`Hari ini`, `Kemarin`, atau `25 Okt 2026`).
String formatChatDayDividerLabel(DateTime utc, DateTime nowUtc) {
  final local = utc.toLocal();
  final nowLocal = nowUtc.toLocal();
  final today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
  final msgDay = DateTime(local.year, local.month, local.day);
  final diffDays = today.difference(msgDay).inDays;
  if (diffDays == 0) return 'Hari ini';
  if (diffDays == 1) return 'Kemarin';
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

/// Pil input pesan komposer bawah putih solid dengan border tegas dan bayangan
/// gelap lembut agar konsisten di Android & iOS dan tidak menyatu ke gelembung
/// obrolan di belakangnya.
class ChatSolidComposerPill extends StatelessWidget {
  const ChatSolidComposerPill({
    super.key,
    required this.child,
    this.borderRadius = 26,
    this.padding,
    this.surfaceColor,
    this.outlineColor,
  });

  static const Color backgroundColor = Color(0xFFFFFFFF);
  static const Color borderColor = Color(0x33161B29);
  static const Color textColor = Color(0xFF242B40);
  static const Color hintColor = Color(0xFF647087);
  static const Color iconColor = Color(0xFF242B40);
  static const List<BoxShadow> shadow = <BoxShadow>[
    BoxShadow(
      color: Color(0x470B0F1A),
      blurRadius: 16,
      offset: Offset(0, 6),
    ),
  ];

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? surfaceColor;
  final Color? outlineColor;

  @override
  Widget build(BuildContext context) {
    final chatTheme = ChatRoomTheme.of(context);
    final radius = BorderRadius.circular(borderRadius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surfaceColor ?? chatTheme.composerFill,
        borderRadius: radius,
        border: Border.all(
          color: outlineColor ?? chatTheme.composerBorder,
          width: 1.1,
        ),
        boxShadow: chatTheme.composerShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        child: Padding(
          padding: padding ?? EdgeInsets.zero,
          child: child,
        ),
      ),
    );
  }
}

/// Tombol kirim pesan berbentuk lingkaran solid mengikuti tema obrolan aktif
/// agar tetap konsisten dan kontras tinggi di Android & iOS pada komposer chat.
class ChatSolidSendButton extends StatelessWidget {
  const ChatSolidSendButton({
    super.key,
    required this.semanticsLabel,
    required this.enabled,
    required this.sending,
    required this.onTap,
    this.size = 50,
  });

  static const Color backgroundColor = Color(0xFFFFFFFF);
  static const Color activeIconColor = Color(0xFF242B40);
  static const Color disabledIconColor = Color(0x66242B40);
  static const Color borderColor = ChatSolidComposerPill.borderColor;

  final String semanticsLabel;
  final bool enabled;
  final bool sending;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final chatTheme = ChatRoomTheme.of(context);
    final iconColor =
        enabled ? chatTheme.sendActiveIcon : chatTheme.sendDisabledIcon;
    return Semantics(
      button: true,
      enabled: enabled && !sending,
      label: semanticsLabel,
      child: SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: chatTheme.sendFill,
            shape: BoxShape.circle,
            border: Border.all(color: chatTheme.composerBorder, width: 1.0),
            boxShadow: chatTheme.composerShadow,
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              splashColor: enabled
                  ? chatTheme.sendActiveIcon.withValues(alpha: 0.14)
                  : Colors.transparent,
              highlightColor: enabled
                  ? chatTheme.sendActiveIcon.withValues(alpha: 0.08)
                  : Colors.transparent,
              onTap: sending ? null : onTap,
              child: Center(
                child: sending
                    ? Padding(
                        padding: const EdgeInsets.all(13),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: chatTheme.sendActiveIcon,
                        ),
                      )
                    : Icon(
                        Icons.send_rounded,
                        size: 20,
                        color: iconColor,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pil kapsul gelap semi-transparan untuk cap waktu & status centang di sudut
/// kanan bawah gelembung foto/video tanpa caption.
class ChatMediaTimestampBadge extends StatelessWidget {
  const ChatMediaTimestampBadge({
    super.key,
    this.badgeKey,
    required this.timeStr,
    required this.isMe,
  });

  final Key? badgeKey;
  final String timeStr;
  final bool isMe;

  static const Color backgroundColor = Color(0x99121724);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: badgeKey,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            timeStr,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          if (isMe) ...<Widget>[
            const SizedBox(width: 3),
            const Icon(
              Icons.check_rounded,
              size: 13,
              color: Color(0xFFE2E8F0),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pil kapsul gelap semi-transparan untuk indikator durasi video di sudut
/// kiri atas thumbnail video obrolan.
class ChatVideoDurationBadge extends StatelessWidget {
  const ChatVideoDurationBadge({
    super.key,
    this.badgeKey,
    required this.durationText,
  });

  final Key? badgeKey;
  final String durationText;

  static const Color backgroundColor = Color(0x99121724);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: badgeKey,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            Icons.videocam_rounded,
            size: 12,
            color: Colors.white,
          ),
          const SizedBox(width: 4),
          Text(
            durationText,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
