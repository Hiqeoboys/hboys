import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/notifications/push_notification_service.dart';

/// Membandingkan dua ruang obrolan berdasarkan aktivitas/pesan terbaru
/// (`lastMessageAtUtc DESC NULLS LAST`, lalu fallback `createdAtUtc DESC`).
int compareRoomsByLatestActivity({
  required DateTime? aLastMessageAtUtc,
  required DateTime aCreatedAtUtc,
  required DateTime? bLastMessageAtUtc,
  required DateTime bCreatedAtUtc,
  String? aId,
  String? bId,
}) {
  if (aLastMessageAtUtc != null && bLastMessageAtUtc != null) {
    final msgCmp = bLastMessageAtUtc.compareTo(aLastMessageAtUtc);
    if (msgCmp != 0) return msgCmp;
  } else if (aLastMessageAtUtc != null) {
    return -1;
  } else if (bLastMessageAtUtc != null) {
    return 1;
  }
  final createdCmp = bCreatedAtUtc.compareTo(aCreatedAtUtc);
  if (createdCmp != 0) return createdCmp;
  if (aId != null && bId != null) {
    return aId.compareTo(bId);
  }
  return 0;
}

@immutable
class SocialLatestPreview {
  const SocialLatestPreview({
    required this.roomKind,
    required this.roomId,
    required this.snippet,
    required this.senderId,
    required this.createdAtUtc,
    required this.hasUnread,
    this.lastMessageId,
  });

  final String roomKind; // 'community'
  final String roomId;
  final String snippet;
  final String senderId;
  final DateTime createdAtUtc;
  final bool hasUnread;
  final String? lastMessageId;

  SocialLatestPreview copyWith({bool? hasUnread}) => SocialLatestPreview(
        roomKind: roomKind,
        roomId: roomId,
        snippet: snippet,
        senderId: senderId,
        createdAtUtc: createdAtUtc,
        hasUnread: hasUnread ?? this.hasUnread,
        lastMessageId: lastMessageId,
      );
}

@immutable
class RoomReadCursor {
  const RoomReadCursor({
    this.lastReadAtUtc,
    this.lastReadMessageId,
  });

  final DateTime? lastReadAtUtc;
  final String? lastReadMessageId;

  bool get hasCursor =>
      lastReadAtUtc != null ||
      (lastReadMessageId != null && lastReadMessageId!.isNotEmpty);
}

/// Menghitung indeks pesan belum dibaca pertama beserta jumlah pesan belum dibaca
/// dari kursor lokal ([cursor]). Jika [cursor] kosong (kunjungan perdana),
/// mengembalikan `(firstUnreadIndex: null, unreadCount: 0)` agar layar langsung
/// bergulir ke pesan terbaru.
({int? firstUnreadIndex, int unreadCount}) computeUnreadMarker<T>({
  required List<T> messages,
  required RoomReadCursor cursor,
  required String currentUserId,
  required String Function(T) idOf,
  required String Function(T) senderIdOf,
  required DateTime Function(T) createdAtOf,
}) {
  if (messages.isEmpty || !cursor.hasCursor) {
    return (firstUnreadIndex: null, unreadCount: 0);
  }

  var startSearchIdx = 0;
  final lastMsgId = cursor.lastReadMessageId;
  if (lastMsgId != null && lastMsgId.isNotEmpty) {
    final idx = messages.indexWhere((m) => idOf(m) == lastMsgId);
    if (idx >= 0) {
      startSearchIdx = idx + 1;
    }
  }

  final hasReadTimestamp = cursor.lastReadAtUtc != null;
  final lastReadMs = cursor.lastReadAtUtc?.toUtc().millisecondsSinceEpoch ?? 0;
  int? firstIdx;
  var unreadCount = 0;

  for (var i = startSearchIdx; i < messages.length; i++) {
    final m = messages[i];
    final sid = senderIdOf(m);
    final isOwn = sid.isNotEmpty && sid == currentUserId;
    final msgMs = createdAtOf(m).toUtc().millisecondsSinceEpoch;
    final isAfterCursor = hasReadTimestamp
        ? msgMs > lastReadMs
        : startSearchIdx > 0;
    if (isAfterCursor && !isOwn) {
      firstIdx ??= i;
      unreadCount++;
    }
  }

  return (firstUnreadIndex: firstIdx, unreadCount: unreadCount);
}

