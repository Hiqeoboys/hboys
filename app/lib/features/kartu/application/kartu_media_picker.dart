import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

/// Media latar yang dipilih pengguna (foto atau video) beserta rasio alaminya.
@immutable
class ShareCardPickedMedia {
  const ShareCardPickedMedia.photo({
    required Uint8List this.photoBytes,
    this.naturalAspectRatio,
  })  : isVideo = false,
        videoPath = null;

  const ShareCardPickedMedia.video({
    required String this.videoPath,
    this.naturalAspectRatio,
  })  : isVideo = true,
        photoBytes = null;

  final bool isVideo;
  final Uint8List? photoBytes;
  final String? videoPath;
  final double? naturalAspectRatio;
}

/// Sumber media foto dan video untuk editor kartu bagikan.
abstract interface class KartuMediaPicker {
  Future<ShareCardPickedMedia?> pickPhoto();
  Future<ShareCardPickedMedia?> pickVideo();
}

class GalleryKartuMediaPicker implements KartuMediaPicker {
  const GalleryKartuMediaPicker();

  @override
  Future<ShareCardPickedMedia?> pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2160,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (file == null) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final ratio = await decodeImageAspectRatio(bytes);
      return ShareCardPickedMedia.photo(
        photoBytes: bytes,
        naturalAspectRatio: ratio,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ShareCardPickedMedia?> pickVideo() async {
    try {
      final file = await ImagePicker().pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(seconds: 30),
      );
      if (file == null || file.path.isEmpty) return null;
      return ShareCardPickedMedia.video(videoPath: file.path);
    } catch (_) {
      return null;
    }
  }

  static Future<double?> decodeImageAspectRatio(Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? img;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      img = frame.image;
      if (img.width <= 0 || img.height <= 0) return null;
      return img.width / img.height;
    } catch (_) {
      return null;
    } finally {
      img?.dispose();
      codec?.dispose();
    }
  }
}
