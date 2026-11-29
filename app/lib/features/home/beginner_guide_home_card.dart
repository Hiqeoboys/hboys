import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/ui/prism/hiqeo_prism_theme.dart';
import '../guides/domain/field_sketch_spec.dart';
import '../guides/presentation/widgets/field_sketch_stepper.dart';

/// Kartu sorotan utama "Panduan Pemula" di Beranda dengan [HiqeoTelemetrySurface]
/// (100% gratis & offline tanpa BackdropFilter di dalam daftar gulir).
class BeginnerGuideHomeCard extends StatelessWidget {
  const BeginnerGuideHomeCard({
    super.key,
    required this.onOpenAll,
  });

  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);

    return HiqeoTelemetrySurface(
      key: const ValueKey<String>('home-beginner-guide-card'),
      borderRadius: 26,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Text(
                  'Panduan Pemula',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: prism.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                LucideIcons.compass,
                size: 22,
                color: prism.textPrimary,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Bekal dasar naik gunung dengan diagram teknis lapangan: susun carrier, dirikan tenda, hingga etika jalur.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: prism.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          const FieldSketchCanvas(
            sketchId: FieldSketchId.homeBeginnerPreview,
            height: 112,
            borderRadius: 16,
            enableZoom: false,
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 48,
            child: FilledButton(
              key: const ValueKey<String>('home-guide-open-all'),
              onPressed: onOpenAll,
              style: FilledButton.styleFrom(
                backgroundColor: prism.ctaBackground,
                foregroundColor: prism.ctaForeground,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Buka Panduan Lengkap'),
            ),
          ),
        ],
      ),
    );
  }
}