typedef SocialLatestFetcher = Future<List<Map<String, dynamic>>> Function();
typedef SocialPrefsLoader = Future<SharedPreferences> Function();
typedef SocialUserIdProvider = String? Function();
typedef SocialAccountCreatedAtProvider = DateTime? Function();
typedef SocialRoomReadSyncer = Future<void> Function({
  required String roomKind,
  required String roomId,
  required DateTime lastReadAtUtc,
  String? lastMessageId,
});
typedef SocialRoomCursorFetcher = Future<RoomReadCursor?> Function({
  required String roomKind,
  required String roomId,
});

/// Menyimpan stempel `last_read_at` & `last_read_message_id` per ruang komunitas
/// secara LOKAL di SharedPreferences dan mensinkronkannya ke server RPC
/// (`mark_room_read`), lalu menggunakan stempel terbesar antara lokal & server
/// saat memuat ulang cuplikan (`social_latest_messages`).
class SocialUnreadStore extends ChangeNotifier {
  SocialUnreadStore({
    SocialLatestFetcher? fetcher,
    SocialPrefsLoader? prefsLoader,
    SocialUserIdProvider? currentUserIdProvider,
    SocialAccountCreatedAtProvider? accountCreatedAtProvider,
    SocialRoomReadSyncer? roomReadSyncer,
    SocialRoomCursorFetcher? roomCursorFetcher,
  })  : _fetcher = fetcher ?? _defaultFetcher,
        _prefsLoader = prefsLoader ?? SharedPreferences.getInstance,
        _currentUserIdProvider = currentUserIdProvider ?? _defaultUserId,
        _accountCreatedAtProvider =
            accountCreatedAtProvider ?? _defaultAccountCreatedAt,
        _roomReadSyncer = roomReadSyncer ?? _defaultRoomReadSyncer,
        _roomCursorFetcher = roomCursorFetcher ?? _defaultRoomCursorFetcher;

  static final SocialUnreadStore instance = SocialUnreadStore();

  static const String _communityPrefix = 'hiqeo_last_read_community_';
  static const String _communityMsgPrefix = 'hiqeo_last_read_msg_community_';

  final SocialLatestFetcher _fetcher;
  final SocialPrefsLoader _prefsLoader;
  final SocialUserIdProvider _currentUserIdProvider;
  final SocialAccountCreatedAtProvider _accountCreatedAtProvider;
  final SocialRoomReadSyncer _roomReadSyncer;
  final SocialRoomCursorFetcher _roomCursorFetcher;

  final Map<String, SocialLatestPreview> _communityPreviews =
      <String, SocialLatestPreview>{};
  final Map<String, int> _localLastReadMs = <String, int>{};
  final Map<String, String> _localLastReadMsgId = <String, String>{};
  bool _refreshing = false;
  int _accountGeneration = 0;
  String? _ownerUserId;

  bool _matchesCurrentOwner() {
    final currentUid = _currentUserIdProvider()?.trim() ?? '';
    if (currentUid.isEmpty) return false;
    return _ownerUserId == null || _ownerUserId == currentUid;
  }

  void _syncAccountScope() {
    final currentUid = _currentUserIdProvider()?.trim() ?? '';
    if (_ownerUserId != null && _ownerUserId != currentUid) {
      _communityPreviews.clear();
      _localLastReadMs.clear();
      _localLastReadMsgId.clear();
      _accountGeneration++;
    }
    _ownerUserId = currentUid.isEmpty ? null : currentUid;
  }

  SocialLatestPreview? communityPreview(String communityId) {
    if (!_matchesCurrentOwner()) return null;
    return _communityPreviews[communityId];
  }

  bool get hasAnyUnread {
    if (!_matchesCurrentOwner()) return false;
    return _communityPreviews.values.any((e) => e.hasUnread);
  }

  /// [Scale P0.2] Channel Realtime global unfiltered `community_messages`
  /// dihapus agar tidak memicu fan-out O(N_online * N_msg) di 10k+ user.
  /// Cuplikan & unread tab Komunitas disegarkan O(1) saat membuka tab / FCM.
  void ensureRealtimeSubscribed() {}

