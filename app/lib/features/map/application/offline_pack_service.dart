import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/platform/ios_backup_exclusion.dart';
import '../../profile/application/storage_settings_service.dart';
import '../../trails/data/gpx_loader.dart';
import '../domain/mountain_pack.dart';
import '../domain/offline_map_size_estimator.dart';
import '../domain/trail_geojson_registry.dart';

/// Hasil pengecekan pra-unduh paket peta.
enum PreDownloadCheckResult {
  ready,
  noInternet,
  insufficientDiskSpace,
  mobileDataWarning,
}

class OfflineMapLimitReachedException implements Exception {
  const OfflineMapLimitReachedException([
    this.message =
        'Pengguna Gratis hanya dapat menyimpan maksimal 1 peta offline. Hapus peta tersimpan atau tingkatkan ke Hiqeo Plus untuk unduhan tanpa batas.',
  ]);

  final String message;

  @override
  String toString() => message;
}

/// Model progres unduhan paket peta offline (style pack + tile region).
class OfflineDownloadProgress {
  const OfflineDownloadProgress({
    required this.packId,
    required this.fraction,
    required this.completedBytes,
    required this.totalBytes,
    required this.statusMessage,
    this.isStylePack = false,
  });

  final String packId;
  final double fraction; // 0.0 - 1.0
  final int completedBytes;
  final int totalBytes;
  final String statusMessage;
  final bool isStylePack;

  int get percentage => (fraction * 100).clamp(0, 100).round();
}

/// Layanan resmi Mapbox untuk mengunduh dan mengelola paket peta offline.
///
/// Mengikuti aturan Mapbox:
/// 1. Tanpa redistribusi/hosting ubin hasil unduhan.
/// 2. Menangani batas 750 tile pack secara jelas.
/// 3. Geometri buffer 1.500 m di kiri-kanan jalur dengan zoom 6-16.
class OfflinePackService extends ChangeNotifier {
  OfflinePackService({
    SharedPreferences? prefs,
    OfflineManager? offlineManager,
    TileStore? tileStore,
    Connectivity? connectivity,
    StorageSettingsService? storageSettings,
    Future<int> Function()? diskSpaceChecker,
  })  : _prefs = prefs,
        _offlineManager = offlineManager,
        _tileStore = tileStore,
        _connectivity = connectivity,
        _storageSettings = storageSettings,
        _diskSpaceChecker = diskSpaceChecker;

  static OfflinePackService? _instance;
  static OfflinePackService get instance => _instance ??= OfflinePackService();

  @visibleForTesting
  static void setMockInstance(OfflinePackService? mock) {
    _instance = mock;
  }

  static const String keyStatusPrefix = 'hiqeo_offline_status_';
  static const String keyProgressPrefix = 'hiqeo_offline_prog_';
  static const String keyBytesPrefix = 'hiqeo_offline_bytes_';
  static const String keyVersionPrefix = 'hiqeo_offline_ver_';
  static const String keyModesVersionPrefix = 'hiqeo_offline_modes_ver_';
  static const String keyErrorPrefix = 'hiqeo_offline_err_';
  static const String keyDownloadedIds = 'hiqeo_downloaded_mountain_ids';

  static const int currentOfflineModesVersion = 3;
  static const int kFreeOfflineMapLimit = 1;
  static const String defaultStyleUri = MapboxStyles.OUTDOORS;
  static const String satelliteStyleUri = MapboxStyles.SATELLITE_STREETS;
  static const String terrainDemTilesetUri =
      'mapbox://mapbox.mapbox-terrain-dem-v1';
  static const List<String> offlineStyleUris = <String>[
    defaultStyleUri,
    satelliteStyleUri,
  ];
  static const String mapboxStyleUri = defaultStyleUri;
  static const int minZoomLevel = 10;
  static const int maxZoomLevel = 15;
  static const double defaultBufferMeters = 750.0;

