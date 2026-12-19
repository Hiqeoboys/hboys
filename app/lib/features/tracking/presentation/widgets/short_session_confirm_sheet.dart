import 'package:flutter/material.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../../design/tokens.dart';
import '../../domain/session_distance_validator.dart';

/// Menampilkan bottom sheet konfirmasi selaras tema Obsidian / Alpine Frost
/// saat pengguna menekan Selesai sebelum jarak minimum terpenuhi.
///
/// Mengembalikan `true` hanya jika pengguna memilih `Akhiri & buang`.
Future<bool> showShortSessionConfirmSheet(
  BuildContext context, {
  required String activityType,
  required double distanceM,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => ShortSessionConfirmSheet(
      activityType: activityType,
      distanceM: distanceM,
    ),
  );
  return result == true;
}

class ShortSessionConfirmSheet extends StatelessWidget {
  const ShortSessionConfirmSheet({
    super.key,
    required this.activityType,
    required this.distanceM,
  });

  final String activityType;
  final double distanceM;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      key: const ValueKey<String>('short-session-confirm-sheet'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: prism.cardBorderSubtle),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: prism.cardBorderSubtle,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Jarak belum memenuhi syarat',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: prism.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              shortSessionConfirmMessage(
                activityType: activityType,
                distanceM: distanceM,
              ),
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: prism.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              key: const ValueKey<String>('short-session-continue-button'),
              onPressed: () => Navigator.of(context).pop(false),
              style: FilledButton.styleFrom(
                backgroundColor: prism.ctaBackground,
                foregroundColor: prism.ctaForeground,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'Lanjutkan sesi',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              key: const ValueKey<String>('short-session-discard-button'),
              onPressed: () => Navigator.of(context).pop(true),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.warningText,
                side: BorderSide(
                  color: colors.warningText.withValues(alpha: 0.45),
                ),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'Akhiri & buang',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
