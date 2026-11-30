import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/utils/connectivity_utils.dart';
import '../../../core/utils/safe_url_launcher.dart';
import '../../../core/utils/uuid_utils.dart';
import '../../../infrastructure/power/device_battery_reader.dart';
import '../../../infrastructure/supabase/app_presence_service.dart';
import '../../../infrastructure/supabase/supabase_services.dart';
import '../../preparation/application/packing_list_store.dart';
import '../../tracking/application/tracking_controller.dart';
import '../domain/emergency_contact.dart';
import '../domain/safety_repository.dart';
import '../domain/sos_category.dart';
import 'sos_location.dart';
import 'sos_offline_queue_service.dart';

const String kEmergencyNumberNational = '112';
const String kEmergencyNumberBasarnas = '115';

/// Satu langkah pulsa Morse SOS (`· · · — — — · · ·`).
class SosMorseStep {
  const SosMorseStep({required this.on, required this.duration});

  final bool on;
  final Duration duration;
}

/// Pola standar ITU Morse SOS: `· · · — — — · · ·` lalu jeda sebelum berulang.
const List<SosMorseStep> kSosMorsePattern = <SosMorseStep>[
  // S (· · ·)
  SosMorseStep(on: true, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: true, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: true, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 450)),
  // O (— — —)
  SosMorseStep(on: true, duration: Duration(milliseconds: 600)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: true, duration: Duration(milliseconds: 600)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: true, duration: Duration(milliseconds: 600)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 450)),
  // S (· · ·)
  SosMorseStep(on: true, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: true, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: true, duration: Duration(milliseconds: 200)),
  SosMorseStep(on: false, duration: Duration(milliseconds: 1200)),
];

/// Membangun URI `tel:` yang aman untuk panggilan darurat (112, 115, dll.).
Uri buildEmergencyCallUri(String number) {
  final cleaned = number.replaceAll(RegExp(r'[^0-9+]'), '');
  return Uri(scheme: 'tel', path: cleaned);
}

/// Membentuk pesan darurat SOS yang dikirim ke kontak darurat, WhatsApp, & SMS.
String formatSosEmergencyMessage({
  required String senderName,
  required SosFix? fix,
  required String? mountainName,
  required int? batteryPercent,
  required SosCategory category,
}) {
  final categoryLabel = switch (category) {
    SosCategory.injury => 'Cedera',
    SosCategory.lost => 'Tersesat',
    SosCategory.weather => 'Cuaca ekstrem',
    SosCategory.medical => 'Medis',
    SosCategory.other => 'Darurat',
  };
  final mountain =
      (mountainName != null && mountainName.trim().isNotEmpty)
          ? mountainName.trim()
          : 'Lokasi saat ini';
  final coords = fix != null
      ? '${fix.lat.toStringAsFixed(5)}, ${fix.lon.toStringAsFixed(5)} '
          '(https://maps.google.com/?q=${fix.lat.toStringAsFixed(5)},${fix.lon.toStringAsFixed(5)})'
      : 'Koordinat GPS belum tersedia';
  final elev = fix?.altitudeM != null
      ? '${fix!.altitudeM!.round()} mdpl'
      : 'Tidak diketahui';
  final bat = batteryPercent != null ? '$batteryPercent%' : 'Tidak diketahui';
  return 'DARURAT SOS HIQEO\n'
      'Pendaki: $senderName\n'
      'Gunung: $mountain\n'
      'Koordinat: $coords\n'
      'Elevasi: $elev\n'
      'Baterai: $bat\n'
      'Kategori: $categoryLabel';
}

