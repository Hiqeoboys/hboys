import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/brand/app_brand.dart';
import '../../../core/config/hiqeo_api_config.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../trails/domain/track_route.dart';
import '../application/kartu_exporter.dart';
import '../application/kartu_map_snapshot_service.dart';
import '../application/kartu_photo_picker.dart';
import '../domain/crop_viewport_math.dart';
import '../domain/kartu_data.dart';
import 'kartu_card.dart';

enum _KartuStage { selectPreset, cropPhoto, finalPreview }

/// Layar Kartu Aktivitas 3-tahap:
/// 1. Galeri 10 preset (2 peta GPX + 8 gaya foto).
/// 2. Pilih foto & potong interaktif 4:5 (otomatis dilewati untuk preset 2D/3D GPX).
/// 3. Pratinjau resolusi penuh + tombol Simpan dan Bagikan.
class KartuPage extends StatefulWidget {
  const KartuPage({
    super.key,
    this.repository,
    this.exporter = const DeviceKartuExporter(),
    this.photoPicker = const GalleryKartuPhotoPicker(),
    this.sessionId,
  });

  final TrackingRepository? repository;
  final KartuExporter exporter;
  final KartuPhotoPicker photoPicker;
  final String? sessionId;

  @override
  State<KartuPage> createState() => _KartuPageState();
}

class _KartuPageState extends State<KartuPage> {
  final GlobalKey _boundaryKey = GlobalKey();
  final GlobalKey<HiqeoRoute3DMapViewState> _live3dMapKey =
      GlobalKey<HiqeoRoute3DMapViewState>();

  AppDatabase? _database;
  bool _loading = true;
  KartuData? _data;
  String? _loadError;

  _KartuStage _stage = _KartuStage.selectPreset;
  KartuPreset _selectedPreset = KartuPreset.map2d;

  Uint8List? _rawPhotoBytes;
  ui.Image? _decodedRawImage;
  CropTransform? _cropTransform;
  Size? _cropFrameSize;
  CropTransform? _gestureStartTransform;
  Offset? _gestureStartFocal;
  Uint8List? _croppedPhotoBytes;

  Uint8List? _map2dThumbBytes;
  Uint8List? _map3dThumbBytes;
  Uint8List? _map2dFullBytes;
  Uint8List? _map3dFullBytes;
  Uint8List? _export3dSnapshotBytes;
  bool _preparingExport = false;

  bool _busy = false;

