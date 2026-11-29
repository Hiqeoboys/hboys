import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/clock.dart';
import '../notifications/push_notification_service.dart';
import 'supabase_services.dart';

typedef PresencePingFn = Future<void> Function();

/// Mengelola kehadiran "Terakhir aktif" (`profiles.last_seen_at`) berdasarkan
/// pembukaan aplikasi (lifecycle `resumed` & heartbeat berkala setiap 2,5 menit),
/// serta sinkronisasi pasif lokasi terakhir perangkat (tanpa prompt izin)
/// agar siaran SOS darurat radius 5 km dapat menjangkau pendaki sekitar.
class AppPresenceService with WidgetsBindingObserver {
  AppPresenceService({
    PresencePingFn? pingFn,
    Clock clock = const SystemClock(),
    Duration interval = const Duration(minutes: 2, seconds: 30),
    Duration minGap = const Duration(seconds: 30),
  })  : _pingFn = pingFn ?? _defaultPing,
        _clock = clock,
        _interval = interval,
        _minGap = minGap;

  static final AppPresenceService instance = AppPresenceService();
  static DateTime? _lastLocationSyncUtc;
  static bool _syncLocationInFlight = false;

  final PresencePingFn _pingFn;
  final Clock _clock;
  final Duration _interval;
  final Duration _minGap;

  Timer? _timer;
  bool _started = false;
  bool _observerAttached = false;
  bool _inFlight = false;
  DateTime? _lastPingAtUtc;

  bool get isStarted => _started;
  bool get isHeartbeatActive => _timer?.isActive ?? false;

  /// Mulai mengamati lifecycle aplikasi dan menjalankan ping kehadiran berkala.
  void start() {
    if (!_observerAttached) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observerAttached = true;
      } catch (_) {
        // Aman pada unit test tanpa WidgetsBinding.
      }
    }
    _started = true;
    _startTimer();
    unawaited(pingNow());
  }

  /// Menghentikan observer dan timer heartbeat (dipanggil saat logout / hapus akun).
  void stop() {
    _started = false;
    _stopTimer();
    if (_observerAttached) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observerAttached = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_started) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _startTimer();
        unawaited(pingNow());
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _stopTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) {
      unawaited(pingNow());
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  /// Mengirim pembaruan `profiles.last_seen_at = now()` dengan throttle agar
  /// event resume beruntun tidak membebani database.
  Future<bool> pingNow({bool force = false}) async {
    if (_inFlight) return false;
    final now = _clock.nowUtc();
    if (!force && _lastPingAtUtc != null) {
      final elapsed = now.difference(_lastPingAtUtc!);
      if (elapsed < _minGap) return false;
    }

    _inFlight = true;
    try {
      await _pingFn();
      _lastPingAtUtc = _clock.nowUtc();
      return true;
    } catch (_) {
      return false;
    } finally {
      _inFlight = false;
    }
  }

  static Future<void> _defaultPing() async {
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;
    try {
      await client.rpc('touch_last_seen');
    } on PostgrestException catch (error) {
      final msg = '${error.message} ${error.details ?? ''}';
      if (error.code == 'PGRST202' ||
          error.code == '42883' ||
          msg.contains('touch_last_seen')) {
        await client
            .from('profiles')
            .update(<String, dynamic>{
              'last_seen_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', user.id);
      }
    } catch (_) {}
    unawaited(instance.syncDeviceLocation());
    unawaited(PushNotificationService.instance.ensureTokenRegistered());
  }

  /// Menyinkronkan koordinat terakhir perangkat ke `public.user_device_locations`
  /// agar lookup SOS radius 5 km selalu menemukan pengguna aktif di sekitar.
  Future<bool> syncDeviceLocation({
    double? lat,
    double? lon,
    int? accuracyM,
    bool force = false,
  }) async {
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return false;

    final now = _clock.nowUtc();
    if (!force &&
        _lastLocationSyncUtc != null &&
        now.difference(_lastLocationSyncUtc!) < const Duration(minutes: 2)) {
      return false;
    }
    if (_syncLocationInFlight) return false;
    _syncLocationInFlight = true;
    try {
      var resolvedLat = lat;
      var resolvedLon = lon;
      var resolvedAcc = accuracyM;

      if (resolvedLat == null || resolvedLon == null) {
        final serviceOn = await Geolocator.isLocationServiceEnabled();
        if (!serviceOn) return false;
        final perm = await Geolocator.checkPermission();
        if (perm != LocationPermission.whileInUse &&
            perm != LocationPermission.always) {
          return false;
        }
        var pos = await Geolocator.getLastKnownPosition();
        final isStale = pos == null ||
            now.difference(pos.timestamp.toUtc()).abs() >
                const Duration(minutes: 2);
        if (isStale) {
          try {
            pos = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.low,
                timeLimit: Duration(seconds: 8),
              ),
            );
          } catch (e) {
            debugPrint('[Presence] getCurrentPosition fallback error: $e');
          }
        }
        if (pos == null) return false;
        resolvedLat = pos.latitude;
        resolvedLon = pos.longitude;
        resolvedAcc = pos.accuracy.isFinite ? pos.accuracy.round() : null;
      }

      if (!resolvedLat.isFinite || !resolvedLon.isFinite) return false;
      await client.rpc(
        'upsert_my_device_location',
        params: <String, dynamic>{
          'p_lat': resolvedLat,
          'p_lon': resolvedLon,
          'p_accuracy_m': resolvedAcc,
        },
      );
      _lastLocationSyncUtc = _clock.nowUtc();
      return true;
    } catch (e) {
      debugPrint('[Presence] upsert_my_device_location failed: $e');
      return false;
    } finally {
      _syncLocationInFlight = false;
    }
  }

  @visibleForTesting
  void resetThrottleForTesting() {
    _lastPingAtUtc = null;
  }
}
