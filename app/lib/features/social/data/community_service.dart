import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/ui/prism/hiqeo_avatar_border_painters.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/notifications/push_notification_service.dart';
import '../../../infrastructure/storage/media_url_normalizer.dart';
import '../../../infrastructure/storage/r2_media_service.dart';
import 'chat_mute_service.dart';
import 'community_media_tools.dart';
import 'social_unread_store.dart';

/// Urutan fallback `sender_name` wajib untuk `community_messages`:
/// `displayName` -> `username` -> awalan email -> `'Pendaki'`.
String resolveCommunitySenderName({
  String? displayName,
  String? fullName,
  String? username,
  String? email,
}) {
  final d = displayName?.trim();
  if (d != null && d.isNotEmpty) return d;
  final f = fullName?.trim();
  if (f != null && f.isNotEmpty) return f;
  final u = username?.trim().replaceFirst(RegExp(r'^@+'), '');
  if (u != null && u.isNotEmpty) return u;
  final e = email?.trim();
  if (e != null && e.contains('@')) {
    final prefix = e.split('@').first.trim();
    if (prefix.isNotEmpty) return prefix;
  }
  return 'Pendaki';
}

@immutable
class CommunitySummary {
  const CommunitySummary({
    required this.id,
    required this.name,
    required this.description,
    this.avatarUrl,
    required this.ownerId,
    this.createdBy,
    this.creatorName,
    this.creatorUsername,
    this.creatorAvatarUrl,
    required this.memberCount,
    required this.isJoined,
    required this.createdAt,
    this.lastMessageAt,
  });

  final String id;
  final String name;
  final String description;
  final String? avatarUrl;
  final String ownerId;
  final String? createdBy;
  final String? creatorName;
  final String? creatorUsername;
  final String? creatorAvatarUrl;
  final int memberCount;
  final bool isJoined;
  final DateTime createdAt;
  final DateTime? lastMessageAt;

  bool isOwner(String? userId) => userId != null && userId == ownerId;

  CommunitySummary copyWith({
    String? name,
    String? description,
    String? avatarUrl,
    String? creatorName,
    String? creatorUsername,
    String? creatorAvatarUrl,
    int? memberCount,
    bool? isJoined,
    DateTime? lastMessageAt,
  }) =>
      CommunitySummary(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        ownerId: ownerId,
        createdBy: createdBy,
        creatorName: creatorName ?? this.creatorName,
        creatorUsername: creatorUsername ?? this.creatorUsername,
        creatorAvatarUrl: creatorAvatarUrl ?? this.creatorAvatarUrl,
        memberCount: memberCount ?? this.memberCount,
        isJoined: isJoined ?? this.isJoined,
        createdAt: createdAt,
        lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      );
}

enum CommunityMessageType { text, image, video }

@immutable
class CommunityMessage {
  const CommunityMessage({
    required this.id,
    required this.communityId,
    required this.senderId,
    required this.senderName,
    this.senderUsername,
    this.senderAvatarUrl,
    required this.messageType,
    this.content,
    this.mediaUrl,
    this.mediaThumbnailUrl,
    this.mediaDurationSec,
    this.isDeleted = false,
    this.deletedAt,
    this.replyToMessageId,
    this.replyToSenderId,
    this.replyToSenderName,
    this.replyToContent,
    this.replyToMessageType,
    this.replyToIsDeleted = false,
    this.mentionedUserIds = const <String>[],
    required this.createdAt,
  });

  final String id;
  final String communityId;
  final String senderId;
  final String senderName;
  final String? senderUsername;
  final String? senderAvatarUrl;
  final CommunityMessageType messageType;
  final String? content;
  final String? mediaUrl;
  final String? mediaThumbnailUrl;
  final int? mediaDurationSec;
  final bool isDeleted;
  final DateTime? deletedAt;
  final String? replyToMessageId;
  final String? replyToSenderId;
  final String? replyToSenderName;
  final String? replyToContent;
  final CommunityMessageType? replyToMessageType;
  final bool replyToIsDeleted;
  final List<String> mentionedUserIds;
  final DateTime createdAt;