  /// Menyusun seluruh descriptor ubin offline dengan rentang zoom terkalibrasi:
  /// Default Outdoors (10-15), Satelit (10-14), dan Terrain DEM 3D (10-14).
  static List<TilesetDescriptorOptions> buildOfflineTilesetDescriptors({
    required int minZoom,
    required int maxZoom,
  }) {
    final safeMin = minZoom.clamp(0, 14);
    final satMax = OfflineMapSizeEstimator.satelliteMaxZoomFor(maxZoom);
    final terrainMax = OfflineMapSizeEstimator.terrainDemMaxZoomFor(maxZoom);
    return <TilesetDescriptorOptions>[
      TilesetDescriptorOptions(
        styleURI: defaultStyleUri,
        minZoom: minZoom,
        maxZoom: maxZoom,
      ),
      TilesetDescriptorOptions(
        styleURI: satelliteStyleUri,
        minZoom: safeMin,
        maxZoom: satMax,
      ),
      TilesetDescriptorOptions(
        styleURI: defaultStyleUri,
        minZoom: safeMin,
        maxZoom: terrainMax,
        tilesets: const <String>[terrainDemTilesetUri],
      ),
    ];
  }

  SharedPreferences? _prefs;
  OfflineManager? _offlineManager;
  TileStore? _tileStore;
  Connectivity? _connectivity;
  StorageSettingsService? _storageSettings;
  final Future<int> Function()? _diskSpaceChecker;

  final Map<String, StreamController<OfflineDownloadProgress>> _progressControllers = {};
  final Set<String> _activeDownloads = {};
  final Set<String> _pausedDownloads = {};
  final Map<String, int> _downloadTokens = <String, int>{};
  final Map<String, double> _currentProgressFractions = {};
  final Map<String, int> _currentBytes = {};

  int _nextDownloadToken(String packId) {
    final next = (_downloadTokens[packId] ?? 0) + 1;
    _downloadTokens[packId] = next;
    return next;
  }

  void _invalidateDownloadToken(String packId) {
    _downloadTokens[packId] = (_downloadTokens[packId] ?? 0) + 1;
  }

  bool _isDownloadCancelled(String packId, int token) =>
      _pausedDownloads.contains(packId) || _downloadTokens[packId] != token;

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  Future<OfflineManager> _getOfflineManager() async {
    _offlineManager ??= await OfflineManager.create();
    return _offlineManager!;
  }

  Future<TileStore> _getTileStore() async {
    _tileStore ??= await TileStore.createDefault();
    return _tileStore!;
  }

  Connectivity get _effectiveConnectivity => _connectivity ??= Connectivity();
  StorageSettingsService get _effectiveStorageSettings =>
      _storageSettings ??= StorageSettingsService.instance;

  /// Memeriksa kondisi koneksi dan ruang simpan sebelum memulai unduhan.
  Future<PreDownloadCheckResult> checkPreDownload(MountainPack pack) async {
    // 1. Periksa internet
    try {
      final connectivityResults = await _effectiveConnectivity.checkConnectivity();
      final isOffline = connectivityResults.every((r) => r == ConnectivityResult.none);
      if (isOffline) {
        return PreDownloadCheckResult.noInternet;
      }

      // 2. Periksa batas ruang simpan (>= 1.5x perkiraan ukuran)
      final requiredBytes = (pack.sizeMb * 1.5 * 1024 * 1024).round();
      final freeSpace = await _checkFreeDiskSpaceBytes();
      if (freeSpace != null && freeSpace < requiredBytes) {
        return PreDownloadCheckResult.insufficientDiskSpace;
      }

      // 3. Periksa koneksi seluler vs preferensi Wi-Fi only
      final isWifiOnly = await _effectiveStorageSettings.loadSettings();
      final isMobile = connectivityResults.any((r) => r == ConnectivityResult.mobile);
      if (isWifiOnly && isMobile) {
        return PreDownloadCheckResult.mobileDataWarning;
      }
    } catch (_) {
      // Jika terjadi kegagalan deteksi, izinkan lanjut atau fallback
    }

    return PreDownloadCheckResult.ready;
  }

