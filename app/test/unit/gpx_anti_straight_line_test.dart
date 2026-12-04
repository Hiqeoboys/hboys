import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:nama_app/features/map/domain/track_geojson.dart';
import 'package:nama_app/features/trails/domain/gpx_trail_parser.dart';
import 'package:path/path.dart' as p;

void main() {
  group('Audit GPX & Anti Garis Lurus', () {
    test('multi-<trkseg> tidak menyambung garis lurus antar segmen', () {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Multi Seg</name>
    <trkseg>
      <trkpt lat="-7.0000" lon="107.0000"><ele>1000</ele></trkpt>
      <trkpt lat="-7.0005" lon="107.0005"><ele>1050</ele></trkpt>
    </trkseg>
    <trkseg>
      <trkpt lat="-7.0200" lon="107.0200"><ele>1500</ele></trkpt>
      <trkpt lat="-7.0205" lon="107.0205"><ele>1550</ele></trkpt>
    </trkseg>
  </trk>
</gpx>''';

      final route = parseGpxXmlString(xml, id: 'multi_seg');
      expect(route.segments.length, 2);
      // Jarak hanya menghitung segmen 1 + segmen 2, bukan lompatan 3 km antar segmen.
      expect(route.totalDistanceM, lessThan(400));
      expect(route.totalElevationGainM, closeTo(100, 30));

      final decoded =
          jsonDecode(trackRouteLineToGeoJson(route)) as Map<String, Object?>;
      final features = decoded['features'] as List<Object?>;
      final geom =
          (features.first as Map<String, Object?>)['geometry'] as Map<String, Object?>;
      expect(geom['type'], 'MultiLineString');
      final coords = geom['coordinates'] as List<Object?>;
      expect(coords.length, 2);
    });

    test('<wpt> saja tidak digambar menjadi garis rute', () {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
  <wpt lat="-7.000" lon="107.000"><ele>1000</ele><name>Pos 1</name></wpt>
  <wpt lat="-7.020" lon="107.020"><ele>2000</ele><name>Puncak</name></wpt>
</gpx>''';

      final route = parseGpxXmlString(xml, id: 'wpt_only');
      expect(route.points, isEmpty);
      expect(route.waypoints.length, 2);

      final decoded =
          jsonDecode(trackRouteLineToGeoJson(route)) as Map<String, Object?>;
      expect(decoded['features'], isEmpty);
    });

    test('tetap mendukung <rte>/<gpxx:rpt> bila ada berkas lama', () {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxx="http://www.garmin.com/xmlschemas/GpxExtensions/v3">
  <rte>
    <name>Kurva Lama</name>
    <rtept lat="-7.7546" lon="112.5485">
      <ele>2000</ele>
      <extensions>
        <gpxx:RoutePointExtension>
          <gpxx:rpt lat="-7.7540" lon="112.5495"/>
          <gpxx:rpt lat="-7.7535" lon="112.5505"/>
        </gpxx:RoutePointExtension>
      </extensions>
    </rtept>
    <rtept lat="-7.7530" lon="112.5515"><ele>2100</ele></rtept>
  </rte>
</gpx>''';

      final route = parseGpxXmlString(xml, id: 'rte_ext');
      expect(route.points.length, 4);
      expect(route.segments.length, 1);
    });

    test('seluruh berkas assets/gpx (>= 35) valid dan bebas anomali koordinat', () {
      final files = Directory('assets/gpx')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.gpx'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

      expect(files.length, greaterThanOrEqualTo(35));

      const jumpThresholdCheck = <String>{
        'LEUSER VIA KEDAH.gpx',
        'LIMAN VIA PULOSARI.gpx',
        'SALAK VIA CIDAHU.gpx',
        'WELIRANG VIA SUMBER BRANTAS.gpx',
        'MANGLAYANG VIA BATU KUDA.gpx',
        'ARGOPURO VIA BADERAN - BERMI.gpx',
      };

      for (final file in files) {
        final name = p.basename(file.path);
        final meta = parseGpxTrailFilename(name);
        final route = parseGpxXmlString(
          file.readAsStringSync(),
          id: meta.trailId,
          defaultName: meta.trailName,
        );

        expect(route.isNotEmpty, isTrue, reason: '$name tidak boleh kosong');
        expect(route.points.length, greaterThanOrEqualTo(50), reason: name);
        expect(route.simplifiedPoints.length, greaterThanOrEqualTo(10),
            reason: name);

        for (final pt in route.points) {
          expect(pt.lat, inInclusiveRange(-11.5, 6.5), reason: name);
          expect(pt.lon, inInclusiveRange(94.5, 141.5), reason: name);
        }

        if (jumpThresholdCheck.contains(name)) {
          final maxAllowedJumpM = name == 'LEUSER VIA KEDAH.gpx' ? 200.0 : 150.0;
          for (var i = 1; i < route.points.length; i++) {
            final d = distanceMeters(
              route.points[i - 1].position,
              route.points[i].position,
            );
            expect(
              d,
              lessThanOrEqualTo(maxAllowedJumpM),
              reason: '$name lompatan tidak wajar di indeks $i ($d m)',
            );
          }
        }
      }
    });
  });
}
