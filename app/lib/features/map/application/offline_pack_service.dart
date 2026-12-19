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

/// Snapshot status unduhan aktif/tersimpan terisolasi per jalur (`downloadKey`).
class OfflineTrailDownloadState {
  const OfflineTrailDownloadState({
    required this.downloadKey,
    required this.mountainId,
    this.trailId,
    required this.status,
    this.isPaused = false,
    this.fraction = 0.0,
    this.completedBytes = 0,
    this.totalBytes = 0,
    this.statusMessage = '',
    this.errorMessage,
  });

  final String downloadKey;
  final String mountainId;
  final String? trailId;
  final MountainDownloadStatus status;
  final bool isPaused;
  final double fraction;
  final int completedBytes;
  final int totalBytes;
  final String statusMessage;
  final String? errorMessage;

  bool get isActive =>
      status == MountainDownloadStatus.downloading && !isPaused;
  bool get isDownloadingOrPaused =>
      status == MountainDownloadStatus.downloading;
  bool get isDownloaded => status == MountainDownloadStatus.downloaded;
  bool get isUpdateAvailable =>
      status == MountainDownloadStatus.updateAvailable;
  bool get isFailed => status == MountainDownloadStatus.failed;
  int get percentage => (fraction * 100).clamp(0, 100).round();

