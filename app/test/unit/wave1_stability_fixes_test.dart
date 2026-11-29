import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/uuid_utils.dart';
import 'package:nama_app/infrastructure/cache/hiqeo_media_cache_service.dart';
import 'package:nama_app/infrastructure/storage/media_url_normalizer.dart';

void main() {
  group('Bug #2 - UUID Normalization', () {
    test('normalizeToUuid mengubah ID berprefiks sos-/invite_hike_ menjadi UUID kanonik stabil',
        () {
      const validUpper = 'D58FBE4E-1234-4111-8111-111111111111';
      expect(normalizeToUuid(validUpper), validUpper.toLowerCase());

      final sosNorm =
          normalizeToUuid('sos-d58fbe4e-1234-4111-8111-111111111111');
      final hikeNorm = normalizeToUuid('invite_hike_1732250000');
      expect(isValidUuid(sosNorm), isTrue);
      expect(isValidUuid(hikeNorm), isTrue);
      expect(
        normalizeToUuid('sos-d58fbe4e-1234-4111-8111-111111111111'),
        sosNorm,
      );
      expect(sosNorm, isNot(equals(hikeNorm)));
    });
  });

  group('Bug #4 - Android 16 Media URL Extraction, Proxy Fallback, & Cache', () {
    test(
        'MediaUrlNormalizer.extractR2ObjectKey mengekstrak key R2 publik & presigned dengan aman',
        () {
      expect(
        MediaUrlNormalizer.extractR2ObjectKey(
          'http://pub-abc123.r2.dev//avatars/u1.webp?v=123',
        ),
        'avatars/u1.webp',
      );
      expect(
        MediaUrlNormalizer.extractR2ObjectKey(
          'https://acct.r2.cloudflarestorage.com/hiqeo-media/community-media/c1/u1/img.webp?X-Amz-Signature=deadbeef',
        ),
        'community-media/c1/u1/img.webp',
      );
      expect(
        MediaUrlNormalizer.extractR2ObjectKey(
          'https://evil.example.com/avatars/../secret.txt',
        ),
        isNull,
      );
    });

    test(
        'HiqeoMediaCacheService fallback ke r2-presign proxy, bertahan offline, dan tidak men-cache error secara permanen',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('hiqeo_media_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final validWebp = Uint8List.fromList(<int>[
        0x52, 0x49, 0x46, 0x46, 0x20, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
        0x56, 0x50, 0x38, 0x20,
      ]);

      var directCalls = 0;
      var proxyShouldFail = true;
      var clockNow = DateTime.utc(2026, 11, 22, 7, 0);

      final service = HiqeoMediaCacheService(
        cacheDirResolver: () async => tempDir,
        nowUtc: () => clockNow,
        httpFetcher: (uri) async {
          directCalls++;
          throw const SocketException('r2.dev blocked by carrier DNS');
        },
        edgeProxyFetcher: (objectKey) async {
          if (proxyShouldFail) {
            return (statusCode: 503, bytes: Uint8List(0));
          }
          return (statusCode: 200, bytes: validWebp);
        },
      );

      const url =
          'https://pub-abc.r2.dev/community-avatars/c1111111-1111-4111-8111-111111111111.webp';

      // 1. Kegagalan sementara tidak di-cache ke disk dan memulih begitu cooldown di-clear / waktu maju.
      final firstAttempt = await service.resolveMediaFile(url);
      expect(firstAttempt, isNull);
      expect(directCalls, 1);

      proxyShouldFail = false;
      service.clearFailureCooldowns();

      // 2. Retry sukses lewat proxy dan tersimpan ke disk cache persisten.
      final recovered = await service.resolveMediaFile(url);
      expect(recovered, isNotNull);
      expect(recovered!.existsSync(), isTrue);
      expect(await recovered.readAsBytes(), validWebp);

      // 3. Permintaan berikutnya (mis. offline) hit cache disk tanpa memanggil jaringan lagi.
      final callsBeforeCacheHit = directCalls;
      final offlineHit = await service.resolveMediaFile(url);
      expect(offlineHit?.path, recovered.path);
      expect(directCalls, callsBeforeCacheHit);
    });
  });
}
