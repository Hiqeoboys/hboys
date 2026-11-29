import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'crypto_interfaces.dart';

/// Identitas perangkat X25519 ringan untuk kompatibilitas pendaftaran profil.
class CryptographyIdentityService implements IdentityService {
  CryptographyIdentityService({
    required SecretValueStore store,
    X25519? keyExchange,
  })  : _store = store,
        _x25519 = keyExchange ?? X25519();

  static const String _privateKeyStorageKey = 'nama.crypto.x25519.private.v1';

  final SecretValueStore _store;
  final X25519 _x25519;

  Future<SimpleKeyPair>? _keyPair;
  Future<Uint8List>? _publicKeyFuture;

  @override
  Future<Uint8List> publicKey() async {
    return _publicKeyFuture ??= _extractPublicKey();
  }

  Future<Uint8List> _extractPublicKey() async {
    final pair = await _loadOrCreateKeyPair();
    final public = await pair.extractPublicKey();
    return Uint8List.fromList(public.bytes);
  }

  Future<SimpleKeyPair> _loadOrCreateKeyPair() {
    return _keyPair ??= _loadOrCreateKeyPairOnce();
  }

  Future<SimpleKeyPair> _loadOrCreateKeyPairOnce() async {
    final stored = await _store.read(_privateKeyStorageKey);
    if (stored != null) {
      try {
        final bytes = base64Decode(stored);
        if (bytes.length == 32) {
          return await _x25519.newKeyPairFromSeed(bytes);
        }
      } on FormatException {
        // Nilai rusak dihapus dan diganti.
      }
      await _store.delete(_privateKeyStorageKey);
    }
    final pair = await _x25519.newKeyPair();
    final privateBytes = await pair.extractPrivateKeyBytes();
    await _store.write(
      _privateKeyStorageKey,
      base64Encode(privateBytes),
    );
    return pair;
  }
}
