import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/auth/domain/auth_service.dart';
import 'package:nama_app/features/auth/domain/profile_repository.dart';

import '../support/account_fakes.dart';

final DateTime now = DateTime.utc(2027, 5, 1);
const AuthUser testUser = AuthUser(id: 'user-1', email: 'budi@example.com');
final Uint8List identityKey =
    Uint8List.fromList(List<int>.generate(32, (i) => i + 1));

UserProfile profileWith({Uint8List? key}) => UserProfile(
      userId: 'user-1',
      username: 'budi_99',
      publicKeyBase64: base64Encode(key ?? identityKey),
    );

class _Harness {
  _Harness({
    required this.auth,
    required this.profiles,
    required this.directory,
    required this.identity,
    required this.controller,
  });

  final FakeAuthService auth;
  final FakeProfileRepository profiles;
  final FakeKeyDirectory directory;
  final FakeIdentity identity;
  final AccountController controller;

  Future<void> dispose() async {
    controller.dispose();
    await auth.close();
  }
}

Future<_Harness> _buildHarness({
  bool signedIn = true,
  UserProfile? profile,
}) async {
  final auth = FakeAuthService(currentUser: signedIn ? testUser : null);
  final profiles = FakeProfileRepository()..current = profile;
  final directory = FakeKeyDirectory();
  final identity = FakeIdentity(identityKey);
  final controller = AccountController(
    authService: auth,
    profileRepository: profiles,
    keyDirectory: directory,
    identity: identity,
    clock: FakeClock(now),
  );
  controller.initialize();
  await pumpEventQueue();
  return _Harness(
    auth: auth,
    profiles: profiles,
    directory: directory,
    identity: identity,
    controller: controller,
  );
}

void main() {
  test('memuat profil untuk pengguna terautentikasi', () async {
    final h = await _buildHarness(profile: profileWith());

    expect(h.controller.profile?.username, 'budi_99');

    await h.dispose();
  });

  test('registrasi username menormalkan dan mendaftarkan kunci publik',
      () async {
    final h = await _buildHarness(profile: null);
    expect(h.controller.needsUsername, isTrue);

    await h.controller.registerUsername('  BudI_99 ');

    expect(h.profiles.registrations, hasLength(1));
    expect(h.profiles.registrations.single.username, 'budi_99');
    expect(
      h.profiles.registrations.single.publicKeyBase64,
      base64Encode(identityKey),
    );
    expect(h.controller.profile?.username, 'budi_99');
    expect(h.controller.needsUsername, isFalse);

    await h.dispose();
  });
}
