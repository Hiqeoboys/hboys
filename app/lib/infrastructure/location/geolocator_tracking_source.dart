import 'dart:async';
import 'dart:io';

import 'package:geolocator/geolocator.dart';

import '../../features/tracking/application/tracking_runtime.dart';
import '../../features/tracking/domain/track_point.dart';
import '../power/power_profile_manager.dart';
import 'barometer_altitude.dart';

/// Sumber GPS nyata. Android menjalankan tracking runtime di isolate utama agar
/// mendapat akses `FusedLocationProviderClient` (Google Play Services) sekaligus
/// fallback otomatis ke `LocationManager` jika Play Services gagal; iOS memakai
/// background location mode.
class GeolocatorTrackingSource implements TrackingLocationSource {
  const GeolocatorTrackingSource();

  @override
  Future<TrackingAccess> checkAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return TrackingAccess.serviceDisabled;
    }
    return switch (await Geolocator.checkPermission()) {
      LocationPermission.always => TrackingAccess.granted,
      LocationPermission.whileInUse => TrackingAccess.whileInUse,
      LocationPermission.denied => TrackingAccess.denied,
      LocationPermission.deniedForever => TrackingAccess.deniedForever,
      LocationPermission.unableToDetermine => TrackingAccess.unableToDetermine,
    };
  }

  LocationSettings _buildSettings(
    PowerProfileConfig config, {
    required bool forceLocationManager,
  }) {
    if (Platform.isAndroid) {
      return AndroidSettings(
        forceLocationManager: forceLocationManager,
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: config.gpsInterval,
      );
    }
    return AppleSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      activityType: ActivityType.fitness,
      pauseLocationUpdatesAutomatically: false,
      showBackgroundLocationIndicator: true,
      allowBackgroundLocationUpdates: true,
    );
  }

  @override
  Stream<TrackPoint> positions(PowerProfileConfig config) {
    final barometer = BarometerAltitude();
    StreamSubscription<Position>? subscription;
    DateTime? streamStartedAtUtc;
    var receivedLiveFix = false;
    var fellBackToLocationManager = false;
    late final StreamController<TrackPoint> controller;

    void emitPosition(Position position) {
      if (controller.isClosed) return;
      receivedLiveFix = true;
      controller.add(_toTrackPoint(position, barometer));
    }

    void listenStream({required bool forceLocationManager}) {
      subscription?.cancel();
      final settings = _buildSettings(
        config,
        forceLocationManager: forceLocationManager,
      );
      subscription = Geolocator.getPositionStream(locationSettings: settings)
          .listen(
        emitPosition,
        onError: (Object error, StackTrace stackTrace) {
          if (Platform.isAndroid &&
              !forceLocationManager &&
              !fellBackToLocationManager &&
              !controller.isClosed) {
            fellBackToLocationManager = true;
            listenStream(forceLocationManager: true);
            return;
          }
          if (!controller.isClosed) {
            controller.addError(error, stackTrace);
          }
        },
        onDone: () {
          if (!controller.isClosed) {
            unawaited(controller.close());
          }
        },
      );
    }

    Future<void> emitWarmStartFix() async {
      try {
        final last = await Geolocator.getLastKnownPosition(
          forceAndroidLocationManager: false,
        );
        final startedAt = streamStartedAtUtc;
        if (last != null && !receivedLiveFix && !controller.isClosed) {
          final tsUtc = last.timestamp.toUtc();
          final isFreshSinceListen =
              startedAt == null || !tsUtc.isBefore(startedAt);
          final age = DateTime.now().toUtc().difference(tsUtc);
          if (isFreshSinceListen &&
              age.abs() <= const Duration(seconds: 20) &&
              last.accuracy.isFinite &&
              last.accuracy <= 35.0) {
            emitPosition(last);
          }
        }
      } catch (_) {}

      if (receivedLiveFix || controller.isClosed) return;
      try {
        final current = await Geolocator.getCurrentPosition(
          locationSettings: _buildSettings(
            config,
            forceLocationManager: false,
          ),
        ).timeout(const Duration(seconds: 6));
        if (!receivedLiveFix && !controller.isClosed) {
          emitPosition(current);
        }
      } catch (_) {}
    }

    controller = StreamController<TrackPoint>(
      onListen: () {
        streamStartedAtUtc = DateTime.now().toUtc();
        barometer.start();
        listenStream(forceLocationManager: false);
        unawaited(emitWarmStartFix());
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () async {
        await subscription?.cancel();
        await barometer.stop();
      },
    );
    return controller.stream;
  }

  TrackPoint _toTrackPoint(Position position, BarometerAltitude barometer) {
    final baroAltitude = barometer.altitudeFor(position);
    final double? altitude =
        baroAltitude ?? (position.hasAltitude ? position.altitude : null);
    final double? altitudeAccuracy = baroAltitude != null
        ? BarometerAltitude.reportedAccuracyM
        : (position.hasAltitudeAccuracy && position.altitudeAccuracy > 0
            ? position.altitudeAccuracy
            : null);
    return TrackPoint(
      lat: position.latitude,
      lon: position.longitude,
      timestampUtc: position.timestamp.toUtc(),
      accuracyM: position.accuracy,
      altitudeM: altitude,
      altitudeAccuracyM: altitudeAccuracy,
      speedMps:
          position.hasSpeed && position.speed >= 0 ? position.speed : null,
      heading: position.heading.isFinite &&
              position.heading >= 0 &&
              position.heading <= 360
          ? position.heading
          : null,
      speedAccuracyMps: position.hasSpeedAccuracy && position.speedAccuracy > 0
          ? position.speedAccuracy
          : null,
      isMocked: position.isMocked,
      receivedAtUtc: DateTime.now().toUtc(),
    );
  }
}