/// Teks koordinat ringkas siap tempel ke papan klip saat pengguna menekan
/// "Salin Koordinat" untuk disampaikan melalui radio HT, telepon, atau SMS.
String formatSosCoordinatesForCopy({
  required SosFix? fix,
  String? mountainName,
}) {
  if (fix == null) return 'Koordinat GPS belum tersedia';
  final latStr = fix.lat.toStringAsFixed(5);
  final lonStr = fix.lon.toStringAsFixed(5);
  final parts = <String>['$latStr, $lonStr'];
  if (fix.altitudeM != null) {
    parts.add('${fix.altitudeM!.round()} mdpl');
  }
  final cleanMountain = mountainName?.trim();
  if (cleanMountain != null && cleanMountain.isNotEmpty) {
    parts.add(cleanMountain);
  }
  parts.add('https://maps.google.com/?q=$latStr,$lonStr');
  return parts.join(' | ');
}

/// Mode pengiriman sinyal SOS online (sedang mendaki atau di rumah/umum).
enum SosDispatchMode {
  soloHike('solo_hike'),
  nearbyHome('nearby');

  const SosDispatchMode(this.wireValue);

  final String wireValue;
}

/// Membangun URI `sms:` dengan isi ter-encode persen (`%20`, bukan `+`) agar
/// kompatibel lintas Android & iOS tanpa membutuhkan izin `SEND_SMS`.
Uri buildEmergencySmsUri(List<String> phones, String body) {
  final phonePattern = RegExp(r'^\+?[0-9]{6,16}$');
  final cleaned = phones
      .map((p) => p.trim())
      .where((p) => phonePattern.hasMatch(p))
      .toList(growable: false);
  final recipients = cleaned.join(',');
  final encodedBody = Uri.encodeComponent(body);
  return Uri.parse('sms:$recipients?body=$encodedBody');
}

/// Membuka aplikasi SMS bawaan dengan pesan & nomor tujuan darurat terisi otomatis.
Future<bool> launchEmergencySmsUri({
  required List<String> phones,
  required String body,
  Future<bool> Function(Uri uri)? urlLauncher,
}) {
  final launcher = urlLauncher ?? launchSafeExternalUrl;
  return launcher(buildEmergencySmsUri(phones, body));
}

Future<bool> launchEmergencyCall112({
  Future<bool> Function(Uri uri)? urlLauncher,
}) =>
    (urlLauncher ?? launchSafeExternalUrl)(
      buildEmergencyCallUri(kEmergencyNumberNational),
    );

Future<bool> launchEmergencyCall115({
  Future<bool> Function(Uri uri)? urlLauncher,
}) =>
    (urlLauncher ?? launchSafeExternalUrl)(
      buildEmergencyCallUri(kEmergencyNumberBasarnas),
    );

Future<bool> copySosCoordinatesToClipboard({
  required SosFix? fix,
  String? mountainName,
}) async {
  if (fix == null) return false;
  await Clipboard.setData(
    ClipboardData(
      text: formatSosCoordinatesForCopy(fix: fix, mountainName: mountainName),
    ),
  );
  return true;
}

class SosDispatchOutcome {
  const SosDispatchOutcome({
    this.flashlightActive = false,
    this.sirenActive = false,
    this.isOnline = false,
    this.savedRemoteUpsert = false,
    this.queuedForServerSync = false,
    this.notifiedEmergencyContacts = false,
    this.openedOfflineSms = false,
    this.whatsappConfigured = false,
    this.whatsappAutoSent = false,
    this.openedWhatsappFallback = false,
    this.hasPhoneEmergencyContacts = false,
    this.sosMode = SosDispatchMode.nearbyHome,
    this.emergencyPhones = const <String>[],
    this.remoteSosId,
    this.batteryPercent,
    this.mountainName,
    this.emergencyMessage,
  });

  final bool flashlightActive;
  final bool sirenActive;
  final bool isOnline;
  final bool savedRemoteUpsert;
  final bool queuedForServerSync;
  final bool notifiedEmergencyContacts;
  final bool openedOfflineSms;
  final bool whatsappConfigured;
  final bool whatsappAutoSent;
  final bool openedWhatsappFallback;
  final bool hasPhoneEmergencyContacts;
  final SosDispatchMode sosMode;
  final List<String> emergencyPhones;
  final String? remoteSosId;
  final int? batteryPercent;
  final String? mountainName;
  final String? emergencyMessage;
}

