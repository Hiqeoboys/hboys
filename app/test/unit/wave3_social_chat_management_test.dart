import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/widgets/nav_bar_visibility.dart';
import 'package:nama_app/features/plus/application/plus_navigation.dart';
import 'package:nama_app/features/plus/application/plus_scope.dart';
import 'package:nama_app/features/plus/domain/plus_plan.dart';
import 'package:nama_app/features/plus/presentation/paywall_page.dart';
import 'package:nama_app/features/social/data/chat_mute_service.dart';
import 'package:nama_app/features/social/data/community_service.dart';
import 'package:nama_app/features/social/presentation/community_chat_page.dart';
import 'package:nama_app/infrastructure/notifications/push_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/plus_fixtures.dart';

CommunitySummary _testCommunity({
  bool isJoined = true,
  String ownerId = 'u-owner',
}) =>
    CommunitySummary(
      id: 'comm-w3',
      name: 'Semeru Hikers',
      description: 'Komunitas Ranu Kumbolo',
      ownerId: ownerId,
      createdBy: ownerId,
      memberCount: 12,
      isJoined: isJoined,
      createdAt: DateTime.utc(2026, 11, 1),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    NavBarVisibilityController.instance.reset();
    PushNotificationService.instance.showNotificationForTesting = null;
  });

  tearDown(() {
    NavBarVisibilityController.instance.reset();
    PushNotificationService.instance.showNotificationForTesting = null;
  });

  testWidgets(
      'CommunityChatPage (#13, #16, #28): membatasi pesan sebelum firstEnteredAt, menyembunyikan tombol muat pesan lama, dan menampilkan centang abu tunggal',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final entryAt = DateTime.utc(2026, 11, 20, 10, 0);
    final messages = <CommunityMessage>[
      CommunityMessage(
        id: 'cm-old',
        communityId: 'comm-w3',
        senderId: 'u-owner',
        senderName: 'Raka',
        messageType: CommunityMessageType.text,
        content: 'Pesan lama sebelum masuk pertama',
        createdAt: entryAt.subtract(const Duration(minutes: 15)),
      ),
      CommunityMessage(
        id: 'cm-mine',
        communityId: 'comm-w3',
        senderId: 'u-me',
        senderName: 'Saya',
        messageType: CommunityMessageType.text,
        content: 'Pesan baru sesudah masuk',
        createdAt: entryAt.add(const Duration(minutes: 1)),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoDarkTheme,
        home: CommunityChatPage(
          community: _testCommunity(isJoined: true),
          initialMessages: messages,
          firstEnteredAtOverride: entryAt,
          hasFullSocialOverride: true,
          currentUserIdOverride: 'u-me',
          muteService: ChatMuteService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pesan lama sebelum masuk pertama'), findsNothing);
    expect(find.text('Pesan baru sesudah masuk'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('community-load-older-btn')),
      findsNothing,
    );
    expect(find.text('Muat pesan sebelumnya'), findsNothing);

    // #28: Pesan sendiri di komunitas memakai 1 centang abu, bukan centang ganda biru.
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    expect(find.byIcon(Icons.done_all_rounded), findsNothing);
  });

  testWidgets(
      'CommunityChatPage (#14, #15): non-anggota melihat "Gabung / Ikuti komunitas", bergabung langsung membuka kolom ketik untuk Tahunan, dan Tiket 1x Naik diarahkan ke Hiqeo Plus lalu kembali ke ruang komunitas',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Bagian A: Pelanggan penuh -> Gabung langsung memunculkan bilah ketik.
    var joinedFull = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoDarkTheme,
        home: CommunityChatPage(
          community: _testCommunity(isJoined: false),
          initialMessages: const <CommunityMessage>[],
          hasFullSocialOverride: true,
          currentUserIdOverride: 'u-me',
          muteService: ChatMuteService(),
          onJoinCommunity: () async {
            joinedFull = true;
            return _testCommunity(isJoined: true);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('community-join-button')),
      findsOneWidget,
    );
    expect(find.text('Gabung / Ikuti komunitas'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('community-input')), findsNothing);

    await tester
        .tap(find.byKey(const ValueKey<String>('community-join-button')));
    await tester.pumpAndSettle();

    expect(joinedFull, isTrue);
    expect(
      find.byKey(const ValueKey<String>('community-join-button')),
      findsNothing,
    );
    expect(
        find.byKey(const ValueKey<String>('community-input')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('community-send-button')),
      findsOneWidget,
    );

    // Bagian B: Pemilik Tiket 1x Naik bergabung -> diarahkan ke PaywallPage dengan penjelasan -> tekan '<' kembali tepat ke ruang komunitas.
    final tripController = await buildPlusController(
      token: 'tok-trip',
      payload: plusPayload(planId: 'trip_pass_3d'),
      config: plusConfig(
        fetchedAtUtc: DateTime.utc(2026, 11, 20),
        plans: const <PlusPlan>[
          PlusPlan(
            id: 'trip_pass_3d',
            title: 'Tiket 1x Naik',
            priceLabel: 'Rp 19.000',
            periodLabel: 'per pendakian',
          ),
          PlusPlan(
            id: 'student_annual',
            title: 'Hiqeo Plus Mahasiswa',
            priceLabel: 'Rp 99.000',
            periodLabel: 'per tahun',
          ),
          annualPlan,
        ],
      ),
    );
    addTearDown(tripController.dispose);

    var joinedTrip = false;
    await tester.pumpWidget(
      PlusScope(
        controller: tripController,
        child: MaterialApp(
          theme: hiqeoLightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const ValueKey<String>('open-comm-room'),
                  onPressed: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CommunityChatPage(
                          community: _testCommunity(isJoined: false),
                          initialMessages: const <CommunityMessage>[],
                          currentUserIdOverride: 'u-me',
                          muteService: ChatMuteService(),
                          onJoinCommunity: () async {
                            joinedTrip = true;
                            return _testCommunity(isJoined: true);
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Buka komunitas'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('open-comm-room')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('community-join-button')),
      findsOneWidget,
    );

    await tester
        .tap(find.byKey(const ValueKey<String>('community-join-button')));
    await tester.pumpAndSettle();

    expect(joinedTrip, isTrue);
    expect(find.byType(PaywallPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('paywall-custom-notice')),
      findsOneWidget,
    );
    expect(find.text('Pelajar'), findsOneWidget);
    expect(find.text('Tahunan'), findsOneWidget);
    expect(find.text('Starter'), findsNothing);
    expect(find.text('Tiket 1x Naik'), findsNothing);

    // Tekan tombol '<' -> wajib kembali tepat ke CommunityChatPage (bukan root).
    await tester.tap(find.bySemanticsLabel('Kembali'));
    await tester.pumpAndSettle();

    expect(find.byType(CommunityChatPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('community-upgrade-plus-button')),
      findsOneWidget,
    );
  });

  testWidgets(
      'Hiqeo Plus back navigation (#15): GoRouter push dari Profil ke /plus lalu tekan "<" kembali ke Profil',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = await buildPlusController(
      config: plusConfig(fetchedAtUtc: DateTime.utc(2026, 11, 20)),
    );
    addTearDown(controller.dispose);

    final router = GoRouter(
      initialLocation: '/profil',
      routes: <RouteBase>[
        GoRoute(
          path: '/profil',
          builder: (context, _) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey<String>('profil-open-plus'),
                onPressed: () => openPlusPaywall(context),
                child: const Text('Halaman Profil'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: PlusRoutes.paywall,
          builder: (_, __) => const PaywallPage(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      PlusScope(
        controller: controller,
        child: MaterialApp.router(
          theme: hiqeoLightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Halaman Profil'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('profil-open-plus')));
    await tester.pumpAndSettle();

    expect(find.byType(PaywallPage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Kembali'));
    await tester.pumpAndSettle();

    expect(find.byType(PaywallPage), findsNothing);
    expect(find.text('Halaman Profil'), findsOneWidget);
  });

  testWidgets(
      'CommunityChatPage (#30): pembuat yang masih bergabung melihat "Keluar komunitas" dan "Hapus komunitas"',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoDarkTheme,
        home: CommunityChatPage(
          community: _testCommunity(isJoined: true, ownerId: 'u-me'),
          initialMessages: const <CommunityMessage>[],
          hasFullSocialOverride: true,
          currentUserIdOverride: 'u-me',
          muteService: ChatMuteService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey<String>('community-hamburger-button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('community-menu-leave')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('community-menu-delete')),
      findsOneWidget,
    );
    expect(find.text('Keluar komunitas'), findsOneWidget);
    expect(find.text('Hapus komunitas'), findsOneWidget);
  });
}
