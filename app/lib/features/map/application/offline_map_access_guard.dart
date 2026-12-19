import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../plus/application/plus_controller.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/plus_dependencies.dart';
import '../data/mountain_catalog_repository.dart';
import '../domain/mountain_pack.dart';
import '../domain/mountain_pack_data.dart';
import 'offline_pack_service.dart';

/// Identitas aktif untuk penentuan hak akses peta offline (Plus, Free, atau Anonim).
@immutable
class OfflineMapIdentity {
  const OfflineMapIdentity({
    required this.userId,
    required this.isSignedIn,
    required this.isPlus,
  });

  final String? userId;
  final bool isSignedIn;
  final bool isPlus;

  /// Namespace penyimpanan slot peta offline: `user:<userId>` atau `guest`.
  String get scopeKey {
    final clean = userId?.trim();
    if (isSignedIn && clean != null && clean.isNotEmpty) {
      return 'user:$clean';
    }
    return 'guest';
  }
}

/// Hasil evaluasi pembukaan atau pengunduhan peta offline.
@immutable
class OfflineMapAccessDecision {
  const OfflineMapAccessDecision({
    required this.allowed,
    required this.identity,
    required this.targetRouteId,
    required this.targetRouteName,
    this.unlockedRouteId,
    this.unlockedRouteName,
    this.claimedSlotNow = false,
  });

  final bool allowed;
  final OfflineMapIdentity identity;
  final String targetRouteId;
  final String targetRouteName;
  final String? unlockedRouteId;
  final String? unlockedRouteName;
  final bool claimedSlotNow;

  bool get isSignedIn => identity.isSignedIn;
  bool get isPlus => identity.isPlus;
}

/// Penjaga hak akses terpusat untuk peta offline lintas akun (Plus, Free, Anonim).
///
/// Aturan:
/// 1. File peta di disk tidak pernah dihapus saat logout/ganti akun.
/// 2. Akun Plus selalu diizinkan membuka & mengunduh semua peta tanpa batas slot.
/// 3. Akun non-Plus (Free atau Anonim) hanya mendapat 1 slot peta offline aktif
///    (`unlockedOfflineRouteId`) yang ditentukan pada ketukan pertama user,
///    disimpan per identitas aktif (`user:<userId>` atau `guest`), dan direset
///    saat logout atau berganti akun.
class OfflineMapAccessGuard extends ChangeNotifier {
  OfflineMapAccessGuard({
    SharedPreferences? prefs,
    OfflinePackService? offlineService,
  })  : _prefs = prefs,
        _offlineService = offlineService;

  static OfflineMapAccessGuard? _instance;
  static OfflineMapAccessGuard get instance =>
      _instance ??= OfflineMapAccessGuard();

  @visibleForTesting
  static void setMockInstance(OfflineMapAccessGuard? mock) {
    _instance = mock;
  }

  static const String _slotKeyPrefix = 'hiqeo_unlocked_offline_route_v1_';
  static const String _slotNameKeyPrefix =
      'hiqeo_unlocked_offline_route_name_v1_';
  static const String _lastScopeKey = 'hiqeo_offline_guard_last_scope_v1';

  SharedPreferences? _prefs;
  final OfflinePackService? _offlineService;

  String? _loadedScopeKey;
  String? _unlockedRouteId;
  String? _unlockedRouteName;
  Set<String> _knownDownloadedIds = const <String>{};

  OfflinePackService get _effectiveOfflineService =>
      _offlineService ?? OfflinePackService.instance;

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  static String scopeKeyForUserId(String? userId) {
    final clean = userId?.trim();
    if (clean != null && clean.isNotEmpty) return 'user:$clean';
    return 'guest';
  }

