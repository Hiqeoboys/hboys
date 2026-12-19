import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/brand/app_brand.dart';

enum ShareCardVideoExportStatus {
  exported,
  nativeCompositorRequired,
  failed,
}

@immutable
class ShareCardVideoExportRequest {
  const ShareCardVideoExportRequest({
    required this.sourceVideoPath,
    required this.overlayPngBytes,
    required this.outputWidth,
    required this.outputHeight,
    required this.mediaScale,
    required this.mediaOffsetNormalized,
    required this.outputFileName,
  });

  final String sourceVideoPath;
  final Uint8List overlayPngBytes;
  final int outputWidth;
  final int outputHeight;
  final double mediaScale;
  final Offset mediaOffsetNormalized;
  final String outputFileName;
}

@immutable
class ShareCardVideoExportResult {
  const ShareCardVideoExportResult({
    required this.status,
    this.outputPath,
    this.message,
  });

  final ShareCardVideoExportStatus status;
  final String? outputPath;
  final String? message;

  bool get isExported =>
      status == ShareCardVideoExportStatus.exported &&
      outputPath != null &&
      outputPath!.isNotEmpty;
}

/// Adapter ekspor video ber-overlay transparan agar pipeline native Android
/// (MediaCodec + EGL/GLES20) dan iOS (AVVideoCompositionCoreAnimationTool)
/// dapat dihubungkan tanpa ketergantungan FFmpeg berat.
abstract interface class ShareCardVideoExporter {
  Future<ShareCardVideoExportResult> exportVideoWithOverlay(
    ShareCardVideoExportRequest request,
  );

  Future<bool> saveVideoToGallery(String filePath, String fileName);
  Future<bool> shareVideo(String filePath, {String? subject});
}

class DeviceShareCardVideoExporter implements ShareCardVideoExporter {
  const DeviceShareCardVideoExporter();

  static const MethodChannel _media = MethodChannel('id.nama.nama_app/media');

  /// Nama metode native yang diharapkan pada channel `id.nama.nama_app/media`.
  static const String compositeMethodName = 'compositeVideoWithOverlay';

  @override
  Future<ShareCardVideoExportResult> exportVideoWithOverlay(
    ShareCardVideoExportRequest request,
  ) async {
    if (request.sourceVideoPath.trim().isEmpty ||
        request.overlayPngBytes.isEmpty) {
      return const ShareCardVideoExportResult(
        status: ShareCardVideoExportStatus.failed,
        message: 'Video atau lapisan overlay belum siap diekspor.',
      );
    }

    File? overlayTemp;
    try {
      final tempDir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      overlayTemp = File('${tempDir.path}/hiqeo_overlay_$stamp.png');
      await overlayTemp.writeAsBytes(request.overlayPngBytes, flush: true);
      final outputPath = '${tempDir.path}/${request.outputFileName}';

      final encodedPath = await _media.invokeMethod<String>(
        compositeMethodName,
        <String, Object?>{
          'sourceVideoPath': request.sourceVideoPath,
          'overlayPngPath': overlayTemp.path,
          'outputPath': outputPath,
          'width': request.outputWidth,
          'height': request.outputHeight,
          'mediaScale': request.mediaScale,
          'mediaOffsetDx': request.mediaOffsetNormalized.dx,
          'mediaOffsetDy': request.mediaOffsetNormalized.dy,
        },
      );

      if (encodedPath != null && encodedPath.isNotEmpty) {
        return ShareCardVideoExportResult(
          status: ShareCardVideoExportStatus.exported,
          outputPath: encodedPath,
        );
      }

      return const ShareCardVideoExportResult(
        status: ShareCardVideoExportStatus.nativeCompositorRequired,
        message:
            'Kompositor video native belum aktif. Anda tetap bisa menyimpan bingkai PNG saat ini.',
      );
    } on MissingPluginException {
      return const ShareCardVideoExportResult(
        status: ShareCardVideoExportStatus.nativeCompositorRequired,
        message:
            'Kompositor video native belum aktif di perangkat ini. Gunakan simpan bingkai PNG.',
      );
    } on PlatformException catch (error) {
      if (error.code == 'UNIMPLEMENTED' || error.code == 'NOT_IMPLEMENTED') {
        return const ShareCardVideoExportResult(
          status: ShareCardVideoExportStatus.nativeCompositorRequired,
          message:
              'Kompositor video native belum aktif di perangkat ini. Gunakan simpan bingkai PNG.',
        );
      }
      return const ShareCardVideoExportResult(
        status: ShareCardVideoExportStatus.failed,
        message: 'Ekspor video gagal diproses. Coba lagi atau simpan sebagai PNG.',
      );
    } catch (_) {
      return const ShareCardVideoExportResult(
        status: ShareCardVideoExportStatus.failed,
        message: 'Ekspor video gagal diproses. Coba lagi atau simpan sebagai PNG.',
      );
    } finally {
      try {
        if (overlayTemp != null && await overlayTemp.exists()) {
          await overlayTemp.delete();
        }
      } catch (_) {}
    }
  }

  @override
  Future<bool> saveVideoToGallery(String filePath, String fileName) async {
    try {
      final uri = await _media.invokeMethod<String>(
        'saveMedia',
        <String, Object?>{
          'name': fileName,
          'mimeType': 'video/mp4',
          'filePath': filePath,
        },
      );
      return uri != null && uri.isNotEmpty;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> shareVideo(String filePath, {String? subject}) async {
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(filePath, mimeType: 'video/mp4')],
          subject: subject ?? AppBrand.shareSubject,
        ),
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (_) {
      return false;
    }
  }
}
