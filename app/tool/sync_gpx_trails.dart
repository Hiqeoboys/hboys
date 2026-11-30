import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nama_app/features/trails/domain/gpx_trail_parser.dart';
import 'package:path/path.dart' as p;

const List<String> _autoSyncColumns = <String>[
  'trail_id',
  'mountain_name',
  'route_name',
  'gpx_filename',
  'distance_km',
  'max_elevation_m',
  'elevation_gain_m',
  'estimated_ascent_minutes',
  'estimated_descent_minutes',
  'waypoint_names',
  'gpx_synced_at',
];

class _SyncedTrailRow {
  const _SyncedTrailRow({
    required this.trailId,
    required this.mountainName,
    required this.routeName,
    required this.gpxFilename,
    required this.distanceKm,
    required this.maxElevationM,
    required this.elevationGainM,
    required this.estimatedAscentMinutes,
    required this.estimatedDescentMinutes,
    required this.waypointNames,
  });

  final String trailId;
  final String mountainName;
  final String routeName;
  final String gpxFilename;
  final double distanceKm;
  final int maxElevationM;
  final int elevationGainM;
  final int estimatedAscentMinutes;
  final int estimatedDescentMinutes;
  final List<String> waypointNames;

  Map<String, Object?> toJson(String syncedAtIso) => <String, Object?>{
        'trail_id': trailId,
        'mountain_name': mountainName,
        'route_name': routeName,
        'gpx_filename': gpxFilename,
        'distance_km': distanceKm,
        'max_elevation_m': maxElevationM,
        'elevation_gain_m': elevationGainM,
        'estimated_ascent_minutes': estimatedAscentMinutes,
        'estimated_descent_minutes': estimatedDescentMinutes,
        'waypoint_names': waypointNames,
        'gpx_synced_at': syncedAtIso,
      };
}

String _sqlStringLiteral(String value) {
  final escaped = value.replaceAll("'", "''");
  return "'$escaped'";
}

double _roundTwoDecimals(double value) => (value * 100.0).round() / 100.0;

String _decodeGpxFile(File file) {
  final bytes = file.readAsBytesSync();
  final lower = file.path.toLowerCase();
  final isGzip =
      (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) ||
          lower.endsWith('.gz');
  return utf8.decode(isGzip ? gzip.decode(bytes) : bytes);
}

List<File> _discoverGpxFiles() {
  final filesByNameLower = <String, File>{};
  for (final dirPath in const <String>['assets/routes', 'assets/gpx']) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) continue;
    final entries = dir
        .listSync(followLinks: false)
        .whereType<File>()
        .where((f) {
          final lower = p.basename(f.path).toLowerCase();
          return lower.endsWith('.gpx') || lower.endsWith('.gpx.gz');
        })
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final file in entries) {
      final key = p.basename(file.path).toLowerCase();
      filesByNameLower.putIfAbsent(key, () => file);
    }
  }
  final sorted = filesByNameLower.values.toList()
    ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
  return sorted;
}