  /// Menyelesaikan status identitas & tier aktif saat ini.
  /// Akun Anonim (`!isSignedIn`) tidak pernah berstatus Plus.
  static OfflineMapIdentity resolveIdentity({
    BuildContext? context,
    PlusController? plusController,
    String? userIdOverride,
    bool? isSignedInOverride,
    bool? hasPlusOverride,
  }) {
    final activeUserId = userIdOverride ?? ActiveAccountScope.currentUserId();
    final cleanUserId =
        activeUserId != null && activeUserId.trim().isNotEmpty
            ? activeUserId.trim()
            : null;
    final isSignedIn = isSignedInOverride ??
        (cleanUserId != null || HiqeoBackendServices.isSignedIn);

    if (!isSignedIn) {
      return const OfflineMapIdentity(
        userId: null,
        isSignedIn: false,
        isPlus: false,
      );
    }

    final bool isPlus;
    if (hasPlusOverride != null) {
      isPlus = hasPlusOverride;
    } else {
      final plus = plusController ??
          (context != null ? PlusScope.maybeOf(context) : null) ??
          PlusDependencies.controller;
      final grantUid = plus.accountUserId?.trim();
      final matchesUser =
          grantUid == null || grantUid.isEmpty || grantUid == cleanUserId;
      isPlus = plus.hasPlus && matchesUser;
    }

    return OfflineMapIdentity(
      userId: cleanUserId,
      isSignedIn: true,
      isPlus: isPlus,
    );
  }

  /// Membaca slot aktif untuk [scopeKey] secara sinkron dari cache memori.
  String? unlockedRouteIdSync(String scopeKey) =>
      _loadedScopeKey == scopeKey ? _unlockedRouteId : null;

  /// Membaca nama jalur slot aktif secara sinkron dari cache memori.
  String? unlockedRouteNameSync(String scopeKey) =>
      _loadedScopeKey == scopeKey ? _unlockedRouteName : null;

  /// Memuat slot tersimpan dari local storage untuk identitas aktif saat ini.
  Future<void> ensureLoaded({
    OfflineMapIdentity? identity,
    Set<String>? downloadedIdsOverride,
  }) async {
    final resolved = identity ?? resolveIdentity();
    final scopeKey = resolved.scopeKey;
    final prefs = await _getPrefs();
    final downloaded = downloadedIdsOverride ??
        await _effectiveOfflineService.getDownloadedPackIds();

    var storedId = prefs.getString('$_slotKeyPrefix$scopeKey')?.trim();
    var storedName = prefs.getString('$_slotNameKeyPrefix$scopeKey')?.trim();
    if (storedId != null && storedId.isEmpty) storedId = null;
    if (storedName != null && storedName.isEmpty) storedName = null;

    // Jika jalur pada slot aktif sudah dihapus dari disk, kosongkan slot.
    if (storedId != null && !downloaded.contains(storedId)) {
      storedId = null;
      storedName = null;
      await prefs.remove('$_slotKeyPrefix$scopeKey');
      await prefs.remove('$_slotNameKeyPrefix$scopeKey');
    }

    await prefs.setString(_lastScopeKey, scopeKey);

    final changed = _loadedScopeKey != scopeKey ||
        _unlockedRouteId != storedId ||
        _unlockedRouteName != storedName ||
        !setEquals(_knownDownloadedIds, downloaded);

    _loadedScopeKey = scopeKey;
    _unlockedRouteId = storedId;
    _unlockedRouteName = storedName;
    _knownDownloadedIds = Set<String>.unmodifiable(downloaded);

    if (changed) notifyListeners();
  }

  /// Mengecek secara sinkron apakah sebuah jalur terunduh sedang terkunci bagi [identity].
  bool isRouteLockedSync({
    required String routeId,
    required bool isDownloaded,
    required OfflineMapIdentity identity,
  }) {
    if (identity.isPlus || !isDownloaded) return false;
    final unlocked = unlockedRouteIdSync(identity.scopeKey);
    if (unlocked == null || unlocked.isEmpty) return false;
    return unlocked != routeId;
  }

