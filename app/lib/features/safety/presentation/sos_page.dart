import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/platform/phone_dialer.dart';
import '../../../core/ui/prism/clockwise_radial_ticks.dart';
import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/swipe_to_start_slider.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/safe_url_launcher.dart';
import '../../../core/utils/uuid_utils.dart';
import '../../../design/background/app_background.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_safety_repository.dart';
import '../../../infrastructure/power/device_battery_reader.dart';
import '../../../infrastructure/api/app_presence_service.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../preparation/application/packing_list_store.dart';
import '../../tracking/application/active_hike_session_store.dart';
import '../../tracking/application/tracking_controller.dart';
import '../application/sos_action_service.dart';
import '../application/sos_location.dart';
import '../application/sos_offline_queue_service.dart';
import '../domain/emergency_contact.dart';
import '../domain/safety_repository.dart';
import '../domain/sos_category.dart';
import '../domain/sos_event.dart';
import '../domain/sos_status_tracker.dart';
import '../domain/sos_trigger_controller.dart';

/// Konstanta kompatibilitas lama untuk petunjuk sekali pakai.
const bool kShowSosHoldHint = false;

/// Item banner status pengiriman SOS di bawah kartu hero.
@immutable
class SosDeliveryBannerItem {
  const SosDeliveryBannerItem({
    required this.keyId,
    required this.text,
    this.isWarning = false,
  });

  final String keyId;
  final String text;
  final bool isWarning;
}

/// Membentuk daftar status pengiriman SOS hanya untuk kondisi yang terpenuhi.
@visibleForTesting
List<SosDeliveryBannerItem> buildWave2SosStatusBanners(
  SosDispatchOutcome? outcome,
) {
  if (outcome == null) return const <SosDeliveryBannerItem>[];
  final items = <SosDeliveryBannerItem>[];

  if (outcome.isOnline && outcome.savedRemoteUpsert) {
    items.add(
      const SosDeliveryBannerItem(
        keyId: 'sos-status-nearby',
        text: 'SOS berhasil dikirim ke pendaki sekitar (radius 5 km)',
      ),
    );
  }

  if (outcome.isOnline &&
      outcome.hasPhoneEmergencyContacts &&
      (outcome.notifiedEmergencyContacts || outcome.whatsappAutoSent)) {
    items.add(
      const SosDeliveryBannerItem(
        keyId: 'sos-status-contacts',
        text: 'SOS berhasil dikirim ke kontak darurat',
      ),
    );
  }

  if (!outcome.isOnline || outcome.queuedForServerSync) {
    items.add(
      const SosDeliveryBannerItem(
        keyId: 'sos-status-offline-queue',
        text:
            'Sedang offline · Sinyal masuk antrean kirim otomatis saat sinyal kembali',
        isWarning: true,
      ),
    );
  }

  return List<SosDeliveryBannerItem>.unmodifiable(items);
}

/// Layar Hybrid SOS Darurat Hiqeo:
/// - Online: 5 km nearby broadcast, alert kontak darurat, webhook WhatsApp,
///   senter Morse, dan sirene.
/// - Offline: antrean sinkronisasi otomatis + tombol aksi cepat Telepon 112,
///   Telepon 115 Basarnas, SMS Darurat (`sms:` URI), dan Salin Koordinat GPS.
class SosPage extends StatefulWidget {
  const SosPage({
    super.key,
    this.repository,
    this.locationProvider = const DeviceSosLocationProvider(),
    this.dialer = const MethodChannelPhoneDialer(),
    this.actionRunner,
    this.offlineQueue,
    this.urlLauncher,
    this.clock = const SystemClock(),
    this.showHoldHint = kShowSosHoldHint,
    this.isHikeSessionActiveOverride,
  });

  final SafetyRepository? repository;
  final SosLocationProvider locationProvider;
  final PhoneDialer dialer;
  final SosActionRunner? actionRunner;
  final SosOfflineQueueService? offlineQueue;
  final Future<bool> Function(Uri uri)? urlLauncher;
  final Clock clock;
  final bool showHoldHint;

  /// Override khusus pengujian widget untuk mensimulasikan sesi mendaki/turun aktif.
  final bool? isHikeSessionActiveOverride;

  @override
  State<SosPage> createState() => _SosPageState();
}

