import '../../../infrastructure/power/power_profile_manager.dart';
import '../application/tracking_status.dart';
import '../domain/elevation_profile.dart';
import '../domain/track_point.dart';

/// Teks metrik Pelacakan. Semua nilai berasal dari rekaman nyata; nilai yang
/// belum punya sumber ditampilkan "—", bukan angka karangan.
String formatTimer(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final secs = safe % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${secs.toString().padLeft(2, '0')}';
}

String formatDistanceValue(double meters) {
  final km = meters / 1000;
  return _decimal(km, 1);
}

/// Formatter jarak jogging 2 angka di belakang koma memakai pemisah koma (`0,05`).
String formatJoggingDistanceKm(double meters) {
  final safeMeters = meters.isFinite && meters > 0 ? meters : 0.0;
  final km = (safeMeters / 1000.0).clamp(0.0, 9999.0);
  return _decimal(km, 2);
}

/// Sumber kebenaran tunggal untuk waktu bergerak, jarak, dan pace Jogging
/// baik di halaman Tracking Jogging maupun di notifikasi foreground service Android.
class JoggingDisplayMetrics {
  const JoggingDisplayMetrics({
    required this.movingSeconds,
    required this.timerText,
    required this.hasValidFix,
    required this.isFixStaleNow,
    required this.distanceKmText,
    required this.distanceWithUnit,
    required this.paceText,
    required this.paceWithUnit,
  });

  factory JoggingDisplayMetrics.fromStatus(
    TrackingStatus? status, {
    DateTime? nowUtc,
    int? movingSecondsOverride,
  }) {
    final effectiveMoving =
        movingSecondsOverride ?? status?.movingSeconds ?? 0;
    final hasFix =
        status != null && (status.hasValidFix || status.pointCount > 0);
    final stale = status?.lastValidFixAtUtc != null &&
        isFixStale(
          status!.lastValidFixAtUtc,
          nowUtc ?? DateTime.now().toUtc(),
        );
    final distMeters = hasFix ? status.distanceM : 0.0;
    final distKm = formatJoggingDistanceKm(distMeters);
    final rawPace = (hasFix && status.isMoving && !stale)
        ? formatPaceValue(status.paceSecPerKm)
        : '--:--';
    final paceText = rawPace == '\u2014' ? '--:--' : rawPace;
    return JoggingDisplayMetrics(
      movingSeconds: effectiveMoving < 0 ? 0 : effectiveMoving,
      timerText: formatTimer(effectiveMoving),
      hasValidFix: hasFix,
      isFixStaleNow: stale,
      distanceKmText: distKm,
      distanceWithUnit: '$distKm km',
      paceText: paceText,
      paceWithUnit: '$paceText /km',
    );
  }

  final int movingSeconds;
  final String timerText;
  final bool hasValidFix;
  final bool isFixStaleNow;
  final String distanceKmText;
  final String distanceWithUnit;
  final String paceText;
  final String paceWithUnit;
}

String formatElevationValue(double meters) => _grouped(meters.round());

/// Pace dalam menit:detik per km, dibatasi ke 3:00 (180 dtk) s/d 60:00 (3600 dtk).
String formatPaceValue(double? secondsPerKm) {
  if (secondsPerKm == null ||
      !secondsPerKm.isFinite ||
      secondsPerKm < 180 ||
      secondsPerKm > 3600) {
    return '—';
  }
  final seconds = secondsPerKm.round();
  final minutes = seconds ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$rest';
}

/// Kecepatan vertikal dalam m/jam, dibatasi ke +/- 3.000 m/jam.
String formatVerticalSpeedValue(double? metersPerHour) {
  if (metersPerHour == null || !metersPerHour.isFinite) return '—';
  final clamped = metersPerHour.clamp(-3000.0, 3000.0);
  return _grouped(clamped.round());
}

String formatStepCount(int? steps, {bool estimated = false}) {
  if (steps == null || steps < 0) return '—';
  final grouped = _grouped(steps);
  return estimated ? '~$grouped' : grouped;
}

String formatCaloriesValue(double? kcal) =>
    kcal == null || !kcal.isFinite || kcal < 0 ? '—' : _grouped(kcal.round());

/// Benar bila fix valid terakhir sudah lebih tua dari [maxAge] (bawaan 10 detik).
bool isFixStale(
  DateTime? lastValidFixAtUtc,
  DateTime nowUtc, {
  Duration maxAge = const Duration(seconds: 10),
}) {
  if (lastValidFixAtUtc == null) return false;
  return nowUtc.difference(lastValidFixAtUtc) > maxAge;
}

String profileLabel(PowerProfile profile) => switch (profile) {
      PowerProfile.normal => 'Normal',
      PowerProfile.saver => 'Hemat',
      PowerProfile.critical => 'Kritis',
    };

