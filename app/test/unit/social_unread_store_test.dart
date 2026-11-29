import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/social/data/social_unread_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('menandai pesan komunitas belum dibaca secara lokal dan membersihkan saat dibuka',
      () async {
    final t1 = DateTime.utc(2026, 11, 20, 10, 0);
    final t2 = DateTime.utc(2026, 11, 20, 10, 5);
    var rows = <Map<String, dynamic>>[
      <String, dynamic>{
        'room_kind': 'community',
        'room_id': 'c-img',
        'message_id': 'cm-1',
        'sender_id': 'user-other',
        'sender_name': 'Rani',
        'message_type': 'image',
        'content': '',
        'created_at': t1.toIso8601String(),
      },
      <String, dynamic>{
        'room_kind': 'community',
        'room_id': 'c-vid',
        'message_id': 'cm-2',
        'sender_id': 'user-other',
        'sender_name': '',
        'message_type': 'video',
        'content': '',
        'created_at': t1.toIso8601String(),
      },
    ];

    final store = SocialUnreadStore(
      fetcher: () async => rows,
      currentUserIdProvider: () => 'user-me',
    );

    await store.refresh();

    final cImg = store.communityPreview('c-img');
    expect(cImg, isNotNull);
    expect(cImg!.hasUnread, isTrue);
    expect(cImg.snippet, 'Rani: Foto');

    final cVid = store.communityPreview('c-vid');
    expect(cVid, isNotNull);
    expect(cVid!.snippet, 'Video');
    expect(store.hasAnyUnread, isTrue);

    await store.markCommunityRead('c-img', at: t1);
    await store.markCommunityRead('c-vid', at: t1);
    expect(store.communityPreview('c-img')!.hasUnread, isFalse);
    expect(store.hasAnyUnread, isFalse);

    // Refresh dengan pesan yang sama tetap dianggap sudah dibaca.
    await store.refresh();
    expect(store.communityPreview('c-img')!.hasUnread, isFalse);

    // Pesan lebih baru memicu titik belum dibaca lagi.
    rows = <Map<String, dynamic>>[
      <String, dynamic>{
        'room_kind': 'community',
        'room_id': 'c-img',
        'message_id': 'cm-3',
        'sender_id': 'user-other',
        'sender_name': 'Budi',
        'message_type': 'text',
        'content': 'Siap mendaki besok!',
        'created_at': t2.toIso8601String(),
      },
    ];
    await store.refresh();
    expect(store.communityPreview('c-img')!.hasUnread, isTrue);
  });
}