class _SosPageState extends State<SosPage> {
  late final SosTriggerController _trigger = SosTriggerController(
    holdDuration: const Duration(seconds: 3),
    countdownDuration: Duration.zero,
  );
  late final SosActionRunner _actionRunner =
      widget.actionRunner ?? DeviceSosActionRunner();
  late final SosOfflineQueueService _offlineQueue =
      widget.offlineQueue ?? SosOfflineQueueService.instance;
  late final Future<SafetyRepository?> _repositoryFuture;

  final ValueNotifier<double> _sosRingProgress = ValueNotifier<double>(0.0);

  AppDatabase? _database;
  String? _repositoryError;

  final SosStatusTracker _tracker = SosStatusTracker();
  SosCategory _category = SosCategory.other;
  SosEvent? _savedEvent;
  SosDispatchOutcome? _sosOutcome;
  String? _activeSosUuid;
  SosFix? _previewFix;
  bool _locatingPreview = true;
  int? _batteryPercent;
  bool _cancelRequested = false;
  bool _cancelling = false;
  bool _saving = false;
  String? _saveNotice;
  String? _notice;
  Object? _token;
  DateTime? _previewFixCapturedAtUtc;
  bool _copiedCoords = false;
  Timer? _copiedResetTimer;
  bool _hasActiveHikeSession = false;

  bool get _canSwipeSos {
    if (widget.isHikeSessionActiveOverride != null) {
      return widget.isHikeSessionActiveOverride!;
    }
    final tracking = TrackingController.instance;
    final activeAscentTracking =
        (tracking.phase == TrackingPhase.recording ||
                tracking.phase == TrackingPhase.paused) &&
            !tracking.isJoggingSession;
    return _hasActiveHikeSession || activeAscentTracking;
  }

  @override
  void initState() {
    super.initState();
    _offlineQueue.addListener(_onQueueChanged);
    TrackingController.instance.addListener(_onTrackingChanged);
    ActiveHikeSessionStore.instance.addListener(_onHikeStoreChanged);
    unawaited(_offlineQueue.load());
    unawaited(_refreshActiveHikeStatus());
    final injected = widget.repository;
    if (injected != null) {
      _repositoryFuture = Future<SafetyRepository?>.value(injected);
    } else {
      _repositoryFuture = _openRepository();
    }
    unawaited(_loadTelemetryPreview());
  }

  void _onHikeStoreChanged() {
    if (!mounted) return;
    unawaited(_refreshActiveHikeStatus());
  }

  void _onTrackingChanged() {
    if (!mounted) return;
    unawaited(_refreshActiveHikeStatus());
    setState(() {});
  }

  Future<void> _refreshActiveHikeStatus() async {
    if (widget.isHikeSessionActiveOverride != null) return;
    var active = false;
    try {
      final expectedOwner = ActiveAccountScope.currentUserId();
      final cached = ActiveHikeSessionStore.instance.cached;
      if (ActiveHikeSessionStore.matchesOwner(cached, expectedOwner)) {
        active = true;
      } else {
        final loaded = await ActiveHikeSessionStore.instance.load(
          expectedOwnerUserId: expectedOwner,
        );
        active = ActiveHikeSessionStore.matchesOwner(loaded, expectedOwner);
      }
    } catch (_) {}
    if (!mounted || active == _hasActiveHikeSession) return;
    setState(() {
      _hasActiveHikeSession = active;
    });
  }