abstract interface class SosActionRunner {
  /// Menjalankan aksi SOS paralel: senter Morse, sirene volume maksimal,
  /// UPSERT server `sos_events` / antrean sinkronisasi lokal, & hook WhatsApp.
  Future<SosDispatchOutcome> activate({
    required String sosUuid,
    required SosFix? fix,
    required SosCategory category,
    required DateTime triggeredAtUtc,
    SafetyRepository? safetyRepository,
  });

  /// Mematikan senter, sirene, menandai batal di antrean, & memperbarui server.
  Future<void> deactivate({String? remoteSosId});
}

/// Implementasi Hybrid SOS (Android/iOS):
/// - Selalu menyalakan senter Morse ITU + sirene volume maksimal.
/// - Saat online: mengirim ke `sos_events` (alert radius 5 km + kontak darurat
///   Hiqeo) dan webhook `send-sos-whatsapp`.
/// - Saat offline: menyimpan ke `SosOfflineQueueService` (auto-kirim begitu
///   internet tersambung) dan menyediakan tombol darurat cepat (`112`, `115`,
///   pre-filled `sms:` URI tanpa izin `SEND_SMS`, serta salin koordinat GPS).
class DeviceSosActionRunner implements SosActionRunner {
  DeviceSosActionRunner({
    SosOfflineQueueService? offlineQueue,
    Future<bool> Function()? onlineChecker,
    Future<bool> Function(Uri uri)? urlLauncher,
    Future<({bool configured, bool sent})> Function(
      String sosUuid,
      String message,
      List<String> phones,
    )? whatsappInvoker,
    Future<bool> Function(Map<String, dynamic> payload)? remoteSosUpserter,
    Future<bool> Function(Map<String, dynamic> record)? sosPushInvoker,
    Future<int?> Function()? batteryLevelReader,
    String Function()? senderNameResolver,
    String Function()? ownerIdResolver,
    String? Function()? mountainNameResolver,
    SosDispatchMode Function()? modeResolver,
    bool enableDeviceHardware = true,
  })  : _offlineQueue = offlineQueue ?? SosOfflineQueueService.instance,
        _onlineChecker = onlineChecker,
        _urlLauncher = urlLauncher ?? launchSafeExternalUrl,
        _whatsappInvoker = whatsappInvoker,
        _remoteSosUpserter = remoteSosUpserter,
        _sosPushInvoker = sosPushInvoker,
        _batteryLevelReader = batteryLevelReader,
        _senderNameResolver = senderNameResolver,
        _ownerIdResolver = ownerIdResolver,
        _mountainNameResolver = mountainNameResolver,
        _modeResolver = modeResolver,
        _enableDeviceHardware = enableDeviceHardware;

  static const MethodChannel _hardwareChannel =
      MethodChannel('id.nama.nama_app/sos_hardware');
  static const String _sirenAssetPath = 'assets/audio/sos_siren.wav';

  final SosOfflineQueueService _offlineQueue;
  final Future<bool> Function()? _onlineChecker;
  final Future<bool> Function(Uri uri) _urlLauncher;
  final Future<({bool configured, bool sent})> Function(
    String sosUuid,
    String message,
    List<String> phones,
  )? _whatsappInvoker;
  final Future<bool> Function(Map<String, dynamic> payload)? _remoteSosUpserter;
  final Future<bool> Function(Map<String, dynamic> record)? _sosPushInvoker;
  final Future<int?> Function()? _batteryLevelReader;
  final String Function()? _senderNameResolver;
  final String Function()? _ownerIdResolver;
  final String? Function()? _mountainNameResolver;
  final SosDispatchMode Function()? _modeResolver;
  final bool _enableDeviceHardware;

  AudioPlayer? _sirenPlayer;
  int _morseRunId = 0;
  bool _morseRunning = false;

