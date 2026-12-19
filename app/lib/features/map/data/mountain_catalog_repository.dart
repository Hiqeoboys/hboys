import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../plus/plus_dependencies.dart';
import '../application/offline_pack_service.dart';
import '../domain/mountain_pack.dart';
import '../domain/mountain_pack_data.dart';

/// Repository tunggal katalog paket gunung lokal (`assets/gpx`) yang
/// disinkronkan penuh dengan [OfflinePackService] untuk ubin peta offline Mapbox.
class MountainCatalogRepository extends ChangeNotifier {
  MountainCatalogRepository({
    SharedPreferences? prefs,
    OfflinePackService? offlineService,
    bool? mockOnline,
  })  : _prefs = prefs,
        _offlineService = offlineService,
        _mockOnline = mockOnline {
    _attachOfflineListener();
  }

  static MountainCatalogRepository? _instance;
  static MountainCatalogRepository get instance =>
      _instance ??= MountainCatalogRepository();

  @visibleForTesting
  static void setMockInstance(MountainCatalogRepository? mock) {
    _instance = mock;
  }

  static const String _downloadedKey = OfflinePackService.keyDownloadedIds;
  static const String _trailKeyPrefix = 'hiqeo_selected_trail_';

  SharedPreferences? _prefs;
  final OfflinePackService? _offlineService;
  bool? _mockOnline;
  List<MountainPack> _packs = <MountainPack>[];
  bool _isLoading = false;
  String? _error;
  final Map<String, double> _downloadProgress = <String, double>{};
  Future<List<MountainPack>>? _inFlightLoad;
  OfflinePackService? _listenedOfflineService;

  OfflinePackService get _effectiveOfflineService =>
      _offlineService ?? OfflinePackService.instance;

  void _attachOfflineListener() {
    final target = _effectiveOfflineService;
    if (identical(_listenedOfflineService, target)) return;
    _listenedOfflineService?.removeListener(_onOfflineServiceChanged);
    _listenedOfflineService = target;
    target.addListener(_onOfflineServiceChanged);
  }

  void _onOfflineServiceChanged() {
    if (_packs.isEmpty) return;
    unawaited(syncStatusesFromOfflineService());
  }