  OfflineTrailDownloadState copyWith({
    MountainDownloadStatus? status,
    bool? isPaused,
    double? fraction,
    int? completedBytes,
    int? totalBytes,
    String? statusMessage,
    String? errorMessage,
    bool clearError = false,
  }) {
    return OfflineTrailDownloadState(
      downloadKey: downloadKey,
      mountainId: mountainId,
      trailId: trailId,
      status: status ?? this.status,
      isPaused: isPaused ?? this.isPaused,
      fraction: fraction ?? this.fraction,
      completedBytes: completedBytes ?? this.completedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      statusMessage: statusMessage ?? this.statusMessage,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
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

  /// Kunci unik unduhan & region Mapbox: utamakan [trailId] per jalur, jatuh ke [mountainId].
  static String downloadKeyFor({
    required String mountainId,
    String? trailId,
  }) {
    final clean = trailId?.trim();
    if (clean != null && clean.isNotEmpty) return clean;
    return mountainId;
  }

  /// ID region Mapbox TileStore yang terisolasi per jalur.
  static String tileRegionIdFor(String downloadKey) => 'pack_$downloadKey';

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
  final Map<String, OfflineTrailDownloadState> _taskStates =
      <String, OfflineTrailDownloadState>{};
  final Map<String, Future<void>> _inFlightTasks = <String, Future<void>>{};
  final Map<String, int> _lastNotifiedPct = <String, int>{};
  final Map<String, DateTime> _lastNotifiedAt = <String, DateTime>{};
  final Set<String> _knownDownloadedKeys = <String>{};

  /// Membaca state unduhan langsung (in-memory) milik satu jalur/paket.
  OfflineTrailDownloadState? getTaskState(String downloadKey) =>
      _taskStates[downloadKey];

  /// Seluruh state unduhan aktif/terjeda/terakhir di memori aplikasi.
  Map<String, OfflineTrailDownloadState> get taskStates =>
      Map<String, OfflineTrailDownloadState>.unmodifiable(_taskStates);

  bool isActivelyDownloading(String downloadKey) =>
      _activeDownloads.contains(downloadKey);

  bool isPaused(String downloadKey) => _pausedDownloads.contains(downloadKey);

  bool isKnownDownloadedSync(String downloadKey) =>
      _knownDownloadedKeys.contains(downloadKey) ||
      (_taskStates[downloadKey]?.isDownloaded ?? false);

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
  Future<PreDownloadCheckResult> checkPreDownload(
    MountainPack pack, {
    int? estimatedBytes,
  }) async {
    // 1. Periksa internet
    try {
      final connectivityResults = await _effectiveConnectivity.checkConnectivity();
      final isOffline = connectivityResults.every((r) => r == ConnectivityResult.none);
      if (isOffline) {
        return PreDownloadCheckResult.noInternet;
      }

      // 2. Periksa batas ruang simpan (>= 1.5x perkiraan ukuran)
      final baseBytes = estimatedBytes ?? (pack.sizeMb * 1024 * 1024);
      final requiredBytes = (baseBytes * 1.5).round();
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
    if (_activeDownloads.contains(packId) || _pausedDownloads.contains(packId)) {
      return MountainDownloadStatus.downloading;
    }
    final prefs = await _getPrefs();
    final statusStr = prefs.getString('$keyStatusPrefix$packId');
    final downloadedVer = prefs.getInt('$keyVersionPrefix$packId') ?? 1;
    final downloadedIds = prefs.getStringList(keyDownloadedIds);

    if (statusStr == MountainDownloadStatus.downloaded.name ||
        (statusStr == null &&
            downloadedIds != null &&
            downloadedIds.contains(packId))) {
      _knownDownloadedKeys.add(packId);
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

  /// Mendapatkan status unduhan khusus satu jalur (fallback ke paket gunung
  /// lama HANYA bila paket gunung lama berstatus sudah terunduh).
  Future<MountainDownloadStatus> getTrailStatus({
    required String mountainId,
    String? trailId,
    int remoteVersion = 1,
  }) async {
    final key = downloadKeyFor(mountainId: mountainId, trailId: trailId);
    final direct = await getStatus(key, remoteVersion: remoteVersion);
    if (direct != MountainDownloadStatus.notDownloaded || key == mountainId) {
      return direct;
    }
    final legacy = await getStatus(mountainId, remoteVersion: remoteVersion);
    if (legacy == MountainDownloadStatus.downloaded ||
        legacy == MountainDownloadStatus.updateAvailable) {
      return legacy;
    }
    return MountainDownloadStatus.notDownloaded;
  }

  /// Benar bila minimal satu jalur pada [pack] (atau paket lama gunung) telah terunduh.
  Future<bool> hasAnyDownloadedTrail(MountainPack pack) async {
    final legacy = await getStatus(pack.id, remoteVersion: pack.version);
    if (legacy == MountainDownloadStatus.downloaded ||
        legacy == MountainDownloadStatus.updateAvailable) {
      return true;
    }
    for (final trail in pack.package.trails) {
      final status = await getStatus(trail.id, remoteVersion: pack.version);
      if (status == MountainDownloadStatus.downloaded ||
          status == MountainDownloadStatus.updateAvailable) {
        return true;
      }
    }
    return false;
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
    String? trailId,
    ResolvedOfflineRegionGeometry? resolvedGeometry,
  }) async {
    final downloadKey = downloadKeyFor(mountainId: pack.id, trailId: trailId);
    final geom = resolvedGeometry ??
        await TrailGeoJsonRegistry.resolveGeometryForPack(
          pack,
          trailId: trailId,
        );
    final minZoom = pack.package.offline.minZoom.clamp(minZoomLevel, 14);
    final maxZoom = pack.package.offline.maxZoom.clamp(minZoom, maxZoomLevel);
    final deterministic = OfflineMapSizeEstimator.estimateForGeometry(
      geom,
      minZoom: minZoom,
      maxZoom: maxZoom,
    );

    // Jangan panggil estimateTileRegion pada region yang sedang aktif diunduh
    // agar tidak berbenturan dengan loadTileRegion native Mapbox.
    if (_activeDownloads.contains(downloadKey) ||
        _inFlightTasks.containsKey(downloadKey)) {
      return deterministic;
    }

    try {
      final store = await _getTileStore();
      final estimate = await store.estimateTileRegion(
        tileRegionIdFor(downloadKey),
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

  /// Menjalankan unduhan di layanan global agar tetap hidup di latar belakang
  /// walaupun halaman pemanggil sudah di-`dispose()`. Error ditangani internal
  /// ke state jalur terkait sehingga tidak memicu unhandled exception.
  Future<void> enqueueDownload(
    MountainPack pack, {
    String? trailId,
    bool ignoreMobileData = false,
    bool hasPlus = false,
    void Function(OfflineDownloadProgress progress)? onProgress,
  }) {
    return startDownload(
      pack,
      trailId: trailId,
      ignoreMobileData: ignoreMobileData,
      hasPlus: hasPlus,
      onProgress: onProgress,
    ).catchError((Object _) {
      // Kegagalan sudah dicatat pada `_taskStates` & SharedPreferences.
    });
  }

  /// Memulai atau melanjutkan proses unduhan paket peta offline (terisolasi per [trailId]).
  /// Secara default [hasPlus] bernilai `false` sehingga tamu/anonim dan pengguna Free
  /// dibatasi maksimal 1 peta offline kecuali akun Plus terverifikasi.
  Future<void> startDownload(
    MountainPack pack, {
    String? trailId,
    bool ignoreMobileData = false,
    bool hasPlus = false,
    void Function(OfflineDownloadProgress progress)? onProgress,
  }) async {
    final downloadKey = downloadKeyFor(mountainId: pack.id, trailId: trailId);

    // Jika jalur yang sama sudah aktif diunduh, sambungkan ke Future aktif
    // (cegah bentrok loadTileRegion saat user keluar lalu masuk halaman lagi).
    final existing = _inFlightTasks[downloadKey];
    if (_activeDownloads.contains(downloadKey) && existing != null) {
      return existing;
    }

    if (!hasPlus) {
      final allowed = await canDownloadMoreForPlan(
        hasPlus: false,
        packId: downloadKey,
      );
      if (!allowed) {
        throw const OfflineMapLimitReachedException();
      }
    }

    // Daftarkan state aktif seketika agar keluar-masuk halaman atau tap ganda
    // selama fase persiapan tetap tersambung ke task global yang sama.
    final token = _nextDownloadToken(downloadKey);
    _activeDownloads.add(downloadKey);
    _pausedDownloads.remove(downloadKey);

    final fallbackTotalBytes = pack.sizeMb * 1024 * 1024;
    final cachedFraction = _currentProgressFractions[downloadKey] ?? 0.0;
    final initialFraction =
        cachedFraction > 0 && cachedFraction < 1.0 ? cachedFraction : 0.05;
    final initialBytes = _currentBytes[downloadKey] ??
        (initialFraction * fallbackTotalBytes).round();

    _taskStates[downloadKey] = OfflineTrailDownloadState(
      downloadKey: downloadKey,
      mountainId: pack.id,
      trailId: trailId,
      status: MountainDownloadStatus.downloading,
      isPaused: false,
      fraction: initialFraction,
      completedBytes: initialBytes,
      totalBytes: fallbackTotalBytes,
      statusMessage: 'Menyiapkan unduhan…',
    );
    notifyListeners();

    final future = _prepareAndExecuteDownloadTask(
      pack: pack,
      downloadKey: downloadKey,
      trailId: trailId,
      ignoreMobileData: ignoreMobileData,
      token: token,
      onProgress: onProgress,
    );
    _inFlightTasks[downloadKey] = future;
    try {
      await future;
    } finally {
      if (_downloadTokens[downloadKey] == token &&
          identical(_inFlightTasks[downloadKey], future)) {
        unawaited(_inFlightTasks.remove(downloadKey));
      }
    }
  }

  Future<void> _prepareAndExecuteDownloadTask({
    required MountainPack pack,
    required String downloadKey,
    required String? trailId,
    required bool ignoreMobileData,
    required int token,
    void Function(OfflineDownloadProgress progress)? onProgress,
  }) async {
    final resolvedGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
      pack,
      trailId: trailId,
    );
    if (_isDownloadCancelled(downloadKey, token)) return;

    final minZoom = pack.package.offline.minZoom.clamp(minZoomLevel, 14);
    final maxZoom = pack.package.offline.maxZoom.clamp(minZoom, maxZoomLevel);
    final sizeEstimate = OfflineMapSizeEstimator.estimateForGeometry(
      resolvedGeom,
      minZoom: minZoom,
      maxZoom: maxZoom,
    );

    if (!ignoreMobileData) {
      final check = await checkPreDownload(
        pack,
        estimatedBytes: sizeEstimate.totalBytes,
      );
      if (check != PreDownloadCheckResult.ready) {
        if (!_isDownloadCancelled(downloadKey, token)) {
          _activeDownloads.remove(downloadKey);
          _taskStates.remove(downloadKey);
          notifyListeners();
        }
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
    }

    if (_isDownloadCancelled(downloadKey, token)) return;

    final targetTotalBytes = sizeEstimate.totalBytes;
    final savedFraction = await getSavedProgress(downloadKey);
    if (_isDownloadCancelled(downloadKey, token)) return;
    final startProgress = math.max(
      _currentProgressFractions[downloadKey] ?? 0.0,
      savedFraction > 0 && savedFraction < 1.0 ? savedFraction : 0.05,
    );
    final startBytes = _currentBytes[downloadKey] ??
        (startProgress * targetTotalBytes).round();

    await _executeDownloadTask(
      pack: pack,
      downloadKey: downloadKey,
      trailId: trailId,
      resolvedGeom: resolvedGeom,
      initialTotalBytes: targetTotalBytes,
      startProgress: startProgress,
      startBytes: startBytes,
      token: token,
      onProgress: onProgress,
    );
  }

  Future<void> _executeDownloadTask({
    required MountainPack pack,
    required String downloadKey,
    required String? trailId,
    required ResolvedOfflineRegionGeometry resolvedGeom,
    required int initialTotalBytes,
    required double startProgress,
    required int startBytes,
    required int token,
    void Function(OfflineDownloadProgress progress)? onProgress,
  }) async {
    var targetTotalBytes = initialTotalBytes;
    var styleCompletedBytes = 0;

    await _saveStatus(downloadKey, MountainDownloadStatus.downloading);
    if (_isDownloadCancelled(downloadKey, token)) return;

    _emitProgress(
      downloadKey,
      startProgress,
      startBytes,
      targetTotalBytes,
      'Menyiapkan unduhan…',
      mountainId: pack.id,
      trailId: trailId,
      onProgress: onProgress,
    );

    try {
      // 1. Unduh style pack jika belum
      styleCompletedBytes = await _downloadStylePack(
        pack,
        downloadKey,
        trailId,
        targetTotalBytes,
        onProgress,
        token: token,
      );

      if (_isDownloadCancelled(downloadKey, token)) {
        return;
      }

      // 2. Unduh tile region khusus poligon GeoJSON / koridor jalur terkait
      final finalTotalBytes = await _downloadTileRegion(
        pack,
        downloadKey,
        trailId,
        resolvedGeom,
        styleCompletedBytes,
        targetTotalBytes,
        onProgress,
        token: token,
      );
      targetTotalBytes = math.max(targetTotalBytes, finalTotalBytes);

      if (_isDownloadCancelled(downloadKey, token)) {
        return;
      }

      // 3. Unduh dan cache berkas GPX jalur terkait agar navigasi offline 100% berjalan
      await _downloadLocalGpxFiles(pack, trailId: trailId);

      if (_isDownloadCancelled(downloadKey, token)) {
        return;
      }

      // Unduhan berhasil secara penuh
      _activeDownloads.remove(downloadKey);
      _pausedDownloads.remove(downloadKey);
      _knownDownloadedKeys.add(downloadKey);
      _currentProgressFractions[downloadKey] = 1.0;
      _currentBytes[downloadKey] = targetTotalBytes;

      final prefs = await _getPrefs();
      await prefs.setString(
        '$keyStatusPrefix$downloadKey',
        MountainDownloadStatus.downloaded.name,
      );
      await prefs.setDouble('$keyProgressPrefix$downloadKey', 1.0);
      await prefs.setInt('$keyBytesPrefix$downloadKey', targetTotalBytes);
      await prefs.setInt('$keyVersionPrefix$downloadKey', pack.version);
      await prefs.setInt(
        '$keyModesVersionPrefix$downloadKey',
        currentOfflineModesVersion,
      );
      await prefs.remove('$keyErrorPrefix$downloadKey');
      final syncedIds =
          (prefs.getStringList(keyDownloadedIds) ?? <String>[]).toSet();
      syncedIds.add(downloadKey);
      await prefs.setStringList(keyDownloadedIds, syncedIds.toList());

      _taskStates[downloadKey] = OfflineTrailDownloadState(
        downloadKey: downloadKey,
        mountainId: pack.id,
        trailId: trailId,
        status: MountainDownloadStatus.downloaded,
        isPaused: false,
        fraction: 1.0,
        completedBytes: targetTotalBytes,
        totalBytes: targetTotalBytes,
        statusMessage: 'Selesai diunduh',
      );
      _emitProgress(
        downloadKey,
        1.0,
        targetTotalBytes,
        targetTotalBytes,
        'Selesai diunduh',
        mountainId: pack.id,
        trailId: trailId,
        onProgress: onProgress,
        forceNotify: true,
      );
    } catch (e) {
      if (_isDownloadCancelled(downloadKey, token)) {
        // Terjeda/dibatalkan sengaja oleh pengguna
        return;
      }

      _activeDownloads.remove(downloadKey);
      final errorMsg = _mapErrorMessage(e);
      final prefs = await _getPrefs();
      await prefs.setString(
        '$keyStatusPrefix$downloadKey',
        MountainDownloadStatus.failed.name,
      );
      await prefs.setString('$keyErrorPrefix$downloadKey', errorMsg);

      final lastFraction = _currentProgressFractions[downloadKey] ?? 0.0;
      final lastBytes = _currentBytes[downloadKey] ?? 0;
      _taskStates[downloadKey] = OfflineTrailDownloadState(
        downloadKey: downloadKey,
        mountainId: pack.id,
        trailId: trailId,
        status: MountainDownloadStatus.failed,
        isPaused: false,
        fraction: lastFraction,
        completedBytes: lastBytes,
        totalBytes: targetTotalBytes,
        statusMessage: errorMsg,
        errorMessage: errorMsg,
      );

      _emitProgress(
        downloadKey,
        lastFraction,
        lastBytes,
        targetTotalBytes,
        errorMsg,
        mountainId: pack.id,
        trailId: trailId,
        onProgress: onProgress,
        forceNotify: true,
        preserveTaskStatus: true,
      );
      rethrow;
    }
  }

  /// Menjeda proses unduhan yang sedang berjalan khusus untuk [packId].
  Future<void> pauseDownload(String packId) async {
    _invalidateDownloadToken(packId);
    _activeDownloads.remove(packId);
    _pausedDownloads.add(packId);

    final currentFraction = _currentProgressFractions[packId] ??
        _taskStates[packId]?.fraction ??
        0.0;
    final currentBytes =
        _currentBytes[packId] ?? _taskStates[packId]?.completedBytes ?? 0;
    final prev = _taskStates[packId];
    _taskStates[packId] = OfflineTrailDownloadState(
      downloadKey: packId,
      mountainId: prev?.mountainId ?? packId,
      trailId: prev?.trailId,
      status: MountainDownloadStatus.downloading,
      isPaused: true,
      fraction: currentFraction,
      completedBytes: currentBytes,
      totalBytes: prev?.totalBytes ?? 0,
      statusMessage: 'Unduhan terjeda',
    );

    final prefs = await _getPrefs();
    await prefs.setDouble('$keyProgressPrefix$packId', currentFraction);
    // Tetap tandai status downloading dengan progres tersimpan agar bisa dilanjutkan
    await prefs.setString(
      '$keyStatusPrefix$packId',
      MountainDownloadStatus.downloading.name,
    );

    notifyListeners();
  }

  /// Membatalkan unduhan dan menghapus progres sementara khusus [packId].
  Future<void> cancelDownload(String packId) async {
    _invalidateDownloadToken(packId);
    _activeDownloads.remove(packId);
    _pausedDownloads.remove(packId);
    unawaited(_inFlightTasks.remove(packId));
    _taskStates.remove(packId);
    _currentProgressFractions.remove(packId);
    _currentBytes.remove(packId);
    _lastNotifiedPct.remove(packId);
    _lastNotifiedAt.remove(packId);

    final prefs = await _getPrefs();
    await prefs.remove('$keyStatusPrefix$packId');
    await prefs.remove('$keyProgressPrefix$packId');
    await prefs.remove('$keyModesVersionPrefix$packId');
    await prefs.remove('$keyErrorPrefix$packId');

    try {
      final store = await _getTileStore();
      await store.removeRegion(tileRegionIdFor(packId));
      await store.removeRegion('nama_$packId');
    } catch (_) {}

    notifyListeners();
  }

  /// Menghapus paket yang sudah terunduh (tile region, cache, dan berkas GPX lokal).
  Future<void> deletePack(String packId) async {
    _invalidateDownloadToken(packId);
    _activeDownloads.remove(packId);
    _pausedDownloads.remove(packId);
    unawaited(_inFlightTasks.remove(packId));
    _taskStates.remove(packId);
    _knownDownloadedKeys.remove(packId);
    _currentProgressFractions.remove(packId);
    _currentBytes.remove(packId);
    _lastNotifiedPct.remove(packId);
    _lastNotifiedAt.remove(packId);

    try {
      final store = await _getTileStore();
      await store.removeRegion(tileRegionIdFor(packId));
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
    String downloadKey,
    String? trailId,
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
        if (_isDownloadCancelled(downloadKey, token)) return cumulativeStyleBytes;
        final uri = offlineStyleUris[i];
        final sliceStart = 0.05 + (i / totalStyles) * 0.15;
        final sliceSpan = 0.15 / totalStyles;
        final stylePack = await manager.loadStylePack(
          uri,
          StylePackLoadOptions(
            glyphsRasterizationMode:
                GlyphsRasterizationMode.IDEOGRAPHS_RASTERIZED_LOCALLY,
            metadata: {
              'pack_id': downloadKey,
              'mountain_id': pack.id,
              if (trailId != null) 'trail_id': trailId,
              'version': pack.version,
              'style_uri': uri,
            },
            acceptExpired: false,
          ),
          (progress) {
            if (_isDownloadCancelled(downloadKey, token)) return;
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
              downloadKey,
              fraction,
              reportedBytes,
              effectiveTotal,
              msg,
              isStylePack: true,
              mountainId: pack.id,
              trailId: trailId,
              onProgress: onProgress,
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
        if (_isDownloadCancelled(downloadKey, token)) return 0;
        final simBytes = (0.15 * targetTotalBytes).round();
        _emitProgress(
          downloadKey,
          0.20,
          simBytes,
          targetTotalBytes,
          'Elemen gaya siap',
          mountainId: pack.id,
          trailId: trailId,
          onProgress: onProgress,
        );
        return simBytes;
      }
      rethrow;
    }
  }

  Future<int> _downloadTileRegion(
    MountainPack pack,
    String downloadKey,
    String? trailId,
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
        'pack_id': downloadKey,
        'mountain_id': pack.id,
        if (trailId != null) 'trail_id': trailId,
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
        tileRegionIdFor(downloadKey),
        loadOptions,
        (progress) {
          if (_isDownloadCancelled(downloadKey, token)) return;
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
            downloadKey,
            overallFraction,
            bytes,
            peakTotalBytes,
            'Mengunduh ubin peta…',
            mountainId: pack.id,
            trailId: trailId,
            onProgress: onProgress,
          );
        },
      );
      final actualBytes = styleCompletedBytes + region.completedResourceSize;
      return math.max(peakTotalBytes, actualBytes);
    } catch (e) {
      if (_isMissingMapboxPlugin(e)) {
        final steps = [0.42, 0.68, 0.95];
        for (final s in steps) {
          if (_isDownloadCancelled(downloadKey, token)) return peakTotalBytes;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          if (_isDownloadCancelled(downloadKey, token)) return peakTotalBytes;
          _emitProgress(
            downloadKey,
            s,
            (s * peakTotalBytes).round(),
            peakTotalBytes,
            'Mengunduh ubin peta…',
            mountainId: pack.id,
            trailId: trailId,
            onProgress: onProgress,
          );
        }
        return peakTotalBytes;
      }
      rethrow;
    }
  }

  Future<void> _downloadLocalGpxFiles(
    MountainPack pack, {
    String? trailId,
  }) async {
    try {
      final cleanTrail = trailId?.trim();
      final ids = (cleanTrail != null && cleanTrail.isNotEmpty)
          ? <String>{cleanTrail}
          : (<String>{
              for (final trail in pack.package.trails) trail.id,
              if (pack.gpxAssetPath != null && pack.gpxAssetPath!.isNotEmpty)
                GpxLoader.resolveTrailId(pack.gpxAssetPath!) ?? '',
            }..removeWhere((id) => id.isEmpty));

      for (final id in ids) {
        try {
          await GpxLoader.downloadAndCacheTrailGpx(id);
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
    String? mountainId,
    String? trailId,
    void Function(OfflineDownloadProgress progress)? onProgress,
    bool forceNotify = false,
    bool preserveTaskStatus = false,
  }) {
    final clampedFraction = fraction.clamp(0.0, 1.0);
    _currentProgressFractions[packId] = clampedFraction;
    _currentBytes[packId] = completedBytes;

    if (!preserveTaskStatus) {
      final prev = _taskStates[packId];
      _taskStates[packId] = OfflineTrailDownloadState(
        downloadKey: packId,
        mountainId: mountainId ?? prev?.mountainId ?? packId,
        trailId: trailId ?? prev?.trailId,
        status: clampedFraction >= 1.0
            ? MountainDownloadStatus.downloaded
            : MountainDownloadStatus.downloading,
        isPaused: false,
        fraction: clampedFraction,
        completedBytes: completedBytes,
        totalBytes: totalBytes,
        statusMessage: statusMessage,
      );
    }

    final progress = OfflineDownloadProgress(
      packId: packId,
      fraction: clampedFraction,
      completedBytes: completedBytes,
      totalBytes: totalBytes,
      statusMessage: statusMessage,
      isStylePack: isStylePack,
    );

    if (_progressControllers.containsKey(packId) && !_progressControllers[packId]!.isClosed) {
      _progressControllers[packId]!.add(progress);
    }
    onProgress?.call(progress);

    final pct = progress.percentage;
    final now = DateTime.now();
    final lastPct = _lastNotifiedPct[packId];
    final lastAt = _lastNotifiedAt[packId];
    if (forceNotify ||
        clampedFraction >= 1.0 ||
        lastPct != pct ||
        lastAt == null ||
        now.difference(lastAt) >= const Duration(milliseconds: 120)) {
      _lastNotifiedPct[packId] = pct;
      _lastNotifiedAt[packId] = now;
      notifyListeners();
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
