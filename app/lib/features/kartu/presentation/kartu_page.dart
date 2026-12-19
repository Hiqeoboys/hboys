import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../../../core/brand/app_brand.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../plus/application/plus_scope.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../trails/domain/track_route.dart';
import '../application/kartu_exporter.dart';
import '../application/kartu_media_picker.dart';
import '../application/kartu_photo_picker.dart';
import '../application/kartu_video_exporter.dart';
import '../domain/kartu_data.dart';
import 'kartu_card.dart';
import 'widgets/share_card_color_sheet.dart';

enum _KartuStage { gallery, editor }

enum _GestureTarget { media, overlay }

/// Studio Kartu Bagikan Hiqeo full-customizable:
/// 1. Galeri 10 preset baru (ref_01..ref_10) + Alpine Polaroid (0 derajat).
/// 2. Editor kanvas fleksibel: rasio Asli/9:16/4:5/3:4/1:1/4:3/16:9,
///    drag & pinch-zoom foto/video latar maupun overlay (dengan snap tengah),
///    edit teks judul/catatan, pemilih warna teks & aksen, latar video,
///    serta aturan logo otomatis per tier akun.
class KartuPage extends StatefulWidget {
  const KartuPage({
    super.key,
    this.repository,
    this.exporter = const DeviceKartuExporter(),
    this.photoPicker = const GalleryKartuPhotoPicker(),
    this.mediaPicker,
    this.videoExporter = const DeviceShareCardVideoExporter(),
    this.sessionId,
    this.accountTierOverride,
    this.initialPresetStorageId,
  });

  final TrackingRepository? repository;
  final KartuExporter exporter;
  final KartuPhotoPicker photoPicker;
  final KartuMediaPicker? mediaPicker;
  final ShareCardVideoExporter videoExporter;
  final String? sessionId;
  final ShareCardAccountTier? accountTierOverride;
  final String? initialPresetStorageId;

  @override
  State<KartuPage> createState() => _KartuPageState();
}

class _KartuPageState extends State<KartuPage> {
  static const String _prefLastPresetKey = 'hiqeo_kartu_last_preset_v2';
  static const double _minOverlayScale = 0.60;
  static const double _maxOverlayScale = 1.85;
  static const double _minMediaScale = 1.0;
  static const double _maxMediaScale = 4.5;
  static const double _snapThresholdPx = 8.0;

  final GlobalKey _boundaryKey = GlobalKey();

  AppDatabase? _database;
  bool _loading = true;
  KartuData? _data;
  String? _loadError;

  _KartuStage _stage = _KartuStage.gallery;
  KartuPreset _selectedPreset = KartuPresetCodec.defaultPreset;
  ShareCardCustomization _customization = const ShareCardCustomization();
  _GestureTarget _gestureTarget = _GestureTarget.overlay;

  Uint8List? _photoBytes;
  String? _videoPath;
  VideoPlayerController? _videoController;
  double? _mediaNaturalAspectRatio;

  // State gestur pan & pinch-zoom (konsisten dengan StoryCardEditorPage).
  Offset _gestureStartOffset = Offset.zero;
  double _gestureStartScale = 1.0;
  Offset _gestureStartFocal = Offset.zero;
  bool _isDragging = false;
  bool _snappedX = false;
  bool _snappedY = false;

  bool _captureTransparentOverlay = false;
  bool _busy = false;

  KartuMediaPicker get _effectiveMediaPicker =>
      widget.mediaPicker ?? _LegacyPhotoPickerBridge(widget.photoPicker);

