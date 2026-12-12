import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/strava/domain/strava_file_parser.dart';

void main() {
  group('StravaFileParser Security Hardening (F-10)', () {
    test('menolak file melebihi batas 20 MB sebelum decode XML/FIT', () {
      final oversized = Uint8List(StravaFileParser.maxFileBytes + 1);
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'giant.gpx',
          bytes: oversized,
        ),
        throwsA(isA<StravaParseException>()),
      );
    });

    test('menolak XML yang mengandung deklarasi DOCTYPE atau ENTITY', () {
      const xxeGpx = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE gpx [
  <!ENTITY xxe SYSTEM "file:///etc/passwd">
]>
<gpx><trk><trkseg>
  <trkpt lat="-7.460" lon="110.438"><ele>2200</ele></trkpt>
  <trkpt lat="-7.454" lon="110.440"><ele>3142</ele></trkpt>
</trkseg></trk></gpx>''';
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'xxe.gpx',
          bytes: Uint8List.fromList(utf8.encode(xxeGpx)),
        ),
        throwsA(isA<StravaParseException>()),
      );

      const bombTcx = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE TrainingCenterDatabase [<!ENTITY lol "lol">]>
<TrainingCenterDatabase/>''';
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'bomb.tcx',
          bytes: Uint8List.fromList(utf8.encode(bombTcx)),
        ),
        throwsA(isA<StravaParseException>()),
      );
    });

    test('menolak GPX dengan jumlah titik koordinat melebihi batas aman', () {
      final sb = StringBuffer()..write('<gpx><trk><trkseg>');
      for (var i = 0; i < StravaFileParser.maxTrackPoints + 5; i++) {
        sb.write('<trkpt lat="-7.46" lon="110.44"><ele>1000</ele></trkpt>');
      }
      sb.write('</trkseg></trk></gpx>');
      final bytes = Uint8List.fromList(utf8.encode(sb.toString()));
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'too_many_points.gpx',
          bytes: bytes,
        ),
        throwsA(isA<StravaParseException>()),
      );
    });

    test('TCX parser berjalan linear O(N) tanpa ReDoS pada tag Trackpoint tidak tertutup', () {
      final sb = StringBuffer()..write('<TrainingCenterDatabase><Activities><Activity Sport="Hiking">');
      for (var i = 0; i < 4000; i++) {
        sb.write('<Trackpoint><Position><LatitudeDegrees>-7.46</LatitudeDegrees>');
      }
      sb.write('</Activity></Activities></TrainingCenterDatabase>');
      final bytes = Uint8List.fromList(utf8.encode(sb.toString()));

      final sw = Stopwatch()..start();
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'malformed_redos.tcx',
          bytes: bytes,
        ),
        throwsA(isA<StravaParseException>()),
      );
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(500));
    });

    test('TCX parser linear mendukung namespace prefix resmi Garmin/Strava', () {
      const namespacedTcx = '''
<?xml version="1.0" encoding="UTF-8"?>
<ns:TrainingCenterDatabase xmlns:ns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <ns:Activities>
    <ns:Activity Sport="Hiking">
      <ns:Notes>Gunung Prau</ns:Notes>
      <ns:Lap>
        <ns:Track>
          <ns:Trackpoint>
            <ns:Time>2026-12-02T00:00:00Z</ns:Time>
            <ns:Position>
              <ns:LatitudeDegrees>-7.186</ns:LatitudeDegrees>
              <ns:LongitudeDegrees>109.922</ns:LongitudeDegrees>
            </ns:Position>
            <ns:AltitudeMeters>2100</ns:AltitudeMeters>
          </ns:Trackpoint>
          <ns:Trackpoint>
            <ns:Time>2026-12-02T01:00:00Z</ns:Time>
            <ns:Position>
              <ns:LatitudeDegrees>-7.180</ns:LatitudeDegrees>
              <ns:LongitudeDegrees>109.926</ns:LongitudeDegrees>
            </ns:Position>
            <ns:AltitudeMeters>2565</ns:AltitudeMeters>
          </ns:Trackpoint>
        </ns:Track>
      </ns:Lap>
    </ns:Activity>
  </ns:Activities>
</ns:TrainingCenterDatabase>''';
      final act = StravaFileParser.parseBytes(
        fileName: 'prau.tcx',
        bytes: Uint8List.fromList(utf8.encode(namespacedTcx)),
      );
      expect(act.title, 'Gunung Prau');
      expect(act.points.length, 2);
      expect(act.session.elevationGainM, greaterThan(400));
    });
  });
}
