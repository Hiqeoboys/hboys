import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/social/data/chat_mute_service.dart';
import 'package:nama_app/features/social/data/community_service.dart';
import 'package:nama_app/features/social/data/friends_service.dart';
import 'package:nama_app/features/social/data/social_unread_store.dart';
import 'package:nama_app/features/social/presentation/chat_mute_sheet.dart';
import 'package:nama_app/features/social/presentation/widgets/community_chat_interactions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestMsg {
  const _TestMsg({
    required this.id,
    required this.senderId,
    required this.createdAtUtc,
  });

  final String id;
  final String senderId;
  final DateTime createdAtUtc;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  tearDown(() async {
    FriendsService.instance.clear();
    await ChatMuteService.instance.clearLocal();
  });

  group('Wave 2 friends offline cache & fallback label', () {
    test('FriendRecord toJson/fromJson round-trip, label fallback, dan loadCached offline', () async {
      final createdAt = DateTime.utc(2026, 11, 15, 8, 30);
      final record = FriendRecord(
        friendshipId: 'f-1',
        userId: 'u-sari',
        username: 'sari_hiker',
        displayName: 'Sari Dewi',
        avatarUrl: 'https://cdn.example.com//avatars/u-sari.webp',
        status: 'accepted',
        isIncoming: false,
        createdAt: createdAt,
      );
      final parsed = FriendRecord.fromJson(record.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.displayName, 'Sari Dewi');
      expect(parsed.username, 'sari_hiker');
      expect(parsed.label, 'Sari Dewi');
      expect(parsed.avatarUrl, 'https://cdn.example.com/avatars/u-sari.webp');

      expect(
        FriendRecord(
          friendshipId: 'f-2',
          userId: 'u-2',
          username: '@bayu',
          displayName: '',
          status: 'accepted',
          isIncoming: false,
          createdAt: createdAt,
        ).label,
        '@bayu',
      );
      expect(
        FriendRecord(
          friendshipId: 'f-3',
          userId: 'u-3',
          username: '',
          displayName: null,
          status: 'accepted',
          isIncoming: false,
          createdAt: createdAt,
        ).label,
        'Pendaki',
      );

      SharedPreferences.setMockInitialValues(<String, Object>{
        'hiqeo_friends_cache_v1_u-me': jsonEncode(<String, dynamic>{
          'friends': <Map<String, dynamic>>[record.toJson()],
          'incoming': const <Map<String, dynamic>>[],
          'outgoing': const <Map<String, dynamic>>[],
        }),
      });
      await FriendsService.instance.loadCached(userIdOverride: 'u-me');
      expect(FriendsService.instance.friends, hasLength(1));
      expect(FriendsService.instance.friends.first.displayName, 'Sari Dewi');
      expect(
        FriendsService.instance.friends.first.avatarUrl,
        'https://cdn.example.com/avatars/u-sari.webp',
      );
    });
  });

  group('Wave 2 community date, @mentions & highlight spans', () {
    final joinedMembers = <CommunityMemberEntry>[
      CommunityMemberEntry(
        userId: 'u-me',
        username: 'aku',
        fullName: 'Aku Sendiri',
        role: 'member',
        joinedAt: DateTime.utc(2026, 10, 1),
      ),
      CommunityMemberEntry(
        userId: 'u-raka',
        username: 'raka_hiker',
        fullName: 'Raka Pratama',
        role: 'admin',
        joinedAt: DateTime.utc(2026, 10, 2),
      ),
      CommunityMemberEntry(
        userId: 'u-sari',
        username: 'sari_dewi',
        fullName: 'Sari Dewi',
        role: 'member',
        joinedAt: DateTime.utc(2026, 10, 3),
      ),
    ];

    test('formatIndonesianFullDate memformat tanggal penuh Bahasa Indonesia', () {
      expect(
        formatIndonesianFullDate(DateTime(2026, 11, 14)),
        '14 November 2026',
      );
      expect(
        formatIndonesianFullDate(DateTime(2026, 1, 5)),
        '5 Januari 2026',
      );
    });

    test('extractActiveMentionQuery dan filterCommunityMentions hanya memuat anggota bergabung', () {
      const value = TextEditingValue(
        text: 'Halo @rak',
        selection: TextSelection.collapsed(offset: 9),
      );
      final match = extractActiveMentionQuery(value);
      expect(match, isNotNull);
      expect(match!.query, 'rak');
      expect(match.startOffset, 5);

      final filtered = filterCommunityMentions(
        joinedMembers,
        match.query,
        excludeUserId: 'u-me',
      );
      expect(filtered.map((m) => m.username), <String>['raka_hiker']);

      // Jangan anggap alamat email sebagai mention
      const emailValue = TextEditingValue(
        text: 'emailku test@rak',
        selection: TextSelection.collapsed(offset: 16),
      );
      expect(extractActiveMentionQuery(emailValue), isNull);
    });

    test('resolveMentionedUserIds hanya mengambil anggota komunitas terdaftar tanpa duplikasi', () {
      final ids = resolveMentionedUserIds(
        'Ketemu @raka_hiker di pos 2 sama @sari_dewi & @raka_hiker plus @orang_luar',
        joinedMembers,
      );
      expect(ids, <String>['u-raka', 'u-sari']);
    });

    test('buildHighlightedMentionSpans menyorot token @username', () {
      const base = TextStyle(color: Colors.white);
      const mention = TextStyle(color: Colors.lightBlueAccent, fontWeight: FontWeight.w700);
      final spans = buildHighlightedMentionSpans(
        'Halo @raka_hiker ayo berangkat',
        baseStyle: base,
        mentionStyle: mention,
      );
      final texts = spans.whereType<TextSpan>().map((s) => s.text).toList();
      final styles = spans.whereType<TextSpan>().map((s) => s.style).toList();
      expect(texts.join(), 'Halo @raka_hiker ayo berangkat');
      final mentionIdx = texts.indexOf('@raka_hiker');
      expect(mentionIdx, greaterThanOrEqualTo(0));
      expect(styles[mentionIdx], mention);
    });
  });

  group('Wave 2 unread cursor & notification mute service', () {
    test('SocialUnreadStore menyimpan last_read_message_id dan computeUnreadMarker menghitung pesan belum dibaca', () async {
      final store = SocialUnreadStore(
        currentUserIdProvider: () => 'u-me',
      );
      final t1 = DateTime.utc(2026, 11, 21, 9, 0);
      final t2 = DateTime.utc(2026, 11, 21, 9, 5);
      final t3 = DateTime.utc(2026, 11, 21, 9, 10);

      await store.markCommunityRead('c-1', at: t1, lastMessageId: 'm-1');
      final cursor = await store.getCommunityReadCursor('c-1');
      expect(cursor.lastReadMessageId, 'm-1');
      expect(cursor.lastReadAtUtc, t1);

      final marker = computeUnreadMarker<_TestMsg>(
        messages: <_TestMsg>[
          _TestMsg(id: 'm-1', senderId: 'u-other', createdAtUtc: t1),
          _TestMsg(id: 'm-2', senderId: 'u-other', createdAtUtc: t2),
          _TestMsg(id: 'm-3', senderId: 'u-other', createdAtUtc: t3),
        ],
        cursor: cursor,
        currentUserId: 'u-me',
        idOf: (m) => m.id,
        senderIdOf: (m) => m.senderId,
        createdAtOf: (m) => m.createdAtUtc,
      );
      expect(marker.firstUnreadIndex, 1);
      expect(marker.unreadCount, 2);

      // Kunjungan perdana tanpa kursor tidak menampilkan divider belum dibaca
      final firstVisit = computeUnreadMarker<_TestMsg>(
        messages: <_TestMsg>[
          _TestMsg(id: 'm-1', senderId: 'u-other', createdAtUtc: t1),
        ],
        cursor: const RoomReadCursor(),
        currentUserId: 'u-me',
        idOf: (m) => m.id,
        senderIdOf: (m) => m.senderId,
        createdAtOf: (m) => m.createdAtUtc,
      );
      expect(firstVisit.firstUnreadIndex, isNull);
      expect(firstVisit.unreadCount, 0);
    });

    test('ChatMuteService menyimpan 1 hari, 1 minggu, selamanya, dan unmute dengan sinkronisasi lokal', () async {
      final remoteCalls = <({String roomType, String roomId, DateTime? until})>[];
      final service = ChatMuteService(
        userIdProvider: () => 'u-me',
        remoteUpsert: (_, roomType, roomId, mutedUntilUtc) async {
          remoteCalls.add((roomType: roomType, roomId: roomId, until: mutedUntilUtc));
        },
        remoteFetchAll: (_) async => const <Map<String, dynamic>>[],
      );
      final now = DateTime.utc(2026, 11, 21, 10, 0);

      await service.muteFor('community', 'c-2', const Duration(days: 1), nowUtc: now);
      expect(service.isMuted('community', 'c-2', nowUtc: now), isTrue);
      expect(service.isMutedForever('community', 'c-2'), isFalse);
      expect(
        chatMuteStatusShortLabel(service, 'community', 'c-2', nowUtc: now),
        '1 hari lagi',
      );

      await service.muteFor('community', 'c-1', const Duration(days: 7), nowUtc: now);
      expect(
        chatMuteStatusShortLabel(service, 'community', 'c-1', nowUtc: now),
        '7 hari lagi',
      );

      await service.muteForever('community', 'c-2');
      expect(service.isMutedForever('community', 'c-2'), isTrue);
      expect(
        chatMuteStatusShortLabel(service, 'community', 'c-2', nowUtc: now),
        'Selamanya',
      );

      await service.unmute('community', 'c-2');
      expect(service.isMuted('community', 'c-2', nowUtc: now), isFalse);
      expect(remoteCalls.length, 4);
      expect(remoteCalls.last.until, isNull);
    });
  });
}
