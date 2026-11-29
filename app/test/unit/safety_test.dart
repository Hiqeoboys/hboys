import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/safety/domain/sos_category.dart';
import 'package:nama_app/features/safety/domain/sos_status_tracker.dart';
import 'package:nama_app/features/safety/domain/sos_trigger_controller.dart';

final t0 = DateTime.utc(2027, 6, 1, 8);

void main() {
  group('SosTriggerController', () {
    test('tahan 3 detik lalu hitung mundur 5 detik lalu terpicu', () {
      final c = SosTriggerController()..holdStarted(t0);
      expect(c.tick(t0.add(const Duration(seconds: 2))), SosTriggerState.holding);
      expect(c.tick(t0.add(const Duration(seconds: 3))), SosTriggerState.countdown);
      expect(c.tick(t0.add(const Duration(seconds: 7))), SosTriggerState.countdown);
      expect(c.tick(t0.add(const Duration(seconds: 8))), SosTriggerState.triggered);
    });

    test('melepas sebelum 3 detik membatalkan tahan', () {
      final c = SosTriggerController()..holdStarted(t0);
      c.tick(t0.add(const Duration(seconds: 1)));
      c.holdReleased();
      expect(c.state, SosTriggerState.idle);
    });

    test('melepas jari saat hitung mundur TIDAK membatalkan', () {
      final c = SosTriggerController()..holdStarted(t0);
      c.tick(t0.add(const Duration(seconds: 3)));
      c.holdReleased();
      expect(c.state, SosTriggerState.countdown);
    });

    test('batal saat hitung mundur', () {
      final c = SosTriggerController()..holdStarted(t0);
      c.tick(t0.add(const Duration(seconds: 3)));
      c.cancel();
      expect(c.state, SosTriggerState.cancelled);
      expect(c.tick(t0.add(const Duration(seconds: 30))), SosTriggerState.cancelled);
    });

    test('sisa hitung mundur', () {
      final c = SosTriggerController()..holdStarted(t0);
      c.tick(t0.add(const Duration(seconds: 3)));
      expect(
        c.countdownRemaining(t0.add(const Duration(seconds: 5))),
        const Duration(seconds: 3),
      );
    });
  });

  group('SosStatusTracker', () {
    test('awalnya tidak boleh mengklaim sampai ke kontak darurat', () {
      final s = SosStatusTracker()..mark(SosDeliveryStage.savedLocally);
      expect(s.mayClaimDeliveredToContact, isFalse);
      expect(s.leftTheGroup, isFalse);
      expect(s.highest, SosDeliveryStage.savedLocally);
    });

    test('diteruskan ke server belum berarti sampai ke kontak', () {
      final s = SosStatusTracker()
        ..mark(SosDeliveryStage.savedLocally)
        ..mark(SosDeliveryStage.forwardedToServer);
      expect(s.leftTheGroup, isTrue);
      expect(s.mayClaimDeliveredToContact, isFalse);
    });

    test('klaim hanya setelah kontak benar-benar menerima', () {
      final s = SosStatusTracker()
        ..mark(SosDeliveryStage.sentToPeers, peers: 2)
        ..mark(SosDeliveryStage.deliveredToEmergencyContact);
      expect(s.mayClaimDeliveredToContact, isTrue);
      expect(s.peerCount, 2);
    });

    test('kategori tak dikenal menjadi other', () {
      expect(SosCategory.fromCode(77), SosCategory.other);
    });
  });
}
