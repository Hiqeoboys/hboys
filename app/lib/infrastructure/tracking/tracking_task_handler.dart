import 'dart:async';
import 'dart:convert';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../../features/tracking/application/tracking_backend.dart';
import '../../../features/tracking/application/tracking_session_checkpoint.dart';

/// Titik masuk keep-alive Foreground Service Android untuk mempertahankan proses
/// tracking tetap hidup saat layar mati sekaligus menyinkronkan status jeda.
/// Harus top-level dan punya entry point.
@pragma('vm:entry-point')
void trackingTaskCallback() {
  FlutterForegroundTask.setTaskHandler(TrackingTaskHandler());
}

class TrackingTaskHandler extends TaskHandler {
  bool _isPaused = false;
  Map<String, Object?>? _checkpoint;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    try {
      final raw = await FlutterForegroundTask.getData<String>(
        key: TrackingTaskProtocol.checkpointKey,
      );
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _checkpoint = Map<String, Object?>.from(decoded);
          _isPaused =
              _checkpoint?['status'] == TrackingSessionCheckpoint.statusPaused;
        }
      }
    } catch (_) {}
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  void onReceiveData(Object data) {
    if (data is! Map) return;
    final command = data[TrackingTaskProtocol.commandKey];
    final rawCheckpoint = data['checkpoint'];
    if (rawCheckpoint is Map) {
      _checkpoint = Map<String, Object?>.from(rawCheckpoint);
      _isPaused =
          _checkpoint?['status'] == TrackingSessionCheckpoint.statusPaused;
      unawaited(
        FlutterForegroundTask.saveData(
          key: TrackingTaskProtocol.checkpointKey,
          value: jsonEncode(_checkpoint),
        ),
      );
    }
    if (command == TrackingTaskProtocol.pauseCommand) {
      _isPaused = true;
    } else if (command == TrackingTaskProtocol.resumeCommand) {
      _isPaused = false;
    } else if (command == TrackingTaskProtocol.statusCommand) {
      FlutterForegroundTask.sendDataToMain(<String, Object?>{
        'type': TrackingTaskProtocol.taskStateType,
        'isPaused': _isPaused,
        'checkpoint': _checkpoint,
      });
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'stop') {
      FlutterForegroundTask.sendDataToMain(<String, Object?>{
        'type': TrackingTaskProtocol.stopCommand,
      });
    }
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
    FlutterForegroundTask.sendDataToMain(<String, Object?>{
      'type': TrackingTaskProtocol.notificationPressedType,
    });
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
