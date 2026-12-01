import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../trails/domain/gpx_trail_parser.dart';
import '../../trails/domain/track_route.dart';
import 'map_package.dart';

/// Memformat durasi menit menjadi label ringkas bahasa Indonesia (contoh: `3 jam 15 mnt`).
String formatTrailDurationId(int minutes) {
  final clamped = minutes < 1 ? 1 : minutes;
  final hours = clamped ~/ 60;
  final rem = clamped % 60;
  if (hours == 0) return '$rem mnt';
  if (rem == 0) return '$hours jam';
  return '$hours jam $rem mnt';
}

const List<String> _indonesianMonthNames = <String>[
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

/// Memformat tanggal verifikasi admin menjadi `<Bulan Tahun>` (contoh: `Desember 2026`).
String formatVerifiedMonthYearId(DateTime dateTime) {
  final local = dateTime.toLocal();
  final monthName = _indonesianMonthNames[(local.month - 1).clamp(0, 11)];
  return '$monthName ${local.year}';
}

String _groupIndonesianThousands(String digits) {
  if (digits.length < 4) return digits;
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write('.');
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// Merapikan format nominal estimasi HTM (mis. `Rp25000` -> `Rp 25.000`,
/// `Rp. 20,000-35,000` -> `Rp 20.000 - 35.000`, `Rp 15.0000` -> `Rp 150.000`)
/// sambil menjaga satuan pendek seperti `Rp 1,5 jt`.
String normalizeHtmEstimate(String raw) {
  var s = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return '';

  s = s.replaceAll(RegExp(r'\.{2,}'), '.');
  s = s.replaceAllMapped(
    RegExp(r'\b[rR][pP]\.?\s*(?=\d)'),
    (_) => 'Rp ',
  );
  s = s.replaceAll(RegExp(r'\s*[\u2013\u2014]\s*'), ' - ');
  s = s.replaceAllMapped(
    RegExp(r'(\d)\s*-\s*(\d)'),
    (m) => '${m.group(1)} - ${m.group(2)}',
  );

  final multiplierAhead = RegExp(
    r'^\s*(?:jt|juta|miliar|milyar|ribu|rb)\b',
    caseSensitive: false,
  );

  s = s.replaceAllMapped(RegExp(r'\d+(?:[.,]\d+)*'), (match) {
    var token = match.group(0)!;
    final after = s.substring(match.end);
    if (multiplierAhead.hasMatch(after) &&
        RegExp(r'^\d{1,3}[.,]\d{1,2}$').hasMatch(token)) {
      return token;
    }

    // Hapus sen nol di akhir format rupiah (mis. `25.000,00` -> `25.000`).
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+,00$').hasMatch(token)) {
      token = token.substring(0, token.length - 3);
    }

    if (!token.contains('.') && !token.contains(',')) {
      return _groupIndonesianThousands(token);
    }

    if (token.contains(',') && !token.contains('.')) {
      final parts = token.split(',');
      final validCommaThousands = parts.length >= 2 &&
          parts.first.isNotEmpty &&
          parts.first.length <= 3 &&
          parts.skip(1).every((g) => g.length == 3);
      if (validCommaThousands) {
        return parts.join('.');
      }
      final digitsOnly = parts.join();
      return _groupIndonesianThousands(digitsOnly);
    }

    if (token.contains('.') && !token.contains(',')) {
      final parts = token.split('.');
      final validDotThousands = parts.length >= 2 &&
          parts.first.isNotEmpty &&
          parts.first.length <= 3 &&
          parts.skip(1).every((g) => g.length == 3);
      if (validDotThousands) {
        return token;
      }
      final digitsOnly = parts.join();
      return _groupIndonesianThousands(digitsOnly);
    }

    final digitsOnly = token.replaceAll(RegExp(r'[.,]'), '');
    return _groupIndonesianThousands(digitsOnly);
  });

  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _cleanText(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

int? _parseInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double? _parseDouble(Object? raw) {
  if (raw is double) return raw.isFinite ? raw : null;
  if (raw is num) {
    final v = raw.toDouble();
    return v.isFinite ? v : null;
  }
  if (raw is String) {
    final v = double.tryParse(raw.trim());
    return (v != null && v.isFinite) ? v : null;
  }
  return null;
}

bool? _parseNullableBool(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw.toInt() != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return null;
}

DateTime? _parseDateUtc(Object? raw) {
  final s = _cleanText(raw);
  if (s == null) return null;
  return DateTime.tryParse(s)?.toUtc();
}

List<String> _parseStringList(Object? raw) {
  Object? source = raw;
  if (source is String) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return const <String>[];
    try {
      source = jsonDecode(trimmed);
    } catch (_) {
      return const <String>[];
    }
  }
  if (source is! Iterable) return const <String>[];
  final out = <String>[];
  for (final item in source) {
    final s = _cleanText(item);
    if (s != null) out.add(s);
  }
  return List<String>.unmodifiable(out);
}

/// Model terpadu informasi jalur gunung yang memisahkan data otomatis GPX
/// (metrik, estimasi Naismith, urutan pos) dan data kurasi admin Hiqeo.
@immutable
class MountainTrailGuide {
  const MountainTrailGuide({
    required this.trailId,
    required this.mountainName,
    required this.routeName,
    required this.gpxFilename,
    this.distanceKm,
    this.maxElevationM,
    this.elevationGainM,
    this.estimatedAscentMinutes,
    this.estimatedDescentMinutes,
    this.waypointNames = const <String>[],
    this.gpxSyncedAtUtc,
    this.trailStatus = 'open',
    this.trailStatusNote,
    this.difficultyLevel,
    this.beginnerFriendly,
    this.htmEstimate,
    this.htmNote,
    this.bookingType,
    this.bookingUrl,
    this.bookingLabel,
    this.guidePolicy,
    this.requirements = const <String>[],
    this.waterSourceInfo,
    this.facilitiesInfo,
    this.safetyNotes,
    this.verifiedAtUtc,
    this.updatedAtUtc,
    this.cachedAtUtc,
    this.isFromServer = false,
  });

  final String trailId;
  final String mountainName;
  final String routeName;
  final String gpxFilename;

  // Data otomatis GPX
  final double? distanceKm;
  final int? maxElevationM;
  final int? elevationGainM;
  final int? estimatedAscentMinutes;
  final int? estimatedDescentMinutes;
  final List<String> waypointNames;
  final DateTime? gpxSyncedAtUtc;

  // Data kurasi admin
  final String trailStatus;
  final String? trailStatusNote;
  final String? difficultyLevel;
  final bool? beginnerFriendly;
  final String? htmEstimate;
  final String? htmNote;
  final String? bookingType;
  final String? bookingUrl;
  final String? bookingLabel;
  final String? guidePolicy;
  final List<String> requirements;
  final String? waterSourceInfo;
  final String? facilitiesInfo;
  final String? safetyNotes;
  final DateTime? verifiedAtUtc;
  final DateTime? updatedAtUtc;
  final DateTime? cachedAtUtc;
  final bool isFromServer;

  bool get isStatusCurated => isFromServer;

  bool get hasTicketSection =>
      htmEstimate != null ||
      htmNote != null ||
      bookingType != null ||
      bookingUrl != null ||
      bookingLabel != null;

  bool get hasFieldNotesSection =>
      waterSourceInfo != null || facilitiesInfo != null || safetyNotes != null;

  bool get hasAdminCuration =>
      verifiedAtUtc != null ||
      difficultyLevel != null ||
      beginnerFriendly != null ||
      guidePolicy != null ||
      hasTicketSection ||
      requirements.isNotEmpty ||
      hasFieldNotesSection ||
      trailStatusNote != null ||
      (isFromServer && trailStatus != 'open');

  String get trailStatusLabel => switch (trailStatus) {
        'closed' => 'Tutup Sementara',
        'restricted' => 'Terbatas',
        _ => 'Buka',
      };

  String get trailStatusShortLabel => switch (trailStatus) {
        'closed' => 'Tutup',
        'restricted' => 'Terbatas',
        _ => 'Jalur Buka',
      };

  String? get difficultyLabel {
    switch (difficultyLevel) {
      case 'pemula':
        return 'Ramah Pemula';
      case 'menengah':
        return 'Menengah';
      case 'mahir':
        return 'Mahir';
    }
    if (beginnerFriendly == true) return 'Ramah Pemula';
    return null;
  }

  String? get guidePolicyLabel => switch (guidePolicy) {
        'optional' => 'Pemandu Opsional',
        'recommended' => 'Disarankan Pemandu',
        'mandatory' => 'Wajib Pemandu Lokal',
        _ => null,
      };

  String? get guidePolicyShortLabel => switch (guidePolicy) {
        'optional' => 'Opsional',
        'recommended' => 'Disarankan',
        'mandatory' => 'Wajib Guide',
        _ => null,
      };

  String? get bookingTypeLabel => switch (bookingType) {
        'online' => 'Online',
        'onsite' => 'Di Lokasi',
        'both' => 'Online & Di Lokasi',
        _ => null,
      };

  String? get bookingTypeShortLabel => switch (bookingType) {
        'online' => 'Online',
        'onsite' => 'Di Lokasi',
        'both' => 'Online & Lokasi',
        _ => null,
      };

  /// Membangun fallback murni dari berkas/metrik GPX lokal saat offline & belum ter-cache.
  factory MountainTrailGuide.fromLocalGpx({
    required String trailId,
    required String mountainName,
    required String routeName,
    String? gpxFilename,
    TrackRoute? route,
    MapTrail? fallbackTrail,
  }) {
    final cleanId = trailId.trim().isNotEmpty
        ? trailId.trim()
        : (fallbackTrail?.id ?? 'jalur');
    final distM = (route != null && route.totalDistanceM > 0)
        ? route.totalDistanceM
        : (fallbackTrail?.effectiveDistanceM ?? 0.0);
    final gainM = (route != null && route.totalElevationGainM > 0)
        ? route.totalElevationGainM
        : (fallbackTrail?.elevationGainM ?? 0.0);
    final maxElev = route?.maxElevationM ?? fallbackTrail?.maxElevationM;

    final hasMetrics = distM > 0 || gainM > 0;
    final durations = hasMetrics
        ? estimateTrailDurationsNaismith(
            distanceM: distM,
            elevationGainM: gainM,
          )
        : null;

    final waypoints =
        route != null ? extractOrderedWaypointNames(route) : const <String>[];
    final assetPath = fallbackTrail?.gpxAssetPath ?? '';
    final fileName = _cleanText(gpxFilename) ??
        (assetPath.isNotEmpty ? assetPath.split('/').last : '');

    return MountainTrailGuide(
      trailId: cleanId,
      mountainName: mountainName.trim().isNotEmpty ? mountainName.trim() : 'Gunung',
      routeName: routeName.trim().isNotEmpty
          ? routeName.trim()
          : (fallbackTrail?.name ?? 'Jalur Utama'),
      gpxFilename: fileName,
      distanceKm: distM > 0 ? ((distM / 1000.0) * 100).round() / 100.0 : null,
      maxElevationM: maxElev != null && maxElev > 0 ? maxElev.round() : null,
      elevationGainM: gainM > 0 ? gainM.round() : null,
      estimatedAscentMinutes: durations?.ascentMinutes,
      estimatedDescentMinutes: durations?.descentMinutes,
      waypointNames: waypoints,
      isFromServer: false,
    );
  }

  factory MountainTrailGuide.fromRemoteJson(Map<String, dynamic> row) {
    final statusRaw = (_cleanText(row['trail_status']) ?? 'open').toLowerCase();
    final safeStatus =
        (statusRaw == 'closed' || statusRaw == 'restricted') ? statusRaw : 'open';
    return MountainTrailGuide(
      trailId: _cleanText(row['trail_id']) ?? '',
      mountainName: _cleanText(row['mountain_name']) ?? 'Gunung',
      routeName: _cleanText(row['route_name']) ?? 'Jalur Utama',
      gpxFilename: _cleanText(row['gpx_filename']) ?? '',
      distanceKm: _parseDouble(row['distance_km']),
      maxElevationM: _parseInt(row['max_elevation_m']),
      elevationGainM: _parseInt(row['elevation_gain_m']),
      estimatedAscentMinutes: _parseInt(row['estimated_ascent_minutes']),
      estimatedDescentMinutes: _parseInt(row['estimated_descent_minutes']),
      waypointNames: _parseStringList(row['waypoint_names']),
      gpxSyncedAtUtc: _parseDateUtc(row['gpx_synced_at']),
      trailStatus: safeStatus,
      trailStatusNote: _cleanText(row['trail_status_note']),
      difficultyLevel: _cleanText(row['difficulty_level'])?.toLowerCase(),
      beginnerFriendly: _parseNullableBool(row['beginner_friendly']),
      htmEstimate: _cleanText(row['htm_estimate']),
      htmNote: _cleanText(row['htm_note']),
      bookingType: _cleanText(row['booking_type'])?.toLowerCase(),
      bookingUrl: _cleanText(row['booking_url']),
      bookingLabel: _cleanText(row['booking_label']),
      guidePolicy: _cleanText(row['guide_policy'])?.toLowerCase(),
      requirements: _parseStringList(row['requirements']),
      waterSourceInfo: _cleanText(row['water_source_info']),
      facilitiesInfo: _cleanText(row['facilities_info']),
      safetyNotes: _cleanText(row['safety_notes']),
      verifiedAtUtc: _parseDateUtc(row['verified_at']),
      updatedAtUtc: _parseDateUtc(row['updated_at']),
      cachedAtUtc: DateTime.now().toUtc(),
      isFromServer: true,
    );
  }

  factory MountainTrailGuide.fromSqliteRow(Map<String, dynamic> row) {
    final statusRaw = (_cleanText(row['trail_status']) ?? 'open').toLowerCase();
    final safeStatus =
        (statusRaw == 'closed' || statusRaw == 'restricted') ? statusRaw : 'open';
    final cachedMs = _parseInt(row['cached_at']);
    final cachedAt = (cachedMs != null && cachedMs > 0)
        ? DateTime.fromMillisecondsSinceEpoch(cachedMs, isUtc: true)
        : null;
    final fromServer = _parseNullableBool(row['is_from_server']) ?? true;

    return MountainTrailGuide(
      trailId: _cleanText(row['trail_id']) ?? '',
      mountainName: _cleanText(row['mountain_name']) ?? 'Gunung',
      routeName: _cleanText(row['route_name']) ?? 'Jalur Utama',
      gpxFilename: _cleanText(row['gpx_filename']) ?? '',
      distanceKm: _parseDouble(row['distance_km']),
      maxElevationM: _parseInt(row['max_elevation_m']),
      elevationGainM: _parseInt(row['elevation_gain_m']),
      estimatedAscentMinutes: _parseInt(row['estimated_ascent_minutes']),
      estimatedDescentMinutes: _parseInt(row['estimated_descent_minutes']),
      waypointNames: _parseStringList(row['waypoint_names_json']),
      gpxSyncedAtUtc: _parseDateUtc(row['gpx_synced_at']),
      trailStatus: safeStatus,
      trailStatusNote: _cleanText(row['trail_status_note']),
      difficultyLevel: _cleanText(row['difficulty_level'])?.toLowerCase(),
      beginnerFriendly: _parseNullableBool(row['beginner_friendly']),
      htmEstimate: _cleanText(row['htm_estimate']),
      htmNote: _cleanText(row['htm_note']),
      bookingType: _cleanText(row['booking_type'])?.toLowerCase(),
      bookingUrl: _cleanText(row['booking_url']),
      bookingLabel: _cleanText(row['booking_label']),
      guidePolicy: _cleanText(row['guide_policy'])?.toLowerCase(),
      requirements: _parseStringList(row['requirements_json']),
      waterSourceInfo: _cleanText(row['water_source_info']),
      facilitiesInfo: _cleanText(row['facilities_info']),
      safetyNotes: _cleanText(row['safety_notes']),
      verifiedAtUtc: _parseDateUtc(row['verified_at']),
      updatedAtUtc: _parseDateUtc(row['updated_at']),
      cachedAtUtc: cachedAt,
      isFromServer: fromServer,
    );
  }

  /// Melengkapi field GPX yang kosong dari data lokal sambil mempertahankan
  /// seluruh kurasi admin dan status sinkronisasi server.
  MountainTrailGuide mergeWithLocalGpx(
    MountainTrailGuide localFallback, {
    DateTime? cachedAtUtc,
  }) {
    return MountainTrailGuide(
      trailId: trailId.isNotEmpty ? trailId : localFallback.trailId,
      mountainName: mountainName.isNotEmpty
          ? mountainName
          : localFallback.mountainName,
      routeName: routeName.isNotEmpty ? routeName : localFallback.routeName,
      gpxFilename: gpxFilename.isNotEmpty
          ? gpxFilename
          : localFallback.gpxFilename,
      distanceKm: distanceKm ?? localFallback.distanceKm,
      maxElevationM: maxElevationM ?? localFallback.maxElevationM,
      elevationGainM: elevationGainM ?? localFallback.elevationGainM,
      estimatedAscentMinutes:
          estimatedAscentMinutes ?? localFallback.estimatedAscentMinutes,
      estimatedDescentMinutes:
          estimatedDescentMinutes ?? localFallback.estimatedDescentMinutes,
      waypointNames:
          waypointNames.isNotEmpty ? waypointNames : localFallback.waypointNames,
      gpxSyncedAtUtc: gpxSyncedAtUtc ?? localFallback.gpxSyncedAtUtc,
      trailStatus: trailStatus,
      trailStatusNote: trailStatusNote,
      difficultyLevel: difficultyLevel,
      beginnerFriendly: beginnerFriendly,
      htmEstimate: htmEstimate,
      htmNote: htmNote,
      bookingType: bookingType,
      bookingUrl: bookingUrl,
      bookingLabel: bookingLabel,
      guidePolicy: guidePolicy,
      requirements: requirements,
      waterSourceInfo: waterSourceInfo,
      facilitiesInfo: facilitiesInfo,
      safetyNotes: safetyNotes,
      verifiedAtUtc: verifiedAtUtc,
      updatedAtUtc: updatedAtUtc,
      cachedAtUtc: cachedAtUtc ?? this.cachedAtUtc,
      isFromServer: isFromServer,
    );
  }
}
