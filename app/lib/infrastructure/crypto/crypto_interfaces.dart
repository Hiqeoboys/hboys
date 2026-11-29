import 'dart:typed_data';

/// Antarmuka kriptografi untuk identitas perangkat dan penyimpanan rahasia.
abstract interface class IdentityService {
  /// Kunci publik perangkat ini (didaftarkan ke server untuk kompatibilitas profil).
  Future<Uint8List> publicKey();
}

/// Penyimpanan nilai rahasia. Implementasi produksi memakai keystore/Keychain;
/// tes memakai penyimpanan dalam memori.
abstract interface class SecretValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}
