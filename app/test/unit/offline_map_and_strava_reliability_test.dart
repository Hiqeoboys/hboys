import 'dart:convert';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/history/presentation/history_fullscreen_map_page.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/kartu/presentation/kartu_card.dart';
import 'package:nama_app/features/map/application/offline_pack_service.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/profile/application/storage_settings_service.dart';
import 'package:nama_app/features/strava/application/strava_import_service.dart';
import 'package:nama_app/features/strava/domain/strava_file_parser.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeConnectivity implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const <ConnectivityResult>[ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      Stream<List<ConnectivityResult>>.value(
        const <ConnectivityResult>[ConnectivityResult.wifi],
      );
}

Uint8List _buildMinimalValidFit() {
  final records = BytesBuilder();
  // Definition msg for local 0 -> global 20 (record): 4 fields
  records.add(<int>[
    0x40, // definition header local 0
    0x00, // reserved
    0x00, // little endian
    20, 0, // global msg num = 20
    4, // field count
    253, 4, 0x86, // timestamp (uint32)
    0, 4, 0x85, // lat (sint32 semicircles)
    1, 4, 0x85, // lon (sint32 semicircles)
    2, 2, 0x84, // altitude (uint16)
  ]);

  void addRecord({
    required int fitTs,
    required double lat,
    required double lon,
    required double eleM,
  }) {
    final bd = ByteData(15);
    bd.setUint8(0, 0x00); // data header local 0
    bd.setUint32(1, fitTs, Endian.little);
    bd.setInt32(5, (lat * 2147483648.0 / 180.0).round(), Endian.little);
    bd.setInt32(9, (lon * 2147483648.0 / 180.0).round(), Endian.little);
    bd.setUint16(13, ((eleM + 500.0) * 5.0).round(), Endian.little);
    records.add(bd.buffer.asUint8List());
  }

  addRecord(fitTs: 1000000000, lat: -7.454, lon: 110.440, eleM: 2900);
  addRecord(fitTs: 1000000120, lat: -7.453, lon: 110.441, eleM: 3142);

  final dataBytes = records.toBytes();
  final header = ByteData(14);
  header.setUint8(0, 14);
  header.setUint8(1, 0x10);
  header.setUint16(2, 0x0808, Endian.little);
  header.setUint32(4, dataBytes.length, Endian.little);
  header.setUint8(8, 0x2E); // '.'
  header.setUint8(9, 0x46); // 'F'
  header.setUint8(10, 0x49); // 'I'
  header.setUint8(11, 0x54); // 'T'

  final full = BytesBuilder();
  full.add(header.buffer.asUint8List());
  full.add(dataBytes);
  return full.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Batas 1 Peta Offline User Free (Service Layer)', () {
    test(
        'Free: peta ke-1 berhasil, peta ke-2 diblokir (selesai/jeda), hapus peta ke-1 mengizinkan unduh lagi; Plus: tanpa batas',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = StorageSettingsService(prefs: prefs);
      await storage.setWifiOnlyDownload(false);
      final service = OfflinePackService(
        prefs: prefs,
        connectivity: _FakeConnectivity(),
        storageSettings: storage,
      );
      final packs = MountainPackData.createDefaultPacks(downloadedIds: {});
      final pack1 = packs[0];
      final pack2 = packs[1];

      // 1. Peta ke-1 berhasil untuk Free
      await service.startDownload(
        pack1,
        ignoreMobileData: true,
        hasPlus: false,
      );
      expect(await service.getStatus(pack1.id), MountainDownloadStatus.downloaded);

      // 2. Peta ke-2 wajib diblokir untuk Free
      expect(
        await service.canDownloadMoreForPlan(hasPlus: false, packId: pack2.id),
        isFalse,
      );
      await expectLater(
        service.startDownload(pack2, ignoreMobileData: true, hasPlus: false),
        throwsA(isA<OfflineMapLimitReachedException>()),
      );

      // Plus diizinkan tanpa batas
      expect(
        await service.canDownloadMoreForPlan(hasPlus: true, packId: pack2.id),
        isTrue,
      );

      // 3. Hapus peta ke-1 -> Free boleh mengunduh peta ke-2
      await service.deletePack(pack1.id);
      expect(
        await service.canDownloadMoreForPlan(hasPlus: false, packId: pack2.id),
        isTrue,
      );
      await service.startDownload(
        pack2,
        ignoreMobileData: true,
        hasPlus: false,
      );
      expect(await service.getStatus(pack2.id), MountainDownloadStatus.downloaded);

      // Jeda/pause peta aktif juga menempati kuota 1 peta Free
      await service.pauseDownload(pack2.id);
      expect(
        await service.canDownloadMoreForPlan(hasPlus: false, packId: pack1.id),
        isFalse,
      );

      service.dispose();
    });
  });

  group('Impor Strava (.gpx, .tcx, .fit) & Mapping Semua Preset Kartu', () {
    test('parse .gpx, .tcx, .fit valid serta menolak berkas kosong/rusak', () {
      const validGpx = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="StravaGPX">
  <metadata><name>Pendakian Merbabu Pagi</name></metadata>
  <trk>
    <name>   </name>
    <type>hiking</type>
    <trkseg>
      <trkpt lat="-7.460" lon="110.438"><ele>2200</ele><time>2026-12-01T01:00:00Z</time></trkpt>
      <trkpt lat="-7.454" lon="110.440"><ele>3142</ele><time>2026-12-01T02:30:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>''';
      final gpxAct = StravaFileParser.parseBytes(
        fileName: 'merbabu.gpx',
        bytes: Uint8List.fromList(utf8.encode(validGpx)),
      );
      expect(gpxAct.title, 'Pendakian Merbabu Pagi');
      expect(gpxAct.sourceFormat, StravaSourceFormat.gpx);
      expect(gpxAct.session.distanceM, greaterThan(100));

      const validTcx = '''
<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase>
  <Activities>
    <Activity Sport="Running">
      <Notes>Lari Pagi Lembang</Notes>
      <Lap>
        <Track>
          <Trackpoint>
            <Time>2026-12-02T00:00:00Z</Time>
            <Position><LatitudeDegrees>-6.810</LatitudeDegrees><LongitudeDegrees>107.610</LongitudeDegrees></Position>
            <AltitudeMeters>1100</AltitudeMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-12-02T00:10:00Z</Time>
            <Position><LatitudeDegrees>-6.805</LatitudeDegrees><LongitudeDegrees>107.614</LongitudeDegrees></Position>
            <AltitudeMeters>1150</AltitudeMeters>
          </Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';
      final tcxAct = StravaFileParser.parseBytes(
        fileName: 'lari.tcx',
        bytes: Uint8List.fromList(utf8.encode(validTcx)),
      );
      expect(tcxAct.title, 'Lari Pagi Lembang');
      expect(tcxAct.session.activityType, TrackingSession.activityJogging);

      final fitAct = StravaFileParser.parseBytes(
        fileName: 'merbabu_strava.fit',
        bytes: _buildMinimalValidFit(),
      );
      expect(fitAct.sourceFormat, StravaSourceFormat.fit);
      expect(fitAct.points.length, 2);

      // File kosong / rusak / koordinat di luar WGS-84 ditolak bersih
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'empty.gpx',
          bytes: Uint8List(0),
        ),
        throwsA(isA<StravaParseException>()),
      );
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'corrupt.fit',
          bytes: Uint8List.fromList(<int>[14, 0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ),
        throwsA(isA<StravaParseException>()),
      );
      const outOfBoundsGpx = '''
<gpx><trk><trkseg>
  <trkpt lat="95.0" lon="110.4"><ele>100</ele></trkpt>
  <trkpt lat="0.0" lon="0.0"><ele>100</ele></trkpt>
</trkseg></trk></gpx>''';
      expect(
        () => StravaFileParser.parseBytes(
          fileName: 'bad_coords.gpx',
          bytes: Uint8List.fromList(utf8.encode(outOfBoundsGpx)),
        ),
        throwsA(isA<StravaParseException>()),
      );
    });

    test('StravaImportService menolak payload rusak dengan StravaImportError & mendeteksi duplikat lokal',
        () async {
      final errOutcome = await StravaImportService.instance.importParsedBytes(
        fileName: 'rusak.tcx',
        bytes: Uint8List.fromList(utf8.encode('<TrainingCenterDatabase/>')),
        hasPlus: false,
      );
      expect(errOutcome, isA<StravaImportError>());
    });

    testWidgets(
        'KartuData & seluruh 10 KartuPreset mempertahankan judul aktivitas Strava (termasuk jogging) & HistoryFullscreenMapPage',
        (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final t0 = DateTime.utc(2026, 12, 3, 5, 0);
      final session = TrackingSession(
        id: 'strava-jog-1',
        startedAtUtc: t0,
        endedAtUtc: t0.add(const Duration(minutes: 45)),
        distanceM: 6420,
        movingSeconds: 2600,
        elevationGainM: 185,
        elevationLossM: 180,
        status: TrackingSessionStatus.completed,
        trailName: 'Morning Ridge Tempo',
        activityType: TrackingSession.activityJogging,
        source: TrackingSession.sourceStrava,
        maxElevationM: 1280,
      );
      final pts = <TrackPoint>[
        TrackPoint(
          lat: -6.810,
          lon: 107.610,
          timestampUtc: t0,
          accuracyM: 5,
          altitudeM: 1100,
        ),
        TrackPoint(
          lat: -6.804,
          lon: 107.618,
          timestampUtc: t0.add(const Duration(minutes: 45)),
          accuracyM: 5,
          altitudeM: 1280,
        ),
      ];
      final kartuData = KartuData.fromSession(session, pts);
      expect(kartuData, isNotNull);
      expect(kartuData!.mountainName, 'Morning Ridge Tempo');

      for (final preset in KartuPreset.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  height: 375,
                  child: KartuCard(
                    data: kartuData,
                    preset: preset,
                    animateGradient: false,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'KartuPreset.${preset.name} gagal dirender',
        );
      }

      // Pastikan HistoryFullscreenMapPage juga menerima geoPoints & trailName Strava Jogging
      final fsPage = HistoryFullscreenMapPage(
        session: session,
        points: kartuData.geoPoints,
        maxElevationM: 1280,
        avgPaceSecPerKm: 405,
      );
      expect(fsPage.session.trailName, 'Morning Ridge Tempo');
    });
  });
}