  /// Mengecek secara sinkron apakah kartu gunung di daftar peta berstatus terkunci.
  ///
  /// Bernilai `true` hanya bila gunung sudah terunduh, user bukan Plus, slot aktif
  /// sudah dipilih pada jalur lain, dan tidak ada satu pun jalur milik gunung ini
  /// yang menempati slot terbuka.
  bool isMountainLockedSync({
    required MountainPack pack,
    required OfflineMapIdentity identity,
  }) {
    if (identity.isPlus) return false;
    if (!pack.isDownloaded && !pack.isUpdateAvailable) return false;
    final unlocked = unlockedRouteIdSync(identity.scopeKey);
    if (unlocked == null || unlocked.isEmpty) return false;
    if (pack.id == unlocked) return false;
    for (final trail in pack.package.trails) {
      if (trail.id == unlocked) return false;
    }
    return true;
  }

  /// Mengevaluasi ketukan user untuk membuka peta offline jalur [routeId].
  ///
  /// - Plus: selalu diizinkan.
  /// - Non-Plus (Free/Anonim):
  ///   - Bila slot kosong, ketukan pertama langsung mengunci slot ke [routeId]
  ///     dan mengizinkan peta dibuka.
  ///   - Bila slot sama dengan [routeId], tetap diizinkan.
  ///   - Bila slot berisi jalur lain, pembukaan diblokir dan mengembalikan nama
  ///     jalur aktif untuk ditampilkan di sheet gating.
  Future<OfflineMapAccessDecision> evaluateOpen({
    required String routeId,
    required String routeName,
    required OfflineMapIdentity identity,
    Set<String>? downloadedIdsOverride,
  }) async {
    if (identity.isPlus) {
      return OfflineMapAccessDecision(
        allowed: true,
        identity: identity,
        targetRouteId: routeId,
        targetRouteName: routeName,
      );
    }

    final prefs = await _getPrefs();
    final scopeKey = identity.scopeKey;
    final downloaded = downloadedIdsOverride ??
        await _effectiveOfflineService.getDownloadedPackIds();
    _knownDownloadedIds = Set<String>.unmodifiable(downloaded);

    var unlockedId = prefs.getString('$_slotKeyPrefix$scopeKey')?.trim();
    var unlockedName = prefs.getString('$_slotNameKeyPrefix$scopeKey')?.trim();
    if (unlockedId != null && unlockedId.isEmpty) unlockedId = null;
    if (unlockedName != null && unlockedName.isEmpty) unlockedName = null;

    if (unlockedId != null && !downloaded.contains(unlockedId)) {
      unlockedId = null;
      unlockedName = null;
      await prefs.remove('$_slotKeyPrefix$scopeKey');
      await prefs.remove('$_slotNameKeyPrefix$scopeKey');
    }

    if (unlockedId == null) {
      final cleanName = routeName.trim().isNotEmpty
          ? routeName.trim()
          : resolveRouteDisplayName(routeId);
      await _persistSlot(
        prefs: prefs,
        scopeKey: scopeKey,
        routeId: routeId,
        routeName: cleanName,
      );
      return OfflineMapAccessDecision(
        allowed: true,
        identity: identity,
        targetRouteId: routeId,
        targetRouteName: cleanName,
        unlockedRouteId: routeId,
        unlockedRouteName: cleanName,
        claimedSlotNow: true,
      );
    }

    if (unlockedId == routeId) {
      final resolvedName = unlockedName ?? resolveRouteDisplayName(unlockedId);
      _syncMemory(
        scopeKey: scopeKey,
        routeId: unlockedId,
        routeName: resolvedName,
      );
      return OfflineMapAccessDecision(
        allowed: true,
        identity: identity,
        targetRouteId: routeId,
        targetRouteName: routeName,
        unlockedRouteId: unlockedId,
        unlockedRouteName: resolvedName,
      );
    }

    final activeName = unlockedName ?? resolveRouteDisplayName(unlockedId);
    _syncMemory(
      scopeKey: scopeKey,
      routeId: unlockedId,
      routeName: activeName,
    );
    return OfflineMapAccessDecision(
      allowed: false,
      identity: identity,
      targetRouteId: routeId,
      targetRouteName: routeName,
      unlockedRouteId: unlockedId,
      unlockedRouteName: activeName,
    );
  }

