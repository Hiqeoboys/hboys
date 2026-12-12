import 'package:flutter/foundation.dart';

import '../../../infrastructure/api/hiqeo_api_client.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';

@immutable
class JejakMediaAttachment {
  const JejakMediaAttachment({
    required this.objectKey,
    required this.publicUrl,
    required this.mediaType,
    required this.contentType,
    this.byteSize,
    this.width,
    this.height,
    this.durationSec,
    this.thumbnailUrl,
  });

  final String objectKey;
  final String publicUrl;
  final String mediaType;
  final String contentType;
  final int? byteSize;
  final int? width;
  final int? height;
  final int? durationSec;
  final String? thumbnailUrl;

  Map<String, Object?> toJson() => <String, Object?>{
        'objectKey': objectKey,
        'publicUrl': publicUrl,
        'mediaType': mediaType,
        'contentType': contentType,
        if (byteSize != null) 'byteSize': byteSize,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (durationSec != null) 'durationSec': durationSec,
        if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
      };

  factory JejakMediaAttachment.fromJson(Map<String, dynamic> m) =>
      JejakMediaAttachment(
        objectKey: m['object_key']?.toString() ?? m['objectKey']?.toString() ?? '',
        publicUrl: m['public_url']?.toString() ?? m['publicUrl']?.toString() ?? '',
        mediaType: m['media_type']?.toString() ?? m['mediaType']?.toString() ?? 'image',
        contentType: m['content_type']?.toString() ?? m['contentType']?.toString() ?? 'image/webp',
        byteSize: m['byte_size'] as int?,
        width: m['width'] as int?,
        height: m['height'] as int?,
        durationSec: m['duration_sec'] as int?,
        thumbnailUrl: m['thumbnail_url']?.toString(),
      );
}

@immutable
class JejakPost {
  const JejakPost({
    required this.id,
    required this.authorId,
    required this.caption,
    required this.visibility,
    required this.likesCount,
    required this.commentsCount,
    required this.viewerLiked,
    required this.createdAtUtc,
    this.authorUsername,
    this.authorFullName,
    this.authorAvatarUrl,
    this.authorHasPlusRim = false,
    this.authorIsOfficial = false,
    this.mountainId,
    this.mountainName,
    this.trailName,
    this.media = const <JejakMediaAttachment>[],
  });

  final String id;
  final String authorId;
  final String caption;
  final String visibility;
  final int likesCount;
  final int commentsCount;
  final bool viewerLiked;
  final DateTime createdAtUtc;
  final String? authorUsername;
  final String? authorFullName;
  final String? authorAvatarUrl;
  final bool authorHasPlusRim;
  final bool authorIsOfficial;
  final String? mountainId;
  final String? mountainName;
  final String? trailName;
  final List<JejakMediaAttachment> media;

  factory JejakPost.fromJson(Map<String, dynamic> m) {
    final rawMedia = m['media'];
    final media = rawMedia is List
        ? rawMedia
            .whereType<Map>()
            .map((e) => JejakMediaAttachment.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <JejakMediaAttachment>[];
    return JejakPost(
      id: m['id']?.toString() ?? '',
      authorId: m['author_id']?.toString() ?? '',
      caption: m['caption']?.toString() ?? '',
      visibility: m['visibility']?.toString() ?? 'public',
      likesCount: (m['likes_count'] as num?)?.toInt() ?? 0,
      commentsCount: (m['comments_count'] as num?)?.toInt() ?? 0,
      viewerLiked: m['viewer_liked'] == true,
      createdAtUtc:
          DateTime.tryParse(m['created_at']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      authorUsername: m['username']?.toString(),
      authorFullName: m['full_name']?.toString(),
      authorAvatarUrl: m['avatar_url']?.toString(),
      authorHasPlusRim: m['has_plus_rim'] == true,
      authorIsOfficial: m['is_official'] == true,
      mountainId: m['mountain_id']?.toString(),
      mountainName: m['mountain_name']?.toString(),
      trailName: m['trail_name']?.toString(),
      media: media,
    );
  }
}

@immutable
class JejakComment {
  const JejakComment({
    required this.id,
    required this.postId,
    required this.authorId,
    required this.content,
    required this.createdAtUtc,
    this.authorUsername,
    this.authorFullName,
    this.authorAvatarUrl,
    this.authorHasPlusRim = false,
  });

  final String id;
  final String postId;
  final String authorId;
  final String content;
  final DateTime createdAtUtc;
  final String? authorUsername;
  final String? authorFullName;
  final String? authorAvatarUrl;
  final bool authorHasPlusRim;

  factory JejakComment.fromJson(Map<String, dynamic> m) => JejakComment(
        id: m['id']?.toString() ?? '',
        postId: m['post_id']?.toString() ?? '',
        authorId: m['author_id']?.toString() ?? '',
        content: m['content']?.toString() ?? '',
        createdAtUtc:
            DateTime.tryParse(m['created_at']?.toString() ?? '')?.toUtc() ??
                DateTime.now().toUtc(),
        authorUsername: m['username']?.toString(),
        authorFullName: m['full_name']?.toString(),
        authorAvatarUrl: m['avatar_url']?.toString(),
        authorHasPlusRim: m['has_plus_rim'] == true,
      );
}

class JejakFeedPage {
  const JejakFeedPage({required this.items, this.nextCursor});
  final List<JejakPost> items;
  final String? nextCursor;
}

class JejakService {
  JejakService({HiqeoApiClient? api})
      : _api = api ?? HiqeoBackendServices.apiClient;

  final HiqeoApiClient _api;
  static final JejakService instance = JejakService();

  Future<JejakMediaAttachment> uploadMedia({
    required Uint8List bytes,
    required String contentType,
    required String mediaType,
    int? width,
    int? height,
    int? durationSec,
  }) async {
    final presign = await _api.postJson(
      '/v1/jejak/upload-url',
      body: <String, Object?>{
        'contentType': contentType,
        'bytes': bytes.length,
      },
    );
    final uploadUrl = presign['uploadUrl']?.toString() ?? '';
    final publicUrl = presign['publicUrl']?.toString() ?? '';
    final objectKey = presign['objectKey']?.toString() ?? '';
    final rawHeaders = presign['headers'] as Map? ?? const <String, dynamic>{};
    final headers = rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()));

    await _api.uploadBytesPut(
      uploadUrl: uploadUrl,
      bytes: bytes,
      headers: headers,
    );

    return JejakMediaAttachment(
      objectKey: objectKey,
      publicUrl: publicUrl,
      mediaType: mediaType,
      contentType: contentType,
      byteSize: bytes.length,
      width: width,
      height: height,
      durationSec: durationSec,
    );
  }

