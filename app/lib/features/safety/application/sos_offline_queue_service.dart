import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/utils/connectivity_utils.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';

@immutable
class PendingSosSyncItem {
  const PendingSosSyncItem({
    required this.sosUuid,
    required this.authorId,
    required this.categoryIndex,
    required this.lat,
    required this.lon,
    required this.message,
    required this.createdAtUtc,
    required this.queuedAtUtc,
    this.sosMode = 'nearby',
    this.localTimeHhmm,
    this.accuracyM,
    this.altitudeM,
    this.batteryPercent,
    this.mountainName,
    this.senderName,
    this.status = 'active',
    this.cancelledAtUtc,
    this.dbSynced = false,
  });

  final String sosUuid;
  final String authorId;
  final String sosMode;
  final String? localTimeHhmm;
  final int categoryIndex;
  final double lat;
  final double lon;
  final int? accuracyM;
  final double? altitudeM;
  final int? batteryPercent;
  final String? mountainName;
  final String? senderName;
  final String message;
  final DateTime createdAtUtc;
  final DateTime queuedAtUtc;
  final String status;
  final DateTime? cancelledAtUtc;
  final bool dbSynced;

  PendingSosSyncItem copyWith({
    String? status,
    DateTime? cancelledAtUtc,
    bool? dbSynced,
  }) =>
      PendingSosSyncItem(
        sosUuid: sosUuid,
        authorId: authorId,
        sosMode: sosMode,
        localTimeHhmm: localTimeHhmm,
        categoryIndex: categoryIndex,
        lat: lat,
        lon: lon,
        accuracyM: accuracyM,
        altitudeM: altitudeM,
        batteryPercent: batteryPercent,
        mountainName: mountainName,
        senderName: senderName,
        message: message,
        createdAtUtc: createdAtUtc,
        queuedAtUtc: queuedAtUtc,
        status: status ?? this.status,
        cancelledAtUtc: cancelledAtUtc ?? this.cancelledAtUtc,
        dbSynced: dbSynced ?? this.dbSynced,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'sosUuid': sosUuid,
        'authorId': authorId,
        'sosMode': sosMode,
        'localTimeHhmm': localTimeHhmm,
        'categoryIndex': categoryIndex,
        'lat': lat,
        'lon': lon,
        'accuracyM': accuracyM,
        'altitudeM': altitudeM,
        'batteryPercent': batteryPercent,
        'mountainName': mountainName,
        'senderName': senderName,
        'message': message,
        'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
        'queuedAtUtc': queuedAtUtc.toUtc().toIso8601String(),
        'status': status,
        'cancelledAtUtc': cancelledAtUtc?.toUtc().toIso8601String(),
        'dbSynced': dbSynced,
      };