  /// Mengevaluasi izin pengunduhan jalur baru [routeId] untuk [identity].
  ///
  /// Konsisten dengan aturan pembukaan: jika Free/Anonim sudah memiliki
  /// `unlockedOfflineRouteId` aktif atau peta terunduh/berjalan lain, unduhan
  /// jalur berbeda diblokir dengan detail jalur aktif untuk sheet gating.
  Future<OfflineMapAccessDecision> evaluateDownload({
    required String routeId,
    required String routeName,
    required OfflineMapIdentity identity,
    Set<String>? occupiedIdsOverride,
  }) async {
    if (identity.isPlus) {
      return OfflineMapAccessDecision(
        allowed: true,
        identity: identity,
        targetRouteId: routeId,
        targetRouteName: routeName,
      );
    }

    final prefs = await _getPrefs();
    final scopeKey = identity.scopeKey;
    final occupied = occupiedIdsOverride ??
        await _effectiveOfflineService.getOccupiedPackIds();

    var unlockedId = prefs.getString('$_slotKeyPrefix$scopeKey')?.trim();
    var unlockedName = prefs.getString('$_slotNameKeyPrefix$scopeKey')?.trim();
    if (unlockedId != null && unlockedId.isEmpty) unlockedId = null;
    if (unlockedName != null && unlockedName.isEmpty) unlockedName = null;

    if (unlockedId != null && !occupied.contains(unlockedId)) {
      unlockedId = null;
      unlockedName = null;
      await prefs.remove('$_slotKeyPrefix$scopeKey');
      await prefs.remove('$_slotNameKeyPrefix$scopeKey');
    }

    if (unlockedId != null && unlockedId != routeId) {
      final activeName = unlockedName ?? resolveRouteDisplayName(unlockedId);
      _syncMemory(
        scopeKey: scopeKey,
        routeId: unlockedId,
        routeName: activeName,
      );
      return OfflineMapAccessDecision(
        allowed: false,
        identity: identity,
        targetRouteId: routeId,
        targetRouteName: routeName,
        unlockedRouteId: unlockedId,
        unlockedRouteName: activeName,
      );
    }

    final otherOccupied =
        occupied.where((id) => id != routeId).toList(growable: false);
    if (otherOccupied.isNotEmpty) {
      final blockerId = unlockedId ?? otherOccupied.first;
      final blockerName =
          (blockerId == unlockedId ? unlockedName : null) ??
              resolveRouteDisplayName(blockerId);
      return OfflineMapAccessDecision(
        allowed: false,
        identity: identity,
        targetRouteId: routeId,
        targetRouteName: routeName,
        unlockedRouteId: blockerId,
        unlockedRouteName: blockerName,
      );
    }

    return OfflineMapAccessDecision(
      allowed: true,
      identity: identity,
      targetRouteId: routeId,
      targetRouteName: routeName,
      unlockedRouteId: unlockedId,
      unlockedRouteName: unlockedName,
    );
  }

  /// Mereset slot peta offline saat logout, hapus akun, atau pindah antar akun.
  /// File peta di disk tidak disentuh sama sekali.
  Future<void> resetForAccountChange({
    String? nextUserId,
    String? previousUserId,
  }) async {
    final prefs = await _getPrefs();
    final scopesToClear = <String>{
      'guest',
      if (previousUserId != null && previousUserId.trim().isNotEmpty)
        scopeKeyForUserId(previousUserId),
      if (nextUserId != null && nextUserId.trim().isNotEmpty)
        scopeKeyForUserId(nextUserId),
    };
    for (final scope in scopesToClear) {
      await prefs.remove('$_slotKeyPrefix$scope');
      await prefs.remove('$_slotNameKeyPrefix$scope');
    }
    final nextScope = scopeKeyForUserId(nextUserId);
    await prefs.setString(_lastScopeKey, nextScope);
    _loadedScopeKey = nextScope;
    _unlockedRouteId = null;
    _unlockedRouteName = null;
    notifyListeners();
  }