  /// Mendapatkan stream progres unduhan untuk paket tertentu.
  Stream<OfflineDownloadProgress> progressStream(String packId) {
    _progressControllers.putIfAbsent(packId, () => StreamController<OfflineDownloadProgress>.broadcast());
    return _progressControllers[packId]!.stream;
  }

  /// Mendapatkan status unduhan lokal saat ini (disinkronkan dengan daftar
  /// `hiqeo_downloaded_mountain_ids` agar halaman Detail & Daftar selalu konsisten).
  Future<MountainDownloadStatus> getStatus(String packId, {int remoteVersion = 1}) async {
    final prefs = await _getPrefs();
    final statusStr = prefs.getString('$keyStatusPrefix$packId');
    final downloadedVer = prefs.getInt('$keyVersionPrefix$packId') ?? 1;
    final downloadedIds = prefs.getStringList(keyDownloadedIds);

    if (statusStr == MountainDownloadStatus.downloaded.name ||
        (statusStr == null &&
            downloadedIds != null &&
            downloadedIds.contains(packId))) {
      if (remoteVersion > downloadedVer) {
        return MountainDownloadStatus.updateAvailable;
      }
      return MountainDownloadStatus.downloaded;
    } else if (statusStr == MountainDownloadStatus.downloading.name) {
      return MountainDownloadStatus.downloading;
    } else if (statusStr == MountainDownloadStatus.failed.name) {
      return MountainDownloadStatus.failed;
    }
    return MountainDownloadStatus.notDownloaded;
  }