Future<void> main(List<String> args) async {
  final pushMode = args.contains('--push');
  final sqlMode = args.contains('--sql') || !pushMode;

  final gpxFiles = _discoverGpxFiles();
  if (gpxFiles.isEmpty) {
    stderr.writeln('Tidak ada berkas .gpx/.gpx.gz ditemukan di assets/gpx/.');
    exitCode = 1;
    return;
  }

  final rows = <_SyncedTrailRow>[];
  final seenTrailIds = <String, String>{};
  final errors = <String>[];

  for (final file in gpxFiles) {
    final fileName = p.basename(file.path);
    try {
      final parsedMeta = parseGpxTrailFilename(fileName);
      final existingFile = seenTrailIds[parsedMeta.trailId];
      if (existingFile != null) {
        errors.add(
          'Duplikat trail_id "${parsedMeta.trailId}" antara "$existingFile" dan "$fileName".',
        );
        continue;
      }
      seenTrailIds[parsedMeta.trailId] = fileName;

      final xml = _decodeGpxFile(file);
      final route = parseGpxXmlString(
        xml,
        id: parsedMeta.trailId,
        defaultName: parsedMeta.trailName,
        simplifyToleranceM: 6.0,
        elevationThresholdM: 2.5,
      );
      if (route.isEmpty) {
        errors.add('Berkas GPX "$fileName" tidak memiliki titik jalur.');
        continue;
      }

      final durations = estimateTrailDurationsNaismith(
        distanceM: route.totalDistanceM,
        elevationGainM: route.totalElevationGainM,
      );
      rows.add(
        _SyncedTrailRow(
          trailId: parsedMeta.trailId,
          mountainName: parsedMeta.mountainName,
          routeName: parsedMeta.trailName,
          gpxFilename: fileName,
          distanceKm: _roundTwoDecimals(route.totalDistanceM / 1000.0),
          maxElevationM: (route.maxElevationM ?? 0).round(),
          elevationGainM: route.totalElevationGainM.round(),
          estimatedAscentMinutes: durations.ascentMinutes,
          estimatedDescentMinutes: durations.descentMinutes,
          waypointNames: extractOrderedWaypointNames(route),
        ),
      );
    } catch (error) {
      errors.add('Gagal memproses "$fileName": $error');
    }
  }

  if (errors.isNotEmpty) {
    for (final err in errors) {
      stderr.writeln('ERROR: $err');
    }
    exitCode = 1;
    return;
  }

  rows.sort((a, b) => a.trailId.compareTo(b.trailId));
  stdout.writeln(
    'Parsed ${rows.length} GPX trail file(s) with distinct trail_id keys.',
  );

  if (sqlMode) {
    final seedRelativePath = Directory('../supabase').existsSync()
        ? '../supabase/seeds/sync_mountain_trail_guides.sql'
        : 'supabase/seeds/sync_mountain_trail_guides.sql';
    final outFile = File(seedRelativePath);
    outFile.parent.createSync(recursive: true);

    final buffer = StringBuffer()
      ..writeln('-- ============================================================================')
      ..writeln('-- AUTO-GENERATED BY `dart run tool/sync_gpx_trails.dart --sql`')
      ..writeln('-- Non-destructive upsert: HANYA memperbarui kolom otomatis dari GPX.')
      ..writeln('-- Kolom kurasi admin (status, HTM, syarat, fasilitas, dll.) TIDAK tersentuh.')
      ..writeln('-- Total jalur GPX: ${rows.length}')
      ..writeln('-- ============================================================================')
      ..writeln()
      ..writeln('begin;')
      ..writeln()
      ..writeln('insert into public.mountain_trail_guides (')
      ..writeln('  trail_id,')
      ..writeln('  mountain_name,')
      ..writeln('  route_name,')
      ..writeln('  gpx_filename,')
      ..writeln('  distance_km,')
      ..writeln('  max_elevation_m,')
      ..writeln('  elevation_gain_m,')
      ..writeln('  estimated_ascent_minutes,')
      ..writeln('  estimated_descent_minutes,')
      ..writeln('  waypoint_names,')
      ..writeln('  gpx_synced_at')
      ..writeln(')')
      ..writeln('values');

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final wpJson = jsonEncode(row.waypointNames);
      final comma = i == rows.length - 1 ? '' : ',';
      buffer.writeln(
        '  (${_sqlStringLiteral(row.trailId)}, '
        '${_sqlStringLiteral(row.mountainName)}, '
        '${_sqlStringLiteral(row.routeName)}, '
        '${_sqlStringLiteral(row.gpxFilename)}, '
        '${row.distanceKm.toStringAsFixed(2)}, '
        '${row.maxElevationM}, '
        '${row.elevationGainM}, '
        '${row.estimatedAscentMinutes}, '
        '${row.estimatedDescentMinutes}, '
        '${_sqlStringLiteral(wpJson)}::jsonb, '
        'now())$comma',
      );
    }

    buffer
      ..writeln('on conflict (trail_id) do update set')
      ..writeln('  mountain_name             = excluded.mountain_name,')
      ..writeln('  route_name                = excluded.route_name,')
      ..writeln('  gpx_filename              = excluded.gpx_filename,')
      ..writeln('  distance_km               = excluded.distance_km,')
      ..writeln('  max_elevation_m           = excluded.max_elevation_m,')
      ..writeln('  elevation_gain_m          = excluded.elevation_gain_m,')
      ..writeln('  estimated_ascent_minutes  = excluded.estimated_ascent_minutes,')
      ..writeln('  estimated_descent_minutes = excluded.estimated_descent_minutes,')
      ..writeln('  waypoint_names            = excluded.waypoint_names,')
      ..writeln('  gpx_synced_at             = excluded.gpx_synced_at;')
      ..writeln()
      ..writeln('commit;');

    outFile.writeAsStringSync(buffer.toString());
    stdout.writeln('Generated ${outFile.path} (${rows.length} rows).');
  }

  if (pushMode) {
    final supabaseUrl =
        (Platform.environment['SUPABASE_URL'] ?? '').trim().replaceAll(
              RegExp(r'/+$'),
              '',
            );
    final serviceRoleKey =
        (Platform.environment['SUPABASE_SERVICE_ROLE_KEY'] ?? '').trim();

    if (supabaseUrl.isEmpty || serviceRoleKey.isEmpty) {
      stderr.writeln(
        'ERROR: Set SUPABASE_URL dan SUPABASE_SERVICE_ROLE_KEY di environment variable untuk mode --push.',
      );
      exitCode = 2;
      return;
    }

    final syncedAtIso = DateTime.now().toUtc().toIso8601String();
    final columnsQuery = _autoSyncColumns.join(',');
    final endpoint = Uri.parse(
      '$supabaseUrl/rest/v1/mountain_trail_guides'
      '?on_conflict=trail_id&columns=$columnsQuery',
    );
    final payload = jsonEncode(
      rows.map((r) => r.toJson(syncedAtIso)).toList(growable: false),
    );

    final response = await http
        .post(
          endpoint,
          headers: <String, String>{
            'apikey': serviceRoleKey,
            'Authorization': 'Bearer $serviceRoleKey',
            'Content-Type': 'application/json',
            'Prefer': 'resolution=merge-duplicates,return=minimal',
          },
          body: payload,
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      stderr.writeln(
        'ERROR: Supabase REST upsert gagal (${response.statusCode}): ${response.body}',
      );
      exitCode = 1;
      return;
    }

    stdout.writeln(
      'Pushed ${rows.length} non-destructive GPX rows to Supabase mountain_trail_guides.',
    );
  }
}
