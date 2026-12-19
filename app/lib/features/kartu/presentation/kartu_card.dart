import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../plus/application/plus_scope.dart';
import '../domain/kartu_data.dart';
import '../domain/share_card_config.dart';
import 'presets/share_card_presets_1_to_5.dart';
import 'presets/share_card_presets_6_to_10.dart';
import 'presets/share_card_presets_11_to_15.dart';
import 'presets/share_card_presets_16_to_20.dart';

export '../domain/share_card_config.dart';

/// Kanvas Kartu Bagikan Hiqeo bersudut tajam 0 derajat (`BorderRadius.zero`),
/// responsif untuk segala rasio foto/video melalui `LayoutBuilder`, mendukung
/// drag & zoom latar dan overlay, kustomisasi teks/warna, video looping,
/// serta kebijakan logo Hiqeo otomatis per tier langganan.
class KartuCard extends StatelessWidget {
  const KartuCard({
    super.key,
    required this.data,
    required this.preset,
    this.customization = const ShareCardCustomization(),
    this.accountTier,
    this.photoBytes,
    this.videoController,
    this.mediaNaturalAspectRatio,
    this.transparentBackdrop = false,
    this.previewThumbnail = false,
    this.onTapEditableText,
  });

  final KartuData data;
  final KartuPreset preset;
  final ShareCardCustomization customization;

  /// Jika null, tier akun otomatis dibaca dari [PlusScope.maybeOf].
  final ShareCardAccountTier? accountTier;
  final Uint8List? photoBytes;
  final VideoPlayerController? videoController;
  final double? mediaNaturalAspectRatio;
  final bool transparentBackdrop;
  final bool previewThumbnail;
  final VoidCallback? onTapEditableText;

  @override
  Widget build(BuildContext context) {
    final resolvedTier = accountTier ??
        resolveShareCardAccountTier(PlusScope.maybeOf(context)?.access);

    final payload = ShareCardRenderPayload(
      data: data,
      preset: preset,
      customization: customization,
      accountTier: resolvedTier,
      photoBytes: photoBytes,
      videoController: videoController,
      mediaNaturalAspectRatio: mediaNaturalAspectRatio,
      transparentBackdrop: transparentBackdrop,
      previewThumbnail: previewThumbnail,
      onTapEditableText: onTapEditableText,
    );

    final Widget content = switch (preset) {
      KartuPreset.editorialStem => EditorialStemPreset(p: payload),
      KartuPreset.giantMetric => GiantMetricPreset(p: payload),
      KartuPreset.routeSilhouette => RouteSilhouettePreset(p: payload),
      KartuPreset.modularDeck => ModularDeckPreset(p: payload),
      KartuPreset.verticalIndex => VerticalIndexPreset(p: payload),
      KartuPreset.mattePrint => MattePrintPreset(p: payload),
      KartuPreset.heroNumeral => HeroNumeralPreset(p: payload),
      KartuPreset.elevationTable => ElevationTablePreset(p: payload),
      KartuPreset.slicedBands => SlicedBandsPreset(p: payload),
      KartuPreset.spikyTrend => SpikyTrendPreset(p: payload),
      KartuPreset.peakWindow => PeakWindowPreset(p: payload),
      KartuPreset.smokedPanel => SmokedPanelPreset(p: payload),
      KartuPreset.paceDualWave => PaceDualWavePreset(p: payload),
      KartuPreset.waypointLine => WaypointLinePreset(p: payload),
      KartuPreset.kineticDash => KineticDashPreset(p: payload),
      KartuPreset.splitAxisStats => SplitAxisStatsPreset(p: payload),
      KartuPreset.microEditorial => MicroEditorialPreset(p: payload),
      KartuPreset.hairlineLog => HairlineLogPreset(p: payload),
      KartuPreset.routeReceipt => RouteReceiptPreset(p: payload),
      KartuPreset.cockpitHud => CockpitHudPreset(p: payload),
    };

    // Wajib sudut tajam 0 derajat (ClipRect, dilarang ClipRRect pada bingkai luar).
    return ClipRect(
      key: ValueKey<String>('kartu-card-${preset.name}'),
      child: ColoredBox(
        color: transparentBackdrop
            ? Colors.transparent
            : const Color(0xFF0A0D12),
        child: content,
      ),
    );
  }
}
