import 'tracking_session.dart';

/// Batas jarak minimum (meter) untuk sesi pendakian: wajib melebihi 1.000 m (`> 1000`).
const double kMinHikingDistanceExclusiveM = 1000.0;

/// Batas jarak minimum (meter) untuk sesi jogging: minimal 500 m (`>= 500`).
const double kMinJoggingDistanceInclusiveM = 500.0;

/// Kode error server saat jarak sesi di bawah batas minimum.
const String kSessionDistanceTooShortCode = 'SESSION_DISTANCE_TOO_SHORT';

/// Pesan snackbar netral saat sesi pendek dibuang.
const String kShortSessionDiscardedSnackMessage =
    'Sesi dibuang karena jarak di bawah batas minimum.';

/// Memvalidasi apakah [distanceM] memenuhi syarat minimum untuk [activityType].
///
/// - Pendakian (`hiking`): valid hanya jika `distanceM > 1000.0`.
/// - Jogging (`jogging`): valid jika `distanceM >= 500.0`.
bool isValidSessionDistance({
  required String activityType,
  required double distanceM,
}) {
  if (!distanceM.isFinite || distanceM <= 0) return false;
  final normalized = TrackingSession.normalizeActivityType(activityType);
  if (normalized == TrackingSession.activityJogging) {
    return distanceM >= kMinJoggingDistanceInclusiveM;
  }
  return distanceM > kMinHikingDistanceExclusiveM;
}

/// Memeriksa apakah [session] memenuhi batas jarak minimum untuk disimpan/disinkronkan.
bool isSessionValidForPersistence(TrackingSession session) =>
    isValidSessionDistance(
      activityType: session.activityType,
      distanceM: session.distanceM,
    );

/// Memformat jarak sesi dalam meter/kilometer untuk pesan konfirmasi atau penolakan.
String formatSessionDistanceForNotice(double distanceM) {
  if (!distanceM.isFinite || distanceM <= 0) return '0 m';
  if (distanceM < 1000.0) {
    return '${distanceM.round()} m';
  }
  if (distanceM == 1000.0) {
    return '1.000 m';
  }
  final km = (distanceM / 1000.0).toStringAsFixed(2).replaceAll('.', ',');
  return '$km km';
}

/// Teks syarat jarak minimum sesuai jenis aktivitas.
String minimumDistanceRequirementText(String activityType) {
  final normalized = TrackingSession.normalizeActivityType(activityType);
  if (normalized == TrackingSession.activityJogging) {
    return 'Jogging minimal 500 m';
  }
  return 'Pendakian minimal melebihi 1 km';
}

/// Pesan konfirmasi saat pengguna mengakhiri sesi di bawah batas minimum.
String shortSessionConfirmMessage({
  required String activityType,
  required double distanceM,
}) {
  final current = formatSessionDistanceForNotice(distanceM);
  final requirement = minimumDistanceRequirementText(activityType);
  return 'Jarak saat ini $current. $requirement. Jika diakhiri sekarang, sesi tidak akan disimpan ke riwayat.';
}

/// Pesan penolakan saat impor aktivitas GPX/Strava berada di bawah batas minimum.
String importDistanceRejectionMessage({
  required String activityType,
  required double distanceM,
}) {
  final current = formatSessionDistanceForNotice(distanceM);
  final requirement = minimumDistanceRequirementText(activityType);
  return 'Aktivitas tidak dapat diimpor karena jarak $current belum memenuhi syarat ($requirement).';
}
