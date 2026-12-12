import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel _storageChannel = MethodChannel('id.nama.nama_app/storage');

/// Marks large local map/GPX cache directories with `isExcludedFromBackup` on iOS
/// so offline assets do not inflate iCloud backups (App Store guideline 2.23).
Future<bool> excludePathFromIosBackup(String path) async {
  if (kIsWeb || !Platform.isIOS) return false;
  final clean = path.trim();
  if (clean.isEmpty) return false;
  try {
    return await _storageChannel.invokeMethod<bool>(
          'excludeFromBackup',
          <String, Object?>{'path': clean},
        ) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  } catch (_) {
    return false;
  }
}