  Future<void> unsubscribeRealtime() async {}

  /// Mencatat aktivitas pesan komunitas terbaru secara langsung di memori.
  void recordCommunityActivity({
    required String communityId,
    required DateTime createdAtUtc,
    String? snippet,
    String? senderId,
    String? messageId,
    bool? markUnread,
  }) {
    _recordRoomActivity(
      roomKind: 'community',
      roomId: communityId,
      cache: _communityPreviews,
      createdAtUtc: createdAtUtc,
      snippet: snippet,
      senderId: senderId,
      messageId: messageId,
      markUnread: markUnread,
    );
  }

  void _recordRoomActivity({
    required String roomKind,
    required String roomId,
    required Map<String, SocialLatestPreview> cache,
    required DateTime createdAtUtc,
    String? snippet,
    String? senderId,
    String? messageId,
    bool? markUnread,
  }) {
    if (roomId.isEmpty) return;
    _syncAccountScope();
    final currentUid = _currentUserIdProvider()?.trim() ?? '';
    if (currentUid.isEmpty) return;

    final utc = createdAtUtc.toUtc();
    final existing = cache[roomId];
    if (existing != null && utc.isBefore(existing.createdAtUtc)) {
      return;
    }

    final sid = senderId?.trim() ?? existing?.senderId ?? '';
    final isOwn = sid.isNotEmpty && sid == currentUid;
    final isActiveRoom =
        PushNotificationService.instance.activeRoomType == roomKind &&
            PushNotificationService.instance.activeRoomId == roomId;
    final accountCreatedAt = _accountCreatedAtProvider()?.toUtc();
    final isOlderThanAccount =
        accountCreatedAt != null && !utc.isAfter(accountCreatedAt);

    final nextUnread = isOwn || isActiveRoom || isOlderThanAccount
        ? false
        : (markUnread ?? existing?.hasUnread ?? false);
    final nextSnippet = (snippet != null && snippet.trim().isNotEmpty)
        ? snippet.trim()
        : (existing?.snippet ?? 'Pesan baru');

    cache[roomId] = SocialLatestPreview(
      roomKind: roomKind,
      roomId: roomId,
      snippet: nextSnippet,
      senderId: sid,
      createdAtUtc: utc,
      hasUnread: nextUnread,
      lastMessageId: (messageId != null && messageId.trim().isNotEmpty)
          ? messageId.trim()
          : existing?.lastMessageId,
    );
    notifyListeners();
  }

  static String? _defaultUserId() => HiqeoBackendServices.currentUserIdOrNull;

  static DateTime? _defaultAccountCreatedAt() =>
      HiqeoBackendServices.sharedAccountController?.profile?.createdAtUtc ??
      HiqeoBackendServices.apiClient.currentUser?.createdAtUtc;

  String? _scopedRoomKey(String prefix, String roomId, {String? userId}) {
    final uid = (userId ?? _currentUserIdProvider())?.trim();
    if (uid == null || uid.isEmpty) return null;
    return '${prefix}u_${uid}_$roomId';
  }

