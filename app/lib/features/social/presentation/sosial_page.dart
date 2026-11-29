import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/gooey/gooey_selector.dart';
import '../../../design/tokens.dart';
import '../../../infrastructure/notifications/push_notification_service.dart';
import '../data/community_service.dart';
import '../data/social_unread_store.dart';
import 'community_chat_page.dart';
import 'social_community_tab.dart';
import 'social_leaderboard_tab.dart';

enum _SocialTab { community, leaderboard }

/// Halaman Sosial 2-tab (Komunitas + Leaderboard) tanpa grup & Hiqeo Mesh.
class SosialPage extends StatefulWidget {
  const SosialPage({super.key});

  @override
  State<SosialPage> createState() => _SosialPageState();
}

class _SosialPageState extends State<SosialPage> {
  final SocialUnreadStore _unreadStore = SocialUnreadStore.instance;
  final CommunityService _communityService = CommunityService.instance;
  final PushNotificationService _pushService = PushNotificationService.instance;

  _SocialTab _tab = _SocialTab.community;
  int _handledIntentNonce = -1;
  bool _handlingIntent = false;

  @override
  void initState() {
    super.initState();
    _unreadStore.addListener(_onUnreadChanged);
    _pushService.pendingSocialIntent.addListener(_onPendingSocialIntent);
    _unreadStore.ensureRealtimeSubscribed();
    unawaited(_unreadStore.refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consumePendingIntentIfAny();
    });
  }

  @override
  void dispose() {
    _unreadStore.removeListener(_onUnreadChanged);
    _pushService.pendingSocialIntent.removeListener(_onPendingSocialIntent);
    super.dispose();
  }

  void _onUnreadChanged() {
    if (mounted) setState(() {});
  }

  void _onPendingSocialIntent() {
    if (!mounted) return;
    _consumePendingIntentIfAny();
  }

  void _consumePendingIntentIfAny() {
    final intent = _pushService.pendingSocialIntent.value;
    if (intent == null ||
        intent.nonce == _handledIntentNonce ||
        _handlingIntent) {
      return;
    }
    if (intent.kind != SocialNavigationTargetKind.communityRoom) {
      return;
    }
    _handledIntentNonce = intent.nonce;
    _pushService.consumeSocialIntent();
    unawaited(_openCommunityFromIntent(intent));
  }

  Future<void> _openCommunityFromIntent(SocialNavigationIntent intent) async {
    _handlingIntent = true;
    try {
      if (mounted && _tab != _SocialTab.community) {
        setState(() => _tab = _SocialTab.community);
      }
      if (_communityService.communities.isEmpty) {
        await _communityService.loadCommunities();
      }
      if (!mounted) return;
      final target = _communityService.communities
          .where((c) => c.id == intent.targetId)
          .firstOrNull;
      if (target == null) return;
      await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => CommunityChatPage(
            community: target,
            initialTargetMessageId: intent.messageId,
          ),
        ),
      );
      if (mounted) {
        unawaited(_communityService.loadCommunities());
        unawaited(_unreadStore.refresh());
      }
    } finally {
      _handlingIntent = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final hasCommunityUnread = _unreadStore.hasAnyUnread;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HiqeoSpacing.lg,
              14,
              HiqeoSpacing.lg,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Sosial',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: prism.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                    border: Border.all(
                      color: colors.hairline.withValues(alpha: 0.65),
                    ),
                  ),
                  child: GooeySelector<_SocialTab>(
                    axis: Axis.horizontal,
                    expandItems: true,
                    gap: 4,
                    padding: const EdgeInsets.all(4),
                    itemPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    indicatorColor: colors.primary,
                    selected: _tab,
                    onChanged: (next) {
                      if (next == _tab) return;
                      setState(() => _tab = next);
                    },
                    items: <GooeySelectorItem<_SocialTab>>[
                      GooeySelectorItem<_SocialTab>(
                        value: _SocialTab.community,
                        semanticsLabel: 'Komunitas',
                        builder: (context, itemState) {
                          final fg = Color.lerp(
                            colors.textSecondary,
                            colors.onPrimary,
                            itemState.coverage,
                          );
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                'Komunitas',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: itemState.selected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: fg,
                                ),
                              ),
                              if (hasCommunityUnread) ...<Widget>[
                                const SizedBox(width: 6),
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: itemState.coverage > 0.5
                                        ? colors.onPrimary
                                        : colors.primary,
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                      GooeySelectorItem<_SocialTab>(
                        value: _SocialTab.leaderboard,
                        semanticsLabel: 'Leaderboard',
                        builder: (context, itemState) {
                          final fg = Color.lerp(
                            colors.textSecondary,
                            colors.onPrimary,
                            itemState.coverage,
                          );
                          return Text(
                            'Leaderboard',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: itemState.selected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: fg,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              _SocialTab.community => const SocialCommunityTab(),
              _SocialTab.leaderboard => const SocialLeaderboardTab(),
            },
          ),
        ],
      ),
    );
  }
}
