import 'package:geo_utils/geo_utils.dart';

/// Batas keras radius notifikasi SOS sekitar (tepat 5,0 km = 5.000 meter).
const double kSosNearbyMaxRadiusMeters = 5000.0;

enum SosNearbyRadiusVerdict {
  allowed,
  rejectedPayloadTooFar,
  rejectedDeviceTooFar,
  rejectedUnverifiable,
}

class SosNearbyRadiusResult {
  const SosNearbyRadiusResult({
    required this.verdict,
    this.computedDistanceM,
  });

  final SosNearbyRadiusVerdict verdict;
  final double? computedDistanceM;

  bool get isAllowed => verdict == SosNearbyRadiusVerdict.allowed;
}

bool isValidGeoCoord(double? lat, double? lon) {
  if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
    return false;
  }
  if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) {
    return false;
  }
  if (lat.abs() < 0.0001 && lon.abs() < 0.0001) {
    return false;
  }
  return true;
}

double sosHaversineDistanceMeters(
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  return distanceMeters(LatLng(lat1, lon1), LatLng(lat2, lon2));
}

/// Pertahanan lapis kedua di client: menolak setiap peringatan `sos_nearby`
/// bila jarak server atau jarak GPS perangkat melebihi 5.000 meter.
SosNearbyRadiusResult evaluateSosNearbyRadius({
  required double? payloadDistanceM,
  required double? senderLat,
  required double? senderLon,
  required double? deviceLat,
  required double? deviceLon,
  double maxRadiusM = kSosNearbyMaxRadiusMeters,
}) {
  if (payloadDistanceM != null &&
      (!payloadDistanceM.isFinite ||
          payloadDistanceM < 0.0 ||
          payloadDistanceM > maxRadiusM)) {
    return SosNearbyRadiusResult(
      verdict: SosNearbyRadiusVerdict.rejectedPayloadTooFar,
      computedDistanceM: payloadDistanceM.isFinite ? payloadDistanceM : null,
    );
  }

  final hasSender = isValidGeoCoord(senderLat, senderLon);
  final hasDevice = isValidGeoCoord(deviceLat, deviceLon);

  if (hasSender && hasDevice) {
    final distM = sosHaversineDistanceMeters(
      senderLat!,
      senderLon!,
      deviceLat!,
      deviceLon!,
    );
    if (!distM.isFinite || distM > maxRadiusM) {
      return SosNearbyRadiusResult(
        verdict: SosNearbyRadiusVerdict.rejectedDeviceTooFar,
        computedDistanceM: distM.isFinite ? distM : null,
      );
    }
    return SosNearbyRadiusResult(
      verdict: SosNearbyRadiusVerdict.allowed,
      computedDistanceM: distM,
    );
  }

  if (payloadDistanceM != null &&
      payloadDistanceM.isFinite &&
      payloadDistanceM >= 0.0 &&
      payloadDistanceM <= maxRadiusM) {
    return SosNearbyRadiusResult(
      verdict: SosNearbyRadiusVerdict.allowed,
      computedDistanceM: payloadDistanceM,
    );
  }

  return const SosNearbyRadiusResult(
    verdict: SosNearbyRadiusVerdict.rejectedUnverifiable,
  );
}
