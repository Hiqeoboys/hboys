import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/social/data/community_service.dart';
import 'package:nama_app/infrastructure/notifications/fcm_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FcmNotificationService.instance.activeRoomKey = null;
  });

  test('resolveCommunitySenderName mengikuti urutan displayName -> username -> email -> Pendaki',
      () {
    expect(
      resolveCommunitySenderName(
        displayName: '  Rani Puspita ',
        username: 'rani',
        email: 'rani@mail.com',
      ),
      'Rani Puspita',
    );
    expect(
      resolveCommunitySenderName(
        displayName: '   ',
        username: '@rani_hike',
        email: 'rani@mail.com',
      ),
      'rani_hike',
    );
    expect(
      resolveCommunitySenderName(
        displayName: null,
        username: '',
        email: 'pendaki.jawa@example.com',
      ),
      'pendaki.jawa',
    );
    expect(
      resolveCommunitySenderName(
        displayName: '',
        username: null,
        email: '',
      ),
      'Pendaki',
    );
  });

  test('InAppPushNotification memetakan rute tiap jenis & menekan banner di ruang komunitas yang sedang dibuka',
      () {
    final fcm = FcmNotificationService.instance;
    final comm = InAppPushNotification.fromRemoteData(
      title: 'Pendaki Nusantara',
      body: 'Pesan baru',
      data: <String, dynamic>{
        'kind': 'community_message',
        'community_id': 'c-1',
      },
    );
    expect(comm.route, '/grup');
    expect(fcm.shouldShowForegroundBanner(comm), isTrue);

    fcm.activeRoomKey = 'community:c-1';
    expect(fcm.shouldShowForegroundBanner(comm), isFalse);

    final sos = InAppPushNotification.fromRemoteData(
      data: <String, dynamic>{'kind': 'sos_alert'},
    );
    // Sinyal SOS darurat tidak pernah ditekan.
    expect(sos.isUrgent, isTrue);
    expect(fcm.shouldShowForegroundBanner(sos), isTrue);

    final friend = InAppPushNotification.fromRemoteData(
      data: <String, dynamic>{'kind': 'friend_request'},
    );
    expect(friend.route, '/teman');
  });
}