  bool get _supportsHardwareChannel =>
      _enableDeviceHardware &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<SosDispatchOutcome> activate({
    required String sosUuid,
    required SosFix? fix,
    required SosCategory category,
    required DateTime triggeredAtUtc,
    SafetyRepository? safetyRepository,
  }) async {
    // 1. Senter Morse & Sirene 100% offline selalu langsung berjalan pertama.
    final flashlightFuture = _enableDeviceHardware
        ? _startMorseFlashlight()
        : Future<bool>.value(false);
    final sirenFuture = _enableDeviceHardware
        ? _startMaxVolumeSiren()
        : Future<bool>.value(false);

    // 2. Kumpulkan konteks nyata (baterai, gunung, nama pendaki, mode, koneksi).
    int? batteryPercent;
    try {
      batteryPercent = _batteryLevelReader != null
          ? await _batteryLevelReader()
          : await DeviceBatteryReader().levelPercent();
    } catch (_) {}

    final planStore = GroupHikePlanStore.instance;
    final mountainName = _mountainNameResolver != null
        ? _mountainNameResolver()
        : (TrackingController.instance.activeMountainName ??
            planStore.soloPlan?.mountainName);

    final account = SupabaseServices.sharedAccountController;
    final client = SupabaseServices.clientOrNull;
    final authUser = client?.auth.currentUser;
    final senderId = _ownerIdResolver != null
        ? _ownerIdResolver()
        : (authUser?.id ?? account?.user?.id ?? 'perangkat-lokal');

    final String senderName;
    if (_senderNameResolver != null) {
      senderName = _senderNameResolver();
    } else if (account?.profile?.fullName?.trim().isNotEmpty == true) {
      senderName = account!.profile!.fullName!.trim();
    } else if (account?.profile?.username?.trim().isNotEmpty == true) {
      senderName = '@${account!.profile!.username!.trim()}';
    } else if (account?.user?.displayName?.trim().isNotEmpty == true) {
      senderName = account!.user!.displayName!.trim();
    } else {
      senderName = 'Pendaki';
    }

    final tracking = TrackingController.instance;
    final SosDispatchMode sosMode;
    if (_modeResolver != null) {
      sosMode = _modeResolver();
    } else if ((tracking.isRecording && !tracking.isJoggingSession) ||
        planStore.soloPlan?.isStarted == true) {
      sosMode = SosDispatchMode.soloHike;
    } else {
      sosMode = SosDispatchMode.nearbyHome;
    }

    final localTriggered = triggeredAtUtc.toLocal();
    final localTimeHhmm =
        '${localTriggered.hour.toString().padLeft(2, '0')}:'
        '${localTriggered.minute.toString().padLeft(2, '0')}';

    final emergencyMessage = formatSosEmergencyMessage(
      senderName: senderName,
      fix: fix,
      mountainName: mountainName,
      batteryPercent: batteryPercent,
      category: category,
    );

    final isOnline = _onlineChecker != null
        ? await _onlineChecker()
        : await _checkOnline();

    final phoneContacts = await _loadActivePhoneContacts(
      ownerId: authUser?.id ?? senderId,
      safetyRepository: safetyRepository,
    );
    final phones = phoneContacts
        .map((c) => c.phoneE164.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);

    // 3. Jalankan kanal online & antrean offline secara paralel tanpa menahan UI/hardware.
    var savedRemoteUpsert = false;
    var queuedForServerSync = false;
    var notifiedEmergencyContacts = false;
    var whatsappConfigured = false;
    var whatsappAutoSent = false;
    var openedWhatsappFallback = false;

    final sosRowReady = Completer<bool>();
    void completeSosRowReady(bool value) {
      if (!sosRowReady.isCompleted) {
        sosRowReady.complete(value);
      }
    }

    final dispatchFutures = <Future<void>>[
      // (a) Server `sos_events` UPSERT (online -> 5 km nearby + kontak darurat)
      //     dan pemicuan langsung Edge Function `send-push-notif`,
      //     atau simpan ke antrean sinkronisasi lokal saat offline.
      () async {
        try {
          if (fix == null) {
            debugPrint('[SOS] GPS fix null; melewati upsert sos_events');
            completeSosRowReady(false);
            return;
          }
          final canAttemptUpsert = _remoteSosUpserter != null ||
              (client != null && authUser != null);

          if (isOnline && canAttemptUpsert) {
            final dbMessage = emergencyMessage.length > 240
                ? emergencyMessage.substring(0, 240)
                : emergencyMessage;
            final payload = <String, dynamic>{
              'id': sosUuid,
              'author_id': authUser?.id ?? senderId,
              'sos_mode': sosMode.wireValue,
              'local_time_hhmm': localTimeHhmm,
              'category': category.index,
              'lat': fix.lat,
              'lon': fix.lon,
              if (fix.accuracyM != null) 'accuracy_m': fix.accuracyM,
              if (fix.altitudeM != null) 'altitude_m': fix.altitudeM,
              if (batteryPercent != null) 'battery_pct': batteryPercent,
              if (mountainName != null && mountainName.trim().isNotEmpty)
                'mountain_name': mountainName.trim(),
              'message': dbMessage,
              'created_at': triggeredAtUtc.toUtc().toIso8601String(),
              'status': 'active',
            };
            try {
              if (_remoteSosUpserter != null) {
                savedRemoteUpsert = await _remoteSosUpserter(payload);
              } else if (client != null) {
                await client
                    .from('sos_events')
                    .upsert(payload, onConflict: 'id')
                    .timeout(const Duration(seconds: 8));
                savedRemoteUpsert = true;
              }
            } catch (error, stackTrace) {
              debugPrint(
                '[SOS] upsert sos_events failed ($sosUuid): '
                '$error\n$stackTrace',
              );
              unawaited(
                HiqeoMonitoring.captureException(
                  error,
                  stackTrace,
                  context: 'sos.upsert_event',
                  extras: <String, Object?>{
                    'sos_id': sosUuid,
                    'mode': sosMode.wireValue,
                  },
                ),
              );
              savedRemoteUpsert = false;
            }
            completeSosRowReady(savedRemoteUpsert);
            if (savedRemoteUpsert) {
              notifiedEmergencyContacts = true;
              if (client != null && authUser != null) {
                unawaited(
                  AppPresenceService.instance.syncDeviceLocation(
                    lat: fix.lat,
                    lon: fix.lon,
                    accuracyM: fix.accuracyM,
                    force: true,
                  ),
                );
              }
              try {
                if (_sosPushInvoker != null) {
                  final ok = await _sosPushInvoker(payload)
                      .timeout(const Duration(seconds: 8));
                  debugPrint('[SOS] send-push-notif override result: $ok');
                } else if (client != null && authUser != null) {
                  final pushRes = await client.functions
                      .invoke(
                        'send-push-notif',
                        body: <String, dynamic>{
                          'table': 'sos_events',
                          'type': 'INSERT',
                          'record': <String, dynamic>{'id': sosUuid},
                        },
                      )
                      .timeout(const Duration(seconds: 8));
                  debugPrint(
                    '[SOS] send-push-notif response ($sosUuid): '
                    '${pushRes.status}',
                  );
                }
              } catch (error, stackTrace) {
                debugPrint(
                  '[SOS] send-push-notif failed ($sosUuid): '
                  '$error\n$stackTrace',
                );
                unawaited(
                  HiqeoMonitoring.captureException(
                    error,
                    stackTrace,
                    context: 'sos.send_push',
                    extras: <String, Object?>{
                      'sos_id': sosUuid,
                      'mode': sosMode.wireValue,
                    },
                  ),
                );
              }
              return;
            }
          }

          completeSosRowReady(false);
          await _offlineQueue.enqueue(
            PendingSosSyncItem(
              sosUuid: sosUuid,
              authorId: authUser?.id ?? senderId,
              sosMode: sosMode.wireValue,
              localTimeHhmm: localTimeHhmm,
              categoryIndex: category.index,
              lat: fix.lat,
              lon: fix.lon,
              accuracyM: fix.accuracyM,
              altitudeM: fix.altitudeM,
              batteryPercent: batteryPercent,
              mountainName: mountainName?.trim(),
              senderName: senderName,
              message: emergencyMessage,
              createdAtUtc: triggeredAtUtc.toUtc(),
              queuedAtUtc: DateTime.now().toUtc(),
            ),
          );
          queuedForServerSync = true;
        } finally {
          completeSosRowReady(false);
        }
      }(),

      // (b) Hook WhatsApp otomatis non-blocking (online) + fallback app/web.
      () async {
        if (!isOnline || phones.isEmpty) return;
        final rowPersisted = await sosRowReady.future;
        try {
          if (_whatsappInvoker != null) {
            final res = await _whatsappInvoker(
              sosUuid,
              emergencyMessage,
              phones,
            ).timeout(const Duration(seconds: 4));
            whatsappConfigured = res.configured;
            if (res.sent) {
              whatsappAutoSent = true;
              notifiedEmergencyContacts = true;
            }
          } else if (rowPersisted && client != null && authUser != null) {
            final response = await client.functions
                .invoke(
                  'send-sos-whatsapp',
                  body: <String, dynamic>{
                    'sos_id': sosUuid,
                  },
                )
                .timeout(const Duration(seconds: 4));
            final data = response.data;
            if (data is Map && data['configured'] == true) {
              whatsappConfigured = true;
              final sent = (data['sent'] as num?)?.toInt() ?? 0;
              if (sent > 0) {
                whatsappAutoSent = true;
                notifiedEmergencyContacts = true;
              }
            }
          }

          if (!whatsappAutoSent && sosMode == SosDispatchMode.soloHike) {
            final waUri = buildSafeWhatsappUri(
              phoneE164: phones.first,
              message: emergencyMessage,
            );
            if (waUri != null) {
              var launched = await _urlLauncher(waUri);
              if (!launched) {
                final webUri = buildSafeWhatsappUri(
                  phoneE164: phones.first,
                  message: emergencyMessage,
                  webFallback: true,
                );
                if (webUri != null) {
                  launched = await _urlLauncher(webUri);
                }
              }
              if (launched) {
                openedWhatsappFallback = true;
                notifiedEmergencyContacts = true;
              }
            }
          }
        } catch (error, stackTrace) {
          debugPrint('[SOS] whatsapp dispatch failed ($sosUuid): $error\n$stackTrace');
          unawaited(
            HiqeoMonitoring.captureException(
              error,
              stackTrace,
              context: 'sos.whatsapp_dispatch',
              extras: <String, Object?>{
                'sos_id': sosUuid,
                'mode': sosMode.wireValue,
              },
            ),
          );
        }
      }(),
    ];

    final results = await Future.wait<Object?>(<Future<Object?>>[
      flashlightFuture,
      sirenFuture,
      Future.wait<void>(dispatchFutures),
    ]);

    return SosDispatchOutcome(
      flashlightActive: results[0] == true,
      sirenActive: results[1] == true,
      isOnline: isOnline,
      savedRemoteUpsert: savedRemoteUpsert,
      queuedForServerSync: queuedForServerSync,
      notifiedEmergencyContacts: notifiedEmergencyContacts,
      whatsappConfigured: whatsappConfigured,
      whatsappAutoSent: whatsappAutoSent,
      openedWhatsappFallback: openedWhatsappFallback,
      hasPhoneEmergencyContacts: phones.isNotEmpty,
      sosMode: sosMode,
      emergencyPhones: phones,
      remoteSosId: savedRemoteUpsert ? sosUuid : null,
      batteryPercent: batteryPercent,
      mountainName: mountainName,
      emergencyMessage: emergencyMessage,
    );
  }

