import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../social/data/friends_service.dart';
import '../domain/emergency_contact.dart';
import '../domain/safety_repository.dart';

@immutable
class IncomingEmergencyContactRequest {
  const IncomingEmergencyContactRequest({
    required this.id,
    required this.requesterUserId,
    required this.requesterUsername,
    this.requesterName,
    required this.createdAtUtc,
  });

  final String id;
  final String requesterUserId;
  final String requesterUsername;
  final String? requesterName;
  final DateTime createdAtUtc;

  String get label =>
      (requesterName != null && requesterName!.trim().isNotEmpty)
          ? requesterName!.trim()
          : '@$requesterUsername';
}

/// Sinkronisasi kontak darurat dengan akun Hiqeo lain (permintaan persetujuan
/// via backend Hiqeo, WebSocket Realtime & push FCM).
class EmergencyContactSyncService extends ChangeNotifier {
  EmergencyContactSyncService._();

  static final EmergencyContactSyncService instance =
      EmergencyContactSyncService._();

  final StreamController<IncomingEmergencyContactRequest> _incomingCtrl =
      StreamController<IncomingEmergencyContactRequest>.broadcast();

  Stream<IncomingEmergencyContactRequest> get onIncomingRequest =>
      _incomingCtrl.stream;

  List<IncomingEmergencyContactRequest> _incomingRequests =
      const <IncomingEmergencyContactRequest>[];
  List<IncomingEmergencyContactRequest> get incomingRequests =>
      _incomingRequests;

  StreamSubscription<Map<String, dynamic>>? _channel;
  String? _subscribedUserId;

  void ensureRealtimeSubscribed() {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) return;
    if (_subscribedUserId == uid && _channel != null) return;
    unawaited(disposeChannel());
    _subscribedUserId = uid;

