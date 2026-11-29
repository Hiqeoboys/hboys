import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../tracking/application/tracking_controller.dart';

class SosFix {
  const SosFix({
    required this.lat,
    required this.lon,
    this.accuracyM,
    this.altitudeM,
  });

  final double lat;
  final double lon;
  final int? accuracyM;
  final double? altitudeM;
}

abstract interface class SosLocationProvider {
  /// Mengembalikan `null` bila tidak ada posisi nyata yang tersedia. Tidak
  /// pernah mengarang koordinat.
  Future<SosFix?> locate();
}

/// Urutan sumber: titik terakhir sesi rekaman aktif (jika masih segar),
/// perbaikan GPS baru berakurasi tinggi, lalu posisi terakhir perangkat sebagai
/// fallback agar SOS online selalu memakai koordinat perangkat yang aktual.
class DeviceSosLocationProvider implements SosLocationProvider {
  const DeviceSosLocationProvider({
    this.currentFixTimeout = const Duration(seconds: 6),
  });

  final Duration currentFixTimeout;

  @override
  Future<SosFix?> locate() async {
    try {
      final tracking = TrackingController.instance;
      if (tracking.isRecording) {
        final latest = await tracking.latestRecordedPoint();
        if (latest != null &&
            DateTime.now().toUtc().difference(latest.timestampUtc).abs() <=
                const Duration(minutes: 2)) {
          return SosFix(
            lat: latest.lat,
            lon: latest.lon,
            accuracyM: _accuracy(latest.accuracyM),
            altitudeM: latest.altitudeM,
          );
        }
      }
    } catch (e) {
      debugPrint('[SOS Location] latestRecordedPoint failed: $e');
    }

    try {
      if (await Geolocator.isLocationServiceEnabled()) {
        final permission = await Geolocator.checkPermission();
        if (permission != LocationPermission.denied &&
            permission != LocationPermission.deniedForever) {
          final position = await Geolocator.getCurrentPosition(
            locationSettings: LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: currentFixTimeout,
            ),
          );
          return _fromPosition(position);
        }
      }
    } catch (e) {
      debugPrint('[SOS Location] getCurrentPosition failed: $e');
    }

    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) return _fromPosition(lastKnown);
    } catch (e) {
      debugPrint('[SOS Location] getLastKnownPosition failed: $e');
    }
    return null;
  }

  static SosFix _fromPosition(Position position) => SosFix(
        lat: position.latitude,
        lon: position.longitude,
        accuracyM: _accuracy(position.accuracy),
        altitudeM: position.altitude.isFinite && position.altitude != 0
            ? position.altitude
            : null,
      );

  static int _accuracy(double meters) =>
      meters.isFinite && meters >= 0 ? meters.round() : 0;
}