  bool _canShowLive3dMap(KartuData data) =>
      data.hasRealGeoPoints &&
      HiqeoApiConfig.mapboxAccessToken.trim().isNotEmpty &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _decodedRawImage?.dispose();
    _decodedRawImage = null;
    final database = _database;
    if (database != null) unawaited(database.close());
    super.dispose();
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
              : 'Sesi yang diminta tidak ada di HP ini.';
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
      if (data != null && data.hasAnyGeoLocation) {
        unawaited(_prefetchThumbSnapshots(data));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Data aktivitas gagal dibaca dari HP ini.';
      });
    }
  }

  Future<void> _prefetchThumbSnapshots(KartuData data) async {
    final svc = KartuMapSnapshotService.instance;
    final snap2d = await svc.getOrCreateSnapshot(
      sessionId: data.sessionId,
      points: data.geoPoints,
      is3d: false,
      isThumbnail: true,
      showEndpoints: !data.isJogging,
    );
    if (mounted && snap2d != null) {
      setState(() => _map2dThumbBytes = snap2d);
    }
    if (!mounted) return;
    final snap3d = await svc.getOrCreateSnapshot(
      sessionId: data.sessionId,
      points: data.geoPoints,
      is3d: true,
      isThumbnail: true,
      showEndpoints: !data.isJogging,
    );
    if (mounted && snap3d != null) {
      setState(() => _map3dThumbBytes = snap3d);
    }
  }

  Future<void> _ensureFullSnapshot({required bool is3d}) async {
    final data = _data;
    if (data == null || !data.hasAnyGeoLocation) return;
    if (is3d && _map3dFullBytes != null) return;
    if (!is3d && _map2dFullBytes != null) return;
    final snap = await KartuMapSnapshotService.instance.getOrCreateSnapshot(
      sessionId: data.sessionId,
      points: data.geoPoints,
      is3d: is3d,
      isThumbnail: false,
      showEndpoints: !data.isJogging,
    );
    if (!mounted || snap == null) return;
    setState(() {
      if (is3d) {
        _map3dFullBytes = snap;
      } else {
        _map2dFullBytes = snap;
      }
    });
  }

  Future<ui.Image?> _decodeUiImage(Uint8List bytes) async {
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      return null;
    } finally {
      codec?.dispose();
    }
  }

  Future<bool> _applyPickedPhotoBytes(Uint8List bytes) async {
    final decoded = await _decodeUiImage(bytes);
    if (!mounted) {
      decoded?.dispose();
      return false;
    }
    if (decoded == null) {
      try {
        await precacheImage(MemoryImage(bytes), context);
      } catch (_) {
        if (mounted) {
          _showMessage('Foto tidak dapat dimuat. Pilih gambar lain.');
        }
        return false;
      }
    }
    if (!mounted) {
      decoded?.dispose();
      return false;
    }
    _decodedRawImage?.dispose();
    _decodedRawImage = decoded;
    _cropTransform = null;
    _cropFrameSize = null;
    _gestureStartTransform = null;
    _gestureStartFocal = null;
    _rawPhotoBytes = bytes;
    _croppedPhotoBytes = bytes;
    return true;
  }

  Future<void> _onPresetSelected(KartuPreset preset) async {
    unawaited(HapticFeedback.selectionClick());
    if (!preset.requiresPhoto) {
      setState(() {
        _selectedPreset = preset;
        _stage = _KartuStage.finalPreview;
      });
      unawaited(_ensureFullSnapshot(is3d: preset == KartuPreset.map3d));
      return;
    }

    final bytes = await widget.photoPicker.pick();
    if (!mounted || bytes == null) return;
    final ok = await _applyPickedPhotoBytes(bytes);
    if (!ok || !mounted) return;
    setState(() {
      _selectedPreset = preset;
      _stage = _KartuStage.cropPhoto;
    });
  }

  Future<void> _repickPhoto() async {
    final bytes = await widget.photoPicker.pick();
    if (!mounted || bytes == null) return;
    final ok = await _applyPickedPhotoBytes(bytes);
    if (!ok || !mounted) return;
    setState(() {});
  }

  Future<void> _confirmCrop() async {
    if (_busy) return;
    setState(() => _busy = true);
    Uint8List? cropped = _rawPhotoBytes;
    ui.Image? rendered;
    try {
      final uiImage = _decodedRawImage;
      final frameSize = _cropFrameSize;
      if (uiImage != null &&
          frameSize != null &&
          frameSize.width > 0 &&
          frameSize.height > 0) {
        final imageSize = Size(
          uiImage.width.toDouble(),
          uiImage.height.toDouble(),
        );
        final transform = _cropTransform == null
            ? CropViewportMath.centeredInitial(
                imageSize: imageSize,
                frameSize: frameSize,
              )
            : CropViewportMath.clamp(
                scale: _cropTransform!.scale,
                offset: _cropTransform!.offset,
                imageSize: imageSize,
                frameSize: frameSize,
              );
        final srcRect = CropViewportMath.sourceRect(
          transform: transform,
          imageSize: imageSize,
          frameSize: frameSize,
        );
        const outW = 1080;
        const outH = 1350;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImageRect(
          uiImage,
          srcRect,
          Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
          Paint()..filterQuality = FilterQuality.high,
        );
        final picture = recorder.endRecording();
        rendered = await picture.toImage(outW, outH);
        picture.dispose();
        final byteData =
            await rendered.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null && byteData.lengthInBytes > 0) {
          cropped = byteData.buffer.asUint8List();
        }
      }
    } catch (_) {
      cropped = _rawPhotoBytes;
    } finally {
      rendered?.dispose();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _croppedPhotoBytes = cropped;
      _stage = _KartuStage.finalPreview;
    });
  }

  void _handleBack() {
    unawaited(HapticFeedback.lightImpact());
    switch (_stage) {
      case _KartuStage.finalPreview:
        setState(() {
          _stage = _selectedPreset.requiresPhoto
              ? _KartuStage.cropPhoto
              : _KartuStage.selectPreset;
        });
      case _KartuStage.cropPhoto:
        setState(() => _stage = _KartuStage.selectPreset);
      case _KartuStage.selectPreset:
        Navigator.of(context).maybePop();
    }
  }

  String _fileName(KartuData data) {
    final local = data.startedAtUtc.toLocal();
    final stamp = '${local.year.toString().padLeft(4, '0')}'
        '${local.month.toString().padLeft(2, '0')}'
        '${local.day.toString().padLeft(2, '0')}-'
        '${local.hour.toString().padLeft(2, '0')}'
        '${local.minute.toString().padLeft(2, '0')}';
    return 'hiqeo-kartu-$stamp.png';
  }

  Future<Uint8List?> _capture() async {
    final data = _data;
    final needsLive3dComposite =
        data != null && _selectedPreset == KartuPreset.map3d && _canShowLive3dMap(data);
    Uint8List? liveSnap;
    if (needsLive3dComposite) {
      liveSnap = await _live3dMapKey.currentState?.captureSnapshot() ??
          _map3dFullBytes ??
          _map3dThumbBytes;
    }
    if (mounted) {
      setState(() {
        _preparingExport = true;
        _export3dSnapshotBytes = liveSnap;
      });
      await SchedulerBinding.instance.endOfFrame;
    }
    try {
      final bytes = await widget.exporter.capturePng(_boundaryKey);
      return bytes == null || bytes.isEmpty ? null : bytes;
    } finally {
      if (mounted) {
        setState(() {
          _preparingExport = false;
          _export3dSnapshotBytes = null;
        });
      }
    }
  }

  Future<void> _savePng() async {
    final data = _data;
    if (data == null || _busy) return;
    setState(() => _busy = true);
    final bytes = await _capture();
    var saved = false;
    if (bytes != null) {
      saved = await widget.exporter.savePng(bytes, _fileName(data));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _showMessage(
      saved
          ? 'PNG tersimpan di ${AppBrand.kartuGalleryFolder}.'
          : (bytes == null
              ? 'PNG gagal dibuat. Coba lagi.'
              : 'PNG gagal disimpan. Coba Bagikan.'),
    );
  }

  Future<void> _sharePng() async {
    final data = _data;
    if (data == null || _busy) return;
    setState(() => _busy = true);
    final bytes = await _capture();
    var opened = false;
    if (bytes != null) {
      opened = await widget.exporter.sharePng(bytes, _fileName(data));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!opened) {
      _showMessage(
        bytes == null
            ? 'PNG gagal dibuat. Coba lagi.'
            : 'Berbagi tidak tersedia di perangkat ini.',
      );
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);

    final String headerTitle = switch (_stage) {
      _KartuStage.selectPreset => 'Pilih Desain Kartu',
      _KartuStage.cropPhoto => 'Potong Foto',
      _KartuStage.finalPreview => 'Pratinjau Kartu',
    };

    return PopScope(
      canPop: _stage == _KartuStage.selectPreset,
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
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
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
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: prism.textPrimary,
                            ),
                          ),
                        ),
                        if (_stage == _KartuStage.cropPhoto)
                          TextButton.icon(
                            key: const ValueKey<String>('kartu-repick-photo'),
                            onPressed: _busy ? null : () => unawaited(_repickPhoto()),
                            icon: Icon(
                              LucideIcons.image,
                              size: 16,
                              color: prism.textPrimary,
                            ),
                            label: Text(
                              'Ganti',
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
                            : switch (_stage) {
                                _KartuStage.selectPreset =>
                                  _buildPresetGallery(prism),
                                _KartuStage.cropPhoto => _buildCropStage(prism),
                                _KartuStage.finalPreview =>
                                  _buildFinalPreviewStage(prism),
                              },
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
          borderRadius: 26,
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
                    'Selesaikan pendakian atau jogging di halaman Track, lalu kembali ke sini untuk membuat kartu.',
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

  Widget _buildPresetGallery(HiqeoPrismTheme prism) {
    final data = _data!;
    return GridView.builder(
      key: const ValueKey<String>('kartu-preset-grid'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 14,
        mainAxisSpacing: 18,
        childAspectRatio: 0.70,
      ),
      itemCount: KartuPreset.values.length,
      itemBuilder: (context, index) {
        final preset = KartuPreset.values[index];
        final Uint8List? thumbSnapshot;
        if (preset == KartuPreset.map2d) {
          thumbSnapshot = _map2dThumbBytes ??
              KartuMapSnapshotService.instance.getCachedInMemory(
                sessionId: data.sessionId,
                points: data.geoPoints,
                is3d: false,
                isThumbnail: true,
                showEndpoints: !data.isJogging,
              );
        } else if (preset == KartuPreset.map3d) {
          thumbSnapshot = _map3dThumbBytes ??
              KartuMapSnapshotService.instance.getCachedInMemory(
                sessionId: data.sessionId,
                points: data.geoPoints,
                is3d: true,
                isThumbnail: true,
                showEndpoints: !data.isJogging,
              );
        } else {
          thumbSnapshot = null;
        }
        return GestureDetector(
          key: ValueKey<String>('kartu-preset-${preset.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => unawaited(_onPresetSelected(preset)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: SizedBox.expand(
                    child: KartuCard(
                      data: data,
                      preset: preset,
                      mapSnapshotBytes: thumbSnapshot,
                      previewThumbnail: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                preset.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: prism.textPrimary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCropStage(HiqeoPrismTheme prism) {
    final raw = _rawPhotoBytes;
    if (raw == null) {
      return const SizedBox.shrink();
    }
    final decoded = _decodedRawImage;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 4 / 5,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: prism.cardBorderSubtle,
                      width: 1.5,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final frameSize = constraints.biggest;
                      _cropFrameSize = frameSize;
                      if (decoded == null ||
                          frameSize.width <= 0 ||
                          frameSize.height <= 0) {
                        return Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            Image.memory(raw, fit: BoxFit.cover),
                            const IgnorePointer(
                              child: CustomPaint(
                                painter: _CropRuleOfThirdsPainter(),
                              ),
                            ),
                          ],
                        );
                      }

                      final imageSize = Size(
                        decoded.width.toDouble(),
                        decoded.height.toDouble(),
                      );
                      final effectiveTransform = _cropTransform == null
                          ? CropViewportMath.centeredInitial(
                              imageSize: imageSize,
                              frameSize: frameSize,
                            )
                          : CropViewportMath.clamp(
                              scale: _cropTransform!.scale,
                              offset: _cropTransform!.offset,
                              imageSize: imageSize,
                              frameSize: frameSize,
                            );

                      return Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          GestureDetector(
                            key: const ValueKey<String>('kartu-crop-viewer'),
                            behavior: HitTestBehavior.opaque,
                            onScaleStart: (details) {
                              _cropFrameSize = frameSize;
                              _gestureStartFocal = details.localFocalPoint;
                              _gestureStartTransform = effectiveTransform;
                            },
                            onScaleUpdate: (details) {
                              final startTransform = _gestureStartTransform ??
                                  effectiveTransform;
                              final startFocal =
                                  _gestureStartFocal ?? details.localFocalPoint;
                              final next =
                                  CropViewportMath.applyFocalZoomAndPan(
                                startTransform: startTransform,
                                startFocal: startFocal,
                                currentFocal: details.localFocalPoint,
                                gestureScale: details.scale,
                                imageSize: imageSize,
                                frameSize: frameSize,
                              );
                              setState(() {
                                _cropFrameSize = frameSize;
                                _cropTransform = next;
                              });
                            },
                            child: CustomPaint(
                              painter: _CroppedPhotoPreviewPainter(
                                image: decoded,
                                transform: effectiveTransform,
                                frameSize: frameSize,
                              ),
                            ),
                          ),
                          const IgnorePointer(
                            child: CustomPaint(
                              painter: _CropRuleOfThirdsPainter(),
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
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(LucideIcons.crop, size: 15, color: prism.textSecondary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Geser & cubit untuk mengatur posisi foto',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: prism.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              key: const ValueKey<String>('kartu-crop-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: prism.ctaBackground,
                foregroundColor: prism.ctaForeground,
                elevation: 0,
                shape: const StadiumBorder(),
              ),
              onPressed: _busy ? null : () => unawaited(_confirmCrop()),
              icon: const Icon(LucideIcons.check, size: 18),
              label: const Text(
                'Lanjut Pratinjau',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinalPreviewStage(HiqeoPrismTheme prism) {
    final data = _data!;
    final showLive3d =
        _selectedPreset == KartuPreset.map3d && _canShowLive3dMap(data);
    final transparentOverlay = showLive3d && !_preparingExport;
    final mapSnapshot = switch (_selectedPreset) {
      KartuPreset.map2d => _map2dFullBytes ?? _map2dThumbBytes,
      KartuPreset.map3d => _preparingExport
          ? _export3dSnapshotBytes
          : (_map3dFullBytes ?? _map3dThumbBytes),
      _ => null,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 4 / 5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (showLive3d)
                        HiqeoRoute3DMapView(
                          key: _live3dMapKey,
                          points: data.geoPoints,
                          showEndpoints: !data.isJogging,
                          interactive: true,
                          showControls: false,
                          hideMapWatermark: true,
                          initialSatellite: true,
                          fallbackMountainSeed:
                              (data.maxElevationM ?? 3145).round(),
                        ),
                      RepaintBoundary(
                        key: _boundaryKey,
                        child: IgnorePointer(
                          ignoring: transparentOverlay,
                          child: KartuCard(
                            data: data,
                            preset: _selectedPreset,
                            photoBytes: _selectedPreset.requiresPhoto
                                ? _croppedPhotoBytes
                                : null,
                            mapSnapshotBytes: mapSnapshot,
                            transparentMapBackdrop: transparentOverlay,
                            animateGradient: !_preparingExport,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: Material(
                    color: prism.cardSurface,
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: prism.cardBorderSubtle,
                        width: 1.2,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const ValueKey<String>('kartu-save'),
                      customBorder: const StadiumBorder(),
                      onTap: _busy ? null : () => unawaited(_savePng()),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            LucideIcons.download,
                            size: 18,
                            color: prism.textPrimary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Simpan',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: prism.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    key: const ValueKey<String>('kartu-share'),
                    style: FilledButton.styleFrom(
                      backgroundColor: prism.ctaBackground,
                      foregroundColor: prism.ctaForeground,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: _busy ? null : () => unawaited(_sharePng()),
                    icon: const Icon(LucideIcons.share2, size: 18),
                    label: const Text(
                      'Bagikan',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CroppedPhotoPreviewPainter extends CustomPainter {
  const _CroppedPhotoPreviewPainter({
    required this.image,
    required this.transform,
    required this.frameSize,
  });

  final ui.Image image;
  final CropTransform transform;
  final Size frameSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final src = CropViewportMath.sourceRect(
      transform: transform,
      imageSize: imageSize,
      frameSize: frameSize,
    );
    canvas.drawImageRect(
      image,
      src,
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(covariant _CroppedPhotoPreviewPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.transform != transform ||
      oldDelegate.frameSize != frameSize;
}

class _CropRuleOfThirdsPainter extends CustomPainter {
  const _CropRuleOfThirdsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.34)
      ..strokeWidth = 0.8;
    final thirdW = size.width / 3;
    final thirdH = size.height / 3;
    canvas.drawLine(Offset(thirdW, 0), Offset(thirdW, size.height), p);
    canvas.drawLine(
      Offset(thirdW * 2, 0),
      Offset(thirdW * 2, size.height),
      p,
    );
    canvas.drawLine(Offset(0, thirdH), Offset(size.width, thirdH), p);
    canvas.drawLine(
      Offset(0, thirdH * 2),
      Offset(size.width, thirdH * 2),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _CropRuleOfThirdsPainter oldDelegate) => false;
}