  Future<JejakPost> createPost({
    required String caption,
    String? mountainId,
    String? mountainName,
    String? trailName,
    String? hikeSessionId,
    String visibility = 'public',
    List<JejakMediaAttachment> media = const <JejakMediaAttachment>[],
  }) async {
    final res = await _api.postJson(
      '/v1/jejak/posts',
      body: <String, Object?>{
        'caption': caption,
        if (mountainId != null) 'mountainId': mountainId,
        if (mountainName != null) 'mountainName': mountainName,
        if (trailName != null) 'trailName': trailName,
        if (hikeSessionId != null) 'hikeSessionId': hikeSessionId,
        'visibility': visibility,
        'media': media.map((m) => m.toJson()).toList(growable: false),
      },
    );
    return JejakPost.fromJson(Map<String, dynamic>.from(res['post'] as Map));
  }

  Future<JejakFeedPage> fetchFeed({
    String? cursor,
    String? mountainId,
    String scope = 'all',
    int limit = 20,
  }) async {
    final res = await _api.getJson(
      '/v1/jejak/feed',
      query: <String, String>{
        'limit': '$limit',
        'scope': scope,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        if (mountainId != null && mountainId.isNotEmpty) 'mountainId': mountainId,
      },
      cacheKey: cursor == null ? 'jejak_feed_${scope}_${mountainId ?? 'all'}' : null,
      cacheTtl: const Duration(hours: 6),
    );
    final raw = res['items'] as List? ?? const <dynamic>[];
    return JejakFeedPage(
      items: raw
          .whereType<Map>()
          .map((e) => JejakPost.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
      nextCursor: res['nextCursor']?.toString(),
    );
  }

  Future<void> setLike(String postId, {required bool liked}) async {
    if (liked) {
      await _api.postJson('/v1/jejak/posts/$postId/like');
    } else {
      await _api.deleteJson('/v1/jejak/posts/$postId/like');
    }
  }

  Future<List<JejakComment>> fetchComments(String postId) async {
    final res = await _api.getJson('/v1/jejak/posts/$postId/comments');
    final raw = res['comments'] as List? ?? const <dynamic>[];
    return raw
        .whereType<Map>()
        .map((e) => JejakComment.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<JejakComment> addComment(String postId, String content) async {
    final res = await _api.postJson(
      '/v1/jejak/posts/$postId/comments',
      body: <String, Object?>{'content': content},
    );
    return JejakComment.fromJson(Map<String, dynamic>.from(res['comment'] as Map));
  }

  Future<void> reportPost(
    String postId, {
    required String reason,
    String? details,
  }) async {
    await _api.postJson(
      '/v1/jejak/posts/$postId/report',
      body: <String, Object?>{
        'reason': reason,
        if (details != null && details.isNotEmpty) 'details': details,
      },
    );
  }

  Future<void> deletePost(String postId) async {
    await _api.deleteJson('/v1/jejak/posts/$postId');
  }
}