  Future<void> _loadTelemetryPreview() async {
    SosFix? fix;
    try {
      fix = await widget.locationProvider.locate();
    } catch (error) {
      debugPrint('[SOS Page] preview locate failed: $error');
    }
    if (fix != null) {
      _previewFixCapturedAtUtc = widget.clock.nowUtc();
      unawaited(
        AppPresenceService.instance.syncDeviceLocation(
          lat: fix.lat,
          lon: fix.lon,
          accuracyM: fix.accuracyM,
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _previewFix = fix ?? _previewFix;
      _locatingPreview = false;
    });

    int? bat;
    try {
      bat = await DeviceBatteryReader().levelPercent();
    } catch (_) {}
    if (!mounted || bat == null) return;
    setState(() {
      _batteryPercent = bat;
    });
  }

  void _onQueueChanged() {
    if (!mounted) return;
    final activeId = _activeSosUuid;
    if (activeId != null && _offlineQueue.wasSynced(activeId)) {
      _tracker.mark(SosDeliveryStage.forwardedToServer);
    }
    setState(() {});
  }

  String _resolveSenderName() {
    final account = HiqeoBackendServices.sharedAccountController;
    final full = account?.profile?.fullName?.trim();
    if (full != null && full.isNotEmpty) return full;
    final uname = account?.profile?.username?.trim();
    if (uname != null && uname.isNotEmpty) return '@$uname';
    final disp = account?.user?.displayName?.trim();
    if (disp != null && disp.isNotEmpty) return disp;
    return 'Pendaki';
  }

  String? _resolveMountainName() {
    final cachedHike = ActiveHikeSessionStore.matchesOwner(
      ActiveHikeSessionStore.instance.cached,
      ActiveAccountScope.currentUserId(),
    )
        ? ActiveHikeSessionStore.instance.cached
        : null;
    return _sosOutcome?.mountainName ??
        TrackingController.instance.activeMountainName ??
        cachedHike?.mountainName ??
        GroupHikePlanStore.instance.soloPlan?.mountainName;
  }

  Future<void> _dialEmergency(String number) async {
    var launched = await widget.dialer.dial(number);
    if (!launched) {
      final launcher = widget.urlLauncher ?? launchSafeExternalUrl;
      launched = await launcher(buildEmergencyCallUri(number));
    }
    if (!launched && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Dialer tidak terbuka otomatis. Hubungi $number secara manual.',
            ),
          ),
        );
    }
  }

  Future<void> _openEmergencySms() async {
    var phones = _sosOutcome?.emergencyPhones ?? const <String>[];
    if (phones.isEmpty) {
      final repo = await _repositoryFuture;
      if (repo != null) {
        final uid = HiqeoBackendServices.currentUserIdOrNull ??
            'perangkat-lokal';
        Future<List<EmergencyContact>> readGranted(String owner) async {
          try {
            return (await repo.contactsOf(owner))
                .where(
                  (c) =>
                      !c.isHiqeoAccount &&
                      c.consentStatus ==
                          EmergencyContactConsentStatus.granted &&
                      c.phoneE164.trim().isNotEmpty,
                )
                .toList(growable: false);
          } catch (_) {
            return const <EmergencyContact>[];
          }
        }

        var list = await readGranted(uid);
        if (list.isEmpty && uid != 'perangkat-lokal') {
          list = await readGranted('perangkat-lokal');
        }
        phones = list.map((c) => c.phoneE164.trim()).toList(growable: false);
      }
    }

    final body = _sosOutcome?.emergencyMessage ??
        formatSosEmergencyMessage(
          senderName: _resolveSenderName(),
          fix: _previewFix,
          mountainName: _resolveMountainName(),
          batteryPercent: _batteryPercent,
          category: _category,
        );
    final ok = await launchEmergencySmsUri(
      phones: phones,
      body: body,
      urlLauncher: widget.urlLauncher,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Aplikasi SMS tidak tersedia di perangkat ini.'),
          ),
        );
    }
  }

  Future<void> _copyCoordinates() async {
    var fix = _previewFix;
    if (fix == null) {
      try {
        final fresh = await widget.locationProvider.locate();
        if (!mounted) return;
        if (fresh != null) {
          fix = fresh;
          setState(() => _previewFix = fresh);
        }
      } catch (_) {}
    }
    final copied = await copySosCoordinatesToClipboard(
      fix: fix,
      mountainName: _resolveMountainName(),
    );
    if (!mounted) return;
    if (!copied) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Koordinat GPS belum tersedia.')),
        );
      return;
    }
    setState(() => _copiedCoords = true);
    _copiedResetTimer?.cancel();
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedCoords = false);
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Koordinat GPS disalin ke papan klip.')),
      );
  }

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    _offlineQueue.removeListener(_onQueueChanged);
    TrackingController.instance.removeListener(_onTrackingChanged);
    ActiveHikeSessionStore.instance.removeListener(_onHikeStoreChanged);
    _sosRingProgress.dispose();
    if (_active ||
        _sosOutcome?.flashlightActive == true ||
        _sosOutcome?.sirenActive == true) {
      unawaited(
        _actionRunner.deactivate(remoteSosId: null),
      );
    }
    final database = _database;
    if (database != null) unawaited(database.close());
    super.dispose();
  }

  Future<SafetyRepository?> _openRepository() async {
    try {
      final file = await defaultAppDatabaseFile();
      final database = openAppDatabase(file);
      if (!mounted) {
        await database.close();
        return null;
      }
      _database = database;
      return DriftSafetyRepository(database);
    } catch (_) {
      if (mounted) {
        setState(() {
          _repositoryError =
              'Penyimpanan lokal belum dapat dibuka; SOS tidak dapat disimpan di HP.';
        });
      }
      return null;
    }
  }

  SosTriggerState get _state => _trigger.state;

  bool get _active =>
      _state == SosTriggerState.countdown ||
      _state == SosTriggerState.triggered;

  void _triggerSosFromSwipe() {
    if (!_canSwipeSos || _active || _saving) return;
    final now = widget.clock.nowUtc();
    _token = Object();
    _cancelRequested = false;
    _cancelling = false;
    _saveNotice = null;
    _notice = null;
    _savedEvent = null;
    _sosOutcome = null;
    _sosRingProgress.value = 1.0;

    _trigger.holdStarted(now);
    _trigger.tick(now.add(_trigger.holdDuration));

    unawaited(HapticFeedback.heavyImpact());
    _saving = true;
    final sosUuid = generateUuidV4();
    _activeSosUuid = sosUuid;
    setState(() {});

    final previewAge = _previewFixCapturedAtUtc == null
        ? null
        : now.difference(_previewFixCapturedAtUtc!).abs();
    final previewIsFresh = _previewFix != null &&
        previewAge != null &&
        previewAge <= const Duration(seconds: 30);
    final fixFuture = previewIsFresh
        ? Future<SosFix?>.value(_previewFix)
        : widget.locationProvider.locate();
    unawaited(
      _dispatchAndPersistSos(
        token: _token,
        sosUuid: sosUuid,
        fix: fixFuture,
        category: _category,
        startedAt: now,
      ),
    );
  }

  Future<void> _dispatchAndPersistSos({
    required Object? token,
    required String sosUuid,
    required Future<SosFix?>? fix,
    required SosCategory category,
    required DateTime startedAt,
  }) async {
    final repository = await _repositoryFuture;
    SosFix? located;
    try {
      located = await (fix ?? widget.locationProvider.locate());
    } catch (error) {
      debugPrint('[SOS Page] locate failed ($sosUuid): $error');
      located = null;
    }
    if (!mounted || token != _token) return;
    if (located != null) {
      _previewFix = located;
      _previewFixCapturedAtUtc = widget.clock.nowUtc();
    }
    if (_cancelRequested) {
      setState(() => _saving = false);
      return;
    }

    final actionFuture = _actionRunner
        .activate(
          sosUuid: sosUuid,
          fix: located,
          category: category,
          triggeredAtUtc: startedAt,
          safetyRepository: repository,
        )
        .catchError((Object error, StackTrace stackTrace) {
          debugPrint('[SOS Page] actionRunner.activate failed: $error\n$stackTrace');
          return const SosDispatchOutcome();
        });

    SosEvent? savedEvent;
    String? localNotice;
    if (located == null) {
      localNotice =
          'Lokasi GPS belum tersedia. Senter & sirene SOS tetap aktif; koordinat belum tersimpan di HP.';
    } else if (repository == null) {
      localNotice =
          'Penyimpanan lokal belum siap. Senter & sirene SOS tetap aktif.';
    } else {
      final candidate = SosEvent(
        id: sosUuid,
        authorId: 'perangkat-lokal',
        category: category,
        lat: located.lat,
        lon: located.lon,
        accuracyM: located.accuracyM,
        createdAtUtc: startedAt,
        receivedAtUtc: widget.clock.nowUtc(),
      );
      try {
        await repository.saveSosEvent(candidate);
        savedEvent = candidate;
      } catch (_) {
        localNotice = 'SOS gagal disimpan di HP. Coba lagi.';
      }
    }

    final outcome = await actionFuture;

    if (!mounted || token != _token) {
      if (outcome.flashlightActive || outcome.sirenActive) {
        unawaited(
          _actionRunner.deactivate(remoteSosId: null),
        );
      }
      return;
    }

    if (_cancelRequested) {
      unawaited(
        _actionRunner.deactivate(remoteSosId: outcome.remoteSosId ?? sosUuid),
      );
      if (savedEvent != null) {
        await _cancelPersisted(savedEvent);
      }
      if (mounted) setState(() => _saving = false);
      return;
    }

    if (savedEvent != null) {
      _tracker.mark(SosDeliveryStage.savedLocally);
    }
    if (outcome.savedRemoteUpsert || _offlineQueue.wasSynced(sosUuid)) {
      _tracker.mark(SosDeliveryStage.forwardedToServer);
    }
    if (outcome.notifiedEmergencyContacts ||
        outcome.openedOfflineSms ||
        outcome.whatsappAutoSent) {
      _tracker.mark(SosDeliveryStage.deliveredToEmergencyContact);
    }

    setState(() {
      _savedEvent = savedEvent;
      _sosOutcome = outcome;
      _batteryPercent = outcome.batteryPercent ?? _batteryPercent;
      _saving = false;
      _saveNotice = localNotice;
    });
  }

  Future<void> _cancelAndReset() async {
    if (_cancelling) return;
    _trigger.cancel();
    _cancelRequested = true;
    setState(() => _cancelling = true);
    final remoteId = _sosOutcome?.remoteSosId ?? _activeSosUuid;
    if (remoteId != null) {
      unawaited(_offlineQueue.markCancelled(remoteId, widget.clock.nowUtc()));
    }
    try {
      await _actionRunner.deactivate(remoteSosId: remoteId);
    } catch (_) {}
    final event = _savedEvent;
    if (event != null) await _cancelPersisted(event);
    if (!mounted) return;
    _trigger.reset();
    _token = null;
    _cancelRequested = false;
    _cancelling = false;
    _saving = false;
    _saveNotice = null;
    _notice = null;
    _savedEvent = null;
    _sosOutcome = null;
    _activeSosUuid = null;
    _category = SosCategory.other;
    _sosRingProgress.value = 0.0;
    setState(() {});
  }

  Future<void> _cancelPersisted(SosEvent event) async {
    final repository = await _repositoryFuture;
    var cancelled = false;
    if (repository != null) {
      try {
        cancelled = await repository.cancelSosEvent(
          event.id,
          widget.clock.nowUtc(),
        );
      } catch (_) {
        cancelled = false;
      }
    }
    if (!mounted) return;
    setState(() {
      if (cancelled) {
        _savedEvent = SosEvent(
          id: event.id,
          authorId: event.authorId,
          groupId: event.groupId,
          category: event.category,
          lat: event.lat,
          lon: event.lon,
          accuracyM: event.accuracyM,
          batteryPercent: event.batteryPercent,
          createdAtUtc: event.createdAtUtc,
          receivedAtUtc: event.receivedAtUtc,
          status: SosEventStatus.cancelled,
          cancelledAtUtc: widget.clock.nowUtc(),
        );
        _notice = null;
      } else {
        _notice =
            'SOS tersimpan di HP tetapi status batal gagal disimpan. Periksa kembali di perangkat ini.';
      }
    });
  }

  Future<void> _requestClose() async {
    if (_cancelling) return;
    if (!_active) {
      Navigator.of(context).maybePop();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Matikan SOS?'),
        content: const Text(
          'Senter Morse, sirene darurat, dan status SOS aktif akan dimatikan.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Biarkan aktif'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Matikan SOS'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _cancelAndReset();
    if (!mounted || _notice != null) return;
    Navigator.of(context).pop();
  }

  String _formatCoord(double? val) {
    if (val == null || !val.isFinite) return '---';
    final absVal = val.abs();
    return absVal >= 100
        ? absVal.toStringAsFixed(2)
        : absVal.toStringAsFixed(3);
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final fix = _previewFix;
    final latTitle = fix == null
        ? 'LINTANG'
        : (fix.lat >= 0 ? 'LINTANG (N)' : 'LINTANG (S)');
    final lonTitle =
        fix == null ? 'BUJUR' : (fix.lon >= 0 ? 'BUJUR (E)' : 'BUJUR (W)');
    final elevText =
        fix?.altitudeM != null ? '${fix!.altitudeM!.round()} m' : '-';
    final accText = fix?.accuracyM != null ? '±${fix!.accuracyM} m' : '-';
    final batText = _batteryPercent != null ? '$_batteryPercent%' : '-';

    final statusBanners = _active
        ? buildWave2SosStatusBanners(_sosOutcome)
        : const <SosDeliveryBannerItem>[];

    return HiqeoSurfaceStyleScope(
      framedCards: true,
      child: PopScope<void>(
        canPop: !_active,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          unawaited(_requestClose());
        },
        child: AppBackground(
        page: AppBackgroundPage.pengaturan,
        showAura: false,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Header tanpa eyebrow "Protokol Penyelamatan": tombol < + "SOS Darurat" + Pill status kanan
                  Row(
                    children: <Widget>[
                      HiqeoBackButton(
                        key: const ValueKey('sos-close'),
                        onTap: _cancelling
                            ? null
                            : () => unawaited(_requestClose()),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'SOS Darurat',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                color: prism.textPrimary,
                              ),
                        ),
                      ),
                      Container(
                        key: const ValueKey<String>('sos-status-pill'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _active
                              ? const Color(0xFFE13245)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _active
                                ? const Color(0xFFE13245)
                                : prism.crimson.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          _active ? 'Terkirim' : 'Siaga',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _active
                                ? const Color(0xFFF8FAFC)
                                : prism.crimson,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Kartu Hero sosCrimson + pendar halus + lingkaran 42 garis SOS bertumpang tindih
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.topCenter,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 52),
                        child: HiqeoGradientCard(
                          palette: HiqeoMeshPaletteId.crimsonBeacon,
                          borderRadius: 28,
                          padding: const EdgeInsets.fromLTRB(18, 66, 18, 20),
                          child: Builder(
                            builder: (cardCtx) {
                              final fg = HiqeoGradientCard.foregroundFor(cardCtx);
                              final fgSub = HiqeoGradientCard
                                  .secondaryForegroundFor(cardCtx);
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Text(
                                    fix != null
                                        ? 'KOORDINAT GPS TERKUNCI'
                                        : (_locatingPreview
                                            ? 'MENCARI KOORDINAT GPS'
                                            : 'GPS BELUM TERSEDIA'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.5,
                                      color: fgSub,
                                    ),
                                  ),
                                  const SizedBox(height: 14),

                                  // Kotak koordinat dot-matrix
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      color: HiqeoGradientCard.chipFillFor(
                                        cardCtx,
                                      ),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: HiqeoGradientCard.chipBorderFor(
                                          cardCtx,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Column(
                                            children: <Widget>[
                                              Text(
                                                latTitle,
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 1.0,
                                                  color: fgSub,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: DotMatrixText(
                                                  _formatCoord(fix?.lat),
                                                  dotSize: 2.5,
                                                  dotGap: 0.9,
                                                  letterSpacing: 2.0,
                                                  color: fg,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            children: <Widget>[
                                              Text(
                                                lonTitle,
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 1.0,
                                                  color: fgSub,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: DotMatrixText(
                                                  _formatCoord(fix?.lon),
                                                  dotSize: 2.5,
                                                  dotGap: 0.9,
                                                  letterSpacing: 2.0,
                                                  color: fg,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),

                                  // Metrik Elevasi, Akurasi, Baterai
                                  Row(
                                    children: <Widget>[
                                      _SosMetricColumn(
                                        label: 'Elevasi',
                                        value: elevText,
                                      ),
                                      _SosMetricColumn(
                                        label: 'Akurasi',
                                        value: accText,
                                      ),
                                      _SosMetricColumn(
                                        label: 'Baterai',
                                        value: batText,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 18),

                                  if (_saveNotice != null && _active)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: Text(
                                        _saveNotice!,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: fgSub,
                                        ),
                                      ),
                                    ),

                                  if (!_active) ...<Widget>[
                                    SwipeToStartSlider(
                                      key: const ValueKey('sos-swipe-slider'),
                                      label: _saving
                                          ? 'Mengirim SOS...'
                                          : 'Geser untuk kirim SOS',
                                      enabled: !_saving &&
                                          !_cancelling &&
                                          _canSwipeSos,
                                      progressNotifier: _sosRingProgress,
                                      resetAfterComplete: false,
                                      trackColor: _canSwipeSos
                                          ? const Color(0x180B1020)
                                          : const Color(0x120B1020),
                                      trackBorderColor: _canSwipeSos
                                          ? const Color(0x380B1020)
                                          : const Color(0x240B1020),
                                      labelColor: fg,
                                      thumbColor: fg,
                                      thumbForegroundColor:
                                          const Color(0xFFFFF1F2),
                                      thumbChild: const FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'SOS',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFFFF1F2),
                                          ),
                                        ),
                                      ),
                                      onCompleted: _triggerSosFromSwipe,
                                    ),
                                    if (!_canSwipeSos) ...<Widget>[
                                      const SizedBox(height: 10),
                                      Container(
                                        key: const ValueKey<String>(
                                          'sos-inactive-hike-notice',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          color: HiqeoGradientCard.chipFillFor(
                                            cardCtx,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color:
                                                HiqeoGradientCard.chipBorderFor(
                                              cardCtx,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          children: <Widget>[
                                            Icon(
                                              LucideIcons.lock,
                                              size: 15,
                                              color: fg,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                'Slider SOS hanya aktif saat sesi mendaki (melalui Siapkan Pendakian) atau turun sedang berlangsung.',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: fg,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ]
                                  else
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 54,
                                      ),
                                      child: FilledButton(
                                        key: const ValueKey('sos-cancel'),
                                        onPressed: _cancelling
                                            ? null
                                            : () => unawaited(_cancelAndReset()),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: fg,
                                          foregroundColor:
                                              const Color(0xFFFFF1F2),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 12,
                                          ),
                                          shape: const StadiumBorder(),
                                          textStyle: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        child: Text(
                                          _cancelling
                                              ? 'Membatalkan...'
                                              : 'Batalkan / Reset Status SOS',
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),

                      // Lingkaran 42 garis SOS bertumpang tindih di atas kartu
                      Positioned(
                        top: 0,
                        child: Container(
                          width: 110,
                          height: 110,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF3E121B),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                              width: 1.5,
                            ),
                            boxShadow: const <BoxShadow>[
                              BoxShadow(
                                color: Color(0x40000000),
                                blurRadius: 16,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Center(
                            child: ClockwiseRadialTicks(
                              key: const ValueKey('sos-ring'),
                              progressListenable: _sosRingProgress,
                              size: 98,
                              activeColor: const Color(0xFFF8FAFC),
                              inactiveColor:
                                  const Color(0xFFF8FAFC).withValues(alpha: 0.36),
                              strokeWidth: 1.8,
                              baseTickLength: 6.0,
                              maxAdditionalLength: 8.5,
                              semanticLabel: _active
                                  ? 'Lingkaran SOS aktif'
                                  : 'Lingkaran indikator geser SOS',
                              centerChild: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'SOS',
                                    style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.2,
                                      color: Color(0xFFF8FAFC),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),
                  HiqeoTelemetrySurface(
                    key: const ValueKey<String>('sos-hybrid-actions-card'),
                    borderRadius: 24,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          'Aksi darurat cepat (berfungsi offline & online)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: prism.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey<String>('sos-call-112'),
                                onPressed: () => unawaited(
                                  _dialEmergency(kEmergencyNumberNational),
                                ),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                                icon:
                                    const Icon(LucideIcons.phoneCall, size: 16),
                                label: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('Telepon 112'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey<String>('sos-call-115'),
                                onPressed: () => unawaited(
                                  _dialEmergency(kEmergencyNumberBasarnas),
                                ),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                                icon:
                                    const Icon(LucideIcons.lifeBuoy, size: 16),
                                label: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('Basarnas 115'),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey<String>('sos-open-sms'),
                                onPressed: () => unawaited(_openEmergencySms()),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                                icon: const Icon(
                                  LucideIcons.messageSquare,
                                  size: 16,
                                ),
                                label: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('SMS Darurat'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey<String>('sos-copy-coords'),
                                onPressed: () => unawaited(_copyCoordinates()),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                                icon: Icon(
                                  _copiedCoords
                                      ? LucideIcons.check
                                      : LucideIcons.copy,
                                  size: 16,
                                ),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _copiedCoords
                                        ? 'Tersalin'
                                        : 'Salin Koordinat',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  if (_repositoryError != null && !_active) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      _repositoryError!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: prism.crimson,
                          ),
                    ),
                  ],

                  // Banner status pengiriman HANYA muncul jika kondisi pengiriman terpenuhi
                  if (statusBanners.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 16),
                    for (var i = 0; i < statusBanners.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(height: 10),
                      HiqeoTelemetrySurface(
                        key: ValueKey<String>(statusBanners[i].keyId),
                        borderRadius: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              statusBanners[i].isWarning
                                  ? LucideIcons.wifiOff
                                  : LucideIcons.check,
                              size: 18,
                              color: statusBanners[i].isWarning
                                  ? prism.crimson
                                  : prism.emerald,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                statusBanners[i].text,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: prism.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _SosMetricColumn extends StatelessWidget {
  const _SosMetricColumn({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    return Expanded(
      child: Column(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: fgSub,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