  @override
  Future<void> deactivate({String? remoteSosId}) async {
    _morseRunning = false;
    _morseRunId++;
    if (_enableDeviceHardware) {
      await _setTorch(false);
      try {
        await _sirenPlayer?.stop();
        await _sirenPlayer?.dispose();
      } catch (_) {}
      _sirenPlayer = null;
      try {
        if (_supportsHardwareChannel) {
          await _hardwareChannel.invokeMethod<void>('restoreVolume');
        }
      } catch (_) {}
    }

    if (remoteSosId != null && remoteSosId.isNotEmpty) {
      final nowUtc = DateTime.now().toUtc();
      await _offlineQueue.markCancelled(remoteSosId, nowUtc);
      if (isValidUuid(remoteSosId)) {
        final client = SupabaseServices.clientOrNull;
        if (client != null && client.auth.currentUser != null) {
          try {
            await client
                .from('sos_events')
                .update(<String, dynamic>{
                  'status': 'cancelled',
                  'cancelled_at': nowUtc.toIso8601String(),
                })
                .eq('id', remoteSosId)
                .timeout(const Duration(seconds: 6));
          } catch (error, stackTrace) {
            debugPrint('[SOS] cancel sos_events failed ($remoteSosId): $error');
            unawaited(
              HiqeoMonitoring.captureException(
                error,
                stackTrace,
                context: 'sos.cancel_event',
                extras: <String, Object?>{'sos_id': remoteSosId},
              ),
            );
          }
        }
      }
    }
  }