  /// Dipanggil saat transisi dari sesi tamu (anonim) ke sesi login akun.
  ///
  /// Jika sebelumnya perangkat sedang dalam mode `guest`, slot `guest` dibersihkan
  /// dan slot akun tujuan juga dimulai bersih. Jika cold-start di akun yang sama,
  /// slot tersimpan akun tetap dipertahankan.
  Future<void> syncScopeOnSignIn(String userId) async {
    final prefs = await _getPrefs();
    final nextScope = scopeKeyForUserId(userId);
    final lastScope = prefs.getString(_lastScopeKey);
    if (lastScope != null && lastScope != nextScope) {
      await prefs.remove('$_slotKeyPrefix$lastScope');
      await prefs.remove('$_slotNameKeyPrefix$lastScope');
      await prefs.remove('$_slotKeyPrefix$nextScope');
      await prefs.remove('$_slotNameKeyPrefix$nextScope');
      _loadedScopeKey = nextScope;
      _unlockedRouteId = null;
      _unlockedRouteName = null;
    }
    await prefs.setString(_lastScopeKey, nextScope);
    await ensureLoaded(
      identity: OfflineMapIdentity(
        userId: userId,
        isSignedIn: true,
        isPlus: false,
      ),
    );
  }

  /// Mengosongkan slot aktif apabila jalur terkait dihapus dari perangkat.
  Future<void> onRouteDeleted(String routeId) async {
    final prefs = await _getPrefs();
    var changed = false;
    final keys = prefs.getKeys().toList(growable: false);
    for (final key in keys) {
      if (!key.startsWith(_slotKeyPrefix)) continue;
      if (prefs.getString(key) == routeId) {
        final scope = key.substring(_slotKeyPrefix.length);
        await prefs.remove(key);
        await prefs.remove('$_slotNameKeyPrefix$scope');
        if (_loadedScopeKey == scope && _unlockedRouteId == routeId) {
          _unlockedRouteId = null;
          _unlockedRouteName = null;
        }
        changed = true;
      }
    }
    if (_unlockedRouteId == routeId) {
      _unlockedRouteId = null;
      _unlockedRouteName = null;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  Future<void> _persistSlot({
    required SharedPreferences prefs,
    required String scopeKey,
    required String routeId,
    required String routeName,
  }) async {
    await prefs.setString('$_slotKeyPrefix$scopeKey', routeId);
    await prefs.setString('$_slotNameKeyPrefix$scopeKey', routeName);
    await prefs.setString(_lastScopeKey, scopeKey);
    _syncMemory(scopeKey: scopeKey, routeId: routeId, routeName: routeName);
  }

  void _syncMemory({
    required String scopeKey,
    required String? routeId,
    required String? routeName,
  }) {
    final changed = _loadedScopeKey != scopeKey ||
        _unlockedRouteId != routeId ||
        _unlockedRouteName != routeName;
    _loadedScopeKey = scopeKey;
    _unlockedRouteId = routeId;
    _unlockedRouteName = routeName;
    if (changed) notifyListeners();
  }

  /// Menyusun nama jalur ramah baca untuk pesan gating kontekstual.
  static String formatRouteDisplayName({
    required String mountainName,
    String? trailName,
  }) {
    final m = mountainName.trim();
    final t = trailName?.trim();
    if (t != null && t.isNotEmpty) {
      if (m.isEmpty) return t;
      return '$m · $t';
    }
    return m.isNotEmpty ? m : 'jalur tersimpan';
  }

  /// Mencari nama ramah baca dari katalog lokal bila hanya tersedia [routeId].
  static String resolveRouteDisplayName(String routeId) {
    final clean = routeId.trim();
    if (clean.isEmpty) return 'jalur tersimpan';

    final repoPacks = MountainCatalogRepository.instance.packs;
    final packs = repoPacks.isNotEmpty
        ? repoPacks
        : MountainPackData.createDefaultPacks();
    for (final pack in packs) {
      if (pack.id == clean) return pack.name;
      for (final trail in pack.package.trails) {
        if (trail.id == clean) {
          return formatRouteDisplayName(
            mountainName: pack.name,
            trailName: trail.name,
          );
        }
      }
    }
    return clean.replaceAll('_', ' ');
  }
}