  bool get _hasActiveVideo =>
      _selectedPreset.supportsVideo &&
      _videoPath != null &&
      _videoPath!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.initialPresetStorageId != null) {
      _selectedPreset =
          KartuPresetCodec.fromStorageId(widget.initialPresetStorageId);
    }
    unawaited(_restoreSavedPreset());
    unawaited(_load());
  }

  @override
  void dispose() {
    _disposeVideoController();
    final database = _database;
    if (database != null) unawaited(database.close());
    super.dispose();
  }

  void _disposeVideoController() {
    final controller = _videoController;
    _videoController = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
  }

  Future<void> _restoreSavedPreset() async {
    if (widget.initialPresetStorageId != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString(_prefLastPresetKey);
      if (!mounted || savedId == null) return;
      final resolved = KartuPresetCodec.fromStorageId(savedId);
      setState(() => _selectedPreset = resolved);
    } catch (_) {
      // Abaikan bila SharedPreferences tidak tersedia di lingkungan tes.
    }
  }

  Future<void> _persistSelectedPreset(KartuPreset preset) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefLastPresetKey,
        KartuPresetCodec.toStorageId(preset),
      );
    } catch (_) {}
  }

  Future<TrackingRepository?> _repository() async {
    final injected = widget.repository;
    if (injected != null) return injected;
    try {
      final file = await defaultAppDatabaseFile();
      final database = openAppDatabase(file);
      if (!mounted) {
        await database.close();
        return null;
      }
      _database = database;
      return DriftTrackingRepository(database);
    } catch (_) {
      return null;
    }
  }

  Future<TrackingSession?> _pickSession(TrackingRepository repository) async {
    final requested = widget.sessionId;
    if (requested != null) {
      final session = await repository.findSession(requested);
      if (session == null ||
          session.status != TrackingSessionStatus.completed) {
        return null;
      }
      return session;
    }
    final sessions = await repository.watchSessions().first;
    final completed = sessions
        .where((session) => session.status == TrackingSessionStatus.completed)
        .toList()
      ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
    return completed.isEmpty ? null : completed.first;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final repository = await _repository();
    if (!mounted) return;
    if (repository == null) {
      setState(() {
        _loading = false;
        _loadError = 'Data aktivitas lokal belum dapat dibuka.';
      });
      return;
    }
    try {
      final session = await _pickSession(repository);
      if (session == null) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _data = null;
          _loadError = widget.sessionId == null
              ? null
              : 'Sesi yang diminta tidak ada di perangkat ini.';
        });
        return;
      }
      final points = await repository.points(session.id);
      List<TrackRoutePoint>? fallbackPoints;
      final hasEnoughEle = points.where((p) => p.altitudeM != null).length >= 2;
      if (!session.isJogging && (!hasEnoughEle || points.length < 2)) {
        fallbackPoints = await KartuData.resolveFallbackRoutePoints(session);
      }
      final data = KartuData.fromSession(
        session,
        points,
        fallbackRoutePoints: fallbackPoints,
        ensureFallback: true,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _data = data;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Data aktivitas gagal dibaca dari perangkat ini.';
      });
    }
  }

  void _selectPreset(KartuPreset preset, {bool openEditor = true}) {
    unawaited(HapticFeedback.selectionClick());
    final droppingVideo = !preset.supportsVideo && _videoPath != null;
    if (droppingVideo) {
      _disposeVideoController();
      _videoPath = null;
    }
    setState(() {
      _selectedPreset = preset;
      // Reset warna kustom ke bawaan preset baru agar kontras tetap terjaga,
      // sambil mempertahankan rasio dan media latar yang sudah dipilih.
      _customization = _customization.copyWith(
        clearTextColor: true,
        clearAccentColor: true,
        clearCustomTitle: true,
        clearCustomSubtitle: true,
        overlayOffset: Offset.zero,
        overlayScale: 1.0,
      );
      if (openEditor) {
        _stage = _KartuStage.editor;
      }
    });
    unawaited(_persistSelectedPreset(preset));
    if (droppingVideo) {
      _showMessage('Preset ini khusus foto/statis. Latar video dinonaktifkan.');
    }
  }

  Future<void> _pickPhoto() async {
    if (_busy) return;
    final picked = await _effectiveMediaPicker.pickPhoto();
    if (!mounted || picked == null || picked.photoBytes == null) return;
    _disposeVideoController();
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _videoPath = null;
      _photoBytes = picked.photoBytes;
      _mediaNaturalAspectRatio = picked.naturalAspectRatio;
      _customization = _customization.copyWith(
        mediaOffset: Offset.zero,
        mediaScale: 1.0,
      );
      _gestureTarget = _GestureTarget.media;
    });
  }

  Future<void> _pickVideo() async {
    if (_busy || !_selectedPreset.supportsVideo) return;
    final picked = await _effectiveMediaPicker.pickVideo();
    if (!mounted || picked == null || picked.videoPath == null) return;

    final path = picked.videoPath!;
    final controller = VideoPlayerController.file(File(path));
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(0.0);
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _disposeVideoController();
      final ratio = controller.value.aspectRatio > 0
          ? controller.value.aspectRatio
          : picked.naturalAspectRatio;
      unawaited(HapticFeedback.selectionClick());
      setState(() {
        _photoBytes = null;
        _videoPath = path;
        _videoController = controller;
        _mediaNaturalAspectRatio = ratio;
        _customization = _customization.copyWith(
          mediaOffset: Offset.zero,
          mediaScale: 1.0,
        );
        _gestureTarget = _GestureTarget.media;
      });
    } catch (_) {
      await controller.dispose();
      if (mounted) {
        _showMessage('Video gagal dimuat. Pilih berkas MP4/MOV lain.');
      }
    }
  }

  void _clearMedia() {
    _disposeVideoController();
    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _photoBytes = null;
      _videoPath = null;
      _mediaNaturalAspectRatio = null;
      _customization = _customization.copyWith(
        mediaOffset: Offset.zero,
        mediaScale: 1.0,
      );
      _gestureTarget = _GestureTarget.overlay;
    });
  }

  Future<void> _openMediaSheet() async {
    final supportsVideo = _selectedPreset.supportsVideo;
    final hasMedia = _photoBytes != null || _videoPath != null;

    if (!supportsVideo && !hasMedia) {
      await _pickPhoto();
      return;
    }

    final prism = HiqeoPrismTheme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: prism.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        final safeBottom = MediaQuery.paddingOf(sheetCtx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 16 + safeBottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Pilih Latar Media',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: prism.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              _SheetActionTile(
                key: const ValueKey<String>('kartu-pick-photo-option'),
                icon: LucideIcons.image,
                title: 'Pilih Foto dari Galeri',
                subtitle: 'Mendukung semua rasio asli, drag, dan zoom',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_pickPhoto());
                },
              ),
              if (supportsVideo)
                _SheetActionTile(
                  key: const ValueKey<String>('kartu-pick-video-option'),
                  icon: LucideIcons.video,
                  title: 'Pilih Video Latar (Looping)',
                  subtitle: 'Pratinjau gerak bisu berulang di belakang overlay',
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_pickVideo());
                  },
                ),
              if (hasMedia)
                _SheetActionTile(
                  key: const ValueKey<String>('kartu-clear-media-option'),
                  icon: LucideIcons.trash2,
                  title: 'Hapus Latar Media',
                  subtitle: 'Kembali ke kanvas editorial bawaan preset',
                  destructive: true,
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _clearMedia();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openTextEditorSheet() async {
    final spec = _selectedPreset.spec;
    final result = await showModalBottomSheet<({bool reset, String title, String subtitle})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: HiqeoPrismTheme.of(context).cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _TextEditorBottomSheet(
        spec: spec,
        initialTitle: _customization.resolvedTitle(_selectedPreset),
        initialSubtitle: _customization.resolvedSubtitle(_selectedPreset),
      ),
    );
    if (!mounted || result == null) return;
    if (result.reset) {
      setState(() {
        _customization = _customization.copyWith(
          clearCustomTitle: true,
          clearCustomSubtitle: true,
        );
      });
      return;
    }
    setState(() {
      _customization = _customization.copyWith(
        customTitle: result.title,
        clearCustomTitle: result.title.isEmpty,
        customSubtitle: spec.supportsCustomSubtitle ? result.subtitle : null,
        clearCustomSubtitle:
            !spec.supportsCustomSubtitle || result.subtitle.isEmpty,
      );
    });
  }

  Future<void> _openColorSheet() async {
    final spec = _selectedPreset.spec;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (_) => ShareCardColorSheet(
        initialTextColor: _customization.resolvedTextColor(_selectedPreset),
        initialAccentColor: _customization.resolvedAccentColor(_selectedPreset),
        defaultTextColor: spec.defaultTextColor,
        defaultAccentColor: spec.defaultAccentColor,
        onTextColorChanged: (color) {
          if (!mounted) return;
          setState(() {
            _customization = _customization.copyWith(textColor: color);
          });
        },
        onAccentColorChanged: (color) {
          if (!mounted) return;
          setState(() {
            _customization = _customization.copyWith(accentColor: color);
          });
        },
        onResetColors: () {
          if (!mounted) return;
          setState(() {
            _customization = _customization.resetColors();
          });
        },
      ),
    );
  }

  Future<void> _openPresetSwitcherSheet() async {
    final prism = HiqeoPrismTheme.of(context);
    final data = _data;
    if (data == null) return;
    final tier = _resolveAccountTier(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: prism.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        final safeBottom = MediaQuery.paddingOf(sheetCtx).bottom;
        return SizedBox(
          height: MediaQuery.sizeOf(sheetCtx).height * 0.62,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 12 + safeBottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Ganti Preset Kartu',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: prism.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.68,
                    ),
                    itemCount: KartuPreset.values.length,
                    itemBuilder: (_, index) {
                      final preset = KartuPreset.values[index];
                      final selected = preset == _selectedPreset;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          _selectPreset(preset, openEditor: false);
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              child: Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: selected
                                        ? prism.accentTeal
                                        : prism.cardBorderSubtle,
                                    width: selected ? 2.2 : 1.0,
                                  ),
                                ),
                                child: KartuCard(
                                  data: data,
                                  preset: preset,
                                  accountTier: tier,
                                  photoBytes: _photoBytes,
                                  previewThumbnail: true,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              preset.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: selected
                                    ? prism.accentTeal
                                    : prism.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _resetTransforms() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _customization = _customization.resetTransforms();
      _snappedX = false;
      _snappedY = false;
    });
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _gestureStartFocal = details.localFocalPoint;
    if (_gestureTarget == _GestureTarget.media) {
      _gestureStartOffset = _customization.mediaOffset;
      _gestureStartScale = _customization.mediaScale;
    } else {
      _gestureStartOffset = _customization.overlayOffset;
      _gestureStartScale = _customization.overlayScale;
    }
    setState(() => _isDragging = true);
  }

  void _handleScaleUpdate(ScaleUpdateDetails details, Size canvasSize) {
    if (canvasSize.width <= 0 || canvasSize.height <= 0) return;
    final delta = details.localFocalPoint - _gestureStartFocal;
    final normDx = delta.dx / canvasSize.width;
    final normDy = delta.dy / canvasSize.height;

    if (_gestureTarget == _GestureTarget.media) {
      final nextScale = (_gestureStartScale * details.scale)
          .clamp(_minMediaScale, _maxMediaScale);
      final maxNorm = ((nextScale - 1.0) * 0.55 + 0.35).clamp(0.35, 1.8);
      final nextOffset = Offset(
        (_gestureStartOffset.dx + normDx).clamp(-maxNorm, maxNorm),
        (_gestureStartOffset.dy + normDy).clamp(-maxNorm, maxNorm),
      );
      setState(() {
        _customization = _customization.copyWith(
          mediaScale: nextScale,
          mediaOffset: nextOffset,
        );
        _snappedX = false;
        _snappedY = false;
      });
      return;
    }

    // Mode Overlay: geser + pinch-zoom dengan snap magnetik di sumbu tengah.
    final nextScale = (_gestureStartScale * details.scale)
        .clamp(_minOverlayScale, _maxOverlayScale);
    var nextDx = (_gestureStartOffset.dx + normDx).clamp(-0.38, 0.38);
    var nextDy = (_gestureStartOffset.dy + normDy).clamp(-0.38, 0.38);

    final snapThresholdX = _snapThresholdPx / canvasSize.width;
    final snapThresholdY = _snapThresholdPx / canvasSize.height;
    var snapX = false;
    var snapY = false;
    if (nextDx.abs() <= snapThresholdX) {
      nextDx = 0.0;
      snapX = true;
    }
    if (nextDy.abs() <= snapThresholdY) {
      nextDy = 0.0;
      snapY = true;
    }
    if ((snapX && !_snappedX) || (snapY && !_snappedY)) {
      unawaited(HapticFeedback.selectionClick());
    }

    setState(() {
      _customization = _customization.copyWith(
        overlayScale: nextScale,
        overlayOffset: Offset(nextDx, nextDy),
      );
      _snappedX = snapX;
      _snappedY = snapY;
    });
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    if (!_isDragging) return;
    setState(() {
      _isDragging = false;
      _snappedX = false;
      _snappedY = false;
    });
  }

  void _handleBack() {
    unawaited(HapticFeedback.lightImpact());
    if (_stage == _KartuStage.editor) {
      setState(() => _stage = _KartuStage.gallery);
      return;
    }
    Navigator.of(context).maybePop();
  }

  String _fileStamp(KartuData data) {
    final local = data.startedAtUtc.toLocal();
    return '${local.year.toString().padLeft(4, '0')}'
        '${local.month.toString().padLeft(2, '0')}'
        '${local.day.toString().padLeft(2, '0')}-'
        '${local.hour.toString().padLeft(2, '0')}'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  Future<Uint8List?> _captureCanvasPng({bool transparentBackdrop = false}) async {
    if (transparentBackdrop && mounted) {
      setState(() => _captureTransparentOverlay = true);
      await SchedulerBinding.instance.endOfFrame;
    }
    try {
      final bytes = await widget.exporter.capturePng(_boundaryKey);
      return bytes == null || bytes.isEmpty ? null : bytes;
    } finally {
      if (transparentBackdrop && mounted) {
        setState(() => _captureTransparentOverlay = false);
      }
    }
  }

  Future<void> _export({required bool share}) async {
    final data = _data;
    if (data == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (_hasActiveVideo) {
        final overlayBytes =
            await _captureCanvasPng(transparentBackdrop: true);
        if (!mounted) return;
        if (overlayBytes != null) {
          final ratio = _customization.aspectRatio
              .resolve(mediaNaturalAspectRatio: _mediaNaturalAspectRatio);
          const outWidth = 1080;
          final outHeight = (outWidth / ratio).round().clamp(540, 1920);
          final evenHeight = outHeight.isEven ? outHeight : outHeight + 1;
          final videoResult = await widget.videoExporter.exportVideoWithOverlay(
            ShareCardVideoExportRequest(
              sourceVideoPath: _videoPath!,
              overlayPngBytes: overlayBytes,
              outputWidth: outWidth,
              outputHeight: evenHeight,
              mediaScale: _customization.mediaScale,
              mediaOffsetNormalized: _customization.mediaOffset,
              outputFileName: 'hiqeo-kartu-${_fileStamp(data)}.mp4',
            ),
          );
          if (!mounted) return;
          if (videoResult.isExported) {
            final fileName = 'hiqeo-kartu-${_fileStamp(data)}.mp4';
            final ok = share
                ? await widget.videoExporter.shareVideo(videoResult.outputPath!)
                : await widget.videoExporter
                    .saveVideoToGallery(videoResult.outputPath!, fileName);
            if (!mounted) return;
            if (!share || !ok) {
              _showMessage(
                ok
                    ? 'Video MP4 tersimpan di galeri.'
                    : 'Ekspor video belum tersedia di perangkat ini.',
              );
            }
            return;
          }
          // Fallback jujur ke bingkai PNG saat kompositor video native belum aktif.
          if (videoResult.status ==
              ShareCardVideoExportStatus.nativeCompositorRequired) {
            await _exportPngFallback(
              data,
              share: share,
              prefixNotice:
                  'Kompositor video native belum aktif, bingkai PNG diproses. ',
            );
            return;
          }
          _showMessage(
            videoResult.message ?? 'Video gagal diproses. Coba lagi.',
          );
          return;
        }
      }

      await _exportPngFallback(data, share: share);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPngFallback(
    KartuData data, {
    required bool share,
    String prefixNotice = '',
  }) async {
    final bytes = await _captureCanvasPng(transparentBackdrop: false);
    if (!mounted) return;
    final fileName = 'hiqeo-kartu-${_fileStamp(data)}.png';
    if (bytes == null) {
      _showMessage('PNG gagal dibuat. Coba lagi.');
      return;
    }
    final ok = share
        ? await widget.exporter.sharePng(bytes, fileName)
        : await widget.exporter.savePng(bytes, fileName);
    if (!mounted) return;
    if (share) {
      if (!ok) {
        _showMessage('Berbagi tidak tersedia di perangkat ini.');
      } else if (prefixNotice.isNotEmpty) {
        _showMessage(prefixNotice.trim());
      }
    } else {
      _showMessage(
        ok
            ? '${prefixNotice}PNG tersimpan di ${AppBrand.kartuGalleryFolder}.'
            : 'PNG gagal disimpan. Coba Bagikan.',
      );
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 72),
          content: Text(message),
        ),
      );
  }

  ShareCardAccountTier _resolveAccountTier(BuildContext context) {
    final override = widget.accountTierOverride;
    if (override != null) return override;
    return resolveShareCardAccountTier(PlusScope.maybeOf(context)?.access);
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final tier = _resolveAccountTier(context);

    final headerTitle = _stage == _KartuStage.gallery
        ? 'Pilih Desain Kartu'
        : _selectedPreset.title;

    return PopScope(
      canPop: _stage == _KartuStage.gallery,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: prism.canvasColor,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const Positioned.fill(child: HiqeoMicroDotGrid()),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Row(
                      children: <Widget>[
                        HiqeoBackButton(
                          key: const ValueKey<String>('kartu-back-button'),
                          onTap: _handleBack,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            headerTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: prism.textPrimary,
                            ),
                          ),
                        ),
                        if (_stage == _KartuStage.editor &&
                            _customization.hasTransformEdits)
                          TextButton.icon(
                            key: const ValueKey<String>('kartu-reset-pos-btn'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(44, 44),
                            ),
                            onPressed: _resetTransforms,
                            icon: Icon(
                              LucideIcons.rotateCcw,
                              size: 15,
                              color: prism.textPrimary,
                            ),
                            label: Text(
                              'Reset',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: prism.textPrimary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : (_data == null || _loadError != null)
                            ? _buildEmptyState(prism, theme)
                            : _stage == _KartuStage.gallery
                                ? _buildPresetGallery(prism, tier)
                                : _buildStudioEditor(prism, tier),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(HiqeoPrismTheme prism, ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: HiqeoTelemetrySurface(
          borderRadius: 20,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                _loadError == null
                    ? LucideIcons.mountain
                    : LucideIcons.triangleAlert,
                size: 40,
                color: prism.textPrimary,
              ),
              const SizedBox(height: 14),
              Text(
                _loadError != null
                    ? 'Kartu belum bisa dibuat'
                    : 'Belum ada aktivitas selesai',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: prism.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _loadError ??
                    'Selesaikan satu sesi aktivitas di halaman Track, lalu kembali ke sini untuk membuat kartu.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: prism.textSecondary,
                  height: 1.4,
                ),
              ),
              if (_loadError != null) ...<Widget>[
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(120, 44),
                    backgroundColor: prism.ctaBackground,
                    foregroundColor: prism.ctaForeground,
                  ),
                  onPressed: () => unawaited(_load()),
                  child: const Text('Coba lagi'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPresetGallery(
    HiqeoPrismTheme prism,
    ShareCardAccountTier tier,
  ) {
    final data = _data!;
    return GridView.builder(
      key: const ValueKey<String>('kartu-preset-grid'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 14,
        mainAxisSpacing: 18,
        childAspectRatio: 0.68,
      ),
      itemCount: KartuPreset.values.length,
      itemBuilder: (context, index) {
        final preset = KartuPreset.values[index];
        return Semantics(
          button: true,
          label: 'Pilih preset ${preset.title}',
          child: GestureDetector(
            key: ValueKey<String>('kartu-preset-${preset.name}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _selectPreset(preset, openEditor: true),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // Sudut tajam 0 derajat (tanpa ClipRRect) konsisten dengan ekspor.
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: prism.cardBorderSubtle,
                        width: 1.0,
                      ),
                    ),
                    child: SizedBox.expand(
                      child: KartuCard(
                        data: data,
                        preset: preset,
                        accountTier: tier,
                        previewThumbnail: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        preset.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: prism.textPrimary,
                        ),
                      ),
                    ),
                    if (preset.supportsVideo) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: prism.cardBorderSubtle,
                            width: 1,
                          ),
                        ),
                        child: Text(
                          'VIDEO',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: prism.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  preset.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: prism.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStudioEditor(
    HiqeoPrismTheme prism,
    ShareCardAccountTier tier,
  ) {
    final data = _data!;
    final resolvedRatio = _customization.aspectRatio.resolve(
      mediaNaturalAspectRatio: _mediaNaturalAspectRatio,
    );
    final hasMedia = _photoBytes != null || _videoPath != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Pratinjau Kanvas Interaktif bersudut tajam 0 derajat
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Center(
              child: AspectRatio(
                aspectRatio: resolvedRatio,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final canvasSize = constraints.biggest;
                    return Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        // Bingkai ekspor sudut tajam 0 derajat (ClipRect, NO ClipRRect).
                        ClipRect(
                          child: RepaintBoundary(
                            key: _boundaryKey,
                            child: KartuCard(
                              data: data,
                              preset: _selectedPreset,
                              customization: _customization,
                              accountTier: tier,
                              photoBytes: _photoBytes,
                              videoController: _videoController,
                              mediaNaturalAspectRatio: _mediaNaturalAspectRatio,
                              transparentBackdrop: _captureTransparentOverlay,
                              onTapEditableText: () =>
                                  unawaited(_openTextEditorSheet()),
                            ),
                          ),
                        ),
                        // Garis bantu tengah DI LUAR RepaintBoundary
                        if (_isDragging &&
                            _gestureTarget == _GestureTarget.overlay)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _CenterSnapGuidesPainter(
                                  showVertical: _snappedX,
                                  showHorizontal: _snappedY,
                                ),
                              ),
                            ),
                          ),
                        // Lapisan gestur drag & pinch-zoom (ketuk 2x reset)
                        Positioned.fill(
                          child: Semantics(
                            label: _gestureTarget == _GestureTarget.media
                                ? 'Geser atau cubit untuk mengatur posisi dan zoom foto atau video latar. Ketuk dua kali untuk reset.'
                                : 'Geser atau cubit untuk mengatur posisi dan skala overlay. Ketuk dua kali untuk reset.',
                            child: GestureDetector(
                              key: const ValueKey<String>(
                                'kartu-canvas-gesture-layer',
                              ),
                              behavior: HitTestBehavior.translucent,
                              onDoubleTap: _resetTransforms,
                              onScaleStart: _handleScaleStart,
                              onScaleUpdate: (d) =>
                                  _handleScaleUpdate(d, canvasSize),
                              onScaleEnd: _handleScaleEnd,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        // Toggle target gestur: Geser Latar vs Geser Overlay
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _GestureTargetChip(
                  key: const ValueKey<String>('kartu-gesture-media'),
                  icon: LucideIcons.move,
                  label: hasMedia ? 'Geser Latar' : 'Latar (Pilih Media)',
                  selected: _gestureTarget == _GestureTarget.media,
                  enabled: hasMedia,
                  onTap: () {
                    if (!hasMedia) {
                      unawaited(_openMediaSheet());
                      return;
                    }
                    setState(() => _gestureTarget = _GestureTarget.media);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _GestureTargetChip(
                  key: const ValueKey<String>('kartu-gesture-overlay'),
                  icon: LucideIcons.layers,
                  label: 'Geser Overlay',
                  selected: _gestureTarget == _GestureTarget.overlay,
                  enabled: true,
                  onTap: () =>
                      setState(() => _gestureTarget = _GestureTarget.overlay),
                ),
              ),
            ],
          ),
        ),
        // Pemilih Rasio Dinamis: Asli, 9:16, 4:5, 3:4, 1:1, 4:3, 16:9
        SizedBox(
          height: 44,
          child: ListView.separated(
            key: const ValueKey<String>('kartu-ratio-strip'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: ShareCardAspectRatio.values.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final ratio = ShareCardAspectRatio.values[index];
              final selected = _customization.aspectRatio == ratio;
              return Semantics(
                button: true,
                selected: selected,
                label: 'Rasio ${ratio.label}',
                child: InkWell(
                  key: ValueKey<String>('kartu-ratio-${ratio.name}'),
                  onTap: () {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() {
                      _customization =
                          _customization.copyWith(aspectRatio: ratio);
                    });
                  },
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 50, minHeight: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? prism.ctaBackground : prism.cardSurface,
                      border: Border.all(
                        color: selected
                            ? prism.ctaBackground
                            : prism.cardBorderSubtle,
                        width: 1.0,
                      ),
                    ),
                    child: Text(
                      ratio.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? prism.ctaForeground : prism.textPrimary,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        // Baris Alat Kustomisasi: Preset | Media | Teks | Warna
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _EditorToolButton(
                  key: const ValueKey<String>('kartu-tool-preset'),
                  icon: LucideIcons.layoutGrid,
                  label: 'Preset',
                  onTap: () => unawaited(_openPresetSwitcherSheet()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _EditorToolButton(
                  key: const ValueKey<String>('kartu-tool-media'),
                  icon: _selectedPreset.supportsVideo
                      ? LucideIcons.clapperboard
                      : LucideIcons.imagePlus,
                  label: _selectedPreset.supportsVideo ? 'Media' : 'Foto',
                  onTap: () => unawaited(_openMediaSheet()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _EditorToolButton(
                  key: const ValueKey<String>('kartu-tool-text'),
                  icon: LucideIcons.type,
                  label: 'Teks',
                  onTap: () => unawaited(_openTextEditorSheet()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _EditorToolButton(
                  key: const ValueKey<String>('kartu-tool-color'),
                  icon: LucideIcons.palette,
                  label: 'Warna',
                  onTap: () => unawaited(_openColorSheet()),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Aksi Utama Simpan & Bagikan di Thumb Zone
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('kartu-save'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: prism.textPrimary,
                      side: BorderSide(
                        color: prism.cardBorderSubtle,
                        width: 1.2,
                      ),
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => unawaited(_export(share: false)),
                    icon: const Icon(LucideIcons.download, size: 17),
                    label: Text(
                      _hasActiveVideo ? 'Simpan Video' : 'Simpan',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    key: const ValueKey<String>('kartu-share'),
                    style: FilledButton.styleFrom(
                      backgroundColor: prism.ctaBackground,
                      foregroundColor: prism.ctaForeground,
                      elevation: 0,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => unawaited(_export(share: true)),
                    icon: const Icon(LucideIcons.share2, size: 17),
                    label: const Text(
                      'Bagikan',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TextEditorBottomSheet extends StatefulWidget {
  const _TextEditorBottomSheet({
    required this.spec,
    required this.initialTitle,
    required this.initialSubtitle,
  });

  final ShareCardPresetSpec spec;
  final String initialTitle;
  final String initialSubtitle;

  @override
  State<_TextEditorBottomSheet> createState() => _TextEditorBottomSheetState();
}

class _TextEditorBottomSheetState extends State<_TextEditorBottomSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialTitle);
    _subtitleCtrl = TextEditingController(text: widget.initialSubtitle);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        16 + (bottomInset > 0 ? bottomInset : safeBottom),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Edit Teks Kartu',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: prism.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey<String>('kartu-text-reset'),
                  onPressed: () => Navigator.of(context).pop(
                    (reset: true, title: '', subtitle: ''),
                  ),
                  child: Text(
                    'Reset',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: prism.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (widget.spec.supportsCustomTitle) ...<Widget>[
              Text(
                'Judul Utama',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: prism.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey<String>('kartu-title-input'),
                controller: _titleCtrl,
                maxLength: 48,
                textInputAction: widget.spec.supportsCustomSubtitle
                    ? TextInputAction.next
                    : TextInputAction.done,
                decoration: InputDecoration(
                  hintText: widget.spec.titleHint,
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (widget.spec.supportsCustomSubtitle) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                'Catatan / Subjudul',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: prism.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey<String>('kartu-subtitle-input'),
                controller: _subtitleCtrl,
                maxLines: 3,
                minLines: 1,
                maxLength: 110,
                decoration: InputDecoration(
                  hintText: widget.spec.subtitleHint,
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const ValueKey<String>('kartu-text-apply'),
                style: FilledButton.styleFrom(
                  backgroundColor: prism.ctaBackground,
                  foregroundColor: prism.ctaForeground,
                ),
                onPressed: () => Navigator.of(context).pop(
                  (
                    reset: false,
                    title: _titleCtrl.text.trim(),
                    subtitle: _subtitleCtrl.text.trim(),
                  ),
                ),
                child: const Text(
                  'Terapkan Teks',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GestureTargetChip extends StatelessWidget {
  const _GestureTargetChip({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected
                ? prism.ctaBackground.withValues(alpha: 0.14)
                : prism.cardSurface,
            border: Border.all(
              color: selected ? prism.accentTeal : prism.cardBorderSubtle,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 14,
                color: selected
                    ? prism.accentTeal
                    : (enabled
                        ? prism.textPrimary
                        : prism.textSecondary),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected
                        ? prism.textPrimary
                        : prism.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorToolButton extends StatelessWidget {
  const _EditorToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: prism.cardSurface,
            border: Border.all(color: prism.cardBorderSubtle, width: 1.0),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 17, color: prism.textPrimary),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: prism.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final fg = destructive ? const Color(0xFFEF4444) : prism.textPrimary;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: 10,
      leading: Icon(icon, color: fg, size: 20),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12,
          color: prism.textSecondary,
        ),
      ),
      onTap: onTap,
    );
  }
}

class _CenterSnapGuidesPainter extends CustomPainter {
  const _CenterSnapGuidesPainter({
    required this.showVertical,
    required this.showHorizontal,
  });

  final bool showVertical;
  final bool showHorizontal;

  @override
  void paint(Canvas canvas, Size size) {
    if (!showVertical && !showHorizontal) return;
    final paint = Paint()
      ..color = const Color(0xCC2DD4BF)
      ..strokeWidth = 1.0;
    if (showVertical) {
      final cx = size.width / 2;
      canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), paint);
    }
    if (showHorizontal) {
      final cy = size.height / 2;
      canvas.drawLine(Offset(0, cy), Offset(size.width, cy), paint);
    }
  }

  @override
  bool shouldRepaint(_CenterSnapGuidesPainter oldDelegate) =>
      oldDelegate.showVertical != showVertical ||
      oldDelegate.showHorizontal != showHorizontal;
}

class _LegacyPhotoPickerBridge implements KartuMediaPicker {
  const _LegacyPhotoPickerBridge(this._photoPicker);

  final KartuPhotoPicker _photoPicker;

  @override
  Future<ShareCardPickedMedia?> pickPhoto() async {
    final bytes = await _photoPicker.pick();
    if (bytes == null || bytes.isEmpty) return null;
    final ratio = await GalleryKartuMediaPicker.decodeImageAspectRatio(bytes);
    return ShareCardPickedMedia.photo(
      photoBytes: bytes,
      naturalAspectRatio: ratio,
    );
  }

  @override
  Future<ShareCardPickedMedia?> pickVideo() =>
      const GalleryKartuMediaPicker().pickVideo();
}