  CommunityMessage copyWith({
    String? senderName,
    String? senderUsername,
    String? senderAvatarUrl,
    String? content,
    bool? isDeleted,
    DateTime? deletedAt,
    String? replyToMessageId,
    String? replyToSenderId,
    String? replyToSenderName,
    String? replyToContent,
    CommunityMessageType? replyToMessageType,
    bool? replyToIsDeleted,
  }) =>
      CommunityMessage(
        id: id,
        communityId: communityId,
        senderId: senderId,
        senderName: senderName ?? this.senderName,
        senderUsername: senderUsername ?? this.senderUsername,
        senderAvatarUrl: senderAvatarUrl ?? this.senderAvatarUrl,
        messageType: messageType,
        content: content ?? this.content,
        mediaUrl: mediaUrl,
        mediaThumbnailUrl: mediaThumbnailUrl,
        mediaDurationSec: mediaDurationSec,
        isDeleted: isDeleted ?? this.isDeleted,
        deletedAt: deletedAt ?? this.deletedAt,
        replyToMessageId: replyToMessageId ?? this.replyToMessageId,
        replyToSenderId: replyToSenderId ?? this.replyToSenderId,
        replyToSenderName: replyToSenderName ?? this.replyToSenderName,
        replyToContent: replyToContent ?? this.replyToContent,
        replyToMessageType: replyToMessageType ?? this.replyToMessageType,
        replyToIsDeleted: replyToIsDeleted ?? this.replyToIsDeleted,
        mentionedUserIds: mentionedUserIds,
        createdAt: createdAt,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'community_id': communityId,
        'sender_id': senderId,
        'sender_name': senderName,
        if (senderUsername != null) 'sender_username': senderUsername,
        if (senderAvatarUrl != null) 'sender_avatar_url': senderAvatarUrl,
        'message_type': messageType.name,
        if (content != null) 'content': content,
        if (mediaUrl != null) 'media_url': mediaUrl,
        if (mediaThumbnailUrl != null)
          'media_thumbnail_url': mediaThumbnailUrl,
        if (mediaDurationSec != null) 'media_duration_sec': mediaDurationSec,
        'is_deleted': isDeleted,
        if (deletedAt != null)
          'deleted_at': deletedAt!.toUtc().toIso8601String(),
        if (replyToMessageId != null) 'reply_to_message_id': replyToMessageId,
        if (replyToSenderId != null) 'reply_to_sender_id': replyToSenderId,
        if (replyToSenderName != null)
          'reply_to_sender_name': replyToSenderName,
        if (replyToContent != null) 'reply_to_content': replyToContent,
        if (replyToMessageType != null)
          'reply_to_message_type': replyToMessageType!.name,
        'reply_to_is_deleted': replyToIsDeleted,
        if (mentionedUserIds.isNotEmpty) 'mentioned_user_ids': mentionedUserIds,
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  static CommunityMessage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final communityId = raw['community_id']?.toString() ?? '';
    final senderId = raw['sender_id']?.toString() ?? '';
    if (id.isEmpty || communityId.isEmpty || senderId.isEmpty) return null;
    final rawMentions = raw['mentioned_user_ids'];
    final mentions = <String>[
      if (rawMentions is List)
        for (final m in rawMentions)
          if (m != null && m.toString().trim().isNotEmpty) m.toString().trim(),
    ];
    final isDeleted = raw['is_deleted'] == true || raw['deleted_at'] != null;
    final rawReplyType = raw['reply_to_message_type']?.toString();
    return CommunityMessage(
      id: id,
      communityId: communityId,
      senderId: senderId,
      senderName: raw['sender_name']?.toString() ?? 'Pendaki',
      senderUsername: raw['sender_username']?.toString(),
      senderAvatarUrl: MediaUrlNormalizer.normalize(
        (raw['sender_avatar_url'] ?? raw['sender_avatar'])?.toString(),
      ),
      messageType: CommunityService._parseMessageType(
        raw['message_type']?.toString(),
      ),
      content: isDeleted ? null : raw['content']?.toString(),
      mediaUrl: isDeleted
          ? null
          : MediaUrlNormalizer.normalize(raw['media_url']?.toString()),
      mediaThumbnailUrl: isDeleted
          ? null
          : MediaUrlNormalizer.normalize(raw['media_thumbnail_url']?.toString()),
      mediaDurationSec:
          isDeleted ? null : (raw['media_duration_sec'] as num?)?.toInt(),
      isDeleted: isDeleted,
      deletedAt: raw['deleted_at'] != null
          ? DateTime.tryParse(raw['deleted_at'].toString())?.toUtc()
          : null,
      replyToMessageId: raw['reply_to_message_id']?.toString(),
      replyToSenderId: raw['reply_to_sender_id']?.toString(),
      replyToSenderName: raw['reply_to_sender_name']?.toString(),
      replyToContent: raw['reply_to_content']?.toString(),
      replyToMessageType: rawReplyType != null
          ? CommunityService._parseMessageType(rawReplyType)
          : null,
      replyToIsDeleted: raw['reply_to_is_deleted'] == true,
      mentionedUserIds: mentions,
      createdAt: DateTime.tryParse(raw['created_at']?.toString() ?? '')
              ?.toUtc() ??
          DateTime.now().toUtc(),
    );
  }
}

@immutable
class CommunityMemberEntry {
  const CommunityMemberEntry({
    required this.userId,
    required this.username,
    required this.fullName,
    this.avatarUrl,
    required this.role,
    required this.joinedAt,
    this.lastSeenAt,
    this.isOfficial = false,
  });

  final String userId;
  final String username;
  final String fullName;
  final String? avatarUrl;
  final String role;
  final DateTime joinedAt;
  final DateTime? lastSeenAt;
  final bool isOfficial;
}

