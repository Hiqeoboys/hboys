import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/auth/presentation/account_page.dart';
import 'package:nama_app/features/guides/presentation/beginner_guide_page.dart';
import 'package:nama_app/features/map/data/mountain_catalog_repository.dart';
import 'package:nama_app/features/map/presentation/mountain_list_page.dart';
import 'package:nama_app/features/notifications/data/user_notifications_service.dart';
import 'package:nama_app/features/notifications/presentation/notifications_page.dart';
import 'package:nama_app/features/plus/presentation/widgets/plus_widgets.dart';
import 'package:nama_app/features/profile/presentation/profil_page.dart';
import 'package:nama_app/features/safety/presentation/first_aid_guide_page.dart';
import 'package:nama_app/features/social/presentation/friends_page.dart';
import 'package:nama_app/features/social/presentation/sosial_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/account_fakes.dart';
import '../support/plus_fixtures.dart';

Future<void> _pumpWithPadding(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: hiqeoLightTheme,
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: const EdgeInsets.only(top: 44, bottom: 34),
          disableAnimations: true,
        ),
        child: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

AccountController _buildAccountController() {
  final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
  return AccountController(
    authService: FakeAuthService(),
    profileRepository: FakeProfileRepository(),
    keyDirectory: FakeKeyDirectory(),
    identity: FakeIdentity(key),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    MountainCatalogRepository.setMockInstance(null);
  });

  group('Poin 6A — Konsistensi Judul Tab Utama (Acuan: Peta Gunung)', () {
    testWidgets(
        'Peta Gunung, Sosial, dan Profil berbagi ukuran font, ketebalan, serta posisi X/Y identik',
        (tester) async {
      final repo = MountainCatalogRepository(mockOnline: true);
      await _pumpWithPadding(
        tester,
        Scaffold(
          body: MountainListPage(repository: repo),
        ),
      );
      final mapText = tester.widget<Text>(find.text('Peta Gunung'));
      final mapTopLeft = tester.getTopLeft(find.text('Peta Gunung'));
      final mapFontSize = mapText.style?.fontSize;
      final mapWeight = mapText.style?.fontWeight;
      final mapSpacing = mapText.style?.letterSpacing;

      expect(mapFontSize, 30);
      expect(mapWeight, FontWeight.w800);
      expect(mapTopLeft.dx, 20.0);

      // Sosial tab
      await _pumpWithPadding(
        tester,
        const Scaffold(body: SosialPage()),
      );
      final sosialFinder = find.text('Sosial').first;
      final sosialText = tester.widget<Text>(sosialFinder);
      final sosialTopLeft = tester.getTopLeft(sosialFinder);

      expect(sosialText.style?.fontSize, mapFontSize);
      expect(sosialText.style?.fontWeight, mapWeight);
      expect(sosialText.style?.letterSpacing, mapSpacing);
      expect(sosialTopLeft.dx, closeTo(mapTopLeft.dx, 0.5));
      expect(sosialTopLeft.dy, closeTo(mapTopLeft.dy, 0.5));

      // Profil tab + perataan vertikal tombol pengaturan
      final account = _buildAccountController();
      addTearDown(account.dispose);
      final tracking = FakeTrackingRepository();
      await _pumpWithPadding(
        tester,
        Scaffold(
          body: ProfilPage(
            accountController: account,
            trackingRepository: tracking,
            downloadedMountainCount: () async => 0,
          ),
        ),
      );
      final profilFinder = find.text('Profil').first;
      final profilText = tester.widget<Text>(profilFinder);
      final profilTopLeft = tester.getTopLeft(profilFinder);
      final profilCenterY = tester.getCenter(profilFinder).dy;
      final settingsCenterY = tester
          .getCenter(find.byKey(const ValueKey<String>('profil-settings-button')))
          .dy;

      expect(profilText.style?.fontSize, mapFontSize);
      expect(profilText.style?.fontWeight, mapWeight);
      expect(profilText.style?.letterSpacing, mapSpacing);
      expect(profilTopLeft.dx, closeTo(mapTopLeft.dx, 0.5));
      expect(profilTopLeft.dy, closeTo(mapTopLeft.dy, 0.5));
      expect((profilCenterY - settingsCenterY).abs(), lessThanOrEqualTo(2.0));
    });
  });

  group('Poin 6B — Konsistensi Judul Sub-Halaman (Acuan: Hiqeo Plus)', () {
    testWidgets(
        'Panduan Keselamatan, Panduan Pemula, Notifikasi, Akun, dan Daftar Teman cocok presisi dengan Hiqeo Plus pada layar sempit 360px',
        (tester) async {
      // 1. Referensi Hiqeo Plus (PlusTopBar + PlusScrollPage)
      await _pumpWithPadding(
        tester,
        PlusScrollPage(
          topBar: PlusTopBar(
            title: 'Hiqeo Plus',
            onBack: () {},
          ),
          children: const <Widget>[SizedBox(height: 20)],
        ),
        size: const Size(360, 780),
      );
      final refFinder = find.text('Hiqeo Plus');
      final refRect = tester.getRect(refFinder);
      expect(refRect.left, closeTo(72.0, 0.5));

      Future<void> verifySubpage(
        Widget page,
        String expectedTitle, {
        bool checkNoEllipsisClip = true,
      }) async {
        await _pumpWithPadding(
          tester,
          page,
          size: const Size(360, 780),
        );
        final titleFinder = find.text(expectedTitle);
        expect(titleFinder, findsOneWidget);
        final widgetText = tester.widget<Text>(titleFinder);
        final rect = tester.getRect(titleFinder);

        expect(widgetText.style?.fontSize, 18);
        expect(widgetText.style?.fontWeight, FontWeight.w700);
        expect(rect.left, closeTo(refRect.left, 0.5));
        expect(rect.top, closeTo(refRect.top, 2.0));
        if (checkNoEllipsisClip) {
          expect(rect.right, lessThanOrEqualTo(360 - 16));
        }
      }

      await verifySubpage(
        const FirstAidGuidePage(),
        'Panduan Keselamatan',
      );
      await verifySubpage(
        const BeginnerGuidePage(),
        'Panduan Pemula',
      );

      final notifService = UserNotificationsService.createForTesting(
        initialItems: <UserNotificationItem>[
          UserNotificationItem(
            id: 'n-1',
            userId: 'u1',
            type: 'friend_request',
            title: 'Permintaan teman',
            body: 'Rani mengajak berteman',
            isRead: false,
            createdAtUtc: DateTime.utc(2026, 12, 5, 9),
          ),
        ],
      );
      await verifySubpage(
        NotificationsPage(service: notifService, autoLoad: false),
        'Notifikasi',
      );

      final account = _buildAccountController();
      addTearDown(account.dispose);
      await verifySubpage(
        AccountPage(controller: account),
        'Akun',
      );

      await verifySubpage(
        const FriendsPage(),
        'Daftar Teman',
      );
    });
  });
}
