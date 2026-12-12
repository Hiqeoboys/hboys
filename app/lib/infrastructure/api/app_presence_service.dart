import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/utils/clock.dart';
import '../notifications/push_notification_service.dart';
import 'hiqeo_backend_services.dart';

typedef PresencePingFn = Future<void> Function();

/// Mengelola kehadiran "Terakhir aktif" (`last_seen_at`) dan sinkronisasi pasif
/// lokasi perangkat ke PostgreSQL PostGIS agar siaran SOS radius 5 km akurat.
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

  void start() {
    if (!_observerAttached) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observerAttached = true;
      } catch (_) {}
    }
    _started = true;
    _startTimer();
    unawaited(pingNow());
  }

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

  Future<bool> pingNow({bool force = false}) async {
    if (_inFlight) return false;
    final now = _clock.nowUtc();
    if (!force &&
        _lastPingAtUtc != null &&
        now.difference(_lastPingAtUtc!) < _minGap) {
      return false;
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
    if (!HiqeoBackendServices.isSignedIn) {
      await PushNotificationService.instance.registerAnonymousDeviceIfPermitted(
        requestPermissions: false,
      );
      unawaited(syncPassiveDeviceLocationIfPermitted());
      return;
    }
    await HiqeoBackendServices.apiClient.postJson('/v1/presence/heartbeat');
    await PushNotificationService.instance.ensureTokenRegistered();
    unawaited(syncPassiveDeviceLocationIfPermitted());
  }

  static Future<void> syncPassiveDeviceLocationIfPermitted({
    bool force = false,
  }) async {
    if (!HiqeoBackendServices.isAvailable || _syncLocationInFlight) return;
    final now = DateTime.now().toUtc();
    if (!force &&
        _lastLocationSyncUtc != null &&
        now.difference(_lastLocationSyncUtc!) < const Duration(minutes: 10)) {
      return;
    }
    _syncLocationInFlight = true;
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always &&
          perm != LocationPermission.whileInUse) {
        return;
      }
      final pos = await Geolocator.getLastKnownPosition();
      if (pos == null ||
          !pos.latitude.isFinite ||
          !pos.longitude.isFinite ||
          (pos.latitude.abs() < 0.0001 && pos.longitude.abs() < 0.0001)) {
        return;
      }
      await syncExplicitDeviceLocation(
        lat: pos.latitude,
        lon: pos.longitude,
        accuracyM: pos.accuracy,
      );
    } catch (_) {
    } finally {
      _syncLocationInFlight = false;
    }
  }

  Future<void> syncDeviceLocation({
    required double lat,
    required double lon,
    num? accuracyM,
    bool force = false,
  }) async {
    if (!HiqeoBackendServices.isAvailable || _syncLocationInFlight) return;
    final now = _clock.nowUtc();
    if (!force &&
        _lastLocationSyncUtc != null &&
        now.difference(_lastLocationSyncUtc!) < const Duration(minutes: 2)) {
      return;
    }
    _syncLocationInFlight = true;
    try {
      await syncExplicitDeviceLocation(
        lat: lat,
        lon: lon,
        accuracyM: accuracyM?.toDouble(),
      );
    } catch (_) {
    } finally {
      _syncLocationInFlight = false;
    }
  }

  static Future<void> syncExplicitDeviceLocation({
    required double lat,
    required double lon,
    double? accuracyM,
  }) async {
    if (!HiqeoBackendServices.isAvailable) return;
    if (!lat.isFinite ||
        !lon.isFinite ||
        (lat.abs() < 0.0001 && lon.abs() < 0.0001)) {
      return;
    }
    if (!HiqeoBackendServices.isSignedIn) {
      await PushNotificationService.instance.registerAnonymousDeviceIfPermitted(
        lat: lat,
        lon: lon,
      );
      _lastLocationSyncUtc = DateTime.now().toUtc();
      return;
    }
    await HiqeoBackendServices.apiClient.putJson(
      '/v1/presence/device-location',
      body: <String, Object?>{
        'lat': lat,
        'lon': lon,
        if (accuracyM != null && accuracyM.isFinite) 'accuracyM': accuracyM,
      },
    );
    _lastLocationSyncUtc = DateTime.now().toUtc();
  }
}