/// Layanan komunitas online-only (backend Hiqeo PostgreSQL + Cloudflare R2
/// Presigned URL untuk avatar & media).
class CommunityService extends ChangeNotifier {
  CommunityService._();

  static final CommunityService instance = CommunityService._();

  static const String mediaBucket = 'community-media';
  static const int maxVideoDurationSec = 60;

  List<CommunitySummary> _communities = const <CommunitySummary>[];
  bool _loading = false;
  String? _error;

  List<CommunitySummary> get communities => _communities;
  bool get isLoading => _loading;
  String? get error => _error;

  @visibleForTesting
  void setCommunitiesForTesting(List<CommunitySummary> value) {
    _communities = List<CommunitySummary>.of(value)..sort(_compareCommunities);
    _loading = false;
    _error = null;
    notifyListeners();
  }

  static int _compareCommunities(CommunitySummary a, CommunitySummary b) {
    final liveA =
        SocialUnreadStore.instance.communityPreview(a.id)?.createdAtUtc;
    final liveB =
        SocialUnreadStore.instance.communityPreview(b.id)?.createdAtUtc;
    final lastA = _latestUtc(a.lastMessageAt, liveA);
    final lastB = _latestUtc(b.lastMessageAt, liveB);
    return compareRoomsByLatestActivity(
      aLastMessageAtUtc: lastA,
      aCreatedAtUtc: a.createdAt,
      bLastMessageAtUtc: lastB,
      bCreatedAtUtc: b.createdAt,
      aId: a.id,
      bId: b.id,
    );
  }

  static DateTime? _latestUtc(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return b.isAfter(a) ? b : a;
  }

  /// Memajukan stempel pesan terbaru komunitas [communityId] dan langsung
  /// mengurutkan ulang daftar komunitas sehingga berada di posisi teratas.
  void recordLatestActivity(String communityId, DateTime atUtc) {
    if (communityId.isEmpty || _communities.isEmpty) return;
    final utc = atUtc.toUtc();
    var changed = false;
    final updated = _communities.map((c) {
      if (c.id != communityId) return c;
      if (c.lastMessageAt != null && !utc.isAfter(c.lastMessageAt!)) {
        return c;
      }
      changed = true;
      return c.copyWith(lastMessageAt: utc);
    }).toList();
    if (!changed) return;
    updated.sort(_compareCommunities);
    _communities = updated;
    notifyListeners();
  }

  /// Mengosongkan daftar komunitas dan stempel kunjungan saat berganti akun.
  void clearForAccountChange({String? userId}) {
    _communities = const <CommunitySummary>[];
    _firstEnteredCache.clear();
    _messagesCache.clear();
    _loading = false;
    _error = null;
    notifyListeners();
    unawaited(clearPersistedCaches(userId: userId));
  }

