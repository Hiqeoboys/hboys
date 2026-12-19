import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/config/hiqeo_api_config.dart';
import 'hiqeo_api_client.dart';

/// Klien WebSocket ringan ke `/v1/ws` untuk pesan dan notifikasi realtime.
class HiqeoWsClient {
  HiqeoWsClient(this._apiClient);

  final HiqeoApiClient _apiClient;
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();
  final Set<String> _communitySubs = <String>{};

  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  int _retryAttempt = 0;
  bool _disposed = false;
  bool _connecting = false;

  Stream<Map<String, dynamic>> get events => _events.stream;

  Future<void> connect() async {
    if (kIsWeb || _disposed || _connecting || _socket != null) return;
    final token = _apiClient.accessToken;
    final wsBase = HiqeoApiConfig.wsBaseUrl;
    if (token == null || token.isEmpty || wsBase.isEmpty) return;

    _connecting = true;
    try {
      final sock = await WebSocket.connect(
        '$wsBase/v1/ws',
        headers: <String, dynamic>{'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));

      if (_disposed) {
        try {
          await sock.close();
        } catch (_) {}
        return;
      }

      _socket = sock;
      _retryAttempt = 0;

      for (final cid in _communitySubs) {
        _sendFrame(<String, Object?>{'type': 'subscribe_community', 'communityId': cid});
      }

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        _sendFrame(<String, Object?>{'type': 'ping'});
      });

      await _socketSub?.cancel();
      _socketSub = sock.listen(
        (raw) {
          if (_disposed || _events.isClosed || raw is! String) return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic> && !_events.isClosed) {
              _events.add(decoded);
            }
          } catch (_) {}
        },
        onError: (_) {
          if (!_disposed) _scheduleReconnect();
        },
        onDone: () {
          if (!_disposed) _scheduleReconnect();
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (!_disposed) _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void subscribeCommunity(String communityId) {
    _communitySubs.add(communityId);
    _sendFrame(<String, Object?>{
      'type': 'subscribe_community',
      'communityId': communityId,
    });
    if (_socket == null) {
      unawaited(connect());
    }
  }

  void unsubscribeCommunity(String communityId) {
    _communitySubs.remove(communityId);
    _sendFrame(<String, Object?>{
      'type': 'unsubscribe_community',
      'communityId': communityId,
    });
  }

  void _sendFrame(Map<String, Object?> frame) {
    final sock = _socket;
    if (sock == null || sock.readyState != WebSocket.open) return;
    try {
      sock.add(jsonEncode(frame));
    } catch (_) {}
  }

  void _scheduleReconnect() {
    _pingTimer?.cancel();
    _pingTimer = null;
    final sub = _socketSub;
    _socketSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
    if (_disposed || !_apiClient.hasSession) return;

    _reconnectTimer?.cancel();
    final delaySec = (_retryAttempt < 4 ? (1 << _retryAttempt) : 15);
    _retryAttempt++;
    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      unawaited(connect());
    });
  }

  Future<void> disconnect({bool clearSubscriptions = true}) async {
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer = null;
    if (clearSubscriptions) {
      _communitySubs.clear();
    }
    final sub = _socketSub;
    _socketSub = null;
    if (sub != null) {
      try {
        await sub.cancel();
      } catch (_) {}
    }
    final sock = _socket;
    _socket = null;
    if (sock != null) {
      try {
        await sock.close();
      } catch (_) {}
    }
  }

  void dispose() {
    _disposed = true;
    unawaited(disconnect());
    _events.close();
  }
}
