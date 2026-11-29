import '../../tracking/domain/tracking_session.dart';

/// Mengembalikan `true` hanya untuk sesi selesai yang valid (punya jarak,
/// waktu bergerak, elevasi, puncak, atau sesi jalur gunung yang benar-benar
/// dijalankan, bukan sesi uji/batal kosong 0 m / 0 dtk).
bool isMeaningfulCompletedSession(TrackingSession session) {
  if (session.status != TrackingSessionStatus.completed) return false;
  if (session.reachedSummit ||
      session.distanceM >= 10.0 ||
      session.movingSeconds >= 1 ||
      session.elevationGainM > 0) {
    return true;
  }
  final hasRouteContext = (session.mountainName?.trim().isNotEmpty ?? false) ||
      (session.trailName?.trim().isNotEmpty ?? false);
  final elapsedSec = session.endedAtUtc == null
      ? 0
      : session.endedAtUtc!.difference(session.startedAtUtc).inSeconds;
  return hasRouteContext && elapsedSec >= 3;
}

/// Nilai tanjakan kanonik satu sesi agar Profil, Riwayat, & Analitik selalu
/// menjumlahkan angka yang persis sama.
double canonicalSessionElevationGain(TrackingSession session) {
  final gain = session.elevationGainM;
  if (!gain.isFinite || gain <= 0) return 0.0;
  return gain;
}

/// Mengembalikan hanya sesi pendakian (non-jogging) selesai yang valid.
List<TrackingSession> validCompletedHikingSessions(
  Iterable<TrackingSession> sessions,
) =>
    sessions
        .where((s) => isMeaningfulCompletedSession(s) && !s.isJogging)
        .toList(growable: false);

/// Ringkasan lokal untuk layar Profil. Hanya sesi pendakian (non-jogging)
/// selesai yang valid dihitung agar statistik Profil konsisten 100% dengan
/// tab Riwayat Pendakian.
class ProfileSummary {
  const ProfileSummary({
    required this.hikeCount,
    required this.distanceM,
    required this.elevationGainM,
    this.maxElevationM = 0.0,
  });

  static const ProfileSummary empty = ProfileSummary(
    hikeCount: 0,
    distanceM: 0,
    elevationGainM: 0,
    maxElevationM: 0,
  );

  factory ProfileSummary.fromSessions(Iterable<TrackingSession> sessions) {
    var count = 0;
    var distance = 0.0;
    var gain = 0.0;
    var maxElevation = 0.0;
    for (final session in validCompletedHikingSessions(sessions)) {
      count++;
      if (session.distanceM.isFinite && session.distanceM > 0) {
        distance += session.distanceM;
      }
      gain += canonicalSessionElevationGain(session);
      final ele = session.maxElevationM;
      if (ele != null && ele.isFinite && ele > maxElevation) {
        maxElevation = ele;
      }
    }
    return ProfileSummary(
      hikeCount: count,
      distanceM: distance,
      elevationGainM: gain,
      maxElevationM: maxElevation,
    );
  }

  final int hikeCount;
  final double distanceM;
  final double elevationGainM;
  final double maxElevationM;

  String get hikeCountLabel => '$hikeCount';

  String get distanceLabel => formatProfileDistance(distanceM);

  String get elevationGainLabel => '${_grouped(elevationGainM.round())} m';

  /// Digit ramah `DotMatrixText` (`0-9` dan `.`) untuk kartu jarak Profil.
  String get distanceKmDigits {
    final safe = distanceM.isFinite && distanceM > 0 ? distanceM : 0.0;
    final km = safe / 1000;
    if (km <= 0.05) return '0';
    if (km >= 10) return '${km.round()}';
    return km.toStringAsFixed(1);
  }

  /// Digit ramah `DotMatrixText` (`0-9`) untuk kartu elevasi maksimal Profil.
  String get maxElevationDigits => '${maxElevationM.round()}';
}

/// Angka jarak profil mengikuti contoh rancangan: 31 km dan 148 km tanpa
/// desimal. Jarak di bawah 10 km tetap satu desimal supaya pendakian pendek
/// tidak tampak nol.
String formatProfileDistance(double meters) {
  final safe = meters.isFinite && meters > 0 ? meters : 0.0;
  final km = safe / 1000;
  if (km >= 10) return '${_grouped(km.round())} km';
  final text = km.toStringAsFixed(1).replaceAll('.', ',');
  return text == '0,0' ? '0 km' : '$text km';
}

String _grouped(int value) {
  if (value == 0) return '0';
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return value < 0 ? '−$buffer' : buffer.toString();
}
