import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/notifications/data/user_notifications_service.dart';
import 'package:nama_app/features/notifications/presentation/notifications_page.dart';
import 'package:nama_app/features/social/data/chat_mute_service.dart';
import 'package:nama_app/features/social/data/community_service.dart';
import 'package:nama_app/features/social/presentation/community_chat_page.dart';
import 'package:nama_app/features/social/presentation/widgets/community_chat_interactions.dart';
import 'package:nama_app/infrastructure/notifications/push_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

CommunitySummary _testCommunity() => CommunitySummary(
      id: 'comm-batch1-mention',
      name: 'Merbabu Team',
      description: 'Koordinasi Suwanting',
      ownerId: 'u-me',
      createdBy: 'u-me',
      memberCount: 3,
      isJoined: true,
      createdAt: DateTime.utc(2026, 12, 1),
    );

List<CommunityMemberEntry> _testMembers() => <CommunityMemberEntry>[
      CommunityMemberEntry(
        userId: 'u-me',
        username: 'aku',
        fullName: 'Pendaki Aku',
        role: 'owner',
        joinedAt: DateTime.utc(2026, 12, 1),
      ),
      CommunityMemberEntry(
        userId: 'u-budi',
        username: 'budi',
        fullName: 'Budi Santoso',
        role: 'member',
        joinedAt: DateTime.utc(2026, 12, 1),
      ),
      CommunityMemberEntry(
        userId: 'u-siti',
        username: 'siti',
        fullName: 'Siti Aminah',
        role: 'member',
        joinedAt: DateTime.utc(2026, 12, 1),
      ),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PushNotificationService.instance.activeRoomType = null;
    PushNotificationService.instance.activeRoomId = null;
    PushNotificationService.instance.showNotificationForTesting = null;
    PushNotificationService.instance.cancelNotificationForTesting = null;
    await ChatMuteService.instance.clearLocal();
  });

  tearDown(() {
    PushNotificationService.instance.showNotificationForTesting = null;
    PushNotificationService.instance.cancelNotificationForTesting = null;
  });

  group('Poin 5A — Notifikasi Sebutan Komunitas Hanya ke Perangkat (Device Push)', () {
    test('UserNotificationsService mengecualikan community_mention dari inbox in-app', () {
      final now = DateTime.utc(2026, 12, 5, 8);
      final service = UserNotificationsService.createForTesting(
        initialItems: <UserNotificationItem>[
          UserNotificationItem(
            id: 'n-mention',
            userId: 'u-me',
            type: 'community_mention',
            title: 'Budi menyebutmu',
            body: 'Halo @aku',
            roomType: 'community',
            roomId: 'comm-1',
            isRead: false,
            createdAtUtc: now,
          ),
          UserNotificationItem(
            id: 'n-friend',
            userId: 'u-me',
            type: 'friend_request',
            title: 'Permintaan teman',
            body: 'Siti ingin berteman',
            isRead: false,
            createdAtUtc: now.subtract(const Duration(minutes: 1)),
          ),
          UserNotificationItem(
            id: 'n-sos',
            userId: 'u-me',
            type: 'sos',
            title: 'SOS Aktif',
            body: 'Butuh bantuan',
            isRead: false,
            createdAtUtc: now.subtract(const Duration(minutes: 2)),
          ),
        ],
      );

      expect(service.items.map((e) => e.id).toList(), <String>['n-friend', 'n-sos']);
      expect(service.unreadCount, 2);
      expect(UserNotificationsService.excludedChatTypes, contains('community_mention'));
    });

    testWidgets(
        'NotificationsPage tidak pernah menampilkan item Sebutan maupun label Sebutan',
        (tester) async {
      final service = UserNotificationsService.createForTesting(
        initialItems: <UserNotificationItem>[
          UserNotificationItem(
            id: 'n-mention-hidden',
            userId: 'u-me',
            type: 'community_mention',
            title: 'Budi menyebutmu di Merbabu Team',
            body: '@aku ayo berangkat',
            isRead: false,
            createdAtUtc: DateTime.utc(2026, 12, 5, 9),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: NotificationsPage(service: service, autoLoad: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Budi menyebutmu di Merbabu Team'), findsNothing);
      expect(find.text('Sebutan'), findsNothing);
      expect(find.text('Belum ada notifikasi'), findsOneWidget);
      expect(find.textContaining('sebutan @username'), findsNothing);
    });

    test(
        'PushNotificationService mengirim community_mention hanya ke device tray tanpa toast in-app',
        () async {
      final shown = <({int id, String title, String? channelId})>[];
      final foregroundEmitted = <InAppPushNotification>[];
      PushNotificationService.instance.showNotificationForTesting = ({
        required int id,
        required String title,
        required String body,
        required NotificationDetails details,
        required String payload,
      }) async {
        shown.add((
          id: id,
          title: title,
          channelId: details.android?.channelId,
        ));
      };
      final sub = PushNotificationService.instance.onForegroundMessage
          .listen(foregroundEmitted.add);
      addTearDown(sub.cancel);

      await PushNotificationService.instance.handleForegroundRemoteMessageForTesting(
        const RemoteMessage(
          messageId: 'fg-mention-1',
          data: <String, dynamic>{
            'type': 'community_mention',
            'community_id': 'comm-1',
            'room_type': 'community',
            'room_id': 'comm-1',
            'sender_id': 'u-budi',
            'sender_name': 'Budi',
            'message_text': 'Halo @aku cek logistik',
          },
        ),
      );

      expect(shown.length, 1);
      expect(shown.single.channelId, kHiqeoMentionsChannelId);
      expect(foregroundEmitted, isEmpty);
    });
  });

  group('Poin 5B — Anti Double/Triple @mention di Autocomplete & Pengiriman Pesan', () {
    test('filterCommunityMentions mengecualikan username yang sudah ditag di draf', () {
      final members = _testMembers();
      final excluded = extractMentionedUsernames('Halo @budi ayo ');
      expect(excluded, <String>{'budi'});

      final filtered = filterCommunityMentions(
        members,
        '',
        excludeUserId: 'u-me',
        excludeUsernames: excluded,
      );
      expect(filtered.map((m) => m.username).toList(), <String>['siti']);
    });

    test('deduplicateCommunityMentions menghapus duplikat case-insensitive sambil menjaga tag lain', () {
      expect(
        deduplicateCommunityMentions('Halo @Budi @budi @BUDI ayo @siti @siti berangkat'),
        'Halo @Budi ayo @siti berangkat',
      );
      expect(
        deduplicateCommunityMentions('@budi cek pos 2\n@budi bawa air'),
        '@budi cek pos 2\nbawa air',
      );
    });

    test('sanitizeComposerMentionInput menghapus tag duplikat yang selesai diketik tanpa hapus tag aktif', () {
      const value = TextEditingValue(
        text: 'Halo @budi @budi ayo',
        selection: TextSelection.collapsed(offset: 'Halo @budi @budi ayo'.length),
      );
      final sanitized = sanitizeComposerMentionInput(value);
      expect(sanitized.text, 'Halo @budi ayo');
      expect(sanitized.selection.baseOffset, 'Halo @budi ayo'.length);

      // Saat user sedang mengetik @bud di awal sebelum @budi yang sudah ada,
      // tag di belakang tidak boleh terhapus di tengah ketikan.
      const editingPrefix = TextEditingValue(
        text: '@bud cek @budi',
        selection: TextSelection.collapsed(offset: 4),
      );
      expect(sanitizeComposerMentionInput(editingPrefix).text, '@bud cek @budi');
    });

    testWidgets(
        'CommunityChatPage menyembunyikan anggota yang sudah disebut dari saran @ dan mendeduplikasi saat kirim',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? sentText;
      List<String>? sentMentions;

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: CommunityChatPage(
            community: _testCommunity(),
            initialMessages: const <CommunityMessage>[],
            initialMembers: _testMembers(),
            hasFullSocialOverride: true,
            currentUserIdOverride: 'u-me',
            muteService: ChatMuteService(),
            onSendTextWithMeta: ({
              required String text,
              String? replyToMessageId,
              List<String> mentionedUserIds = const <String>[],
            }) async {
              sentText = text;
              sentMentions = mentionedUserIds;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final inputFinder = find.byKey(const ValueKey<String>('community-input'));
      await tester.enterText(inputFinder, '@');
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('community-mention-item-budi')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('community-mention-item-siti')),
        findsOneWidget,
      );

      // Pilih @budi dari saran
      await tester.tap(
        find.byKey(const ValueKey<String>('community-mention-item-budi')),
      );
      await tester.pump();

      // Ketik @ lagi -> budi harus HILANG dari daftar saran, hanya siti tersisa
      await tester.enterText(inputFinder, '@budi @');
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('community-mention-item-budi')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('community-mention-item-siti')),
        findsOneWidget,
      );

      // Coba ketik/tempel tag ganda lalu kirim
      await tester.enterText(inputFinder, '@budi @budi @budi ayo naik @siti');
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('community-send-button')),
      );
      await tester.pumpAndSettle();

      expect(sentText, '@budi ayo naik @siti');
      expect(sentMentions, <String>['u-budi', 'u-siti']);
    });
  });
}
