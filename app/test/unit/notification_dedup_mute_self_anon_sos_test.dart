import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/plus/domain/plus_entitlement.dart';
import 'package:nama_app/features/social/data/chat_mute_service.dart';
import 'package:nama_app/infrastructure/notifications/device_notification_group_store.dart';
import 'package:nama_app/infrastructure/notifications/push_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Leaderboard Plus Eligibility (Student, Annual, Ultima vs Free/Starter)', () {
    test('semua varian Student, Annual, dan Ultima/Lifetime masuk kelayakan sosial penuh', () {
      const eligiblePlans = <String>[
        'student',
        'student_annual',
        'student_yearly',
        'student_monthly',
        'student_alam',
        'pelajar',
        'pelajar_tahunan',
        'mahasiswa',
        'mahasiswa_tahunan',
        'plus_student',
        'annual',
        'yearly',
        'tahunan',
        'plus_annual',
        'plus_yearly',
        'alam_annual',
        'hiqeo_annual',
        'lifetime',
        'ultima',
        'plus_ultima',
        'hiqeo_ultima',
        'plus_lifetime',
        'hiqeo_lifetime',
      ];
      for (final plan in eligiblePlans) {
        expect(PlusAccess.isFullSocialPlan(plan), isTrue, reason: 'Plan $plan wajib masuk');
      }

      expect(PlusAccess.isFullSocialPlan('free'), isFalse);
      expect(PlusAccess.isFullSocialPlan('starter'), isFalse);
      expect(PlusAccess.isFullSocialPlan(''), isFalse);
      expect(PlusAccess.isFullSocialPlan(null), isFalse);
    });
  });

  group('Notifikasi: Anti-Duplikasi, Mute->Unmute, Anti Self-Notif & SOS Anonim', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      DeviceNotificationGroupStore.instance.setPrefsLoaderForTesting(null);
      await DeviceNotificationGroupStore.instance.clearAll();
      await ChatMuteService.instance.clearLocal();
      PushNotificationService.instance.showNotificationForTesting = null;
      PushNotificationService.instance.cancelNotificationForTesting = null;
      PushNotificationService.instance.anonymousRegisterOverrideForTesting = null;
      PushNotificationService.instance.tokenProviderOverrideForTesting = null;
      PushNotificationService.instance.activeRoomType = null;
      PushNotificationService.instance.activeRoomId = null;
    });

    test('Notifikasi ruang komunitas bebas groupKey (anti orphan "Buka Hiqeo"), autoCancel, dan deduplikasi messageId', () async {
      final delivered = <({int id, NotificationDetails details})>[];
      PushNotificationService.instance.showNotificationForTesting = ({
        required int id,
        required String title,
        required String body,
        required NotificationDetails details,
        required String payload,
      }) async {
        delivered.add((id: id, details: details));
      };

      const msg = RemoteMessage(
        messageId: 'fcm-1',
        data: <String, dynamic>{
          'type': 'community_chat',
          'community_id': 'comm-abc',
          'room_name': 'Gunung Ciremai',
          'message_id': 'msg-unique-100',
          'sender_id': 'user-other-1',
          'sender_name': 'Raka',
          'message_text': 'Halo pendaki!',
        },
      );

      await PushNotificationService.instance.handleBackgroundRemoteMessage(msg);
      await PushNotificationService.instance.handleBackgroundRemoteMessage(msg);

      expect(delivered, hasLength(1));
      expect(delivered.first.details.android?.groupKey, isNull);
      expect(delivered.first.details.android?.autoCancel, isTrue);
    });

    test('Siklus mute -> unmute tidak membangkitkan kunci legacy setelah unmute', () async {
      const uid = 'user-mute-test';
      const cid = 'comm-salak';
      SharedPreferences.setMockInitialValues(<String, Object>{
        'hiqeo_chat_mutes_active_uid_v2': uid,
        'hiqeo_chat_mutes_v2_u_$uid':
            '{"community:$cid":{"u":"9999-12-31T23:59:59.000Z"}}',
        'muted_community_ids_u_$uid': <String>[cid],
      });

      final serverMuted = <String>{cid};
      final svc = ChatMuteService(
        userIdProvider: () => uid,
        remoteUpsert: (_, __, rid, until) async {
          if (until == null) {
            serverMuted.remove(rid);
          } else {
            serverMuted.add(rid);
          }
        },
        remoteFetchAll: (_) async => serverMuted
            .map(
              (id) => <String, dynamic>{
                'room_type': 'community',
                'room_id': id,
                'is_muted': true,
              },
            )
            .toList(),
      );

      await svc.ensureLoaded(forceReload: true);
      expect(svc.isMuted('community', cid), isTrue);

      await svc.unmute('community', cid);
      expect(svc.isMuted('community', cid), isFalse);

      // Pastikan kunci lama tidak memunculkan kembali mute saat dimuat ulang di isolate baru
      final freshIsolateSvc = ChatMuteService(
        userIdProvider: () => uid,
        remoteUpsert: (_, __, ___, ____) async {},
        remoteFetchAll: (_) async => const <Map<String, dynamic>>[],
      );
      await freshIsolateSvc.ensureLoaded(forceReload: true);
      expect(freshIsolateSvc.isMuted('community', cid), isFalse);
    });

    test('Guard lapis kedua memblokir notifikasi pesan milik sendiri walau berjalan di background isolate', () async {
      const selfUid = 'user-self-999';
      SharedPreferences.setMockInitialValues(<String, Object>{
        'hiqeo_active_push_uid_v1': selfUid,
      });

      final shown = <String>[];
      PushNotificationService.instance.showNotificationForTesting = ({
        required int id,
        required String title,
        required String body,
        required NotificationDetails details,
        required String payload,
      }) async {
        shown.add(title);
      };

      await PushNotificationService.instance.handleBackgroundRemoteMessage(
        const RemoteMessage(
          messageId: 'self-msg-1',
          data: <String, dynamic>{
            'type': 'community_chat',
            'community_id': 'comm-1',
            'room_name': 'Pendaki Nusantara',
            'message_id': 'msg-self-1',
            'sender_id': selfUid,
            'sender_name': 'Saya',
            'message_text': 'Pesan saya sendiri',
          },
        ),
      );
      await PushNotificationService.instance.handleForegroundRemoteMessageForTesting(
        const RemoteMessage(
          messageId: 'self-msg-2',
          data: <String, dynamic>{
            'type': 'community_mention',
            'community_id': 'comm-1',
            'room_name': 'Pendaki Nusantara',
            'message_id': 'msg-self-2',
            'sender_id': selfUid,
            'sender_name': 'Saya',
            'message_text': '@orang halo',
          },
        ),
      );

      expect(shown, isEmpty);
    });

    test('Perangkat anonim mendaftarkan device_id, token FCM, dan koordinat SOS tanpa login', () async {
      final payloads = <Map<String, dynamic>>[];
      PushNotificationService.instance.tokenProviderOverrideForTesting =
          () async => 'fcm-anon-token-xyz';
      PushNotificationService.instance.anonymousRegisterOverrideForTesting =
          (payload) async => payloads.add(payload);

      await PushNotificationService.instance.registerAnonymousDeviceIfPermitted(
        lat: -6.789,
        lon: 106.983,
      );

      expect(payloads, hasLength(1));
      expect(payloads.first['device_id'], isA<String>());
      expect((payloads.first['device_id'] as String).isNotEmpty, isTrue);
      expect(payloads.first['fcm_token'], 'fcm-anon-token-xyz');
      expect(payloads.first['lat'], -6.789);
      expect(payloads.first['lon'], 106.983);
    });
  });
}