  /// Menghapus cache pesan komunitas & kunjungan dari disk (`SharedPreferences`)
  /// saat keluar akun agar riwayat privat tidak tertinggal di penyimpanan datar.
  Future<void> clearPersistedCaches({String? userId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final msgPrefix = userId != null && userId.trim().isNotEmpty
          ? 'hiqeo_comm_msgs_v1_${userId.trim()}_'
          : 'hiqeo_comm_msgs_v1_';
      final entryPrefix = userId != null && userId.trim().isNotEmpty
          ? 'community_first_entry_${userId.trim()}_'
          : 'community_first_entry_';
      final keysToRemove = prefs
          .getKeys()
          .where((k) => k.startsWith(msgPrefix) || k.startsWith(entryPrefix))
          .toList(growable: false);
      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }

  final Map<String, List<CommunityMessage>> _messagesCache =
      <String, List<CommunityMessage>>{};

  static String _messagesCachePrefKey(String userId, String communityId) =>
      'hiqeo_comm_msgs_v1_${userId}_$communityId';

  Future<List<CommunityMessage>> loadCachedMessages(
    String communityId, {
    DateTime? sinceUtc,
  }) async {
    var list = _messagesCache[communityId];
    if (list == null || list.isEmpty) {
      try {
        final uid = HiqeoBackendServices.currentUserIdOrNull ?? 'anon';
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_messagesCachePrefKey(uid, communityId));
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            list = decoded
                .map(CommunityMessage.fromJson)
                .whereType<CommunityMessage>()
                .toList(growable: false);
            if (list.isNotEmpty) {
              _storeMessagesInMemory(communityId, list);
            }
          }
        }
      } catch (_) {}
    }

    if (list == null || list.isEmpty) return const <CommunityMessage>[];
    final filtered = sinceUtc == null
        ? list
        : list
            .where((m) => !m.createdAt.isBefore(sinceUtc.toUtc()))
            .toList(growable: false);
    if (filtered.isEmpty) return const <CommunityMessage>[];

    final senderIds = filtered
        .map((m) => m.senderId.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (senderIds.isNotEmpty) {
      await PublicProfileCacheService.instance.hydrateFromDisk(senderIds);
    }
    return filtered;
  }

  void _storeMessagesInMemory(
    String communityId,
    List<CommunityMessage> messages,
  ) {
    final capped = messages.length > 40
        ? messages.sublist(messages.length - 40)
        : List<CommunityMessage>.of(messages);
    if (_messagesCache.containsKey(communityId)) {
      _messagesCache.remove(communityId);
    } else if (_messagesCache.length >= 6) {
      _messagesCache.remove(_messagesCache.keys.first);
    }
    _messagesCache[communityId] = capped;
  }

  Future<void> _saveMessagesCache(
    String communityId,
    List<CommunityMessage> messages,
  ) async {
    _storeMessagesInMemory(communityId, messages);
    try {
      final uid = HiqeoBackendServices.currentUserIdOrNull ?? 'anon';
      final prefs = await SharedPreferences.getInstance();
      final toPersist = messages.length > 30
          ? messages.sublist(messages.length - 30)
          : messages;
      await prefs.setString(
        _messagesCachePrefKey(uid, communityId),
        jsonEncode(
          toPersist.map((m) => m.toJson()).toList(growable: false),
        ),
      );
    } catch (_) {}
  }

  Future<void> loadCommunities() async {
    if (!HiqeoBackendServices.isSignedIn) {
      _communities = const <CommunitySummary>[];
      _error = 'Masuk akun dan sambungkan internet untuk mengakses Komunitas.';
      notifyListeners();
      return;
    }

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final res = await HiqeoBackendServices.apiClient.getJson(
        '/v1/communities',
        cacheKey: 'communities_list',
      );
      final rows = res['communities'] as List? ?? const <dynamic>[];
      final ownerIds = <String>{
        for (final r in rows)
          if (r is Map && r['owner_id'] != null) r['owner_id'].toString(),
      };
      final owners = ownerIds.isNotEmpty
          ? await PublicProfileCacheService.instance.fetchProfiles(ownerIds)
          : const <String, PublicProfile>{};

      _communities = rows.whereType<Map>().map<CommunitySummary>((raw) {
        final r = Map<String, dynamic>.from(raw);
        final id = r['id']?.toString() ?? '';
        final ownerId = r['owner_id']?.toString() ?? '';
        final creator = owners[ownerId];
        return CommunitySummary(
          id: id,
          name: r['name']?.toString() ?? 'Komunitas',
          description: r['description']?.toString() ?? '',
          avatarUrl: MediaUrlNormalizer.normalize(r['avatar_url']?.toString()),
          ownerId: ownerId,
          createdBy: ownerId,
          creatorName: creator?.displayName,
          creatorUsername: creator?.username,
          creatorAvatarUrl: creator?.avatarUrl,
          memberCount:
              ((r['member_count'] as num?)?.toInt() ?? 1).clamp(1, 999999),
          isJoined: r['is_member'] == true || r['is_joined'] == true,
          createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ??
              DateTime.now().toUtc(),
          lastMessageAt:
              DateTime.tryParse(r['last_message_at']?.toString() ?? '')?.toUtc(),
        );
      }).toList()
        ..sort(_compareCommunities);
      _loading = false;
      notifyListeners();
      _syncJoinedCommunityTopics();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('CommunityService.loadCommunities failed: $e');
      }
      _loading = false;
      _error = 'Belum bisa memuat komunitas. Periksa sinyal lalu coba lagi.';
      notifyListeners();
    }
  }

  Future<String> _uploadCommunityAvatar(
    File file, {
    required String communityId,
    R2MediaService? mediaService,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Sesi akun tidak aktif.');
    }
    return (mediaService ?? R2MediaService.instance).uploadCommunityAvatar(
      file,
      communityId: communityId,
    );
  }

  Future<({String senderName, String? senderAvatar})> _resolveCurrentSender() async {
    final cached = HiqeoBackendServices.sharedAccountController?.profile;
    final user = HiqeoBackendServices.apiClient.currentUser;
    final resolved = resolveCommunitySenderName(
      displayName: cached?.fullName ?? user?.displayName,
      username: cached?.username,
      email: cached?.email ?? user?.email,
    );
    return (
      senderName: resolved,
      senderAvatar: cached?.avatarUrl ?? user?.avatarUrl,
    );
  }

  final Map<String, DateTime> _firstEnteredCache = <String, DateTime>{};

  static String _firstEntryPrefKey(String userId, String communityId) =>
      'community_first_entry_${userId}_$communityId';

  Future<CommunitySummary> createCommunity({
    required String name,
    required String description,
    File? avatarFile,
    R2MediaService? mediaService,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Masuk akun terlebih dahulu.');
    }
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Nama komunitas tidak boleh kosong.');
    }
    if (trimmedName.length > 80) {
      throw ArgumentError('Nama komunitas maksimal 80 karakter.');
    }

    final trimmedDesc = description.trim();
    final r2 = mediaService ?? R2MediaService.instance;
    final res = await HiqeoBackendServices.apiClient.postJson(
      '/v1/communities',
      body: <String, Object?>{
        'name': trimmedName,
        'description': trimmedDesc,
      },
    );
    final row = Map<String, dynamic>.from(res['community'] as Map);
    final communityId = row['id'].toString();
    final nowUtc = DateTime.now().toUtc();
    _firstEnteredCache[communityId] = nowUtc;

    String? avatarUrl;
    if (avatarFile != null) {
      final webpBytes = await r2.prepareAvatarWebp(avatarFile);
      avatarUrl = await r2.uploadPreparedCommunityAvatarWebp(
        webpBytes,
        communityId: communityId,
      );
      if (avatarUrl.isNotEmpty) {
        await HiqeoBackendServices.apiClient.patchJson(
          '/v1/communities/$communityId',
          body: <String, Object?>{'avatar_url': avatarUrl},
        );
      }
    }

    final created = CommunitySummary(
      id: communityId,
      name: row['name'].toString(),
      description: row['description']?.toString() ?? '',
      avatarUrl: MediaUrlNormalizer.normalize(avatarUrl),
      ownerId: row['owner_id'].toString(),
      createdBy: row['owner_id'].toString(),
      memberCount: 1,
      isJoined: true,
      createdAt:
          DateTime.tryParse(row['created_at']?.toString() ?? '') ?? nowUtc,
    );
    _communities = <CommunitySummary>[
      created,
      ..._communities.where((c) => c.id != communityId),
    ];
    notifyListeners();
    unawaited(loadCommunities());
    return created;
  }

  Future<CommunitySummary> updateCommunity({
    required CommunitySummary community,
    required String name,
    required String description,
    File? newAvatarFile,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Koneksi tidak tersedia.');
    }
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Nama komunitas tidak boleh kosong.');
    }
    if (trimmedName.length > 80) {
      throw ArgumentError('Nama komunitas maksimal 80 karakter.');
    }

    String? avatarUrl = community.avatarUrl;
    if (newAvatarFile != null) {
      avatarUrl = await _uploadCommunityAvatar(
        newAvatarFile,
        communityId: community.id,
      );
    }

    await HiqeoBackendServices.apiClient.patchJson(
      '/v1/communities/${community.id}',
      body: <String, Object?>{
        'name': trimmedName,
        'description': description.trim(),
        'avatar_url': avatarUrl,
      },
    );

    final updated = community.copyWith(
      name: trimmedName,
      description: description.trim(),
      avatarUrl: avatarUrl,
    );
    _communities =
        _communities.map((c) => c.id == updated.id ? updated : c).toList();
    notifyListeners();
    return updated;
  }

  void _syncJoinedCommunityTopics() {
    final snapshot = List<CommunitySummary>.of(_communities);
    if (snapshot.isEmpty) return;
    unawaited(
      ChatMuteService.instance.ensureLoaded().then((_) {
        for (final c in snapshot) {
          unawaited(
            PushNotificationService.instance.syncCommunityTopicSubscription(
              communityId: c.id,
              isJoined: c.isJoined,
              isMuted: ChatMuteService.instance.isMuted('community', c.id),
            ),
          );
        }
      }).catchError((_) {}),
    );
  }

  Future<void> joinCommunity(
    String communityId, {
    bool isOwner = false,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Masuk akun terlebih dahulu.');
    }
    await HiqeoBackendServices.apiClient.postJson('/v1/communities/$communityId/join');
    _communities = _communities
        .map(
          (c) => c.id == communityId && !c.isJoined
              ? c.copyWith(isJoined: true, memberCount: c.memberCount + 1)
              : c,
        )
        .toList(growable: false);
    notifyListeners();
    unawaited(
      PushNotificationService.instance.syncCommunityTopicSubscription(
        communityId: communityId,
        isJoined: true,
        isMuted: ChatMuteService.instance.isMuted('community', communityId),
      ),
    );
    unawaited(loadCommunities());
  }

  Future<void> leaveCommunity(String communityId) async {
    if (!HiqeoBackendServices.isSignedIn) return;
    await HiqeoBackendServices.apiClient.postJson('/v1/communities/$communityId/leave');
    _communities = _communities
        .map(
          (c) => c.id == communityId
              ? c.copyWith(
                  isJoined: false,
                  memberCount: (c.memberCount - 1).clamp(0, 999999),
                )
              : c,
        )
        .toList(growable: false);
    notifyListeners();
    unawaited(
      PushNotificationService.instance.unsubscribeCommunityTopic(communityId),
    );
    unawaited(loadCommunities());
  }

  Future<void> deleteCommunity(String communityId) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Koneksi tidak tersedia.');
    }
    await HiqeoBackendServices.apiClient.deleteJson('/v1/communities/$communityId');
    _firstEnteredCache.remove(communityId);
    _communities = _communities.where((c) => c.id != communityId).toList();
    notifyListeners();
  }

  Future<DateTime?> recordFirstEntry(String communityId) async {
    final cached = _firstEnteredCache[communityId];
    if (cached != null) return cached;

    final uid = HiqeoBackendServices.currentUserIdOrNull ?? 'anon';
    final prefs = await SharedPreferences.getInstance();
    final prefKey = _firstEntryPrefKey(uid, communityId);
    final rawLocal = prefs.getString(prefKey);
    final localParsed =
        rawLocal != null ? DateTime.tryParse(rawLocal)?.toUtc() : null;

    if (HiqeoBackendServices.isSignedIn) {
      try {
        final res = await HiqeoBackendServices.apiClient
            .postJson('/v1/communities/$communityId/first-entry');
        final raw = res['firstEnteredAt']?.toString();
        final parsed = raw != null ? DateTime.tryParse(raw)?.toUtc() : null;
        if (parsed != null) {
          _firstEnteredCache[communityId] = parsed;
          unawaited(prefs.setString(prefKey, parsed.toIso8601String()));
          return parsed;
        }
      } catch (_) {}
    }

    final resolved = localParsed ?? DateTime.now().toUtc();
    _firstEnteredCache[communityId] = resolved;
    unawaited(prefs.setString(prefKey, resolved.toIso8601String()));
    return resolved;
  }

  Future<List<CommunityMessage>> fetchMessages(String communityId) async {
    final page = await fetchMessagesPage(communityId, limit: 40);
    return page.messages;
  }

  Future<({List<CommunityMessage> messages, bool hasMore})> fetchMessagesPage(
    String communityId, {
    int limit = 40,
    DateTime? beforeUtc,
    DateTime? sinceUtc,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) {
      return (messages: const <CommunityMessage>[], hasMore: false);
    }
    final effectiveLimit = limit.clamp(1, 100);
    await recordFirstEntry(communityId);

    final res = await HiqeoBackendServices.apiClient.getJson(
      '/v1/communities/$communityId/messages',
      query: <String, String>{
        'limit': '$effectiveLimit',
        if (beforeUtc != null) 'before': beforeUtc.toUtc().toIso8601String(),
      },
      cacheKey: beforeUtc == null ? 'comm_msgs_$communityId' : null,
    );
    final rows = res['messages'] as List? ?? const <dynamic>[];
    final profilesToSeed = <PublicProfile>[];
    final nowUtc = DateTime.now().toUtc();
    final messages = <CommunityMessage>[];

    for (final item in rows) {
      if (item is! Map) continue;
      final r = Map<String, dynamic>.from(item);
      final sid = r['sender_id']?.toString() ?? '';
      final senderAvatar = MediaUrlNormalizer.normalize(
        r['sender_avatar_url']?.toString() ?? r['sender_avatar']?.toString(),
      );
      final senderName = resolveCommunitySenderName(
        displayName: r['sender_name']?.toString(),
      );
      if (sid.isNotEmpty) {
        final tierInfo = resolveAvatarTierFromRemoteRow(
          r,
          planKey: 'sender_plus_plan_id',
          rimKey: 'sender_has_plus_rim',
          isPlusKey: 'sender_is_plus',
          expiresKey: 'sender_plus_expires_at',
          nowUtc: nowUtc,
        );
        profilesToSeed.add(
          PublicProfile(
            userId: sid,
            fullName: senderName,
            avatarUrl: senderAvatar,
            isOfficial: r['sender_is_official'] == true,
            hasPlusRim: tierInfo.hasPlusRim,
            plusPlanId: tierInfo.canonicalPlanId,
            updatedAtUtc: nowUtc,
          ),
        );
      }
      final rawMentions = r['mentioned_user_ids'];
      final mentions = <String>[
        if (rawMentions is List)
          for (final m in rawMentions)
            if (m != null && m.toString().trim().isNotEmpty)
              m.toString().trim(),
      ];
      final isDeleted = r['is_deleted'] == true || r['deleted_at'] != null;
      messages.add(
        CommunityMessage(
          id: r['id']?.toString() ?? '',
          communityId: communityId,
          senderId: sid,
          senderName: senderName,
          senderAvatarUrl: senderAvatar,
          messageType: _parseMessageType(r['message_type']?.toString()),
          content: isDeleted ? null : r['content']?.toString(),
          mediaUrl: isDeleted
              ? null
              : MediaUrlNormalizer.normalize(r['media_url']?.toString()),
          mediaThumbnailUrl: isDeleted
              ? null
              : MediaUrlNormalizer.normalize(r['media_thumbnail_url']?.toString()),
          mediaDurationSec:
              isDeleted ? null : (r['media_duration_sec'] as num?)?.toInt(),
          isDeleted: isDeleted,
          deletedAt: r['deleted_at'] != null
              ? DateTime.tryParse(r['deleted_at'].toString())?.toUtc()
              : null,
          replyToMessageId: r['reply_to_message_id']?.toString(),
          replyToSenderName: r['reply_sender_name']?.toString(),
          replyToContent: r['reply_content']?.toString(),
          replyToIsDeleted: r['reply_is_deleted'] == true,
          mentionedUserIds: mentions,
          createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '')
                  ?.toUtc() ??
              DateTime.now().toUtc(),
        ),
      );
    }

    if (profilesToSeed.isNotEmpty) {
      unawaited(PublicProfileCacheService.instance.putAll(profilesToSeed));
    }
    if (beforeUtc == null) {
      unawaited(_saveMessagesCache(communityId, messages));
    }
    return (
      messages: messages,
      hasMore: messages.length >= effectiveLimit,
    );
  }

  static CommunityMessageType _parseMessageType(String? rawType) {
    return switch (rawType) {
      'image' => CommunityMessageType.image,
      'video' => CommunityMessageType.video,
      _ => CommunityMessageType.text,
    };
  }

  Future<List<CommunityMemberEntry>> fetchCommunityMembers(
    String communityId,
  ) async {
    if (!HiqeoBackendServices.isSignedIn) return const <CommunityMemberEntry>[];
    try {
      final res = await HiqeoBackendServices.apiClient
          .getJson('/v1/communities/$communityId/members');
      final raw = res['members'];
      if (raw is! List) return const <CommunityMemberEntry>[];
      final members = <CommunityMemberEntry>[];
      final profiles = <PublicProfile>[];
      final nowUtc = DateTime.now().toUtc();
      for (final item in raw) {
        if (item is! Map) continue;
        final r = Map<String, dynamic>.from(item);
        final uid = r['user_id']?.toString() ?? '';
        if (uid.isEmpty) continue;
        final username = r['username']?.toString() ?? '';
        final fullName = r['full_name']?.toString() ?? 'Pendaki';
        final avatarUrl =
            MediaUrlNormalizer.normalize(r['avatar_url']?.toString());
        final lastSeen = r['last_seen_at'] != null
            ? DateTime.tryParse(r['last_seen_at'].toString())?.toUtc()
            : null;
        final isOfficial = r['is_official'] == true;
        final tierInfo = resolveAvatarTierFromRemoteRow(r, nowUtc: nowUtc);
        profiles.add(
          PublicProfile(
            userId: uid,
            username: username.isNotEmpty ? username : null,
            fullName: fullName,
            avatarUrl: avatarUrl,
            lastSeenAtUtc: lastSeen,
            isOfficial: isOfficial,
            hasPlusRim: tierInfo.hasPlusRim,
            plusPlanId: tierInfo.canonicalPlanId,
            updatedAtUtc: nowUtc,
          ),
        );
        members.add(
          CommunityMemberEntry(
            userId: uid,
            username: username,
            fullName: fullName,
            avatarUrl: avatarUrl,
            role: r['role']?.toString() ?? 'member',
            joinedAt:
                DateTime.tryParse(r['joined_at']?.toString() ?? '')?.toUtc() ??
                    DateTime.now().toUtc(),
            lastSeenAt: lastSeen,
            isOfficial: isOfficial,
          ),
        );
      }
      if (profiles.isNotEmpty) {
        unawaited(PublicProfileCacheService.instance.putAll(profiles));
      }
      return members;
    } catch (_) {
      return const <CommunityMemberEntry>[];
    }
  }

  Future<void> deleteMessage(String messageId) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Masuk akun dan pastikan internet aktif.');
    }
    await HiqeoBackendServices.apiClient.deleteJson(
      '/v1/communities/messages/$messageId',
    );
  }

  Future<void> sendTextMessage({
    required String communityId,
    required String text,
    String? replyToMessageId,
    List<String> mentionedUserIds = const <String>[],
  }) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      throw StateError('Masuk akun dan pastikan internet aktif.');
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (trimmed.length > 2000) {
      throw ArgumentError('Pesan maksimal 2000 karakter.');
    }

    final sender = await _resolveCurrentSender();
    await HiqeoBackendServices.apiClient.postJson(
      '/v1/communities/$communityId/messages',
      body: <String, Object?>{
        'message_type': 'text',
        'content': trimmed,
        if (replyToMessageId != null && replyToMessageId.isNotEmpty)
          'reply_to_message_id': replyToMessageId,
        if (mentionedUserIds.isNotEmpty) 'mentioned_user_ids': mentionedUserIds,
      },
    );
    final nowUtc = DateTime.now().toUtc();
    recordLatestActivity(communityId, nowUtc);
    SocialUnreadStore.instance.recordCommunityActivity(
      communityId: communityId,
      createdAtUtc: nowUtc,
      snippet: '${sender.senderName}: $trimmed',
      senderId: uid,
      markUnread: false,
    );
  }

  Future<void> sendImageMessage({
    required String communityId,
    required File imageFile,
    String? caption,
    String? replyToMessageId,
    List<String> mentionedUserIds = const <String>[],
    R2MediaService? mediaService,
  }) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      throw StateError('Masuk akun dan pastikan internet aktif.');
    }
    final url = await (mediaService ?? R2MediaService.instance)
        .uploadCommunityImage(imageFile, communityId: communityId);
    final sender = await _resolveCurrentSender();
    await HiqeoBackendServices.apiClient.postJson(
      '/v1/communities/$communityId/messages',
      body: <String, Object?>{
        'message_type': 'image',
        'media_url': url,
        'media_mime': 'image/webp',
        if (caption != null && caption.trim().isNotEmpty)
          'content': caption.trim(),
        if (replyToMessageId != null && replyToMessageId.isNotEmpty)
          'reply_to_message_id': replyToMessageId,
        if (mentionedUserIds.isNotEmpty) 'mentioned_user_ids': mentionedUserIds,
      },
    );
    final nowUtc = DateTime.now().toUtc();
    recordLatestActivity(communityId, nowUtc);
    final trimmedCaption = caption?.trim() ?? '';
    SocialUnreadStore.instance.recordCommunityActivity(
      communityId: communityId,
      createdAtUtc: nowUtc,
      snippet: trimmedCaption.isEmpty
          ? '${sender.senderName}: Foto'
          : '${sender.senderName}: Foto · $trimmedCaption',
      senderId: uid,
      markUnread: false,
    );
  }

  Future<void> sendVideoMessage({
    required String communityId,
    required File videoFile,
    required int durationSec,
    String? caption,
    String? replyToMessageId,
    List<String> mentionedUserIds = const <String>[],
    R2MediaService? mediaService,
  }) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      throw StateError('Masuk akun dan pastikan internet aktif.');
    }
    final r2 = mediaService ?? R2MediaService.instance;
    Uint8List? thumbBytes;
    try {
      thumbBytes =
          await CommunityMediaChannel.extractVideoThumbnail(videoFile.path);
    } catch (_) {}

    final uploaded = await r2.uploadCommunityVideo(
      videoFile,
      communityId: communityId,
      durationSec: durationSec,
    );

    String? thumbnailUrl;
    if (thumbBytes != null && thumbBytes.isNotEmpty) {
      await CommunityVideoThumbnailCache.instance.saveBytes(
        uploaded.publicUrl,
        thumbBytes,
      );
      try {
        thumbnailUrl = await r2.uploadCommunityImageBytes(
          thumbBytes,
          communityId: communityId,
        );
      } catch (_) {}
    }

    final sender = await _resolveCurrentSender();
    await HiqeoBackendServices.apiClient.postJson(
      '/v1/communities/$communityId/messages',
      body: <String, Object?>{
        'message_type': 'video',
        'media_url': uploaded.publicUrl,
        if (thumbnailUrl != null && thumbnailUrl.isNotEmpty)
          'media_thumbnail_url': thumbnailUrl,
        'media_mime': uploaded.contentType,
        'media_duration_sec': uploaded.durationSec,
        if (caption != null && caption.trim().isNotEmpty)
          'content': caption.trim(),
        if (replyToMessageId != null && replyToMessageId.isNotEmpty)
          'reply_to_message_id': replyToMessageId,
        if (mentionedUserIds.isNotEmpty) 'mentioned_user_ids': mentionedUserIds,
      },
    );
    final nowUtc = DateTime.now().toUtc();
    recordLatestActivity(communityId, nowUtc);
    final trimmedCaption = caption?.trim() ?? '';
    SocialUnreadStore.instance.recordCommunityActivity(
      communityId: communityId,
      createdAtUtc: nowUtc,
      snippet: trimmedCaption.isEmpty
          ? '${sender.senderName}: Video'
          : '${sender.senderName}: Video · $trimmedCaption',
      senderId: uid,
      markUnread: false,
    );
  }

  StreamSubscription<Map<String, dynamic>>? subscribeMessages({
    required String communityId,
    VoidCallback? onChange,
    void Function(CommunityMessage message)? onInsert,
    void Function(CommunityMessage message)? onUpdate,
    void Function(String messageId)? onDelete,
    void Function(String senderId)? onSenderActivity,
  }) {
    if (!HiqeoBackendServices.isSignedIn) return null;
    final ws = HiqeoBackendServices.wsClient;
    ws.subscribeCommunity(communityId);
    return ws.events.listen((event) {
      if (event['communityId']?.toString() != communityId) return;
      final kind = event['event']?.toString();
      if (kind == 'community_message') {
        final raw = event['message'];
        if (raw is Map) {
          final row = Map<String, dynamic>.from(raw);
          final sid = row['sender_id']?.toString().trim();
          if (sid != null && sid.isNotEmpty) {
            onSenderActivity?.call(sid);
          }
          final msg = CommunityMessage.fromJson(row);
          if (msg != null && onInsert != null) {
            onInsert(msg);
            return;
          }
        }
        onChange?.call();
      } else if (kind == 'community_message_deleted') {
        final deletedId = event['messageId']?.toString().trim();
        if (deletedId != null && deletedId.isNotEmpty && onDelete != null) {
          onDelete(deletedId);
          return;
        }
        onChange?.call();
      }
    });
  }

  Future<File> copyToTempIfNeeded(String path) async {
    final file = File(path);
    if (await file.exists()) return file;
    final dir = await getTemporaryDirectory();
    return File(p.join(dir.path, p.basename(path)));
  }
}
