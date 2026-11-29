import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/widgets/nav_bar_visibility.dart';
import 'package:nama_app/features/social/data/chat_mute_service.dart';
import 'package:nama_app/features/social/data/community_media_tools.dart';
import 'package:nama_app/features/social/data/community_service.dart';
import 'package:nama_app/features/social/data/social_unread_store.dart';
import 'package:nama_app/features/social/presentation/chat_media_preview_page.dart';
import 'package:nama_app/features/social/presentation/chat_room_chrome.dart';
import 'package:nama_app/features/social/presentation/community_chat_page.dart';
import 'package:nama_app/infrastructure/notifications/push_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Msg {
  const _Msg(this.id, this.senderId, this.createdAtUtc);
  final String id;
  final String senderId;
  final DateTime createdAtUtc;
}

CommunitySummary _makeCommunity(String id) => CommunitySummary(
      id: id,
      name: 'Semeru Selatan',
      description: 'Koordinasi jalur',
      ownerId: 'u-owner',
      createdBy: 'u-owner',
      memberCount: 25,
      isJoined: true,
      createdAt: DateTime.utc(2026, 11, 1),
    );

List<CommunityMessage> _makeMessages({
  required String communityId,
  required int count,
  required DateTime baseUtc,
  String senderId = 'u-other',
}) =>
    List<CommunityMessage>.generate(
      count,
      (i) => CommunityMessage(
        id: 'm-${i + 1}',
        communityId: communityId,
        senderId: senderId,
        senderName: 'Raka',
        messageType: CommunityMessageType.text,
        content: 'Pesan ke-${i + 1} kondisi jalur cerah dan aman terkendali.',
        createdAt: baseUtc.add(Duration(minutes: i + 1)),
      ),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SocialUnreadStore.instance.clearForAccountChange();
    NavBarVisibilityController.instance.reset();
    PushNotificationService.instance.activeRoomType = null;
    PushNotificationService.instance.activeRoomId = null;
    PushNotificationService.instance.showNotificationForTesting = null;
    PushNotificationService.instance.cancelNotificationForTesting = null;
  });

  tearDown(() {
    SocialUnreadStore.instance.clearForAccountChange();
    NavBarVisibilityController.instance.reset();
  });

  group('Fix 1 — Mirror kamera depan (foto)', () {
    test('mirrorFrontCameraPhotoBytes membalik kiri-kanan & file temp tersimpan',
        () async {
      // Buat gambar 16x16 dengan sisi kiri merah & sisi kanan biru.
      final src = img.Image(width: 16, height: 16);
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 16; x++) {
          if (x < 8) {
            src.setPixelRgb(x, y, 255, 0, 0);
          } else {
            src.setPixelRgb(x, y, 0, 0, 255);
          }
        }
      }
      final pngBytes = img.encodePng(src);
      final mirroredBytes = mirrorFrontCameraPhotoBytes(pngBytes);
      expect(mirroredBytes, isNotNull);

      final decoded = img.decodeImage(mirroredBytes!);
      expect(decoded, isNotNull);
      expect(decoded!.width, 16);
      expect(decoded.height, 16);
      // Setelah dibalik horizontal, sisi kiri menjadi biru dan kanan menjadi merah.
      final leftPx = decoded.getPixel(2, 8);
      final rightPx = decoded.getPixel(13, 8);
      expect(leftPx.b, greaterThan(leftPx.r));
      expect(rightPx.r, greaterThan(rightPx.b));

      final tmpDir = await Directory.systemTemp.createTemp('hiqeo_mirror_test_');
      try {
        final rawFile = File('${tmpDir.path}/front_raw.png');
        await rawFile.writeAsBytes(pngBytes);
        final outPath = mirrorFrontCameraPhotoFile(rawFile.path);
        expect(outPath, isNotNull);
        expect(outPath, isNot(rawFile.path));
        expect(File(outPath!).existsSync(), isTrue);
        expect(rawFile.existsSync(), isFalse);
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });

    test('mirrorFrontCameraPhotoBytes membakar EXIF orientation sebelum flip',
        () {
      // Dimensi mentah 8x16 dengan EXIF 6 (90° CW -> orientasi tampil 16x8).
      final src = img.Image(width: 8, height: 16);
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 8; x++) {
          src.setPixelRgb(x, y, 240, 40, 40);
        }
      }
      src.exif.imageIfd.orientation = 6;
      final jpgWithExif = img.encodeJpg(src, quality: 95);
      final outBytes = mirrorFrontCameraPhotoBytes(jpgWithExif);
      expect(outBytes, isNotNull);
      final decoded = img.decodeImage(outBytes!);
      expect(decoded, isNotNull);
      expect(decoded!.width, 16);
      expect(decoded.height, 8);
    });
  });

  group('Fix 2 — Tema keterangan Obsidian & scrim tombol kembali preview', () {
    testWidgets(
        'Obsidian memakai teks #F5F7FA, hint #9BA6B8, pil #161B27, & scrim gelap di tombol kembali',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: ChatMediaPreviewPage(
            file: File('/tmp/preview_dark.webp'),
            isVideo: false,
          ),
        ),
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('media-preview-caption-input')),
      );
      expect(field.style?.color, const Color(0xFFF5F7FA));
      expect(field.cursorColor, const Color(0xFFF5F7FA));
      expect(field.decoration?.hintStyle?.color, const Color(0xFF9BA6B8));

      final pillDecor = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('media-preview-caption-pill')),
          matching: find.byType(DecoratedBox),
        ),
      );
      final pillBox = pillDecor.decoration as BoxDecoration;
      expect(pillBox.color, const Color(0xFF161B27));

      final scrimFinder =
          find.byKey(const ValueKey<String>('media-preview-back-scrim'));
      expect(scrimFinder, findsOneWidget);
      final scrimDecor = tester.widget<DecoratedBox>(scrimFinder);
      final scrimBox = scrimDecor.decoration as BoxDecoration;
      expect(scrimBox.shape, BoxShape.circle);
      expect((scrimBox.color!.a * 255).round(), greaterThan(80));
    });

    testWidgets(
        'Alpine Frost menjaga teks gelap #111827 & pil putih pada layar preview',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: ChatMediaPreviewPage(
            file: File('/tmp/preview_light.webp'),
            isVideo: false,
          ),
        ),
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('media-preview-caption-input')),
      );
      expect(field.style?.color, const Color(0xFF111827));
      expect(field.decoration?.hintStyle?.color, const Color(0xFF64748B));

      final pillDecor = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('media-preview-caption-pill')),
          matching: find.byType(DecoratedBox),
        ),
      );
      final pillBox = pillDecor.decoration as BoxDecoration;
      expect(pillBox.color, ChatRoomTheme.of(
        tester.element(find.byType(ChatSolidComposerPill)),
      ).composerFill);
    });
  });

  group('Fix 3 — Kursor baca & posisi gulir awal CommunityChatPage', () {
    test(
        'computeUnreadMarker mengabaikan lastReadMessageId usang jika lastReadAtUtc sudah lebih baru',
        () {
      final base = DateTime.utc(2026, 11, 25, 8, 0);
      final messages = List<_Msg>.generate(
        5,
        (i) => _Msg('m-${i + 1}', 'u-other', base.add(Duration(minutes: i))),
      );

      final marker = computeUnreadMarker<_Msg>(
        messages: messages,
        cursor: RoomReadCursor(
          lastReadAtUtc: messages.last.createdAtUtc,
          lastReadMessageId: 'm-2',
        ),
        currentUserId: 'u-me',
        idOf: (m) => m.id,
        senderIdOf: (m) => m.senderId,
        createdAtOf: (m) => m.createdAtUtc,
      );

      expect(marker.unreadCount, 0);
      expect(marker.firstUnreadIndex, isNull);
    });

    test(
        'SocialUnreadStore.refresh dan getCommunityReadCursor(syncFromServer: true) menyelaraskan ID & waktu terbaru',
        () async {
      final t1 = DateTime.utc(2026, 11, 25, 9, 0);
      final t3 = DateTime.utc(2026, 11, 25, 9, 10);
      final t4 = DateTime.utc(2026, 11, 25, 9, 20);

      final store = SocialUnreadStore(
        currentUserIdProvider: () => 'u-me',
        fetcher: () async => <Map<String, dynamic>>[
          <String, dynamic>{
            'room_kind': 'community',
            'room_id': 'c-1',
            'message_id': 'm-3',
            'sender_id': 'u-other',
            'sender_name': 'Budi',
            'message_type': 'text',
            'content': 'Halo',
            'created_at': t3.toIso8601String(),
            'last_read_at': t3.toIso8601String(),
            'last_read_message_id': 'm-3',
          },
        ],
        roomCursorFetcher: ({
          required String roomKind,
          required String roomId,
        }) async {
          if (roomId == 'c-1') {
            return RoomReadCursor(
              lastReadAtUtc: t4,
              lastReadMessageId: 'm-4',
            );
          }
          return null;
        },
      );

      await store.markCommunityRead('c-1', at: t1, lastMessageId: 'm-1');
      await store.refresh();

      final afterRefresh = await store.getCommunityReadCursor('c-1');
      expect(afterRefresh.lastReadAtUtc, t3);
      expect(afterRefresh.lastReadMessageId, 'm-3');

      final afterServerSync = await store.getCommunityReadCursor(
        'c-1',
        syncFromServer: true,
      );
      expect(afterServerSync.lastReadAtUtc, t4);
      expect(afterServerSync.lastReadMessageId, 'm-4');
    });

    testWidgets(
        'CommunityChatPage membuka tepat di pesan terbaru (paling bawah) ketika tidak ada pesan belum dibaca',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const commId = 'comm-bottom';
      final base = DateTime.utc(2026, 11, 25, 10, 0);
      final messages = _makeMessages(
        communityId: commId,
        count: 30,
        baseUtc: base,
      );

      // Kursor lokal punya ID pesan usang (m-5), tapi timestamp sudah membaca m-30.
      await SocialUnreadStore.instance.markCommunityRead(
        commId,
        at: messages.last.createdAt,
        lastMessageId: 'm-5',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: CommunityChatPage(
            community: _makeCommunity(commId),
            initialMessages: messages,
            hasFullSocialOverride: true,
            currentUserIdOverride: 'u-me',
            muteService: ChatMuteService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('chat-unread-divider-pill')),
        findsNothing,
      );

      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      final pos = scrollable.position;
      expect(pos.maxScrollExtent, greaterThan(100));
      expect(pos.pixels, greaterThanOrEqualTo(pos.maxScrollExtent - 2.0));
      expect(find.textContaining('Pesan ke-30'), findsOneWidget);
    });

    testWidgets(
        'CommunityChatPage menampilkan divider untuk pesan baru yang belum dibaca & mengirim pesan membersihkannya',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const commId = 'comm-unread';
      final base = DateTime.utc(2026, 11, 25, 11, 0);
      final messages = _makeMessages(
        communityId: commId,
        count: 30,
        baseUtc: base,
      );

      await SocialUnreadStore.instance.markCommunityRead(
        commId,
        at: messages[26].createdAt,
        lastMessageId: messages[26].id,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: CommunityChatPage(
            community: _makeCommunity(commId),
            initialMessages: messages,
            hasFullSocialOverride: true,
            currentUserIdOverride: 'u-me',
            muteService: ChatMuteService(),
            onSendTextWithMeta: ({
              required String text,
              String? replyToMessageId,
              List<String> mentionedUserIds = const <String>[],
            }) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('chat-unread-divider-pill')),
        findsOneWidget,
      );
      expect(find.text('3 pesan belum dibaca'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('community-input')),
        'Siap merapat pos 3',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('community-send-button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('chat-unread-divider-pill')),
        findsNothing,
      );

      final updatedCursor =
          await SocialUnreadStore.instance.getCommunityReadCursor(commId);
      expect(updatedCursor.lastReadMessageId, messages.last.id);
      expect(
        updatedCursor.lastReadAtUtc!.millisecondsSinceEpoch,
        greaterThanOrEqualTo(messages.last.createdAt.millisecondsSinceEpoch),
      );
    });
  });
}
