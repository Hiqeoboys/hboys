import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nama_app/features/map/domain/indonesia_region_resolver.dart';
import 'package:nama_app/features/trails/domain/gpx_trail_parser.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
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
    required this.mountainId,
    required this.mountainName,
    required this.mountainShort,
    required this.routeName,
    required this.viaShort,
    required this.webCatalogId,
    required this.gpxFilename,
    required this.gpxAssetPath,
    required this.province,
    required this.distanceKm,
    required this.distanceM,
    required this.startEleM,
    required this.maxElevationM,
    required this.elevationGainM,
    required this.trackpointCount,
    required this.waypointCount,
    required this.estimatedAscentMinutes,
    required this.estimatedDescentMinutes,
    required this.waypointNames,
    required this.south,
    required this.west,
    required this.north,
    required this.east,
    required this.previewPoints,
  });

  final String trailId;
  final String mountainId;
  final String mountainName;
  final String mountainShort;
  final String routeName;
  final String viaShort;
  final String webCatalogId;
  final String gpxFilename;
  final String gpxAssetPath;
  final String province;
  final double distanceKm;
  final double distanceM;
  final int startEleM;
  final int maxElevationM;
  final int elevationGainM;
  final int trackpointCount;
  final int waypointCount;
  final int estimatedAscentMinutes;
  final int estimatedDescentMinutes;
  final List<String> waypointNames;
  final double south;
  final double west;
  final double north;
  final double east;
  final List<TrackRoutePoint> previewPoints;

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

  Map<String, Object?> toWebCatalogJson() => <String, Object?>{
        'id': webCatalogId,
        'mountain': mountainShort,
        'via': viaShort,
        'fileName': gpxFilename,
        'distanceKm': distanceKm,
        'startEleM': startEleM,
        'maxEleM': maxElevationM,
        'gainM': elevationGainM,
        'trackpointCount': trackpointCount,
        'waypointCount': waypointCount,
      };
}

String _sqlStringLiteral(String value) {
  final escaped = value.replaceAll("'", "''");
  return "'$escaped'";
}