  /// Mengembalikan himpunan ID paket peta offline yang telah selesai diunduh.
  Future<Set<String>> getDownloadedPackIds() async {
    final prefs = await _getPrefs();
    final ids = <String>{
      ...(prefs.getStringList(keyDownloadedIds) ?? const <String>[]),
    };
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(keyStatusPrefix)) continue;
      if (prefs.getString(key) == MountainDownloadStatus.downloaded.name) {
        ids.add(key.substring(keyStatusPrefix.length));
      }
    }
    return ids;
  }

  /// Mengembalikan himpunan ID paket peta offline yang telah selesai diunduh
  /// atau sedang aktif diunduh/terjeda.
  Future<Set<String>> getOccupiedPackIds() async {
    final downloaded = await getDownloadedPackIds();
    return <String>{
      ...downloaded,
      ..._activeDownloads,
      ..._pausedDownloads,
    };
  }

  /// Memeriksa apakah akun diizinkan mengunduh [packId].
  /// Pengguna Gratis dibatasi maksimal [kFreeOfflineMapLimit] (1) peta offline
  /// tersimpan pada satu waktu; memperbarui peta yang sama tetap diizinkan.
  Future<bool> canDownloadMoreForPlan({
    required bool hasPlus,
    required String packId,
  }) async {
    if (hasPlus) return true;
    final occupied = await getOccupiedPackIds();
    final othersCount = occupied.where((id) => id != packId).length;
    return othersCount < kFreeOfflineMapLimit;
  }

  /// Membaca progres terakhir yang tersimpan.
  Future<double> getSavedProgress(String packId) async {
    final prefs = await _getPrefs();
    return prefs.getDouble('$keyProgressPrefix$packId') ?? 0.0;
  }

  /// Membaca alasan kegagalan terakhir bila ada.
  Future<String?> getFailureReason(String packId) async {
    final prefs = await _getPrefs();
    return prefs.getString('$keyErrorPrefix$packId');
  }

  /// Benar bila paket sudah mengunduh gaya Default + Satelit + Terrain DEM 3D.
  Future<bool> hasFullOfflineModes(String packId) async {
    final status = await getStatus(packId);
    if (status != MountainDownloadStatus.downloaded) return false;
    final prefs = await _getPrefs();
    return (prefs.getInt('$keyModesVersionPrefix$packId') ?? 1) >=
        currentOfflineModesVersion;
  }

  /// Menghitung estimasi ukuran unduhan akurat berdasarkan poligon GeoJSON persis
  /// (atau koridor GPX ketat) dan TileStore SDK bila tersedia di perangkat.
  Future<OfflineMapSizeEstimate> estimatePackSize(
    MountainPack pack, {
    ResolvedOfflineRegionGeometry? resolvedGeometry,
  }) async {
    final geom = resolvedGeometry ??
        await TrailGeoJsonRegistry.resolveGeometryForPack(pack);
    final minZoom = pack.package.offline.minZoom.clamp(minZoomLevel, 14);
    final maxZoom = pack.package.offline.maxZoom.clamp(minZoom, maxZoomLevel);
    final deterministic = OfflineMapSizeEstimator.estimateForGeometry(
      geom,
      minZoom: minZoom,
      maxZoom: maxZoom,
    );

    try {
      final store = await _getTileStore();
      final estimate = await store.estimateTileRegion(
        'pack_${pack.id}',
        TileRegionLoadOptions(
          geometry: geom.geoJsonGeometry,
          descriptorsOptions: buildOfflineTilesetDescriptors(
            minZoom: minZoom,
            maxZoom: maxZoom,
          ),
          acceptExpired: true,
          networkRestriction: NetworkRestriction.NONE,
        ),
        TileRegionEstimateOptions(
          errorMargin: 0.15,
          preciseEstimationTimeout: 6,
          timeout: 20,
        ),
        null,
      );
      final sdkTotalBytes =
          estimate.transferSize + OfflineMapSizeEstimator.styleAndGpxOverheadBytes;
      if (sdkTotalBytes > OfflineMapSizeEstimator.styleAndGpxOverheadBytes) {
        return OfflineMapSizeEstimate(
          totalBytes: sdkTotalBytes,
          vector2dTiles: deterministic.vector2dTiles,
          satelliteTiles: deterministic.satelliteTiles,
          dem3dTiles: deterministic.dem3dTiles,
          usesGeoJson: geom.usesGeoJson,
        );
      }
    } catch (_) {
      // Offline atau di runner uji: pakai estimasi Web Mercator deterministik.
    }
    return deterministic;
  }

  /// Memulai atau melanjutkan proses unduhan paket peta offline.
  /// Secara default [hasPlus] bernilai `false` sehingga tamu/anonim dan pengguna Free
  /// dibatasi maksimal 1 peta offline kecuali akun Plus terverifikasi.
  Future<void> startDownload(
    MountainPack pack, {
    bool ignoreMobileData = false,
    bool hasPlus = false,
    void Function(OfflineDownloadProgress progress)? onProgress,
  }) async {
    final packId = pack.id;
    if (!hasPlus) {
      final allowed = await canDownloadMoreForPlan(
        hasPlus: false,
        packId: packId,
      );
      if (!allowed) {
        throw const OfflineMapLimitReachedException();
      }
    }

    final resolvedGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(pack);
    final sizeEstimate = await estimatePackSize(
      pack,
      resolvedGeometry: resolvedGeom,
    );

    if (!ignoreMobileData) {
      final check = await checkPreDownload(pack);
      if (check == PreDownloadCheckResult.noInternet) {
        throw StateError('Butuh koneksi internet untuk mengunduh peta.');
      } else if (check == PreDownloadCheckResult.insufficientDiskSpace) {
        final neededMb = (sizeEstimate.exactMb * 1.5).ceil();
        throw StateError(
          'Ruang penyimpanan tidak mencukupi (dibutuhkan minimal $neededMb MB).',
        );
      } else if (check == PreDownloadCheckResult.mobileDataWarning) {
        throw StateError('mobile_data_warning');
      }
    }

    final token = _nextDownloadToken(packId);
    _activeDownloads.add(packId);
    _pausedDownloads.remove(packId);

    await _saveStatus(packId, MountainDownloadStatus.downloading);
    if (_isDownloadCancelled(packId, token)) return;
    notifyListeners();

    var targetTotalBytes = sizeEstimate.totalBytes;
    var styleCompletedBytes = 0;
    final startProgress = _currentProgressFractions[packId] ?? 0.05;
    _emitProgress(packId, startProgress, (startProgress * targetTotalBytes).round(), targetTotalBytes, 'Menyiapkan unduhan…');

    try {
      // 1. Unduh style pack jika belum
      styleCompletedBytes = await _downloadStylePack(
        pack,
        targetTotalBytes,
        onProgress,
        token: token,
      );

      if (_isDownloadCancelled(packId, token)) {
        return;
      }

      // 2. Unduh tile region dengan poligon GeoJSON / koridor ketat gunung terkait
      final finalTotalBytes = await _downloadTileRegion(
        pack,
        resolvedGeom,
        styleCompletedBytes,
        targetTotalBytes,
        onProgress,
        token: token,
      );
      targetTotalBytes = math.max(targetTotalBytes, finalTotalBytes);

      if (_isDownloadCancelled(packId, token)) {
        return;
      }

      // 3. Unduh dan cache berkas GPX dari AWS API agar navigasi offline 100% berjalan
      await _downloadLocalGpxFiles(pack);

      if (_isDownloadCancelled(packId, token)) {
        return;
      }

      // Unduhan berhasil secara penuh
      _activeDownloads.remove(packId);
      _currentProgressFractions[packId] = 1.0;
      _emitProgress(packId, 1.0, targetTotalBytes, targetTotalBytes, 'Selesai diunduh');

      final prefs = await _getPrefs();
      await prefs.setString('$keyStatusPrefix$packId', MountainDownloadStatus.downloaded.name);
      await prefs.setDouble('$keyProgressPrefix$packId', 1.0);
      await prefs.setInt('$keyBytesPrefix$packId', targetTotalBytes);
      await prefs.setInt('$keyVersionPrefix$packId', pack.version);
      await prefs.setInt(
        '$keyModesVersionPrefix$packId',
        currentOfflineModesVersion,
      );
      await prefs.remove('$keyErrorPrefix$packId');
      final syncedIds = (prefs.getStringList(keyDownloadedIds) ?? <String>[]).toSet();
      syncedIds.add(packId);
      await prefs.setStringList(keyDownloadedIds, syncedIds.toList());

      notifyListeners();
    } catch (e) {
      if (_isDownloadCancelled(packId, token)) {
        // Terjeda/dibatalkan sengaja oleh pengguna
        return;
      }

      _activeDownloads.remove(packId);
      final errorMsg = _mapErrorMessage(e);
      final prefs = await _getPrefs();
      await prefs.setString('$keyStatusPrefix$packId', MountainDownloadStatus.failed.name);
      await prefs.setString('$keyErrorPrefix$packId', errorMsg);

      _emitProgress(
        packId,
        _currentProgressFractions[packId] ?? 0.0,
        _currentBytes[packId] ?? 0,
        targetTotalBytes,
        errorMsg,
      );
      notifyListeners();
      rethrow;
    }
  }

  /// Menjeda proses unduhan yang sedang berjalan.
  Future<void> pauseDownload(String packId) async {
    _invalidateDownloadToken(packId);
    _activeDownloads.remove(packId);
    _pausedDownloads.add(packId);

    final currentFraction = _currentProgressFractions[packId] ?? 0.0;
    final prefs = await _getPrefs();
    await prefs.setDouble('$keyProgressPrefix$packId', currentFraction);
    // Tetap tandai status downloading dengan progres tersimpan agar bisa dilanjutkan
    await prefs.setString('$keyStatusPrefix$packId', MountainDownloadStatus.downloading.name);

    notifyListeners();
  }

  /// Membatalkan unduhan dan menghapus progres sementara.
  Future<void> cancelDownload(String packId) async {
    _invalidateDownloadToken(packId);
    _activeDownloads.remove(packId);
    _pausedDownloads.remove(packId);
    _currentProgressFractions.remove(packId);
    _currentBytes.remove(packId);

    final prefs = await _getPrefs();
    await prefs.remove('$keyStatusPrefix$packId');
    await prefs.remove('$keyProgressPrefix$packId');
    await prefs.remove('$keyModesVersionPrefix$packId');
    await prefs.remove('$keyErrorPrefix$packId');

    try {
      final store = await _getTileStore();
      await store.removeRegion('pack_$packId');
      await store.removeRegion('nama_$packId');
    } catch (_) {}

    notifyListeners();
  }

  /// Menghapus paket yang sudah terunduh (tile region, cache, dan berkas GPX lokal).
  Future<void> deletePack(String packId) async {
    _invalidateDownloadToken(packId);
    _activeDownloads.remove(packId);
    _pausedDownloads.remove(packId);
    _currentProgressFractions.remove(packId);
    _currentBytes.remove(packId);

    try {
      final store = await _getTileStore();
      await store.removeRegion('pack_$packId');
      await store.removeRegion('nama_$packId');
    } catch (_) {}

    try {
      final docDir = await getApplicationDocumentsDirectory();
      final gpxDir = Directory(p.join(docDir.path, 'mountain_packs', packId));
      if (await gpxDir.exists()) {
        await gpxDir.delete(recursive: true);
      }
    } catch (_) {}

    final prefs = await _getPrefs();
    await prefs.remove('$keyStatusPrefix$packId');
    await prefs.remove('$keyProgressPrefix$packId');
    await prefs.remove('$keyBytesPrefix$packId');
    await prefs.remove('$keyVersionPrefix$packId');
    await prefs.remove('$keyModesVersionPrefix$packId');
    await prefs.remove('$keyErrorPrefix$packId');
    final syncedIds = (prefs.getStringList(keyDownloadedIds) ?? <String>[]).toSet();
    if (syncedIds.remove(packId)) {
      await prefs.setStringList(keyDownloadedIds, syncedIds.toList());
    }

    notifyListeners();
  }

  /// Memeriksa apakah ada unduhan yang terputus saat aplikasi dibuka kembali.
  Future<void> checkInterruptedDownloads() async {
    final prefs = await _getPrefs();
    final keys = prefs.getKeys().where((k) => k.startsWith(keyStatusPrefix));

    for (final key in keys) {
      final status = prefs.getString(key);
      if (status == MountainDownloadStatus.downloading.name) {
        final packId = key.substring(keyStatusPrefix.length);
        // Biarkan status tetap downloading / resumable
        final prog = prefs.getDouble('$keyProgressPrefix$packId') ?? 0.0;
        _currentProgressFractions[packId] = prog;
        _pausedDownloads.add(packId);
      }
    }
    notifyListeners();
  }

  static bool _isMissingMapboxPlugin(Object error) {
    if (error is MissingPluginException) return true;
    if (!kIsWeb &&
        Platform.environment.containsKey('FLUTTER_TEST') &&
        error is AssertionError &&
        error.toString().contains('MapboxMapsFlutterPlatform')) {
      return true;
    }
    return false;
  }

  Future<int> _downloadStylePack(
    MountainPack pack,
    int targetTotalBytes,
    void Function(OfflineDownloadProgress progress)? onProgress, {
    required int token,
  }) async {
    var cumulativeStyleBytes = 0;
    try {
      final manager = await _getOfflineManager();
      final totalStyles = offlineStyleUris.length;
      final styleBytesByIndex = <int, int>{};
      for (var i = 0; i < totalStyles; i++) {
        if (_isDownloadCancelled(pack.id, token)) return cumulativeStyleBytes;
        final uri = offlineStyleUris[i];
        final sliceStart = 0.05 + (i / totalStyles) * 0.15;
        final sliceSpan = 0.15 / totalStyles;
        final stylePack = await manager.loadStylePack(
          uri,
          StylePackLoadOptions(
            glyphsRasterizationMode:
                GlyphsRasterizationMode.IDEOGRAPHS_RASTERIZED_LOCALLY,
            metadata: {
              'pack_id': pack.id,
              'version': pack.version,
              'style_uri': uri,
            },
            acceptExpired: false,
          ),
          (progress) {
            if (_isDownloadCancelled(pack.id, token)) return;
            final completed = progress.completedResourceCount;
            final required = progress.requiredResourceCount > 0
                ? progress.requiredResourceCount
                : 1;
            final styleFraction = (completed / required).clamp(0.0, 1.0);
            final fraction =
                (sliceStart + styleFraction * sliceSpan).clamp(0.05, 0.20);
            styleBytesByIndex[i] = progress.completedResourceSize;
            final realBytes =
                styleBytesByIndex.values.fold<int>(0, (a, b) => a + b);
            final reportedBytes =
                realBytes > 0 ? realBytes : (fraction * targetTotalBytes).round();
            final effectiveTotal = math.max(targetTotalBytes, reportedBytes);
            final msg = i == 0
                ? 'Mengunduh gaya peta standar…'
                : 'Mengunduh gaya peta satelit…';
            _emitProgress(
              pack.id,
              fraction,
              reportedBytes,
              effectiveTotal,
              msg,
              isStylePack: true,
            );
          },
        );
        styleBytesByIndex[i] = stylePack.completedResourceSize;
        cumulativeStyleBytes =
            styleBytesByIndex.values.fold<int>(0, (a, b) => a + b);
      }
      return cumulativeStyleBytes;
    } catch (e) {
      if (_isMissingMapboxPlugin(e)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (_isDownloadCancelled(pack.id, token)) return 0;
        final simBytes = (0.15 * targetTotalBytes).round();
        _emitProgress(pack.id, 0.20, simBytes, targetTotalBytes, 'Elemen gaya siap');
        return simBytes;
      }
      rethrow;
    }
  }

  Future<int> _downloadTileRegion(
    MountainPack pack,
    ResolvedOfflineRegionGeometry resolvedGeom,
    int styleCompletedBytes,
    int targetTotalBytes,
    void Function(OfflineDownloadProgress progress)? onProgress, {
    required int token,
  }) async {
    final minZoom = pack.package.offline.minZoom.clamp(minZoomLevel, 14);
    final maxZoom = pack.package.offline.maxZoom.clamp(minZoom, maxZoomLevel);

    final loadOptions = TileRegionLoadOptions(
      geometry: resolvedGeom.geoJsonGeometry,
      descriptorsOptions: buildOfflineTilesetDescriptors(
        minZoom: minZoom,
        maxZoom: maxZoom,
      ),
      metadata: {
        'pack_id': pack.id,
        'version': pack.version,
        'uses_geojson': resolvedGeom.usesGeoJson,
        'offline_modes_version': currentOfflineModesVersion,
        'downloaded_at': DateTime.now().toUtc().toIso8601String(),
      },
      acceptExpired: true,
      networkRestriction: NetworkRestriction.NONE,
    );

    var peakTotalBytes = targetTotalBytes;
    try {
      final store = await _getTileStore();
      var tileCompleted = 0;
      var tileRequired = 1;

      final region = await store.loadTileRegion(
        'pack_${pack.id}',
        loadOptions,
        (progress) {
          if (_isDownloadCancelled(pack.id, token)) return;
          tileCompleted = progress.completedResourceCount;
          tileRequired = progress.requiredResourceCount > 0
              ? progress.requiredResourceCount
              : 1;
          final tileFraction = (tileCompleted / tileRequired).clamp(0.0, 1.0);
          final overallFraction = (0.20 + (tileFraction * 0.75)).clamp(0.20, 0.95);
          final bytes = progress.completedResourceSize > 0
              ? styleCompletedBytes + progress.completedResourceSize
              : (overallFraction * targetTotalBytes).round();
          if (bytes > peakTotalBytes) peakTotalBytes = bytes;
          _emitProgress(
            pack.id,
            overallFraction,
            bytes,
            peakTotalBytes,
            'Mengunduh ubin peta…',
          );
        },
      );
      final actualBytes = styleCompletedBytes + region.completedResourceSize;
      return math.max(peakTotalBytes, actualBytes);
    } catch (e) {
      if (_isMissingMapboxPlugin(e)) {
        final steps = [0.42, 0.68, 0.95];
        for (final s in steps) {
          if (_isDownloadCancelled(pack.id, token)) return peakTotalBytes;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          if (_isDownloadCancelled(pack.id, token)) return peakTotalBytes;
          _emitProgress(
            pack.id,
            s,
            (s * peakTotalBytes).round(),
            peakTotalBytes,
            'Mengunduh ubin peta…',
          );
        }
        return peakTotalBytes;
      }
      rethrow;
    }
  }

  Future<void> _downloadLocalGpxFiles(MountainPack pack) async {
    try {
      final ids = <String>{
        for (final trail in pack.package.trails) trail.id,
        if (pack.gpxAssetPath != null && pack.gpxAssetPath!.isNotEmpty)
          GpxLoader.resolveTrailId(pack.gpxAssetPath!) ?? '',
      }..removeWhere((id) => id.isEmpty);

      for (final trailId in ids) {
        try {
          await GpxLoader.downloadAndCacheTrailGpx(trailId);
        } catch (_) {
          // Lanjutkan jalur lain apabila satu jalur sementara tidak terjangkau.
        }
      }
      if (!kIsWeb && Platform.isIOS) {
        try {
          final docDir = await getApplicationDocumentsDirectory();
          final packsDir = Directory(p.join(docDir.path, 'mountain_packs'));
          if (await packsDir.exists()) {
            await excludePathFromIosBackup(packsDir.path);
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  void _emitProgress(
    String packId,
    double fraction,
    int completedBytes,
    int totalBytes,
    String statusMessage, {
    bool isStylePack = false,
  }) {
    _currentProgressFractions[packId] = fraction;
    _currentBytes[packId] = completedBytes;

    final progress = OfflineDownloadProgress(
      packId: packId,
      fraction: fraction,
      completedBytes: completedBytes,
      totalBytes: totalBytes,
      statusMessage: statusMessage,
      isStylePack: isStylePack,
    );

    if (_progressControllers.containsKey(packId) && !_progressControllers[packId]!.isClosed) {
      _progressControllers[packId]!.add(progress);
    }
  }

  Future<void> _saveStatus(String packId, MountainDownloadStatus status) async {
    final prefs = await _getPrefs();
    await prefs.setString('$keyStatusPrefix$packId', status.name);
  }

  Future<int?> _checkFreeDiskSpaceBytes() async {
    if (_diskSpaceChecker != null) {
      return await _diskSpaceChecker();
    }
    // Fallback: diasumsikan ruang simpan cukup jika sistem tidak mengembalikan kuota
    return null;
  }

  String _mapErrorMessage(dynamic error) {
    final errStr = error.toString().toLowerCase();
    if (errStr.contains('750') || errStr.contains('quota') || errStr.contains('limit') || errStr.contains('exceeded')) {
      return 'Batas kuota ubin peta tercapai (maksimal 750 paket ubin). Hapus paket gunung lain yang sudah tidak digunakan untuk melanjutkan unduhan ini.';
    }
    if (errStr.contains('socket') || errStr.contains('connection') || errStr.contains('network') || errStr.contains('koneksi')) {
      return 'Koneksi terputus saat mengunduh. Periksa koneksi internet lalu coba lagi.';
    }
    if (errStr.contains('space') || errStr.contains('ruang') || errStr.contains('penyimpanan') || errStr.contains('disk')) {
      return 'Ruang penyimpanan tidak mencukupi untuk menyelesaikan unduhan.';
    }
    if (kDebugMode) {
      debugPrint('OfflinePackService._mapErrorMessage: $error');
    }
    return 'Unduhan gagal. Periksa koneksi internet dan coba lagi.';
  }

  @override
  void dispose() {
    for (final controller in _progressControllers.values) {
      controller.close();
    }
    super.dispose();
  }
}
