import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/infrastructure/database/app_database.dart';
import 'package:nama_app/infrastructure/database/daos/safety_dao.dart';
import 'package:nama_app/infrastructure/database/daos/tracking_dao.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';

final t0 = DateTime.utc(2027, 6, 1, 8);

SessionsCompanion session(String id, {DateTime? startedAtUtc}) =>
    SessionsCompanion.insert(
      id: id,
      startedAtUtc: startedAtUtc ?? t0,
      endedAtUtc: Value(t0.add(const Duration(hours: 2))),
      groupId: const Value('g1'),
      distanceM: const Value(1234.5),
      movingSeconds: const Value(3600),
      elevationGainM: const Value(120),
      elevationLossM: const Value(80),
      status: const Value('completed'),
    );

TrackPointsCompanion point(
  String sessionId, {
  double lat = -6.9,
  double lon = 107.6,
  DateTime? recordedAtUtc,
}) =>
    TrackPointsCompanion.insert(
      sessionId: sessionId,
      lat: lat,
      lon: lon,
      accuracyM: 5,
      recordedAtUtc: recordedAtUtc ?? t0,
    );

SosEventsCompanion sos(String id, {String status = 'active'}) =>
    SosEventsCompanion.insert(
      id: id,
      authorId: 'aaaaaaaaaaaaaaaa',
      categoryCode: 1,
      lat: -6.9,
      lon: 107.6,
      accuracyM: const Value(10),
      batteryPercent: const Value(42),
      createdAtUtc: t0,
      receivedAtUtc: t0,
      status: Value(status),
    );

EmergencyContactsCompanion contact(
  String id, {
  String userId = 'u1',
  String phone = '+628123456789',
}) =>
    EmergencyContactsCompanion.insert(
      id: id,
      userId: userId,
      name: 'Ibu',
      phoneE164: phone,
      createdAtUtc: t0,
    );

void main() {
  late AppDatabase db;

  setUp(() => db = openInMemoryAppDatabase());
  tearDown(() => db.close());

  group('TrackingDao', () {
    test('titik diurutkan menurut waktu dan ikut terhapus dengan sesi',
        () async {
      final dao = TrackingDao(db);
      await dao.upsertSession(session('s1'));
      await dao.insertPoint(
        point('s1', recordedAtUtc: t0.add(const Duration(seconds: 2))),
      );
      await dao.insertPoint(
        point('s1', recordedAtUtc: t0.add(const Duration(seconds: 1))),
      );

      final points = await dao.points('s1');
      expect(
        points.map((p) => p.recordedAtUtc),
        [t0.add(const Duration(seconds: 1)), t0.add(const Duration(seconds: 2))],
      );

      await dao.deleteSession('s1');
      expect(await dao.sessionById('s1'), isNull);
      expect(await dao.points('s1'), isEmpty);
    });

    test('menolak titik untuk sesi yang tidak ada', () async {
      final dao = TrackingDao(db);
      await expectLater(
        dao.insertPoint(point('tidak_ada')),
        throwsA(isA<Exception>()),
      );
    });

    test('menolak koordinat di luar rentang', () async {
      final dao = TrackingDao(db);
      await dao.upsertSession(session('s1'));
      await expectLater(
        dao.insertPoint(point('s1', lat: 91)),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('SafetyDao', () {
    test('SOS aktif bisa dibatalkan satu arah', () async {
      final dao = SafetyDao(db);
      await dao.upsertSosEvent(sos('s1'));
      await dao.upsertSosEvent(sos('s2', status: 'cancelled'));

      final active = await dao.activeSosEvents();
      expect(active.map((s) => s.id), ['s1']);

      expect(
        await dao.cancelSosEvent('s1', t0.add(const Duration(minutes: 1))),
        isTrue,
      );
      expect(await dao.activeSosEvents(), isEmpty);
      final cancelled = await dao.sosEventById('s1');
      expect(cancelled!.status, 'cancelled');
      expect(cancelled.cancelledAtUtc, t0.add(const Duration(minutes: 1)));

      expect(await dao.cancelSosEvent('s1', t0), isFalse);
    });

    test('kontak hanya terlihat oleh pemiliknya', () async {
      final dao = SafetyDao(db);
      await dao.upsertContact(contact('c1'));
      await dao.upsertContact(contact('c2', userId: 'u2'));
      await dao.upsertContact(contact('c3', phone: '+628111111111'));

      expect(
        (await dao.contactsOf('u1')).map((c) => c.id),
        ['c1', 'c3'],
      );
      await dao.deleteContact('c1');
      expect((await dao.contactsOf('u1')).map((c) => c.id), ['c3']);
    });
  });
}