  Future<bool> _checkOnline() async {
    try {
      final res = await Connectivity().checkConnectivity();
      return hasInternetTransport(res);
    } catch (error) {
      debugPrint('[SOS] connectivity check failed: $error');
      return false;
    }
  }

  Future<List<EmergencyContact>> _loadActivePhoneContacts({
    required String ownerId,
    SafetyRepository? safetyRepository,
  }) async {
    if (safetyRepository == null) return const <EmergencyContact>[];
    bool isPhoneGranted(EmergencyContact c) =>
        !c.isHiqeoAccount &&
        c.consentStatus == EmergencyContactConsentStatus.granted &&
        c.phoneE164.trim().isNotEmpty;

    try {
      final list = await safetyRepository.contactsOf(ownerId);
      final granted = list.where(isPhoneGranted).toList(growable: false);
      if (granted.isNotEmpty || ownerId == 'perangkat-lokal') return granted;
      final localList = await safetyRepository.contactsOf('perangkat-lokal');
      return localList.where(isPhoneGranted).toList(growable: false);
    } catch (_) {
      return const <EmergencyContact>[];
    }
  }

  Future<bool> _setTorch(bool enabled) async {
    if (!_supportsHardwareChannel) return false;
    try {
      return await _hardwareChannel.invokeMethod<bool>(
            'setTorch',
            <String, dynamic>{'enabled': enabled},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _startMorseFlashlight() async {
    final ok = await _setTorch(true);
    if (!ok) return false;
    _morseRunning = true;
    final runId = ++_morseRunId;
    unawaited(_runMorseLoop(runId));
    return true;
  }

  Future<void> _runMorseLoop(int runId) async {
    try {
      while (_morseRunning && _morseRunId == runId) {
        for (final step in kSosMorsePattern) {
          if (!_morseRunning || _morseRunId != runId) break;
          await _setTorch(step.on);
          await Future<void>.delayed(step.duration);
        }
      }
    } finally {
      await _setTorch(false);
    }
  }

  Future<bool> _startMaxVolumeSiren() async {
    try {
      if (_supportsHardwareChannel) {
        await _hardwareChannel.invokeMethod<void>('setMaxVolume');
      }
      // On iOS, keep SosHardwareHandler's .playback AVAudioSession active so the silent switch stays bypassed.
      final player = AudioPlayer(
        handleAudioSessionActivation: defaultTargetPlatform != TargetPlatform.iOS,
      );
      _sirenPlayer = player;
      await player.setAsset(_sirenAssetPath);
      await player.setLoopMode(LoopMode.one);
      await player.setVolume(1.0);
      unawaited(player.play());
      return true;
    } catch (_) {
      return false;
    }
  }
}