  static PendingSosSyncItem? fromJson(Map<String, dynamic> map) {
    final id = map['sosUuid']?.toString().trim() ?? '';
    final lat = (map['lat'] as num?)?.toDouble();
    final lon = (map['lon'] as num?)?.toDouble();
    if (id.isEmpty || lat == null || lon == null) return null;
    final rawMode = map['sosMode']?.toString().trim();
    final normalizedMode =
        rawMode == 'solo_hike' ? 'solo_hike' : 'nearby';
    return PendingSosSyncItem(
      sosUuid: id,
      authorId: map['authorId']?.toString() ?? 'perangkat-lokal',
      sosMode: normalizedMode,
      localTimeHhmm: map['localTimeHhmm']?.toString(),
      categoryIndex: (map['categoryIndex'] as num?)?.toInt() ?? 4,
      lat: lat,
      lon: lon,
      accuracyM: (map['accuracyM'] as num?)?.toInt(),
      altitudeM: (map['altitudeM'] as num?)?.toDouble(),
      batteryPercent: (map['batteryPercent'] as num?)?.toInt(),
      mountainName: map['mountainName']?.toString(),
      senderName: map['senderName']?.toString(),
      message: map['message']?.toString() ?? '',
      createdAtUtc:
          DateTime.tryParse(map['createdAtUtc']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      queuedAtUtc:
          DateTime.tryParse(map['queuedAtUtc']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      status: map['status']?.toString() ?? 'active',
      cancelledAtUtc:
          DateTime.tryParse(map['cancelledAtUtc']?.toString() ?? '')?.toUtc(),
      dbSynced: map['dbSynced'] == true,
    );
  }
}

/// Antrean sinkronisasi SOS otomatis berbasis `SharedPreferences`.
///
/// Menyimpan kejadian SOS yang dipicu saat perangkat offline, lalu segera
/// mengunggahnya ke `/v1/sos/activate` begitu sinyal internet kembali agar
/// kontak darurat online segera menerima push notification prioritas tinggi.
class SosOfflineQueueService extends ChangeNotifier {
  SosOfflineQueueService._({
    bool persist = true,
    bool pruneExpired = true,
  })  : _persist = persist,
        _pruneExpired = pruneExpired;

  static final SosOfflineQueueService instance = SosOfflineQueueService._();

  @visibleForTesting
  factory SosOfflineQueueService.forTesting({
    bool persist = false,
    bool pruneExpired = false,
  }) =>
      SosOfflineQueueService._(
        persist: persist,
        pruneExpired: pruneExpired,
      );

  static const String _storageKey = 'hiqeo_pending_sos_queue_v1';
  static const Duration _maxQueueAge = Duration(hours: 12);
  static final math.Random _retryRandom = math.Random();

  final bool _persist;
  final bool _pruneExpired;
  List<PendingSosSyncItem> _items = <PendingSosSyncItem>[];
  final Set<String> _recentlySyncedIds = <String>{};
  bool _loaded = false;
  bool _flushing = false;
  int _consecutiveFailures = 0;
  Timer? _retryTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  List<PendingSosSyncItem> get pendingItems =>
      List<PendingSosSyncItem>.unmodifiable(_items);

  bool isPending(String sosUuid) =>
      _items.any((item) => item.sosUuid == sosUuid);

  bool wasSynced(String sosUuid) => _recentlySyncedIds.contains(sosUuid);

  bool _isExpired(PendingSosSyncItem item, DateTime nowUtc) =>
      _pruneExpired && nowUtc.difference(item.queuedAtUtc) > _maxQueueAge;

  Future<void> load() async {
    if (_loaded || !_persist) {
      _loaded = true;
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final nowUtc = DateTime.now().toUtc();
          _items = decoded
              .whereType<Map>()
              .map(
                (m) => PendingSosSyncItem.fromJson(Map<String, dynamic>.from(m)),
              )
              .whereType<PendingSosSyncItem>()
              .where((item) => !_isExpired(item, nowUtc))
              .toList();
        }
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    if (!_persist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode(
        _items.map((e) => e.toJson()).toList(growable: false),
      );
      await prefs.setString(_storageKey, payload);
    } catch (_) {}
  }

  Future<void> enqueue(PendingSosSyncItem item) async {
    await load();
    _recentlySyncedIds.remove(item.sosUuid);
    _items.removeWhere((e) => e.sosUuid == item.sosUuid);
    _items.add(item);
    notifyListeners();
    await _save();
    _scheduleBackoffRetry();
  }

  Future<void> enqueueCancelOnly({
    required String sosUuid,
    required String authorId,
    required DateTime cancelledAtUtc,
  }) async {
    await load();
    final existingIdx = _items.indexWhere((e) => e.sosUuid == sosUuid);
    if (existingIdx >= 0) {
      await markCancelled(sosUuid, cancelledAtUtc);
      return;
    }
    _recentlySyncedIds.remove(sosUuid);
    final utc = cancelledAtUtc.toUtc();
    _items.add(
      PendingSosSyncItem(
        sosUuid: sosUuid,
        authorId: authorId,
        categoryIndex: 9,
        lat: 0,
        lon: 0,
        message: '',
        createdAtUtc: utc,
        queuedAtUtc: utc,
        status: 'cancelled',
        cancelledAtUtc: utc,
        dbSynced: true,
      ),
    );
    notifyListeners();
    await _save();
    _scheduleBackoffRetry();
  }

  Future<void> markCancelled(String sosUuid, DateTime cancelledAtUtc) async {
    await load();
    var updated = false;
    final next = <PendingSosSyncItem>[];
    for (final item in _items) {
      if (item.sosUuid != sosUuid) {
        next.add(item);
        continue;
      }
      updated = true;
      // Item yang belum sempat terunggah tidak perlu memicu /activate saat online.
      if (!item.dbSynced) {
        continue;
      }
      next.add(
        item.copyWith(
          status: 'cancelled',
          cancelledAtUtc: cancelledAtUtc.toUtc(),
          dbSynced: true,
        ),
      );
    }
    _items = next;
    if (updated) {
      notifyListeners();
      await _save();
      _scheduleBackoffRetry();
    }
  }

  void startConnectivityAutoSync() {
    if (_connectivitySub != null) return;
    try {
      _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
        if (hasInternetTransport(results)) {
          _consecutiveFailures = 0;
          _retryTimer?.cancel();
          _retryTimer = null;
          unawaited(flushPending());
        }
      });
    } catch (_) {}
  }

  void _scheduleBackoffRetry() {
    if (!_persist || _items.isEmpty) return;
    _retryTimer?.cancel();
    final exponent = math.min(_consecutiveFailures, 5);
    final delaySec =
        math.min(300, (5 * (1 << exponent)) + _retryRandom.nextInt(4));
    _retryTimer = Timer(Duration(seconds: delaySec), () {
      _retryTimer = null;
      unawaited(flushPending());
    });
  }

