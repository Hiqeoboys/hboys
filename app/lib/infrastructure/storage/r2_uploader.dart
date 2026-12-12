import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../api/hiqeo_backend_services.dart';
import 'media_url_normalizer.dart';

/// Jenis unggahan yang diizinkan `/v1/media/presign`.
enum R2Kind {
  avatar('avatar'),
  communityAvatar('community-avatar'),
  communityMedia('community-media');

  const R2Kind(this.wire);
  final String wire;
}

typedef R2PresignCall = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> body,
);
typedef R2PutCall = Future<int> Function(
  Uri url,
  Map<String, String> headers,
  Uint8List bytes,
);

/// Pembungkus ringan kompatibel untuk unggahan ke Cloudflare R2 lewat URL PUT
/// bertanda tangan dari Edge Function `r2-presign`.
class R2Uploader {
  R2Uploader({R2PresignCall? presign, R2PutCall? put})
      : _presign = presign ?? _defaultPresign,
        _put = put ?? _httpPut;

  static final R2Uploader instance = R2Uploader();

  final R2PresignCall _presign;
  final R2PutCall _put;

  /// Mengembalikan URL publik berkas. [communityId] wajib untuk jenis komunitas.
  Future<String> upload({
    required R2Kind kind,
    required Uint8List bytes,
    required String contentType,
    String? communityId,
  }) async {
    final grant = await _presign(<String, dynamic>{
      'kind': kind.wire,
      'contentType': contentType,
      'size': bytes.length,
      if (communityId != null) 'communityId': communityId,
    });
    final uploadUrl = grant['uploadUrl'] as String?;
    final rawPublicUrl = grant['publicUrl'] as String?;
    if (uploadUrl == null || rawPublicUrl == null) {
      throw StateError('Izin unggah media ditolak.');
    }
    if (MediaUrlNormalizer.isPresignedOrPrivateR2Url(rawPublicUrl)) {
      throw StateError('URL publik R2 tidak boleh memakai URL presigned.');
    }
    final publicUrl = MediaUrlNormalizer.normalize(rawPublicUrl);
    if (publicUrl == null || !publicUrl.startsWith('https://')) {
      throw StateError('URL publik R2 tidak valid.');
    }
    final headers = <String, String>{
      for (final e in ((grant['headers'] as Map?) ?? const {}).entries)
        e.key.toString(): e.value.toString(),
    };
    final status = await _put(Uri.parse(uploadUrl), headers, bytes);
    if (status < 200 || status >= 300) {
      throw StateError('Unggah media gagal (HTTP $status).');
    }
    return publicUrl;
  }

  static Future<Map<String, dynamic>> _defaultPresign(
    Map<String, dynamic> body,
  ) async {
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Masuk akun dan pastikan internet aktif.');
    }
    final bytes = (body['size'] as num?)?.toInt() ??
        (body['contentLength'] as num?)?.toInt() ??
        (body['bytes'] as num?)?.toInt() ??
        0;
    return HiqeoBackendServices.apiClient.postJson(
      '/v1/media/presign',
      body: <String, Object?>{
        'kind': body['kind']?.toString() ?? 'community-media',
        'contentType': body['contentType']?.toString() ?? 'image/webp',
        'bytes': bytes,
        if (body['communityId'] != null)
          'communityId': body['communityId'].toString(),
      },
    );
  }

  static Future<int> _httpPut(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async {
    final response = await http.put(url, headers: headers, body: bytes);
    return response.statusCode;
  }
}