/// Sampel ketinggian dari titik yang benar-benar tercatat (tiap 10 m atau 5 dtk,
/// dihaluskan rata-rata bergerak 5 titik, maksimal 120 titik).
List<double> elevationSeries(
  List<TrackPoint> points, {
  int maxSamples = 120,
}) =>
    buildElevationProfile(points, maxSamples: maxSamples);

String _decimal(double value, int digits) {
  final text = value.toStringAsFixed(digits);
  return text.replaceAll('.', ',');
}

String _grouped(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return negative ? '-$buffer' : buffer.toString();
}

/// Rentang skala dinamis untuk pengukur Ritme Pace & Kecepatan Vertikal.
class TrackingGaugeScale {
  const TrackingGaugeScale({
    required this.leftLabel,
    required this.rightLabel,
    required this.normalizedValue,
  });

  final String leftLabel;
  final String rightLabel;
  final double normalizedValue;
}

String _formatGaugePaceMmSs(int totalSeconds) {
  final safe = totalSeconds < 0 ? 0 : totalSeconds;
  final minutes = safe ~/ 60;
  final seconds = safe % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

/// Menghitung skala dinamis Ritme Pace jogging (kelipatan 5 menit; makin kanan makin cepat).
TrackingGaugeScale computeJoggingPaceGaugeScale(
  double? paceSecPerKm, {
  required bool active,
}) {
  if (!active ||
      paceSecPerKm == null ||
      !paceSecPerKm.isFinite ||
      paceSecPerKm <= 0) {
    return const TrackingGaugeScale(
      leftLabel: '10:00',
      rightLabel: '05:00',
      normalizedValue: 0.0,
    );
  }
  if (paceSecPerKm <= 300.0) {
    const slowSec = 300.0;
    const fastSec = 60.0;
    final norm = ((slowSec - paceSecPerKm) / (slowSec - fastSec)).clamp(0.0, 1.0);
    return TrackingGaugeScale(
      leftLabel: _formatGaugePaceMmSs(slowSec.round()),
      rightLabel: _formatGaugePaceMmSs(fastSec.round()),
      normalizedValue: norm,
    );
  }
  final bandIndex = ((paceSecPerKm - 1e-6) / 300.0).ceil().clamp(2, 12);
  final slowSec = bandIndex * 300.0;
  final fastSec = (bandIndex - 1) * 300.0;
  final norm = ((slowSec - paceSecPerKm) / (slowSec - fastSec)).clamp(0.0, 1.0);
  return TrackingGaugeScale(
    leftLabel: _formatGaugePaceMmSs(slowSec.round()),
    rightLabel: _formatGaugePaceMmSs(fastSec.round()),
    normalizedValue: norm,
  );
}

(double low, double high) _verticalBandForSpeed(double absSpeedMph) {
  if (absSpeedMph <= 300.0) return (0.0, 300.0);
  if (absSpeedMph <= 600.0) return (300.0, 600.0);
  if (absSpeedMph <= 1000.0) return (600.0, 1000.0);
  final stepIndex = ((absSpeedMph - 1e-6) / 500.0).ceil().clamp(3, 6);
  final high = stepIndex * 500.0;
  return (high - 500.0, high);
}

/// Menghitung skala dinamis Kecepatan Vertikal (`0..300`, `300..600`, `600..1.000` m/jam, serta rentang negatif saat turun).
TrackingGaugeScale computeHikingVerticalGaugeScale(
  double? verticalSpeedMph, {
  required bool active,
}) {
  if (!active ||
      verticalSpeedMph == null ||
      !verticalSpeedMph.isFinite ||
      verticalSpeedMph.abs() < 1e-3) {
    return const TrackingGaugeScale(
      leftLabel: '0 m/jam',
      rightLabel: '300 m/jam',
      normalizedValue: 0.0,
    );
  }
  final isDescending = verticalSpeedMph < 0;
  final absSpeed = verticalSpeedMph.abs().clamp(0.0, 3000.0);
  final (low, high) = _verticalBandForSpeed(absSpeed);
  final span = high - low <= 1e-6 ? 300.0 : (high - low);
  final norm = ((absSpeed - low) / span).clamp(0.0, 1.0);
  final lowInt = low.round();
  final highInt = high.round();
  if (isDescending) {
    final leftLabel =
        lowInt == 0 ? '0 m/jam' : '-${_grouped(lowInt)} m/jam';
    final rightLabel = '-${_grouped(highInt)} m/jam';
    return TrackingGaugeScale(
      leftLabel: leftLabel,
      rightLabel: rightLabel,
      normalizedValue: norm,
    );
  }
  return TrackingGaugeScale(
    leftLabel: '${_grouped(lowInt)} m/jam',
    rightLabel: '${_grouped(highInt)} m/jam',
    normalizedValue: norm,
  );
}