  Future<int> flushPending({
    Future<bool> Function(PendingSosSyncItem item)? uploaderOverride,
    Future<bool> Function()? connectivityCheckOverride,
  }) async {
    await load();
    if (_flushing || _items.isEmpty) return 0;
    _flushing = true;
    var syncedCount = 0;

    try {
      final nowUtc = DateTime.now().toUtc();
      final beforePrune = _items.length;
      if (_pruneExpired) {
        _items = _items
            .where((item) => !_isExpired(item, nowUtc))
            .toList();
      }
      final pruned = _items.length != beforePrune;
      if (_items.isEmpty) {
        if (pruned) {
          await _save();
          notifyListeners();
        }
        return 0;
      }

      final online = connectivityCheckOverride != null
          ? await connectivityCheckOverride()
          : await _hasNetwork();
      if (!online) {
        if (pruned) {
          await _save();
          notifyListeners();
        }
        return 0;
      }

      final remaining = <PendingSosSyncItem>[];
      var mutatedState = pruned;
      for (final item in List<PendingSosSyncItem>.of(_items)) {
        if (uploaderOverride != null) {
          final ok = await uploaderOverride(item);
          if (ok) {
            syncedCount++;
            _recentlySyncedIds.add(item.sosUuid);
          } else {
            remaining.add(item);
          }
          continue;
        }
        final res = await _uploadToServer(item);
        if (res.done) {
          syncedCount++;
          _recentlySyncedIds.add(item.sosUuid);
        } else {
          if (res.item.dbSynced != item.dbSynced) {
            mutatedState = true;
          }
          remaining.add(res.item);
        }
      }
      _items = remaining;
      if (syncedCount > 0 || mutatedState) {
        await _save();
        notifyListeners();
      }
      if (remaining.isEmpty) {
        _consecutiveFailures = 0;
        _retryTimer?.cancel();
        _retryTimer = null;
      } else if (uploaderOverride == null) {
        _consecutiveFailures++;
        _scheduleBackoffRetry();
      }
    } finally {
      _flushing = false;
    }
    return syncedCount;
  }

  Future<bool> _hasNetwork() async {
    try {
      final res = await Connectivity().checkConnectivity();
      return hasInternetTransport(res);
    } catch (e) {
      debugPrint('[SOS Queue] connectivity check failed: $e');
      return false;
    }
  }

  Future<({bool done, PendingSosSyncItem item})> _uploadToServer(
    PendingSosSyncItem item,
  ) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      return (done: false, item: item);
    }
    final normalizedMode =
        item.sosMode == 'solo_hike' ? 'solo_hike' : 'nearby';
    final cleanMsg = item.message.trim();
    final dbMessage =
        cleanMsg.length > 240 ? cleanMsg.substring(0, 240) : cleanMsg;

    var currentItem = item;
    if (currentItem.status == 'cancelled') {
      if (!currentItem.dbSynced) {
        return (done: true, item: currentItem);
      }
      try {
        await HiqeoBackendServices.apiClient.postJson(
          '/v1/sos/${currentItem.sosUuid}/cancel',
        );
        return (done: true, item: currentItem);
      } catch (error, stackTrace) {
        debugPrint(
          '[SOS Queue] /v1/sos/${currentItem.sosUuid}/cancel failed: $error',
        );
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'sos_queue.cancel',
            extras: <String, Object?>{'sos_id': currentItem.sosUuid},
          ),
        );
        return (done: false, item: currentItem);
      }
    }

    if (!currentItem.dbSynced) {
      try {
        await HiqeoBackendServices.apiClient.postJson(
          '/v1/sos/activate',
          body: <String, Object?>{
            'id': item.sosUuid,
            'sos_mode': normalizedMode,
            if (item.localTimeHhmm != null && item.localTimeHhmm!.isNotEmpty)
              'local_time_hhmm': item.localTimeHhmm,
            'category': item.categoryIndex,
            'lat': item.lat,
            'lon': item.lon,
            if (item.accuracyM != null) 'accuracy_m': item.accuracyM,
            if (item.altitudeM != null) 'altitude_m': item.altitudeM,
            if (item.batteryPercent != null)
              'battery_pct': item.batteryPercent!.clamp(0, 100),
            if (item.mountainName != null && item.mountainName!.trim().isNotEmpty)
              'mountain_name': item.mountainName!.trim(),
            'message': dbMessage,
            'created_at': item.createdAtUtc.toUtc().toIso8601String(),
          },
        );
        currentItem = currentItem.copyWith(dbSynced: true);
      } catch (error, stackTrace) {
        debugPrint(
          '[SOS Queue] /v1/sos/activate failed for ${item.sosUuid}: $error',
        );
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'sos_queue.activate',
            extras: <String, Object?>{'sos_id': item.sosUuid},
          ),
        );
        return (done: false, item: currentItem);
      }
    }
    return (done: true, item: currentItem);
  }

  Future<void> disposeListener() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    await _connectivitySub?.cancel();
    _connectivitySub = null;
  }
}
