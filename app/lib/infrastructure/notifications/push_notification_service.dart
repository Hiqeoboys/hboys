import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/notifications/data/user_notifications_service.dart';
import '../../features/safety/domain/sos_radius_guard.dart';
import '../../features/social/data/chat_mute_service.dart';
import '../../features/social/data/social_unread_store.dart';
import '../storage/media_url_normalizer.dart';
import '../api/hiqeo_backend_services.dart';
import 'device_notification_group_store.dart';
import 'notification_avatar_helper.dart';

/// Warna aksen notifikasi Android merek Hiqeo (`#242B40`) & peringatan SOS.
const Color kHiqeoNotificationAccentColor = Color(0xFF242B40);
const Color kHiqeoSosNotificationColor = Color(0xFFB3412F);

/// 4 saluran notifikasi Android terpisah & rapi.
const String kHiqeoCommunityMessagesChannelId = 'hiqeo_community_messages';
const String kHiqeoMentionsChannelId = 'hiqeo_mentions';
const String kHiqeoSocialPrepChannelId = 'hiqeo_social_prep';
const String kHiqeoSosChannelId = 'hiqeo_sos_urgent';

/// Alias kompatibilitas dengan pemanggil lama.
const String kHiqeoMessagesChannelId = kHiqeoCommunityMessagesChannelId;

/// Handler latar belakang top-level wajib untuk Firebase Cloud Messaging.
/// Dijalankan di background isolate saat aplikasi berada di background / mati.
@pragma('vm:entry-point')
Future<void> hiqeoFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
  } catch (_) {}
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('FCM background Firebase.initializeApp skipped: $e');
    }
  }
  await PushNotificationService.instance.handleBackgroundRemoteMessage(message);
}

/// Niat navigasi langsung ke ruang komunitas saat notifikasi diketuk.
enum SocialNavigationTargetKind {
  communityRoom,
}

@immutable
class SocialNavigationIntent {
  const SocialNavigationIntent({
    required this.kind,
    required this.targetId,
    required this.nonce,
    this.messageId,
  });

  final SocialNavigationTargetKind kind;
  final String targetId;
  final int nonce;
  final String? messageId;
}