String _dartStringLiteral(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$');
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

List<TrackRoutePoint> _buildPreviewCurve(
  List<TrackRoutePoint> raw, {
  int maxPoints = 24,
}) {
  if (raw.length <= maxPoints) return raw;
  var pts = simplifyDouglasPeucker(raw, toleranceM: 40.0);
  if (pts.length > maxPoints) {
    pts = simplifyDouglasPeucker(pts, toleranceM: 85.0);
  }
  if (pts.length <= maxPoints) return pts;
  final step = (pts.length - 1) / (maxPoints - 1);
  return <TrackRoutePoint>[
    for (var i = 0; i < maxPoints - 1; i++) pts[(i * step).round()],
    pts.last,
  ];
}

List<File> _discoverGpxFiles() {
  final filesByNameLower = <String, File>{};
  for (final dirPath in const <String>[
    'assets/routes',
    'assets/gpx',
    '../data_pipeline/gpx',
  ]) {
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

String _buildDartCatalogSource(List<_SyncedTrailRow> rows) {
  final sorted = List<_SyncedTrailRow>.of(rows)
    ..sort((a, b) {
      final mCmp = a.mountainName.compareTo(b.mountainName);
      if (mCmp != 0) return mCmp;
      return a.routeName.compareTo(b.routeName);
    });

  final b = StringBuffer()
    ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.')
    ..writeln('// Auto-generated by `dart run tool/sync_gpx_trails.dart --sql`.')
    ..writeln()
    ..writeln("import 'package:geo_utils/geo_utils.dart';")
    ..writeln()
    ..writeln('class GeneratedGpxTrailEntry {')
    ..writeln('  const GeneratedGpxTrailEntry({')
    ..writeln('    required this.mountainId,')
    ..writeln('    required this.mountainName,')
    ..writeln('    required this.province,')
    ..writeln('    required this.trailId,')
    ..writeln('    required this.trailName,')
    ..writeln('    required this.gpxAssetPath,')
    ..writeln('    required this.distanceM,')
    ..writeln('    required this.elevationGainM,')
    ..writeln('    required this.maxElevationM,')
    ..writeln('    required this.south,')
    ..writeln('    required this.west,')
    ..writeln('    required this.north,')
    ..writeln('    required this.east,')
    ..writeln('    required this.previewPoints,')
    ..writeln('  });')
    ..writeln()
    ..writeln('  final String mountainId;')
    ..writeln('  final String mountainName;')
    ..writeln('  final String province;')
    ..writeln('  final String trailId;')
    ..writeln('  final String trailName;')
    ..writeln('  final String gpxAssetPath;')
    ..writeln('  final double distanceM;')
    ..writeln('  final double elevationGainM;')
    ..writeln('  final int maxElevationM;')
    ..writeln('  final double south;')
    ..writeln('  final double west;')
    ..writeln('  final double north;')
    ..writeln('  final double east;')
    ..writeln('  final List<LatLng> previewPoints;')
    ..writeln('}')
    ..writeln()
    ..writeln(
      'const List<GeneratedGpxTrailEntry> kGeneratedGpxCatalog = <GeneratedGpxTrailEntry>[',
    );

  for (final r in sorted) {
    b
      ..writeln('  GeneratedGpxTrailEntry(')
      ..writeln('    mountainId: ${_dartStringLiteral(r.mountainId)},')
      ..writeln('    mountainName: ${_dartStringLiteral(r.mountainName)},')
      ..writeln('    province: ${_dartStringLiteral(r.province)},')
      ..writeln('    trailId: ${_dartStringLiteral(r.trailId)},')
      ..writeln('    trailName: ${_dartStringLiteral(r.routeName)},')
      ..writeln('    gpxAssetPath: ${_dartStringLiteral(r.gpxAssetPath)},')
      ..writeln('    distanceM: ${r.distanceM.toStringAsFixed(1)},')
      ..writeln('    elevationGainM: ${r.elevationGainM.toDouble().toStringAsFixed(1)},')
      ..writeln('    maxElevationM: ${r.maxElevationM},')
      ..writeln('    south: ${r.south.toStringAsFixed(6)},')
      ..writeln('    west: ${r.west.toStringAsFixed(6)},')
      ..writeln('    north: ${r.north.toStringAsFixed(6)},')
      ..writeln('    east: ${r.east.toStringAsFixed(6)},')
      ..writeln('    previewPoints: <LatLng>[');
    for (final pt in r.previewPoints) {
      b.writeln(
        '      LatLng(${pt.lat.toStringAsFixed(6)}, ${pt.lon.toStringAsFixed(6)}),',
      );
    }
    b
      ..writeln('    ],')
      ..writeln('  ),');
  }
  b.writeln('];');
  return b.toString();
}

String _buildSeedSql(List<_SyncedTrailRow> rows) {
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

  return buffer.toString();
}

String _buildWebCatalogTs(List<_SyncedTrailRow> rows) {
  final sorted = List<_SyncedTrailRow>.of(rows)
    ..sort((a, b) => a.gpxFilename.compareTo(b.gpxFilename));
  const encoder = JsonEncoder.withIndent('  ');
  final itemsJson = encoder.convert(
    sorted.map((r) => r.toWebCatalogJson()).toList(growable: false),
  );
  return '''// Auto-generated from assets/gpx/*.gpx by tool/sync_gpx_trails.dart
export interface GpxCatalogItem {
  id: string;
  mountain: string;
  via: string;
  fileName: string;
  distanceKm: number;
  startEleM: number;
  maxEleM: number;
  gainM: number;
  trackpointCount: number;
  waypointCount: number;
}

export const GPX_CATALOG: readonly GpxCatalogItem[] = $itemsJson;
''';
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
    final assetPath = p.posix.join(
      p.basename(p.dirname(file.path)) == 'routes'
          ? 'assets/routes'
          : 'assets/gpx',
      fileName,
    );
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

      final startPt = route.startPoint!;
      final province = IndonesiaRegionResolver.resolve(
        lat: startPt.lat,
        lon: startPt.lon,
        regionHint: route.regionHint,
        description: route.description,
      );
      double? startEle = startPt.ele;
      if (startEle == null) {
        for (final pt in route.points) {
          if (pt.ele != null && pt.ele!.isFinite) {
            startEle = pt.ele;
            break;
          }
        }
      }

      final durations = estimateTrailDurationsNaismith(
        distanceM: route.totalDistanceM,
        elevationGainM: route.totalElevationGainM,
      );
      final mountainShort = parsedMeta.mountainName
          .replaceFirst(RegExp(r'^Gunung\s+', caseSensitive: false), '')
          .trim();
      final viaShort = parsedMeta.trailName
          .replaceFirst(RegExp(r'^Via\s+', caseSensitive: false), '')
          .trim();
      final viaSlug = slugifyTrailToken(viaShort);
      final bounds = route.bounds;
      final previewPoints = _buildPreviewCurve(
        route.simplifiedPoints.length >= 2
            ? route.simplifiedPoints
            : route.points,
      );

      rows.add(
        _SyncedTrailRow(
          trailId: parsedMeta.trailId,
          mountainId: parsedMeta.mountainId,
          mountainName: parsedMeta.mountainName,
          mountainShort: mountainShort,
          routeName: parsedMeta.trailName,
          viaShort: viaShort,
          webCatalogId: '${parsedMeta.mountainId}_via_$viaSlug',
          gpxFilename: fileName,
          gpxAssetPath: assetPath,
          province: province,
          distanceKm: _roundTwoDecimals(route.totalDistanceM / 1000.0),
          distanceM: route.totalDistanceM,
          startEleM: (startEle ?? 0).round(),
          maxElevationM: (route.maxElevationM ?? 0).round(),
          elevationGainM: route.totalElevationGainM.round(),
          trackpointCount: route.points.length,
          waypointCount: route.waypoints.length,
          estimatedAscentMinutes: durations.ascentMinutes,
          estimatedDescentMinutes: durations.descentMinutes,
          waypointNames: extractOrderedWaypointNames(route),
          south: bounds.south,
          west: bounds.west,
          north: bounds.north,
          east: bounds.east,
          previewPoints: previewPoints,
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

  // 1. Update Flutter compiled fallback catalog (`generated_gpx_catalog.g.dart`)
  final dartCatalogFile = File(
    'lib/features/map/domain/generated_gpx_catalog.g.dart',
  );
  dartCatalogFile.parent.createSync(recursive: true);
  dartCatalogFile.writeAsStringSync(_buildDartCatalogSource(rows));
  stdout.writeln(
    'Generated ${dartCatalogFile.path} (${rows.length} trails).',
  );

  // 2. Update Web static catalog (`web/src/data/gpx-catalog.ts`)
  final webCatalogDir = Directory('web/src/data');
  if (webCatalogDir.existsSync()) {
    final webCatalogFile = File('web/src/data/gpx-catalog.ts');
    webCatalogFile.writeAsStringSync(_buildWebCatalogTs(rows));
    stdout.writeln(
      'Generated ${webCatalogFile.path} (${rows.length} trails).',
    );
  }

  // 3. Update SQL seed(s) non-destructively (keep both ../supabase and app/supabase synced)
  if (sqlMode) {
    final sqlContent = _buildSeedSql(rows);
    final seedTargets = <String>[
      if (Directory('../supabase').existsSync())
        '../supabase/seeds/sync_mountain_trail_guides.sql',
      if (Directory('supabase').existsSync() ||
          !Directory('../supabase').existsSync())
        'supabase/seeds/sync_mountain_trail_guides.sql',
    ];
    for (final path in seedTargets) {
      final outFile = File(path);
      outFile.parent.createSync(recursive: true);
      outFile.writeAsStringSync(sqlContent);
      stdout.writeln('Generated ${outFile.path} (${rows.length} rows).');
    }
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
