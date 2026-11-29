import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/features/plus/application/plus_controller.dart';
import 'package:nama_app/features/plus/domain/plus_entitlement.dart';
import 'package:nama_app/features/plus/domain/plus_remote_config.dart';
import 'package:nama_app/features/plus/domain/plus_repositories.dart';
import 'package:nama_app/features/plus/infrastructure/local_plus_stores.dart';

class _OfflineConfigRepo implements PlusRemoteConfigRepository {
  @override
  Future<PlusRemoteConfig> fetch({required DateTime fetchedAtUtc}) =>
      Future<PlusRemoteConfig>.error(const PlusConfigUnavailable('offline'));
}

class _NoopBilling implements PlusBillingRepository {
  @override
  Future<PlusBillingResult> purchase(String planId) async =>
      const PlusBillingResult.unavailable('offline');

  @override
  Future<PlusBillingResult> restore() async =>
      const PlusBillingResult.nothingToRestore();
}

class _RejectVerifier implements EntitlementVerifier {
  @override
  Future<EntitlementPayload?> verify(String token) async => null;
}

void main() {
  test(
      'PlusController menyimpan status Hiqeo Plus dari akun Supabase ke cache lokal untuk mode offline',
      () async {
    final now = DateTime.utc(2026, 11, 19);
    final accountPlusStore = InMemoryAccountPlusCacheStore();

    final onlineController = PlusController(
      configRepository: _OfflineConfigRepo(),
      configStore: InMemoryPlusConfigStore(),
      entitlementStore: InMemoryEntitlementLocalStore(),
      verifier: _RejectVerifier(),
      billing: _NoopBilling(),
      accountPlusStore: accountPlusStore,
      clock: FakeClock(now),
    );
    await onlineController.loadCached();
    expect(onlineController.hasPlus, isFalse);

    await onlineController.syncAccountPlus(
      userId: 'test-google-1',
      isPlus: true,
      planId: 'lifetime',
    );
    expect(onlineController.hasPlus, isTrue);
    expect(onlineController.access.lifetime, isTrue);

    // Cold restart aplikasi saat OFFLINE -> tetap Hiqeo Plus aktif dari cache!
    final offlineRestartController = PlusController(
      configRepository: _OfflineConfigRepo(),
      configStore: InMemoryPlusConfigStore(),
      entitlementStore: InMemoryEntitlementLocalStore(),
      verifier: _RejectVerifier(),
      billing: _NoopBilling(),
      accountPlusStore: accountPlusStore,
      clock: FakeClock(now.add(const Duration(days: 5))),
    );
    await offlineRestartController.loadCached();
    expect(offlineRestartController.hasPlus, isTrue);
    expect(offlineRestartController.access.lifetime, isTrue);
  });
}
