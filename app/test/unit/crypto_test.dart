import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/infrastructure/crypto/crypto_interfaces.dart';
import 'package:nama_app/infrastructure/crypto/cryptography_identity_service.dart';

class MemorySecretStore implements SecretValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  group('CryptographyIdentityService', () {
    test('kunci publik tetap sama untuk penyimpanan yang sama', () async {
      final store = MemorySecretStore();
      final first = await CryptographyIdentityService(store: store).publicKey();
      final second =
          await CryptographyIdentityService(store: store).publicKey();
      expect(second, first);
    });

    test('kunci privat rusak diganti, bukan dipakai', () async {
      final store = MemorySecretStore();
      store.values['nama.crypto.x25519.private.v1'] = 'bukan-base64';
      final service = CryptographyIdentityService(store: store);

      final first = await service.publicKey();
      final second = await service.publicKey();

      expect(first.length, 32);
      expect(second, first);
      expect(store.values['nama.crypto.x25519.private.v1'], isNotNull);
    });
  });
}
