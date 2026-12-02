import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../../features/tracking/application/tracking_backend.dart';

/// Titik masuk keep-alive Foreground Service Android untuk mempertahankan proses
/// tracking tetap hidup saat layar mati. Harus top-level dan punya entry point.
@pragma('vm:entry-point')
void trackingTaskCallback() {
  FlutterForegroundTask.setTaskHandler(TrackingTaskHandler());
}

class TrackingTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  void onReceiveData(Object data) {}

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