/// Muatan notifikasi push FCM yang telah dinormalisasi untuk notifikasi OS
/// perangkat, pengelompokan antrean pesan, dan navigasi otomatis saat diketuk.
@immutable
class InAppPushNotification {
  const InAppPushNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.route,
    this.targetId,
    this.communityId,
    this.inviteId,
    this.sosId,
    this.messageId,
    this.roomName,
    this.roomAvatarUrl,
    this.senderId,
    this.senderName,
    this.senderAvatarUrl,
    this.messageText,
    this.sentAtUtc,
    this.rawData = const <String, String>{},
  });

  final String id;

  /// Tipe kanonik: `community_chat`, `community_mention`,
  /// `community_message_deleted`, `friend_request`, `sos`, `sos_nearby`,
  /// `emergency_contact_request`, atau `general`.
  final String type;

  /// Alias kompatibilitas dengan kode lama yang membaca `kind`.
  String get kind => type;

  final String title;
  final String body;
  final String route;
  final String? targetId;
  final String? communityId;
  final String? inviteId;
  final String? sosId;
  final String? messageId;
  final String? roomName;
  final String? roomAvatarUrl;
  final String? senderId;
  final String? senderName;
  final String? senderAvatarUrl;
  final String? messageText;
  final DateTime? sentAtUtc;
  final Map<String, String> rawData;

  bool get isUrgent =>
      type == 'sos' || type == 'sos_alert' || type == 'sos_nearby';

  bool get isRoomChatNotification =>
      (type == 'community_chat' || type == 'community_mention') &&
      roomType != null &&
      roomId != null &&
      roomId!.isNotEmpty;

  String? get roomType {
    if (type == 'community_chat' ||
        type == 'community_mention' ||
        type == 'community_message_deleted') {
      return 'community';
    }
    if (communityId != null && communityId!.isNotEmpty) return 'community';
    return null;
  }

  String? get roomId {
    if (roomType == 'community') return communityId ?? targetId;
    return null;
  }

  String? get roomKey {
    final rt = roomType;
    final rid = roomId;
    if (rt != null && rid != null && rid.isNotEmpty) return '$rt:$rid';
    return null;
  }

  String toPayloadJson() => jsonEncode(<String, dynamic>{
        'id': id,
        'title': title,
        'body': body,
        'data': rawData,
      });

  static InAppPushNotification? fromPayloadJson(String? payload) {
    if (payload == null || payload.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return null;
      final data = decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : <String, dynamic>{};
      return fromRemoteData(
        id: decoded['id']?.toString(),
        title: decoded['title']?.toString(),
        body: decoded['body']?.toString(),
        data: data,
      );
    } catch (_) {
      return null;
    }
  }

  static InAppPushNotification fromRemoteData({
    String? id,
    String? title,
    String? body,
    required Map<String, dynamic> data,
  }) {
    final normalized = <String, String>{
      for (final e in data.entries)
        if (e.value != null) e.key: e.value.toString(),
    };

    // Normalisasi `data.type` baru maupun `data.kind` lama.
    final rawType = _nonEmpty(normalized['type']) ??
        _nonEmpty(normalized['kind']) ??
        'general';
    final canonicalType = switch (rawType) {
      'community_chat' || 'community_message' => 'community_chat',
      'community_mention' => 'community_mention',
      'community_message_deleted' => 'community_message_deleted',
      'friend_request' => 'friend_request',
      'sos' || 'sos_alert' => 'sos',
      'sos_nearby' => 'sos_nearby',
      'emergency_contact_request' => 'emergency_contact_request',
      _ => rawType,
    };

    final rawTarget =
        _nonEmpty(normalized['target_id']) ?? _nonEmpty(normalized['targetId']);
    final communityId = _nonEmpty(normalized['community_id']) ??
        _nonEmpty(normalized['communityId']) ??
        _nonEmpty(normalized['room_id']) ??
        _nonEmpty(normalized['roomId']) ??
        ((canonicalType == 'community_chat' ||
                canonicalType == 'community_mention' ||
                canonicalType == 'community_message_deleted')
            ? rawTarget
            : null);
    final inviteId =
        _nonEmpty(normalized['invite_id']) ?? _nonEmpty(normalized['inviteId']);
    final sosId = _nonEmpty(normalized['sos_id']) ??
        _nonEmpty(normalized['sosId']) ??
        ((canonicalType == 'sos' || canonicalType == 'sos_nearby')
            ? rawTarget
            : null);
    final messageId = _nonEmpty(normalized['message_id']) ??
        _nonEmpty(normalized['messageId']);
    final roomName =
        _nonEmpty(normalized['room_name']) ?? _nonEmpty(normalized['roomName']);
    final roomAvatarUrl = MediaUrlNormalizer.normalize(
      _nonEmpty(normalized['room_avatar_url']) ??
          _nonEmpty(normalized['roomAvatarUrl']),
    );
    final senderId =
        _nonEmpty(normalized['sender_id']) ?? _nonEmpty(normalized['senderId']);
    final senderName = _nonEmpty(normalized['sender_name']) ??
        _nonEmpty(normalized['senderName']);
    final senderAvatarUrl = MediaUrlNormalizer.normalize(
      _nonEmpty(normalized['sender_avatar_url']) ??
          _nonEmpty(normalized['senderAvatarUrl']),
    );
    final targetId = rawTarget ?? communityId ?? sosId;

    final defaultRoute = switch (canonicalType) {
      'community_chat' ||
      'community_mention' ||
      'community_message_deleted' =>
        '/grup',
      'friend_request' => '/teman',
      'sos' => '/sos',
      'sos_nearby' => '',
      'emergency_contact_request' => '/profil',
      _ => '/beranda',
    };
    final route = _nonEmpty(normalized['route']) ?? defaultRoute;

    final resolvedTitle = _nonEmpty(title) ??
        _nonEmpty(normalized['title']) ??
        roomName ??
        switch (canonicalType) {
          'community_chat' => 'Komunitas Hiqeo',
          'community_mention' => 'Kamu Disebut di Komunitas',
          'friend_request' => 'Permintaan Pertemanan',
          'sos' => 'DARURAT SOS HIQEO',
          'sos_nearby' => 'DARURAT SOS TERDEKAT',
          'emergency_contact_request' => 'Permintaan Kontak Darurat',
          _ => 'Hiqeo',
        };
    final resolvedBody = _nonEmpty(body) ??
        _nonEmpty(normalized['body']) ??
        'Ketuk untuk membuka.';

    var resolvedMessageText = _nonEmpty(normalized['message_text']) ??
        _nonEmpty(normalized['messageText']);
    if (resolvedMessageText == null) {
      if (senderName != null && resolvedBody.startsWith('$senderName: ')) {
        resolvedMessageText =
            resolvedBody.substring(senderName.length + 2).trim();
      } else {
        resolvedMessageText = resolvedBody;
      }
    }
    final sentAtRaw =
        _nonEmpty(normalized['sent_at']) ?? _nonEmpty(normalized['sentAt']);
    final sentAtUtc = sentAtRaw != null
        ? DateTime.tryParse(sentAtRaw)?.toUtc()
        : null;

    return InAppPushNotification(
      id: id ??
          messageId ??
          'fcm_${DateTime.now().microsecondsSinceEpoch}',
      type: canonicalType,
      title: resolvedTitle,
      body: resolvedBody,
      route: route,
      targetId: targetId,
      communityId: communityId,
      inviteId: inviteId,
      sosId: sosId,
      messageId: messageId,
      roomName: roomName ?? resolvedTitle,
      roomAvatarUrl: roomAvatarUrl,
      senderId: senderId,
      senderName: senderName,
      senderAvatarUrl: senderAvatarUrl,
      messageText: resolvedMessageText,
      sentAtUtc: sentAtUtc,
      rawData: normalized,
    );
  }

  static String? _nonEmpty(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

class _NotificationChannelSpec {
  const _NotificationChannelSpec({
    required this.id,
    required this.name,
    required this.description,
    this.importance = Importance.high,
  });

  final String id;
  final String name;
  final String description;
  final Importance importance;
}

/// Mengelola Firebase Cloud Messaging (FCM), `flutter_local_notifications`
/// (4 channel Android rapi, ikon monokrom `ic_stat_hiqeo`, aksen `#242B40`,
/// `MessagingStyleInformation` berkelompok per ruang dengan penghitung persisten),
/// serta deep-link router saat notifikasi perangkat diketuk.
class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  static const String _smallIconDrawable = 'ic_stat_hiqeo';
  static const Person _selfPerson = Person(name: 'Kamu', key: 'hiqeo_self');

  static const List<_NotificationChannelSpec> _channelSpecs =
      <_NotificationChannelSpec>[
    _NotificationChannelSpec(
      id: kHiqeoCommunityMessagesChannelId,
      name: 'Pesan Komunitas',
      description: 'Notifikasi obrolan komunitas pendaki.',
    ),
    _NotificationChannelSpec(
      id: kHiqeoMentionsChannelId,
      name: 'Sebutan @username',
      description: 'Pemberitahuan saat kamu disebut langsung di komunitas.',
    ),
    _NotificationChannelSpec(
      id: kHiqeoSocialPrepChannelId,
      name: 'Sosial & Persiapan',
      description: 'Permintaan teman dan kontak darurat.',
    ),
    _NotificationChannelSpec(
      id: kHiqeoSosChannelId,
      name: 'Darurat SOS Hiqeo',
      description:
          'Peringatan darurat SOS prioritas maksimum dari pendaki terdekat atau kontak darurat.',
      importance: Importance.max,
    ),
  ];

  static String resolveChannelId(InAppPushNotification notif) =>
      switch (notif.type) {
        'sos' || 'sos_alert' || 'sos_nearby' => kHiqeoSosChannelId,
        'community_chat' => kHiqeoCommunityMessagesChannelId,
        'community_mention' => kHiqeoMentionsChannelId,
        _ => kHiqeoSocialPrepChannelId,
      };

  static _NotificationChannelSpec _specForChannel(String channelId) {
    for (final spec in _channelSpecs) {
      if (spec.id == channelId) return spec;
    }
    return _channelSpecs.first;
  }

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final StreamController<InAppPushNotification> _foregroundCtrl =
      StreamController<InAppPushNotification>.broadcast();
  final StreamController<InAppPushNotification> _tapCtrl =
      StreamController<InAppPushNotification>.broadcast();

  /// Hook opsional untuk uji unit verifikasi jarak GPS perangkat pada SOS radius 5 km.
  @visibleForTesting
  Future<({double lat, double lon})?> Function()? deviceLocationOverrideForTesting;

  /// Hook opsional untuk uji unit tanpa kanal platform Android.
  @visibleForTesting
  Future<void> Function({
    required int id,
    required String title,
    required String body,
    required NotificationDetails details,
    required String payload,
  })? showNotificationForTesting;

  /// Hook opsional untuk uji unit penghapusan notifikasi saat masuk ruang chat.
  @visibleForTesting
  Future<void> Function(int id)? cancelNotificationForTesting;

  /// Hook opsional untuk uji unit registrasi perangkat SOS anonim tanpa jaringan.
  @visibleForTesting
  Future<void> Function(Map<String, dynamic> payload)?
      anonymousRegisterOverrideForTesting;

  /// Hook opsional untuk menyediakan token FCM di unit test tanpa Firebase SDK.
  @visibleForTesting
  Future<String?> Function()? tokenProviderOverrideForTesting;

  @visibleForTesting
  bool? isIosOverrideForTesting;

  bool get _isIos => isIosOverrideForTesting ?? (!kIsWeb && Platform.isIOS);
  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  /// Sinyal navigasi mendalam ke ruang komunitas saat notifikasi diketuk.
  final ValueNotifier<SocialNavigationIntent?> pendingSocialIntent =
      ValueNotifier<SocialNavigationIntent?>(null);

  Stream<InAppPushNotification> get onForegroundMessage =>
      _foregroundCtrl.stream;
  Stream<InAppPushNotification> get onNotificationTap => _tapCtrl.stream;

  static const String _lastRegisteredTokenPrefKey = 'hiqeo_last_fcm_reg_v1';
  static const String _subscribedTopicsPrefKey = 'hiqeo_fcm_topics_v1';
  static const String _activePushUidPrefKey = 'hiqeo_active_push_uid_v1';
  static const String _anonDeviceIdPrefKey = 'hiqeo_anon_device_id_v1';

  bool _firebaseInitialized = false;
  bool _messagingWired = false;
  bool _localNotifReady = false;
  String? _currentToken;
  String? _persistedTokenUserId;
  String? _persistedTokenValue;
  final Set<String> _subscribedCommunityTopics = <String>{};
  bool _topicsLoadedFromPrefs = false;
  InAppPushNotification? _pendingInitialTap;
  int _intentNonce = 0;

  static String communityTopicName(String communityId) =>
      'community_${communityId.trim()}';

  /// Ruang komunitas yang sedang dibuka user saat ini (`'community'`)
  /// untuk mencegah notifikasi muncul di ruang yang sama.
  String? activeRoomType;
  String? activeRoomId;

  bool get isFirebaseReady => _firebaseInitialized;

  void setActiveRoom({required String type, required String id}) {
    activeRoomType = type;
    activeRoomId = id;
    unawaited(clearRoomNotifications(type: type, id: id));
  }

  void clearActiveRoom({required String type, required String id}) {
    if (activeRoomType == type && activeRoomId == id) {
      activeRoomType = null;
      activeRoomId = null;
    }
  }

  /// Menghapus notifikasi perangkat OS untuk ruang `(type, id)` sekaligus
  /// mereset penghitung pesan belum dibaca ke 0 saat ruang obrolan dibuka.
  Future<void> clearRoomNotifications({
    required String type,
    required String id,
  }) async {
    final cleanType = type.trim();
    final cleanId = id.trim();
    if (cleanType.isEmpty || cleanId.isEmpty) return;
    await DeviceNotificationGroupStore.instance.clearRoom(
      roomType: cleanType,
      roomId: cleanId,
    );
    final nid = DeviceNotificationGroupStore.notificationIdForRoom(
      cleanType,
      cleanId,
    );
    if (cancelNotificationForTesting != null) {
      await cancelNotificationForTesting!(nid);
      return;
    }
    try {
      await _localNotifications.cancel(id: nid);
    } catch (_) {}
  }

  /// Properti kompatibilitas format `<type>:<id>` (mis. `community:uuid`).
  String? get activeRoomKey {
    final t = activeRoomType;
    final id = activeRoomId;
    if (t == null || id == null || t.isEmpty || id.isEmpty) return null;
    return '$t:$id';
  }

  set activeRoomKey(String? value) {
    if (value == null || value.trim().isEmpty) {
      activeRoomType = null;
      activeRoomId = null;
      return;
    }
    final idx = value.indexOf(':');
    if (idx <= 0 || idx >= value.length - 1) {
      activeRoomType = null;
      activeRoomId = value.trim();
      return;
    }
    activeRoomType = value.substring(0, idx).trim();
    activeRoomId = value.substring(idx + 1).trim();
  }

  InAppPushNotification? takePendingInitialTap() {
    final pending = _pendingInitialTap;
    _pendingInitialTap = null;
    return pending;
  }

  void queueSocialIntent(
    SocialNavigationTargetKind kind,
    String targetId, {
    String? messageId,
  }) {
    if (targetId.trim().isEmpty) return;
    pendingSocialIntent.value = SocialNavigationIntent(
      kind: kind,
      targetId: targetId.trim(),
      nonce: ++_intentNonce,
      messageId: messageId?.trim().isNotEmpty == true ? messageId!.trim() : null,
    );
  }

  SocialNavigationIntent? consumeSocialIntent() {
    final current = pendingSocialIntent.value;
    if (current != null) {
      pendingSocialIntent.value = null;
    }
    return current;
  }

  /// Menginisialisasi Firebase dan mendaftarkan background message handler
  /// top-level secara lokal (tanpa panggilan jaringan server).
  Future<void> initializeFirebase() async {
    if (_firebaseInitialized) return;
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _firebaseInitialized = true;
      FirebaseMessaging.onBackgroundMessage(
        hiqeoFirebaseMessagingBackgroundHandler,
      );
    } catch (e) {
      // Aman bila konfigurasi Firebase belum terpasang pada lingkungan uji/dev.
      if (kDebugMode) {
        debugPrint('FCM Firebase.initializeApp skipped: $e');
      }
    }
  }

  /// Menyiapkan channel notifikasi lokal secara offline-safe saat startup.
  Future<void> initializeLocalNotifications() => _initLocalNotifications();

  /// Menginisialisasi channel notifikasi lokal, listener FCM foreground/tap,
  /// serta memeriksa pesan awal saat aplikasi dibuka dari kondisi mati.
  Future<void> initialize() async {
    await initializeFirebase();
    if (!_firebaseInitialized || _messagingWired) return;
    _messagingWired = true;

    await _initLocalNotifications();

    try {
      final messaging = FirebaseMessaging.instance;
      // Nonaktifkan alert/badge/sound bawaan iOS di foreground agar Flutter
      // selalu memeriksa status mute ruang & ruang aktif terlebih dahulu.
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );

      FirebaseMessaging.onMessage.listen(
        (msg) => unawaited(_handleForegroundRemoteMessage(msg)),
      );
      FirebaseMessaging.onMessageOpenedApp.listen(_handleTapRemoteMessage);
      messaging.onTokenRefresh.listen((token) {
        _currentToken = token;
        if (HiqeoBackendServices.isSignedIn) {
          unawaited(_persistToken(token));
        } else {
          unawaited(registerAnonymousDeviceIfPermitted(requestPermissions: false));
        }
      });
      unawaited(_unsubscribeLegacyCommunityTopics());

      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        final notif = _toNotification(initial);
        _pendingInitialTap = notif;
        if (!_tapCtrl.isClosed) _tapCtrl.add(notif);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FCM listener setup failed: $e');
      }
    }
  }

  Future<void> _initLocalNotifications() async {
    if (_localNotifReady) return;
    try {
      const androidInit = AndroidInitializationSettings(_smallIconDrawable);
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _localNotifications.initialize(
        settings: const InitializationSettings(
          android: androidInit,
          iOS: darwinInit,
        ),
        onDidReceiveNotificationResponse: (response) {
          final notif =
              InAppPushNotification.fromPayloadJson(response.payload);
          if (notif != null && !_tapCtrl.isClosed) {
            _tapCtrl.add(notif);
          }
        },
      );

      final androidPlugin =
          _localNotifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        for (final spec in _channelSpecs) {
          await androidPlugin.createNotificationChannel(
            AndroidNotificationChannel(
              spec.id,
              spec.name,
              description: spec.description,
              importance: spec.importance,
              playSound: true,
              enableVibration: true,
            ),
          );
        }
      }

      final launchDetails =
          await _localNotifications.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final notif = InAppPushNotification.fromPayloadJson(
          launchDetails?.notificationResponse?.payload,
        );
        if (notif != null) {
          _pendingInitialTap ??= notif;
        }
      }
      _localNotifReady = true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Local notifications init skipped: $e');
      }
    }
  }

  /// Memastikan token FCM telah terdaftar dan tersimpan di server untuk sesi
  /// aktif saat ini tanpa memunculkan dialog izin ulang secara agresif.
  Future<void> ensureTokenRegistered() async {
    final userId = HiqeoBackendServices.currentUserIdOrNull;
    if (userId == null) return;
    if (_persistedTokenUserId == userId &&
        _persistedTokenValue != null &&
        _persistedTokenValue!.isNotEmpty) {
      return;
    }
    await registerForCurrentUser(requestPermissions: false);
  }

  Future<String> getOrCreateAnonymousDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_anonDeviceIdPrefKey)?.trim();
    if (existing != null && existing.isNotEmpty) return existing;

    final rng = _secureRandom();
    String hex(int count) {
      final sb = StringBuffer();
      for (var i = 0; i < count; i++) {
        sb.write(rng.nextInt(16).toRadixString(16));
      }
      return sb.toString();
    }

    final generated =
        '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
    await prefs.setString(_anonDeviceIdPrefKey, generated);
    return generated;
  }

  static math.Random _secureRandom() {
    try {
      return math.Random.secure();
    } catch (_) {
      return math.Random();
    }
  }

  Future<void> _waitForApnsTokenIfIos(FirebaseMessaging messaging) async {
    if (!_isIos) return;
    for (var i = 0; i < 5; i++) {
      try {
        final apns = await messaging.getAPNSToken();
        if (apns != null && apns.isNotEmpty) return;
      } catch (_) {}
      if (i < 4) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
  }

  /// Mendaftarkan token FCM + koordinat perangkat ke backend agar pengguna
  /// anonim (belum login) tetap menerima peringatan SOS terdekat radius 5 km.
  Future<void> registerAnonymousDeviceIfPermitted({
    double? lat,
    double? lon,
    bool requestPermissions = false,
  }) async {
    if (HiqeoBackendServices.isSignedIn) return;
    if (!HiqeoBackendServices.isAvailable &&
        anonymousRegisterOverrideForTesting == null) {
      return;
    }

    String? token;
    final tokenOverride = tokenProviderOverrideForTesting;
    if (tokenOverride != null) {
      token = (await tokenOverride())?.trim();
    } else {
      await initialize();
      if (!_firebaseInitialized) return;
      try {
        final messaging = FirebaseMessaging.instance;
        if (requestPermissions) {
          final settings = await messaging.requestPermission(
            alert: true,
            badge: true,
            sound: true,
          );
          if (settings.authorizationStatus == AuthorizationStatus.denied) {
            return;
          }
          if (!kIsWeb && Platform.isAndroid) {
            final androidPlugin = _localNotifications
                .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin>();
            await androidPlugin?.requestNotificationsPermission();
          }
        } else {
          final settings = await messaging.getNotificationSettings();
          if (settings.authorizationStatus == AuthorizationStatus.denied) {
            return;
          }
        }
        await _waitForApnsTokenIfIos(messaging);
        token = ((await messaging.getToken()) ?? _currentToken)?.trim();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[FCM] anon getToken failed: $e');
        }
        return;
      }
    }

    if (token == null || token.isEmpty) return;
    _currentToken = token;

    final deviceId = await getOrCreateAnonymousDeviceId();
    final hasValidCoords =
        lat != null && lon != null && isValidGeoCoord(lat, lon);
    final coords = hasValidCoords
        ? (lat: lat, lon: lon)
        : await _resolveDeviceCoords();

    final platform = _isIos ? 'ios' : 'android';
    final payload = <String, dynamic>{
      'device_id': deviceId,
      'fcm_token': token,
      'platform': platform,
      if (coords != null && isValidGeoCoord(coords.lat, coords.lon)) ...<String, dynamic>{
        'lat': coords.lat,
        'lon': coords.lon,
      },
    };

    try {
      if (anonymousRegisterOverrideForTesting != null) {
        await anonymousRegisterOverrideForTesting!(payload);
        return;
      }
      await HiqeoBackendServices.apiClient.postJson(
        '/v1/presence/anonymous-device',
        body: payload,
        auth: false,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FCM] registerAnonymousDeviceIfPermitted failed: $e');
      }
    }
  }

  /// Dipanggil setelah pengguna berhasil login: meminta izin notifikasi,
  /// mengambil token FCM, dan menyimpannya ke backend Hiqeo.
  Future<void> registerForCurrentUser({bool requestPermissions = true}) async {
    await initialize();
    unawaited(_unsubscribeLegacyCommunityTopics());
    if (!HiqeoBackendServices.isSignedIn) {
      await registerAnonymousDeviceIfPermitted(
        requestPermissions: requestPermissions,
      );
      return;
    }
    final activeUid = HiqeoBackendServices.currentUserIdOrNull?.trim();
    if (activeUid != null && activeUid.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_activePushUidPrefKey, activeUid);
      } catch (_) {}
    }
    if (!_firebaseInitialized && tokenProviderOverrideForTesting == null) return;
    try {
      String? token;
      if (tokenProviderOverrideForTesting != null) {
        token = await tokenProviderOverrideForTesting!();
      } else {
        final messaging = FirebaseMessaging.instance;
        if (requestPermissions) {
          final settings = await messaging.requestPermission(
            alert: true,
            badge: true,
            sound: true,
          );
          if (kDebugMode) {
            debugPrint(
              '[FCM] permission status: ${settings.authorizationStatus}',
            );
          }
          if (!kIsWeb && Platform.isAndroid) {
            final androidPlugin = _localNotifications
                .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin>();
            await androidPlugin?.requestNotificationsPermission();
          }
        }
        await _waitForApnsTokenIfIos(messaging);
        token = (await messaging.getToken()) ?? _currentToken;
      }
      if (token == null || token.isEmpty) {
        debugPrint('[FCM] getToken returned empty; belum bisa simpan token');
        return;
      }
      _currentToken = token;
      await _persistToken(token);
    } catch (e, st) {
      debugPrint('[FCM] registerForCurrentUser failed: $e\n$st');
    }
  }

  /// Alias kompatibilitas dengan pemanggil lama.
  Future<void> syncTokenForCurrentUser() => registerForCurrentUser();

  /// Menghapus / mengosongkan `profiles.fcm_token` menjadi `null` dan menghapus
  /// token perangkat di `user_fcm_tokens` saat pengguna logout / hapus akun.
  Future<void> clearTokenForCurrentUser() async {
    unawaited(DeviceNotificationGroupStore.instance.clearAll());
    final token = _currentToken;
    _currentToken = null;
    _persistedTokenUserId = null;
    _persistedTokenValue = null;
    unawaited(_clearCommunityTopicsOnSignOut());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_lastRegisteredTokenPrefKey);
      await prefs.remove(_activePushUidPrefKey);
    } catch (_) {}
    final userId = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || userId == null) return;
    if (token != null && token.isNotEmpty) {
      try {
        await HiqeoBackendServices.apiClient.deleteJson(
          '/v1/notifications/fcm-token',
          body: <String, dynamic>{'token': token},
        );
      } catch (e) {
        debugPrint('[FCM] delete fcm-token failed: $e');
      }
    }
  }

  /// Alias kompatibilitas dengan pemanggil lama.
  Future<void> removeCurrentToken() => clearTokenForCurrentUser();

  Future<void> _persistToken(String token) async {
    final userId = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || userId == null) return;
    final registrationKey = '$userId:$token';
    String? anonDeviceId;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activePushUidPrefKey, userId);
      anonDeviceId = prefs.getString(_anonDeviceIdPrefKey)?.trim();
      if (_persistedTokenUserId == userId &&
          _persistedTokenValue == token &&
          prefs.getString(_lastRegisteredTokenPrefKey) == registrationKey) {
        return;
      }
      if (prefs.getString(_lastRegisteredTokenPrefKey) == registrationKey) {
        _persistedTokenUserId = userId;
        _persistedTokenValue = token;
        return;
      }
    } catch (_) {}

    final platform = _isIos ? 'ios' : 'android';
    try {
      await HiqeoBackendServices.apiClient.postJson(
        '/v1/notifications/fcm-token',
        body: <String, dynamic>{
          'token': token,
          'platform': platform,
          if (anonDeviceId != null && anonDeviceId.isNotEmpty)
            'device_id': anonDeviceId,
        },
      );
      _persistedTokenUserId = userId;
      _persistedTokenValue = token;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_lastRegisteredTokenPrefKey, registrationKey);
      } catch (_) {}
    } catch (e) {
      debugPrint('[FCM] persist fcm-token failed: $e');
    }
  }

  Future<void> _ensureTopicsLoaded() async {
    if (_topicsLoadedFromPrefs) return;
    _topicsLoadedFromPrefs = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_subscribedTopicsPrefKey);
      if (saved != null) {
        _subscribedCommunityTopics.addAll(saved);
      }
    } catch (_) {}
  }

  Future<void> _saveSubscribedTopics() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _subscribedTopicsPrefKey,
        _subscribedCommunityTopics.toList(growable: false),
      );
    } catch (_) {}
  }

  /// Pengiriman pesan komunitas kini selalu tertarget per-anggota di server,
  /// sehingga langganan topic FCM lama dibersihkan agar tidak membocorkan mute/self notif.
  Future<void> _unsubscribeLegacyCommunityTopics() async {
    await _ensureTopicsLoaded();
    if (_subscribedCommunityTopics.isEmpty) return;
    await _clearCommunityTopicsOnSignOut();
  }

  Future<void> subscribeCommunityTopic(String communityId) async {
    // Sengaja no-op karena dispatch komunitas kini memakai token FCM tertarget per anggota.
  }

  Future<void> unsubscribeCommunityTopic(String communityId) async {
    final clean = communityId.trim();
    if (clean.isEmpty) return;
    await _ensureTopicsLoaded();
    final topic = communityTopicName(clean);
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS) && _firebaseInitialized) {
      try {
        await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
      } catch (_) {}
    }
    if (_subscribedCommunityTopics.remove(topic)) {
      unawaited(_saveSubscribedTopics());
    }
  }

  Future<void> syncCommunityTopicSubscription({
    required String communityId,
    required bool isJoined,
    required bool isMuted,
  }) =>
      unsubscribeCommunityTopic(communityId);

  Future<void> _clearCommunityTopicsOnSignOut() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      _subscribedCommunityTopics.clear();
      return;
    }
    await _ensureTopicsLoaded();
    final topics = _subscribedCommunityTopics.toList(growable: false);
    _subscribedCommunityTopics.clear();
    if (_firebaseInitialized) {
      for (final topic in topics) {
        try {
          await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
        } catch (_) {}
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_subscribedTopicsPrefKey);
    } catch (_) {}
  }

  /// Memeriksa apakah notifikasi dikirim oleh akun pengguna saat ini, termasuk
  /// saat berjalan di background isolate FCM dengan membaca UID tersimpan dari SharedPreferences.
  Future<bool> _isSelfAuthoredRemoteMessageAsync(
    InAppPushNotification notif, {
    bool forceReloadPrefs = false,
  }) async {
    final senderId = notif.senderId?.trim();
    if (senderId == null || senderId.isEmpty) return false;

    var currentUid = HiqeoBackendServices.currentUserIdOrNull?.trim();
    if (currentUid == null || currentUid.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (forceReloadPrefs) {
          try {
            await prefs.reload();
          } catch (_) {}
        }
        currentUid = prefs.getString(_activePushUidPrefKey)?.trim() ??
            prefs.getString('hiqeo_chat_mutes_active_uid_v2')?.trim();
        if (currentUid == null || currentUid.isEmpty) {
          final reg = prefs.getString(_lastRegisteredTokenPrefKey)?.trim();
          if (reg != null && reg.contains(':')) {
            currentUid = reg.split(':').first.trim();
          }
        }
      } catch (_) {}
    }
    return currentUid != null &&
        currentUid.isNotEmpty &&
        senderId == currentUid;
  }

  Future<({double lat, double lon})?> _resolveDeviceCoords() async {
    final override = deviceLocationOverrideForTesting;
    if (override != null) {
      return override();
    }
    try {
      final pos = await Geolocator.getLastKnownPosition();
      if (pos != null && isValidGeoCoord(pos.latitude, pos.longitude)) {
        return (lat: pos.latitude, lon: pos.longitude);
      }
    } catch (_) {}
    return null;
  }

  /// Menolak notifikasi `sos_nearby` yang berasal dari luar radius keras 5,0 km.
  /// Kontak darurat pribadi (`type == 'sos'`) tetap diteruskan tanpa batas jarak.
  Future<bool> shouldDeliverNearbySos(InAppPushNotification notif) async {
    if (notif.type != 'sos_nearby') return true;
    final raw = notif.rawData;
    final payloadDist =
        double.tryParse(raw['distance_m']?.trim() ?? '');
    final senderLat = double.tryParse(raw['lat']?.trim() ?? '');
    final senderLon = double.tryParse(raw['lon']?.trim() ?? '');
    final deviceCoords = await _resolveDeviceCoords();

    final result = evaluateSosNearbyRadius(
      payloadDistanceM: payloadDist,
      senderLat: senderLat,
      senderLon: senderLon,
      deviceLat: deviceCoords?.lat,
      deviceLon: deviceCoords?.lon,
      maxRadiusM: kSosNearbyMaxRadiusMeters,
    );
    return result.isAllowed;
  }

  String _dedupKeyFor(InAppPushNotification notif) {
    final mid = notif.messageId?.trim() ?? '';
    if (mid.isNotEmpty) return '${notif.type}:msg:$mid';
    final sid = notif.sosId?.trim() ?? '';
    if (sid.isNotEmpty && (notif.type == 'sos' || notif.type == 'sos_nearby')) {
      return '${notif.type}:sos:$sid';
    }
    return '';
  }

  Future<void> _handleForegroundRemoteMessage(RemoteMessage message) async {
    final notif = _toNotification(message);
    if (await _isSelfAuthoredRemoteMessageAsync(notif)) return;
    if (!await shouldDeliverNearbySos(notif)) return;
    if (notif.type == 'community_message_deleted') {
      await handleRemoteMessageDeleted(notif);
      unawaited(UserNotificationsService.instance.loadNotifications());
      return;
    }
    if (notif.type == 'community_chat' || notif.type == 'community_mention') {
      // Tetap perbarui daftar komunitas secara senyap tanpa pop-up/suara bila bisu.
      unawaited(SocialUnreadStore.instance.refresh());
    }
    if (notif.type == 'friend_request' ||
        notif.type == 'emergency_contact_request' ||
        notif.isUrgent) {
      unawaited(UserNotificationsService.instance.loadNotifications());
    }
    await ChatMuteService.instance.ensureLoaded();
    if (shouldShowForegroundBanner(notif)) {
      if (notif.type != 'community_mention' && !_foregroundCtrl.isClosed) {
        _foregroundCtrl.add(notif);
      }
      await showLocalNotification(notif);
    }
  }

  /// Dipanggil di background isolate FCM saat notifikasi tiba.
  Future<void> handleBackgroundRemoteMessage(RemoteMessage message) async {
    // APNs/FCM renders alert payloads natively; suppress duplicate local display except silent deletes.
    final isSilentDelete =
        (message.data['type'] ?? message.data['kind'])?.toString() ==
            'community_message_deleted';
    if ((_isAndroid || _isIos) &&
        message.notification != null &&
        !isSilentDelete) {
      return;
    }
    await ChatMuteService.instance.ensureLoaded(forceReload: true);
    final notif = _toNotification(message);
    if (await _isSelfAuthoredRemoteMessageAsync(notif, forceReloadPrefs: true)) {
      return;
    }
    if (!await shouldDeliverNearbySos(notif)) return;
    if (await isSuppressedByMuteAsync(notif, forceReloadPrefs: true)) {
      return;
    }
    await _initLocalNotifications();
    if (notif.type == 'community_message_deleted') {
      await handleRemoteMessageDeleted(notif);
      return;
    }
    await showLocalNotification(notif);
  }

  /// Menyelaraskan notifikasi perangkat aktif secara senyap saat pesan
  /// komunitas dihapus oleh pengirimnya (tidak memunculkan notifikasi baru bila
  /// tidak ada antrean aktif atau ruang sedang dibisukan).
  Future<bool> handleRemoteMessageDeleted(InAppPushNotification notif) async {
    if (await isSuppressedByMuteAsync(notif)) return false;
    final roomType = notif.roomType ?? 'community';
    final roomId = notif.roomId?.trim() ?? '';
    final messageId = notif.messageId?.trim() ?? '';
    if (roomId.isEmpty || messageId.isEmpty) return false;

    final rawReplacement = notif.rawData['replacement_text']?.trim();
    final updated = await DeviceNotificationGroupStore.instance.markMessageDeleted(
      roomType: roomType,
      roomId: roomId,
      messageId: messageId,
      replacementText: (rawReplacement != null && rawReplacement.isNotEmpty)
          ? rawReplacement
          : 'Pesan telah dihapus',
    );
    if (updated == null) return false;

    if (!_localNotifReady && showNotificationForTesting == null) {
      await _initLocalNotifications();
    }
    if (!_localNotifReady && showNotificationForTesting == null) return false;

    await _renderRoomChatNotification(
      state: updated,
      notif: notif,
      channelId: kHiqeoCommunityMessagesChannelId,
      silentUpdate: true,
    );
    return true;
  }

  void _handleTapRemoteMessage(RemoteMessage message) {
    final notif = _toNotification(message);
    if (!_tapCtrl.isClosed) _tapCtrl.add(notif);
  }

  String _formatRoomMessageText(InAppPushNotification notif) {
    final raw = (notif.messageText ?? notif.body).trim();
    return raw.isNotEmpty ? raw : notif.body;
  }

  Future<void> _renderRoomChatNotification({
    required RoomNotificationQueueState state,
    required InAppPushNotification notif,
    required String channelId,
    required bool silentUpdate,
  }) async {
    final channelSpec = _specForChannel(channelId);
    final darwinDetails = DarwinNotificationDetails(
      presentAlert: !silentUpdate,
      presentBanner: !silentUpdate,
      presentList: true,
      presentBadge: true,
      presentSound: !silentUpdate,
      threadIdentifier: '${state.roomType}:${state.roomId}',
      interruptionLevel: InterruptionLevel.active,
    );

    final senderIconBytesByKey = <String, Uint8List?>{};
    for (final m in state.recentMessages) {
      final pKey =
          m.senderId.trim().isNotEmpty ? m.senderId.trim() : m.senderName;
      if (senderIconBytesByKey.containsKey(pKey)) continue;
      senderIconBytesByKey[pKey] =
          await NotificationAvatarHelper.resolveCircularAvatarPng(
        cacheKey: m.senderId.trim().isNotEmpty ? m.senderId.trim() : pKey,
        avatarUrl: m.senderAvatarUrl,
        fallbackLabel: m.senderName,
      );
    }

    // `largeIcon` selalu memakai foto profil/monogram Komunitas,
    // bukan foto profil pengirim.
    final largeBytes = await NotificationAvatarHelper.resolveCircularAvatarPng(
      cacheKey: '${state.roomType}_${state.roomId}',
      avatarUrl: state.roomAvatarUrl,
      fallbackLabel: state.roomName,
      allowMonogramFallback: true,
    );

    final latest =
        state.recentMessages.isNotEmpty ? state.recentMessages.last : null;

    final messagingStyle = MessagingStyleInformation(
      _selfPerson,
      conversationTitle: state.formattedTitle,
      groupConversation: true,
      messages: state.recentMessages.map((m) {
        final pKey =
            m.senderId.trim().isNotEmpty ? m.senderId.trim() : m.senderName;
        final iconBytes = senderIconBytesByKey[pKey];
        return Message(
          m.text,
          m.timestampUtc.toLocal(),
          Person(
            name: m.senderName,
            key: pKey,
            icon: iconBytes != null ? ByteArrayAndroidIcon(iconBytes) : null,
          ),
        );
      }).toList(growable: false),
    );

    final androidDetails = AndroidNotificationDetails(
      channelSpec.id,
      channelSpec.name,
      channelDescription: channelSpec.description,
      icon: _smallIconDrawable,
      color: kHiqeoNotificationAccentColor,
      importance: channelSpec.importance,
      priority: Priority.high,
      largeIcon: largeBytes != null ? ByteArrayAndroidBitmap(largeBytes) : null,
      styleInformation: messagingStyle,
      subText: '${state.unreadCount} pesan baru',
      number: state.unreadCount,
      autoCancel: true,
      silent: silentUpdate,
      onlyAlertOnce: silentUpdate,
      playSound: !silentUpdate,
      enableVibration: !silentUpdate,
      category: AndroidNotificationCategory.message,
    );

    final nid = state.notificationId;
    final title = state.formattedTitle;
    final body = latest == null
        ? notif.body
        : '${latest.senderName}: ${latest.text}';
    final payload = notif.toPayloadJson();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );
    if (showNotificationForTesting != null) {
      await showNotificationForTesting!(
        id: nid,
        title: title,
        body: body,
        details: details,
        payload: payload,
      );
      return;
    }
    try {
      await _localNotifications.show(
        id: nid,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (_) {}
  }

  static int _deterministicNonRoomId(InAppPushNotification notif) {
    final key = (notif.messageId?.trim().isNotEmpty == true)
        ? notif.messageId!.trim()
        : (notif.sosId?.trim().isNotEmpty == true)
            ? '${notif.type}:${notif.sosId!.trim()}'
            : '${notif.type}:${notif.route}:${notif.targetId ?? ''}:${notif.title}:${notif.body}';
    var hash = 0x811c9dc5;
    for (var i = 0; i < key.length; i++) {
      hash ^= key.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    // Rentang khusus 50.000..99.999 agar konsisten di semua vendor Android dan tidak bentrok dengan serviceId 4101.
    return 50000 + (hash % 50000);
  }

  /// Menampilkan notifikasi sistem OS Android/iOS dengan ikon monokrom putih
  /// (`ic_stat_hiqeo`), aksen `#242B40`, `MessagingStyleInformation`
  /// berkelompok per ruang (`"Nama · N pesan baru"`), dan avatar melingkar.
  Future<void> showLocalNotification(InAppPushNotification notif) async {
    if (await _isSelfAuthoredRemoteMessageAsync(notif, forceReloadPrefs: true)) {
      return;
    }
    if (await isSuppressedByMuteAsync(notif)) return;
    if (notif.type == 'community_message_deleted') {
      await handleRemoteMessageDeleted(notif);
      return;
    }
    final dedupKey = _dedupKeyFor(notif);
    if (dedupKey.isNotEmpty &&
        await DeviceNotificationGroupStore.instance
            .hasSeenAndMarkGlobal(dedupKey)) {
      return;
    }
    if (!_localNotifReady && showNotificationForTesting == null) {
      await _initLocalNotifications();
    }
    if (!_localNotifReady && showNotificationForTesting == null) return;

    final channelId = resolveChannelId(notif);
    final channelSpec = _specForChannel(channelId);
    final isUrgent = notif.isUrgent;

    final darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentBadge: true,
      presentSound: true,
      threadIdentifier: isUrgent ? 'hiqeo_sos' : 'hiqeo_${notif.type}',
      interruptionLevel: isUrgent
          ? InterruptionLevel.timeSensitive
          : InterruptionLevel.active,
    );

    if (notif.isRoomChatNotification) {
      final roomType = notif.roomType!;
      final roomId = notif.roomId!;
      final incomingMsg = PendingRoomNotificationMessage(
        messageId: notif.messageId ?? notif.id,
        senderId: notif.senderId ?? '',
        senderName: notif.senderName ?? 'Pendaki',
        text: _formatRoomMessageText(notif),
        senderAvatarUrl: notif.senderAvatarUrl,
        timestampUtc: notif.sentAtUtc ?? DateTime.now().toUtc(),
      );
      final state = await DeviceNotificationGroupStore.instance.appendMessage(
        roomType: roomType,
        roomId: roomId,
        roomName: notif.roomName ?? notif.title,
        roomAvatarUrl: notif.roomAvatarUrl,
        message: incomingMsg,
      );
      await _renderRoomChatNotification(
        state: state,
        notif: notif,
        channelId: channelId,
        silentUpdate: false,
      );
      return;
    }

    Uint8List? avatarBytes;
    if ((notif.senderAvatarUrl != null && notif.senderAvatarUrl!.isNotEmpty) ||
        (notif.senderId != null && notif.senderId!.isNotEmpty)) {
      avatarBytes = await NotificationAvatarHelper.resolveCircularAvatarPng(
        cacheKey: notif.senderId ?? notif.id,
        avatarUrl: notif.senderAvatarUrl,
        fallbackLabel: notif.senderName ?? notif.title,
        allowMonogramFallback: false,
      );
    }

    final androidDetails = AndroidNotificationDetails(
      channelSpec.id,
      channelSpec.name,
      channelDescription: channelSpec.description,
      icon: _smallIconDrawable,
      color: isUrgent
          ? kHiqeoSosNotificationColor
          : kHiqeoNotificationAccentColor,
      importance: isUrgent ? Importance.max : channelSpec.importance,
      priority: isUrgent ? Priority.max : Priority.high,
      visibility: isUrgent ? NotificationVisibility.public : null,
      largeIcon:
          avatarBytes != null ? ByteArrayAndroidBitmap(avatarBytes) : null,
      styleInformation: BigTextStyleInformation(
        notif.body,
        contentTitle: notif.title,
      ),
      autoCancel: true,
      playSound: true,
      enableVibration: true,
      category: isUrgent
          ? AndroidNotificationCategory.alarm
          : AndroidNotificationCategory.social,
    );
    final nid = _deterministicNonRoomId(notif);
    final payload = notif.toPayloadJson();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );
    if (showNotificationForTesting != null) {
      await showNotificationForTesting!(
        id: nid,
        title: notif.title,
        body: notif.body,
        details: details,
        payload: payload,
      );
      return;
    }
    try {
      await _localNotifications.show(
        id: nid,
        title: notif.title,
        body: notif.body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (e, st) {
      debugPrint('[FCM] showLocalNotification failed: $e\n$st');
    }
  }

  /// Memeriksa status mute untuk notifikasi obrolan komunitas secara sinkron.
  /// Pengecualian keselamatan: sinyal darurat SOS (`isUrgent`) selalu lolos.
  bool isSuppressedByMute(InAppPushNotification notif) {
    if (notif.isUrgent) return false;
    final incomingType = notif.roomType;
    final incomingId = notif.roomId;
    if (incomingType == null || incomingId == null || incomingId.isEmpty) {
      return false;
    }
    if (notif.type == 'community_chat' ||
        notif.type == 'community_mention' ||
        notif.type == 'community_message_deleted') {
      return ChatMuteService.instance.isMuted(incomingType, incomingId);
    }
    return false;
  }

  /// Memastikan status mute terhidrasi dari SharedPreferences (penting di
  /// background isolate) lalu memeriksa apakah notifikasi wajib dibatalkan 100%.
  Future<bool> isSuppressedByMuteAsync(
    InAppPushNotification notif, {
    bool forceReloadPrefs = false,
  }) async {
    if (notif.isUrgent) return false;
    await ChatMuteService.instance.ensureLoaded(forceReload: forceReloadPrefs);
    return isSuppressedByMute(notif);
  }

  /// Anti-spam in-app & per-ruang mute (`chat_notification_mutes`):
  /// - Sinyal SOS (`isUrgent`) selalu ditampilkan menembus mute dan ruang aktif.
  /// - Ruang obrolan yang sedang dibuka user tidak memunculkan pop-up.
  /// - Semua pesan komunitas (termasuk mention) di ruang yang dibisukan
  ///   diblokir 100% dari banner/suara/getar/notifikasi OS.
  bool shouldShowForegroundBanner(InAppPushNotification notif) {
    if (notif.type == 'community_message_deleted') return false;
    if (notif.isUrgent) return true;
    final incomingType = notif.roomType;
    final incomingId = notif.roomId;
    if (incomingType != null &&
        incomingId != null &&
        activeRoomType == incomingType &&
        activeRoomId == incomingId) {
      return false;
    }
    if (isSuppressedByMute(notif)) {
      return false;
    }
    return true;
  }

  InAppPushNotification _toNotification(RemoteMessage message) {
    return InAppPushNotification.fromRemoteData(
      id: message.messageId,
      title: message.notification?.title,
      body: message.notification?.body,
      data: message.data,
    );
  }

  @visibleForTesting
  Future<void> handleForegroundRemoteMessageForTesting(
    RemoteMessage message,
  ) =>
      _handleForegroundRemoteMessage(message);

  @visibleForTesting
  void emitForegroundForTesting(InAppPushNotification notif) {
    if (!shouldShowForegroundBanner(notif)) return;
    unawaited(showLocalNotification(notif));
    if (notif.type != 'community_mention' && !_foregroundCtrl.isClosed) {
      _foregroundCtrl.add(notif);
    }
  }

  @visibleForTesting
  void emitTapForTesting(InAppPushNotification notif) {
    if (!_tapCtrl.isClosed) _tapCtrl.add(notif);
  }
}