    _channel = HiqeoBackendServices.wsClient.events.listen((event) async {
      if (event['event']?.toString() != 'emergency_contact') return;
      await refreshIncomingRequests();
      final raw = event['contact'];
      final rowId = raw is Map ? raw['id']?.toString() : null;
      if (rowId != null) {
        for (final req in _incomingRequests) {
          if (req.id == rowId) {
            _incomingCtrl.add(req);
            break;
          }
        }
      }
    });
  }

  Future<void> disposeChannel() async {
    final ch = _channel;
    _channel = null;
    _subscribedUserId = null;
    if (ch != null) {
      await ch.cancel();
    }
  }

  Future<void> refreshIncomingRequests() async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      _incomingRequests = const <IncomingEmergencyContactRequest>[];
      notifyListeners();
      return;
    }
    try {
      final res = await HiqeoBackendServices.apiClient.getJson('/v1/safety/contacts');
      final allRows = res['contacts'] as List? ?? const <dynamic>[];
      final rows = allRows.whereType<Map>().where((r) =>
          r['contact_user_id']?.toString() == uid &&
          r['contact_kind']?.toString() == 'hiqeo_account' &&
          r['consent_status']?.toString() == 'pending');

      final requesterIds = <String>{
        for (final r in rows)
          if ((r['user_id']?.toString() ?? '').isNotEmpty)
            r['user_id'].toString(),
      };
      final profs = requesterIds.isNotEmpty
          ? await PublicProfileCacheService.instance.fetchProfiles(requesterIds)
          : const <String, PublicProfile>{};

      _incomingRequests = rows.map((r) {
        final reqId = r['user_id']?.toString() ?? '';
        final prof = profs[reqId];
        return IncomingEmergencyContactRequest(
          id: r['id']?.toString() ?? '',
          requesterUserId: reqId,
          requesterUsername: prof?.username ?? r['owner_username']?.toString() ?? 'pendaki',
          requesterName: prof?.fullName ?? r['owner_full_name']?.toString(),
          createdAtUtc:
              DateTime.tryParse(r['created_at']?.toString() ?? '')?.toUtc() ??
                  DateTime.now().toUtc(),
        );
      }).where((r) => r.id.isNotEmpty).toList(growable: false);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> respondToRequest(
    String requestId, {
    required bool accept,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) return;
    await HiqeoBackendServices.apiClient.postJson(
      '/v1/safety/contacts/$requestId/respond',
      body: <String, Object?>{'accept': accept},
    );
    await refreshIncomingRequests();
  }

  Future<EmergencyContact> sendHiqeoAccountRequest({
    required UserSearchResult target,
    required SafetyRepository localRepo,
  }) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      throw StateError(
        'Masuk akun dan sambungkan internet untuk mengundang akun Hiqeo.',
      );
    }
    if (target.userId == uid) {
      throw StateError('Tidak dapat menambahkan diri sendiri.');
    }

    final res = await HiqeoBackendServices.apiClient.postJson(
      '/v1/safety/contacts',
      body: <String, Object?>{
        'name': target.label,
        'contact_kind': 'hiqeo_account',
        'contact_user_id': target.userId,
        'contact_username': target.username,
      },
    );
    final inserted = res['contact'] as Map? ?? const <String, dynamic>{};
    final contact = EmergencyContact(
      id: inserted['id']?.toString() ?? '',
      userId: uid,
      name: target.label,
      phoneE164: '',
      linkedUserId: target.userId,
      linkedUsername: target.username,
      consentStatus: EmergencyContactConsentStatus.pending,
      createdAtUtc:
          DateTime.tryParse(inserted['created_at']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
    );
    await localRepo.saveContact(contact);
    return contact;
  }

  Future<void> syncOutgoingContacts(
    SafetyRepository localRepo,
    String ownerUserId,
  ) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null || uid != ownerUserId) return;
    try {
      final res = await HiqeoBackendServices.apiClient.getJson('/v1/safety/contacts');
      final allRows = res['contacts'] as List? ?? const <dynamic>[];
      final rows = allRows.whereType<Map>().where((r) =>
          r['user_id']?.toString() == uid &&
          r['contact_kind']?.toString() == 'hiqeo_account');

      for (final r in rows) {
        final id = r['id']?.toString() ?? '';
        final targetUid = r['contact_user_id']?.toString() ?? '';
        if (id.isEmpty || targetUid.isEmpty) continue;
        final statusStr = r['consent_status']?.toString() ?? 'pending';
        final status = switch (statusStr) {
          'granted' => EmergencyContactConsentStatus.granted,
          'revoked' => EmergencyContactConsentStatus.revoked,
          _ => EmergencyContactConsentStatus.pending,
        };
        await localRepo.saveContact(
          EmergencyContact(
            id: id,
            userId: ownerUserId,
            name: r['name']?.toString() ?? '@${r['contact_username'] ?? 'pendaki'}',
            phoneE164: '',
            linkedUserId: targetUid,
            linkedUsername: r['contact_username']?.toString() ?? 'pendaki',
            consentStatus: status,
            consentAtUtc: DateTime.tryParse(r['consent_at']?.toString() ?? '')
                ?.toUtc(),
            createdAtUtc: DateTime.tryParse(r['created_at']?.toString() ?? '')
                    ?.toUtc() ??
                DateTime.now().toUtc(),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> mirrorPhoneContactToRemote(EmergencyContact contact) async {
    if (!HiqeoBackendServices.isSignedIn || contact.isHiqeoAccount) return;
    try {
      await HiqeoBackendServices.apiClient.postJson(
        '/v1/safety/contacts',
        body: <String, Object?>{
          'name': contact.name,
          'phone_e164': contact.phoneE164,
          'channel': contact.channel.name,
          'contact_kind': 'phone',
        },
      );
    } catch (_) {}
  }

  Future<void> syncDeleteRemote(String contactId) async {
    if (!HiqeoBackendServices.isSignedIn) return;
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(contactId)) return;
    try {
      await HiqeoBackendServices.apiClient.deleteJson('/v1/safety/contacts/$contactId');
    } catch (_) {}
  }
}