  static Future<void> _defaultRoomReadSyncer({
    required String roomKind,
    required String roomId,
    required DateTime lastReadAtUtc,
    String? lastMessageId,
  }) async {
    if (!HiqeoBackendServices.isSignedIn || roomKind != 'community') return;
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(roomId)) {
      return;
    }
    try {
      await HiqeoBackendServices.apiClient.postJson(
        '/v1/communities/$roomId/read',
        body: <String, Object?>{
          if (lastMessageId != null && lastMessageId.isNotEmpty)
            'messageId': lastMessageId,
        },
      );
    } catch (_) {}
  }

  static Future<RoomReadCursor?> _defaultRoomCursorFetcher({
    required String roomKind,
    required String roomId,
  }) async {
    if (roomKind != 'community' || !HiqeoBackendServices.isSignedIn) return null;
    try {
      final res = await HiqeoBackendServices.apiClient
          .getJson('/v1/communities/latest-unread');
      final items = res['items'] as List? ?? const <dynamic>[];
      for (final item in items) {
        if (item is Map && item['room_id']?.toString() == roomId) {
          final rawReadAt = item['last_read_at']?.toString() ?? '';
          final rawMsgId = item['last_read_message_id']?.toString().trim();
          return RoomReadCursor(
            lastReadAtUtc: DateTime.tryParse(rawReadAt)?.toUtc(),
            lastReadMessageId:
                (rawMsgId != null && rawMsgId.isNotEmpty) ? rawMsgId : null,
          );
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> _defaultFetcher() async {
    if (!HiqeoBackendServices.isSignedIn) {
      return const <Map<String, dynamic>>[];
    }
    final res = await HiqeoBackendServices.apiClient.getJson(
      '/v1/communities/latest-unread',
      cacheKey: 'social_latest_unread',
    );
    final raw = res['items'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  Future<RoomReadCursor> getCommunityReadCursor(
    String communityId, {
    bool syncFromServer = false,
  }) =>
      _getReadCursor(
        'community',
        _communityPrefix,
        _communityMsgPrefix,
        communityId,
        syncFromServer: syncFromServer,
      );

  Future<RoomReadCursor> _getReadCursor(
    String roomKind,
    String timePrefix,
    String msgPrefix,
    String roomId, {
    bool syncFromServer = false,
  }) async {
    if (roomId.isEmpty) return const RoomReadCursor();
    _syncAccountScope();
    final startUid = _currentUserIdProvider()?.trim() ?? '';
    final timeKey = _scopedRoomKey(timePrefix, roomId, userId: startUid);
    final msgKey = _scopedRoomKey(msgPrefix, roomId, userId: startUid);
    if (timeKey == null || msgKey == null) return const RoomReadCursor();
    final startGen = _accountGeneration;

    var bestMs = _localLastReadMs[timeKey] ?? 0;
    final memMsgId = _localLastReadMsgId[msgKey];
    String? bestMsgId =
        (memMsgId != null && memMsgId.isNotEmpty) ? memMsgId : null;

    SharedPreferences? prefs;
    try {
      prefs = await _prefsLoader();
      final prefsMs = prefs.getInt(timeKey) ?? 0;
      final rawPrefsMsgId = prefs.getString(msgKey);
      final prefsMsgId =
          (rawPrefsMsgId != null && rawPrefsMsgId.isNotEmpty)
              ? rawPrefsMsgId
              : null;
      if (prefsMs > bestMs) {
        bestMs = prefsMs;
        bestMsgId = prefsMsgId;
        _localLastReadMs[timeKey] = bestMs;
        if (bestMsgId != null) {
          _localLastReadMsgId[msgKey] = bestMsgId;
        } else {
          _localLastReadMsgId.remove(msgKey);
        }
      } else if (prefsMs == bestMs &&
          bestMsgId == null &&
          prefsMsgId != null) {
        bestMsgId = prefsMsgId;
        _localLastReadMsgId[msgKey] = bestMsgId;
      }
    } catch (_) {}

    if (syncFromServer) {
      try {
        final server = await _roomCursorFetcher(
          roomKind: roomKind,
          roomId: roomId,
        );
        if (startGen != _accountGeneration ||
            (_currentUserIdProvider()?.trim() ?? '') != startUid) {
          return const RoomReadCursor();
        }
        if (server != null) {
          final serverMs =
              server.lastReadAtUtc?.toUtc().millisecondsSinceEpoch ?? 0;
          final rawServerMsgId = server.lastReadMessageId?.trim();
          final serverMsgId =
              (rawServerMsgId != null && rawServerMsgId.isNotEmpty)
                  ? rawServerMsgId
                  : null;
          if (serverMs > bestMs) {
            bestMs = serverMs;
            bestMsgId = serverMsgId;
            _localLastReadMs[timeKey] = bestMs;
            if (bestMsgId != null) {
              _localLastReadMsgId[msgKey] = bestMsgId;
            } else {
              _localLastReadMsgId.remove(msgKey);
            }
            if (prefs != null) {
              try {
                await prefs.setInt(timeKey, bestMs);
                if (bestMsgId != null) {
                  await prefs.setString(msgKey, bestMsgId);
                } else {
                  await prefs.remove(msgKey);
                }
              } catch (_) {}
            }
          } else if (serverMs == bestMs &&
              bestMsgId == null &&
              serverMsgId != null) {
            bestMsgId = serverMsgId;
            _localLastReadMsgId[msgKey] = bestMsgId;
            if (prefs != null) {
              try {
                await prefs.setString(msgKey, bestMsgId);
              } catch (_) {}
            }
          } else if (bestMs > serverMs && bestMs > 0) {
            unawaited(
              _roomReadSyncer(
                roomKind: roomKind,
                roomId: roomId,
                lastReadAtUtc: DateTime.fromMillisecondsSinceEpoch(
                  bestMs,
                  isUtc: true,
                ),
                lastMessageId: bestMsgId,
              ).catchError((_) {}),
            );
          }
        }
      } catch (_) {}
    }

    return RoomReadCursor(
      lastReadAtUtc: bestMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(bestMs, isUtc: true)
          : null,
      lastReadMessageId: bestMsgId,
    );
  }

  Future<void> markCommunityRead(
    String communityId, {
    DateTime? at,
    String? lastMessageId,
    bool syncToServer = true,
  }) async {
    unawaited(
      PushNotificationService.instance
          .clearRoomNotifications(type: 'community', id: communityId)
          .catchError((_) {}),
    );
    await _markRead(
      'community',
      _communityPrefix,
      _communityMsgPrefix,
      communityId,
      _communityPreviews,
      at: at,
      lastMessageId: lastMessageId,
      syncToServer: syncToServer,
    );
  }

  Future<void> _markRead(
    String roomKind,
    String prefix,
    String msgPrefix,
    String roomId,
    Map<String, SocialLatestPreview> cache, {
    DateTime? at,
    String? lastMessageId,
    bool syncToServer = true,
  }) async {
    if (roomId.isEmpty) return;
    _syncAccountScope();
    final startUid = _currentUserIdProvider()?.trim() ?? '';
    final memKey = _scopedRoomKey(prefix, roomId, userId: startUid);
    final memMsgKey = _scopedRoomKey(msgPrefix, roomId, userId: startUid);
    if (memKey == null || memMsgKey == null) return;
    final startGen = _accountGeneration;
    final preview = cache[roomId];
    final memPrev = _localLastReadMs[memKey] ?? 0;

    var stampMs = (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final previewMs = preview?.createdAtUtc.toUtc().millisecondsSinceEpoch ?? 0;
    if (previewMs > stampMs) {
      stampMs = previewMs;
    }
    if (memPrev > stampMs) {
      stampMs = memPrev;
    }

    final explicitMsgId = lastMessageId?.trim();
    final previewMsgId =
        (preview?.lastMessageId?.trim().isNotEmpty == true &&
                previewMs >= memPrev)
            ? preview!.lastMessageId!.trim()
            : null;
    final cleanMsgId = (explicitMsgId != null && explicitMsgId.isNotEmpty)
        ? explicitMsgId
        : previewMsgId;

    // Mutasi cache in-memory bersifat sinkron sebelum await agar navigasi cepat
    // keluar-masuk ruang obrolan langsung membaca kursor terbaru.
    _localLastReadMs[memKey] = stampMs;
    if (cleanMsgId != null) {
      _localLastReadMsgId[memMsgKey] = cleanMsgId;
    } else if (stampMs > memPrev) {
      _localLastReadMsgId.remove(memMsgKey);
    }

    if (preview != null && preview.hasUnread) {
      cache[roomId] = preview.copyWith(hasUnread: false);
      notifyListeners();
    }

    try {
      final prefs = await _prefsLoader();
      if (startGen != _accountGeneration ||
          (_currentUserIdProvider()?.trim() ?? '') != startUid) {
        return;
      }
      final prevPrefsMs = prefs.getInt(memKey) ?? 0;
      final nextMs = math.max(stampMs, prevPrefsMs);
      _localLastReadMs[memKey] = nextMs;
      stampMs = nextMs;
      await prefs.setInt(memKey, nextMs);
      if (cleanMsgId != null && stampMs >= prevPrefsMs) {
        _localLastReadMsgId[memMsgKey] = cleanMsgId;
        await prefs.setString(memMsgKey, cleanMsgId);
      } else if (cleanMsgId == null && stampMs > prevPrefsMs) {
        _localLastReadMsgId.remove(memMsgKey);
        await prefs.remove(memMsgKey);
      }
    } catch (_) {}

    final persistedMsgId = _localLastReadMsgId[memMsgKey] ?? cleanMsgId;
    if (syncToServer) {
      unawaited(
        _roomReadSyncer(
          roomKind: roomKind,
          roomId: roomId,
          lastReadAtUtc:
              DateTime.fromMillisecondsSinceEpoch(stampMs, isUtc: true),
          lastMessageId: persistedMsgId,
        ).catchError((_) {}),
      );
    }
  }

  /// Menjalankan 1 kueri ringan untuk memperbarui cuplikan pesan terakhir dan
  /// status titik belum dibaca pada tab Komunitas.
  Future<void> refresh() async {
    if (_refreshing) return;
    _syncAccountScope();
    final currentUserId = _currentUserIdProvider()?.trim() ?? '';
    if (currentUserId.isEmpty) return;

    final startGen = _accountGeneration;
    _refreshing = true;
    try {
      final rows = await _fetcher();
      if (startGen != _accountGeneration ||
          (_currentUserIdProvider()?.trim() ?? '') != currentUserId) {
        return;
      }
      final prefs = await _prefsLoader();
      if (startGen != _accountGeneration ||
          (_currentUserIdProvider()?.trim() ?? '') != currentUserId) {
        return;
      }
      final fallbackAccountCreatedAt = _accountCreatedAtProvider()?.toUtc();
      final nextCommunities = <String, SocialLatestPreview>{};

      for (final row in rows) {
        final roomKind = row['room_kind']?.toString() ?? '';
        final roomId = row['room_id']?.toString() ?? '';
        final msgId = row['message_id']?.toString() ?? '';
        final senderId = row['sender_id']?.toString() ?? '';
        final rawCreated = row['created_at']?.toString() ?? '';
        final createdAt = DateTime.tryParse(rawCreated)?.toUtc();
        if (roomKind != 'community' || roomId.isEmpty || createdAt == null) {
          continue;
        }

        final scopedTimeKey =
            _scopedRoomKey(_communityPrefix, roomId, userId: currentUserId);
        final scopedMsgKey =
            _scopedRoomKey(_communityMsgPrefix, roomId, userId: currentUserId);
        if (scopedTimeKey == null || scopedMsgKey == null) continue;
        final localMs = math.max(
          prefs.getInt(scopedTimeKey) ?? 0,
          _localLastReadMs[scopedTimeKey] ?? 0,
        );
        final serverReadAt =
            DateTime.tryParse(row['last_read_at']?.toString() ?? '')?.toUtc();
        final serverMs = serverReadAt?.millisecondsSinceEpoch ?? 0;
        final rawServerMsgId = row['last_read_message_id']?.toString().trim();
        final serverMsgId =
            (rawServerMsgId != null && rawServerMsgId.isNotEmpty)
                ? rawServerMsgId
                : null;
        final lastReadMs = math.max(localMs, serverMs);
        if (serverMs > localMs) {
          _localLastReadMs[scopedTimeKey] = lastReadMs;
          try {
            await prefs.setInt(scopedTimeKey, lastReadMs);
            if (serverMsgId != null) {
              _localLastReadMsgId[scopedMsgKey] = serverMsgId;
              await prefs.setString(scopedMsgKey, serverMsgId);
            } else {
              _localLastReadMsgId.remove(scopedMsgKey);
              await prefs.remove(scopedMsgKey);
            }
          } catch (_) {}
        }

        final joinedAt =
            DateTime.tryParse(row['joined_at']?.toString() ?? '')?.toUtc();
        final firstEnteredAt =
            DateTime.tryParse(row['first_entered_at']?.toString() ?? '')
                ?.toUtc();
        final rowAccountCreatedAt =
            DateTime.tryParse(row['account_created_at']?.toString() ?? '')
                ?.toUtc();
        final accountCreatedAt = rowAccountCreatedAt ?? fallbackAccountCreatedAt;
        final effectiveFloorMs = math.max(
          lastReadMs,
          math.max(
            accountCreatedAt?.millisecondsSinceEpoch ?? 0,
            math.max(
              joinedAt?.millisecondsSinceEpoch ?? 0,
              firstEnteredAt?.millisecondsSinceEpoch ?? 0,
            ),
          ),
        );

        final localMsgId = _localLastReadMsgId[scopedMsgKey] ??
            prefs.getString(scopedMsgKey);
        final alreadyReadById = msgId.isNotEmpty &&
            (msgId == localMsgId || msgId == serverMsgId);
        final hasUnread = senderId.isNotEmpty &&
            senderId != currentUserId &&
            !alreadyReadById &&
            createdAt.millisecondsSinceEpoch > effectiveFloorMs;

        final snippet = _resolveCommunitySnippet(row);
        nextCommunities[roomId] = SocialLatestPreview(
          roomKind: 'community',
          roomId: roomId,
          snippet: snippet,
          senderId: senderId,
          createdAtUtc: createdAt,
          hasUnread: hasUnread,
          lastMessageId: msgId.isNotEmpty ? msgId : null,
        );
      }

      if (startGen != _accountGeneration ||
          (_currentUserIdProvider()?.trim() ?? '') != currentUserId) {
        return;
      }

      for (final entry in _communityPreviews.entries) {
        final incoming = nextCommunities[entry.key];
        if (incoming != null &&
            entry.value.createdAtUtc.isAfter(incoming.createdAtUtc)) {
          nextCommunities[entry.key] = entry.value;
        }
      }

      _ownerUserId = currentUserId;
      _communityPreviews
        ..clear()
        ..addAll(nextCommunities);
      notifyListeners();
    } catch (_) {
      // Abaikan bila offline atau RPC belum aktif agar tab Sosial tetap mulus.
    } finally {
      if (startGen == _accountGeneration) {
        _refreshing = false;
      }
    }
  }

  static String resolveCommunitySnippetFromRow(Map<String, dynamic> row) {
    final sender = row['sender_name']?.toString().trim() ?? '';
    final prefix = sender.isNotEmpty ? '$sender: ' : '';
    if (row['is_deleted'] == true) return '${prefix}Pesan telah dihapus';
    final msgType = row['message_type']?.toString() ?? 'text';
    if (msgType == 'image') return '${prefix}Foto';
    if (msgType == 'video') return '${prefix}Video';
    final text = row['content']?.toString().trim() ?? '';
    if (text.isEmpty) return '${prefix}Pesan baru';
    return '$prefix$text';
  }

  String _resolveCommunitySnippet(Map<String, dynamic> row) =>
      resolveCommunitySnippetFromRow(row);

  void clear() {
    _accountGeneration++;
    _ownerUserId = null;
    _communityPreviews.clear();
    notifyListeners();
  }

  /// Mengosongkan seluruh cache unread & kursor baca di memori saat akun berganti,
  /// keluar, atau pendaftaran akun baru, serta membersihkan kunci lama tanpa userId.
  void clearForAccountChange({String? userId}) {
    unawaited(unsubscribeRealtime());
    _accountGeneration++;
    _ownerUserId = null;
    _communityPreviews.clear();
    _localLastReadMs.clear();
    _localLastReadMsgId.clear();
    _refreshing = false;
    notifyListeners();
    unawaited(_purgeUnscopedAndStaleUnreadCache(userId: userId));
  }

  Future<void> _purgeUnscopedAndStaleUnreadCache({String? userId}) async {
    try {
      final prefs = await _prefsLoader();
      final keysToRemove = prefs.getKeys().where((k) {
        if (k.startsWith(_communityPrefix) &&
            !k.startsWith('${_communityPrefix}u_')) {
          return true;
        }
        if (k.startsWith(_communityMsgPrefix) &&
            !k.startsWith('${_communityMsgPrefix}u_')) {
          return true;
        }
        if (k.contains('social_latest_unread')) {
          if (userId == null || userId.trim().isEmpty) return true;
          return k.contains(userId.trim()) || k.contains('_anon');
        }
        return false;
      }).toList(growable: false);
      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }
}

/// Format jam ringkas (`HH:mm` hari ini atau `dd/MM` hari sebelumnya).
String formatSocialTimeShort(DateTime utc) {
  final local = utc.toLocal();
  final now = DateTime.now();
  final sameDay = local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  if (sameDay) {
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
  final dd = local.day.toString().padLeft(2, '0');
  final mo = local.month.toString().padLeft(2, '0');
  return '$dd/$mo';
}