  /// Menyinkronkan status ringkasan daftar gunung dari state unduhan per-jalur
  /// pada [OfflinePackService] (termasuk unduhan yang berjalan di latar belakang).
  Future<void> syncStatusesFromOfflineService() async {
    if (_packs.isEmpty) return;
    final service = _effectiveOfflineService;
    final downloadedKeys = await service.getDownloadedPackIds();
    var changed = false;
    final nextPacks = <MountainPack>[];
    for (final pack in _packs) {
      final trailKeys = <String>[
        pack.id,
        for (final trail in pack.package.trails) trail.id,
      ];
      final hasDownloaded = trailKeys.any(
        (key) => downloadedKeys.contains(key) || service.isKnownDownloadedSync(key),
      );
      double? activeProgress;
      for (final key in trailKeys) {
        final task = service.getTaskState(key);
        if (task != null && task.isDownloadingOrPaused) {
          activeProgress = activeProgress == null
              ? task.fraction
              : (task.fraction > activeProgress ? task.fraction : activeProgress);
        }
      }

      MountainPack updated = pack;
      if (hasDownloaded) {
        if (!pack.isDownloaded || pack.progress != 1.0) {
          updated = pack.copyWith(
            status: MountainDownloadStatus.downloaded,
            progress: 1.0,
          );
          changed = true;
        }
      } else if (activeProgress != null) {
        if (!pack.isDownloading || (pack.progress - activeProgress).abs() >= 0.01) {
          updated = pack.copyWith(
            status: MountainDownloadStatus.downloading,
            progress: activeProgress,
          );
          changed = true;
        }
      } else if (pack.isDownloaded || pack.isDownloading) {
        updated = pack.copyWith(
          status: MountainDownloadStatus.notDownloaded,
          progress: 0.0,
        );
        changed = true;
      }
      nextPacks.add(updated);
    }
    if (changed) {
      _packs = nextPacks;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _listenedOfflineService?.removeListener(_onOfflineServiceChanged);
    _listenedOfflineService = null;
    super.dispose();
  }

  List<MountainPack> get packs => List.unmodifiable(_packs);
  bool get isLoading => _isLoading;
  String? get error => _error;

  Future<bool> isOnline() async {
    if (_mockOnline != null) return _mockOnline!;
    try {
      final results = await Connectivity().checkConnectivity();
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  void setMockOnline(bool? online) {
    _mockOnline = online;
    notifyListeners();
  }

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  Future<Set<String>> _readSyncedDownloadedIds(SharedPreferences prefs) async {
    _attachOfflineListener();
    final ids = (prefs.getStringList(_downloadedKey) ?? const <String>[]).toSet();
    final baseIds = <String>{
      for (final pack in MountainPackData.createDefaultPacks()) ...<String>[
        pack.id,
        for (final trail in pack.package.trails) trail.id,
      ],
      for (final key in prefs.getKeys())
        if (key.startsWith(OfflinePackService.keyStatusPrefix))
          key.substring(OfflinePackService.keyStatusPrefix.length),
    };
    for (final packId in baseIds) {
      final status = await _effectiveOfflineService.getStatus(
        packId,
        remoteVersion: 1,
      );
      if (status == MountainDownloadStatus.downloaded ||
          status == MountainDownloadStatus.updateAvailable) {
        ids.add(packId);
      } else if (prefs.getString('${OfflinePackService.keyStatusPrefix}$packId') ==
          MountainDownloadStatus.notDownloaded.name) {
        ids.remove(packId);
      }
    }
    return ids;
  }

  Future<void> _saveDownloadedIds(Set<String> ids) async {
    final prefs = await _getPrefs();
    await prefs.setStringList(_downloadedKey, ids.toList());
  }

  /// Memuat katalog gunung dari berkas GPX lokal (`assets/gpx`) sekaligus
  /// menyinkronkan status unduhan Mapbox Offline.
  Future<List<MountainPack>> loadPacks({bool forceRefresh = false}) {
    if (!forceRefresh && _inFlightLoad != null) {
      return _inFlightLoad!;
    }
    final future = _loadPacksInternal(forceRefresh: forceRefresh);
    _inFlightLoad = future;
    return future;
  }

  Future<List<MountainPack>> _loadPacksInternal({
    required bool forceRefresh,
  }) async {
    if (_packs.isEmpty || forceRefresh) {
      _isLoading = true;
      _error = null;
      notifyListeners();
    } else {
      _error = null;
    }

    try {
      final prefs = await _getPrefs();
      final downloaded = await _readSyncedDownloadedIds(prefs);

      // Pastikan status di OfflinePackService & SharedPreferences konsisten.
      for (final id in downloaded) {
        if (prefs.getString('${OfflinePackService.keyStatusPrefix}$id') == null) {
          await prefs.setString(
            '${OfflinePackService.keyStatusPrefix}$id',
            MountainDownloadStatus.downloaded.name,
          );
          await prefs.setDouble('${OfflinePackService.keyProgressPrefix}$id', 1.0);
        }
      }

      _packs = await MountainPackData.loadHydratedPacks(
        downloadedIds: downloaded,
        forceRefresh: forceRefresh,
      );

      // Terapkan progres unduhan yang sedang berjalan bila ada (per gunung maupun per jalur).
      final service = _effectiveOfflineService;
      _packs = _packs.map((p) {
        if (_downloadProgress.containsKey(p.id)) {
          final prog = _downloadProgress[p.id]!;
          return p.copyWith(
            status: prog >= 1.0
                ? MountainDownloadStatus.downloaded
                : MountainDownloadStatus.downloading,
            progress: prog,
          );
        }
        if (!p.isDownloaded) {
          for (final trail in p.package.trails) {
            final task = service.getTaskState(trail.id);
            if (task != null && task.isDownloadingOrPaused) {
              return p.copyWith(
                status: MountainDownloadStatus.downloading,
                progress: task.fraction,
              );
            }
          }
        }
        return p;
      }).toList();

      _isLoading = false;
      notifyListeners();
      return _packs;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('MountainCatalogRepository load failed: $e');
      }
      _isLoading = false;
      _error = 'Daftar gunung belum bisa dimuat saat ini. Coba muat ulang.';
      notifyListeners();
      return _packs;
    } finally {
      _inFlightLoad = null;
    }
  }

  /// Memulai unduhan ubin peta Mapbox Offline (khusus bounding box gunung
  /// terkait) dan berkas GPX lokal secara reaktif.
  Future<void> startDownload(
    String mountainId, {
    void Function(double progress)? onProgress,
    bool? hasPlusOverride,
  }) async {
    final effectiveHasPlus = hasPlusOverride ??
        (HiqeoBackendServices.isSignedIn && PlusDependencies.controller.hasPlus);
    final allowed = await _effectiveOfflineService.canDownloadMoreForPlan(
      hasPlus: effectiveHasPlus,
      packId: mountainId,
    );
    if (!allowed) {
      throw const OfflineMapLimitReachedException();
    }
    final online = await isOnline();
    if (!online) {
      throw StateError('Butuh internet untuk mengunduh');
    }

    final index = _packs.indexWhere((p) => p.id == mountainId);
    if (index < 0) return;
    final pack = _packs[index];

    _downloadProgress[mountainId] = 0.05;
    _packs[index] = pack.copyWith(
      status: MountainDownloadStatus.downloading,
      progress: 0.05,
    );
    notifyListeners();
    onProgress?.call(0.05);

    StreamSubscription<OfflineDownloadProgress>? sub;
    try {
      sub = _effectiveOfflineService.progressStream(mountainId).listen((event) {
        _downloadProgress[mountainId] = event.fraction;
        final curIdx = _packs.indexWhere((p) => p.id == mountainId);
        if (curIdx >= 0) {
          _packs[curIdx] = _packs[curIdx].copyWith(
            status: event.fraction >= 1.0
                ? MountainDownloadStatus.downloaded
                : MountainDownloadStatus.downloading,
            progress: event.fraction,
          );
          notifyListeners();
          onProgress?.call(event.fraction);
        }
      });

      await _effectiveOfflineService.startDownload(
        pack,
        ignoreMobileData: true,
        hasPlus: effectiveHasPlus,
      );
      await markDownloaded(mountainId);
    } catch (e) {
      _downloadProgress.remove(mountainId);
      final curIdx = _packs.indexWhere((p) => p.id == mountainId);
      if (curIdx >= 0) {
        _packs[curIdx] = _packs[curIdx].copyWith(
          status: MountainDownloadStatus.failed,
          failureReason: e.toString(),
        );
        notifyListeners();
      }
      rethrow;
    } finally {
      await sub?.cancel();
    }
  }

  /// Menandai gunung sudah terunduh di seluruh repo & preferences.
  Future<void> markDownloaded(String mountainId) async {
    final prefs = await _getPrefs();
    final downloaded = (prefs.getStringList(_downloadedKey) ?? const <String>[]).toSet();
    downloaded.add(mountainId);
    await _saveDownloadedIds(downloaded);
    await prefs.setString(
      '${OfflinePackService.keyStatusPrefix}$mountainId',
      MountainDownloadStatus.downloaded.name,
    );
    await prefs.setDouble('${OfflinePackService.keyProgressPrefix}$mountainId', 1.0);

    _downloadProgress.remove(mountainId);
    final idx = _packs.indexWhere((p) => p.id == mountainId);
    if (idx >= 0) {
      _packs[idx] = _packs[idx].copyWith(
        status: MountainDownloadStatus.downloaded,
        progress: 1.0,
      );
      notifyListeners();
    }
  }

  /// Menghapus status unduhan gunung agar daftar & halaman detail langsung sinkron.
  Future<void> markDeleted(String mountainId) async {
    final prefs = await _getPrefs();
    final downloaded = (prefs.getStringList(_downloadedKey) ?? const <String>[]).toSet();
    downloaded.remove(mountainId);
    await _saveDownloadedIds(downloaded);

    _downloadProgress.remove(mountainId);
    final idx = _packs.indexWhere((p) => p.id == mountainId);
    if (idx >= 0) {
      _packs[idx] = _packs[idx].copyWith(
        status: MountainDownloadStatus.notDownloaded,
        progress: 0.0,
      );
      notifyListeners();
    }
  }

  Future<String?> getLastSelectedTrailId(String mountainId) async {
    final prefs = await _getPrefs();
    return prefs.getString('$_trailKeyPrefix$mountainId');
  }

  Future<void> saveSelectedTrailId(String mountainId, String trailId) async {
    final prefs = await _getPrefs();
    await prefs.setString('$_trailKeyPrefix$mountainId', trailId);
  }
}
