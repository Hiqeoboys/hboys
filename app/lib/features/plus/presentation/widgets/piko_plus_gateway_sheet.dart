import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../../core/ui/prism/piko_companion.dart';
import '../../../../design/tokens.dart';
import '../../../../design/widgets/hiqeo_button.dart';
import '../../../../design/widgets/hiqeo_sheet.dart';
import '../../application/plus_navigation.dart';

/// Gerbang Piko saat pengguna anonim atau Free mencoba mengunduh peta offline ke-2.
Future<void> showPikoOfflineLimitGateway(
  BuildContext context, {
  required bool isSignedIn,
  String? mountainName,
  VoidCallback? onManageSavedMaps,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.64,
      minChildSize: 0.45,
      maxChildSize: 0.90,
      builder: (context, scrollController) => PikoPlusGatewaySheet(
        isSignedIn: isSignedIn,
        mountainName: mountainName,
        onManageSavedMaps: onManageSavedMaps,
        scrollController: scrollController,
      ),
    ),
  );
}

/// Konten lembar modal gerbang Plus dengan maskot Piko.
class PikoPlusGatewaySheet extends StatelessWidget {
  const PikoPlusGatewaySheet({
    super.key,
    required this.isSignedIn,
    this.mountainName,
    this.onManageSavedMaps,
    this.scrollController,
  });

  final bool isSignedIn;
  final String? mountainName;
  final VoidCallback? onManageSavedMaps;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final targetLabel = (mountainName != null && mountainName!.trim().isNotEmpty)
        ? mountainName!.trim()
        : 'peta berikutnya';

    final title = isSignedIn
        ? 'Batas 1 Peta Offline Free'
        : 'Batas 1 Peta Offline Tercapai';
    final description = isSignedIn
        ? 'Paket Free hanya menyimpan 1 peta offline dalam satu waktu. '
            'Tingkatkan ke Hiqeo Plus untuk menyimpan $targetLabel tanpa menghapus peta sebelumnya.'
        : 'Pengguna tamu (belum masuk) memiliki batas 1 peta offline sama seperti pengguna Free. '
            'Masuk ke akun yang sudah memiliki Hiqeo Plus, atau masuk akun lalu beli Hiqeo Plus untuk mengunduh $targetLabel.';

    return HiqeoSheet(
      title: title,
      subtitle: isSignedIn
          ? 'Hiqeo Plus membuka unduhan tanpa batas'
          : 'Masuk akun Hiqeo atau tingkatkan ke Plus',
      child: SingleChildScrollView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: PikoCompanion(
                staticExpression: PikoExpression.curious,
                prism: prism,
                width: 140,
                height: 104,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              description,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            if (!isSignedIn) ...<Widget>[
              HiqeoButton(
                key: const ValueKey<String>('piko-gateway-signin'),
                label: 'Masuk Akun Hiqeo',
                onPressed: () {
                  unawaited(HapticFeedback.lightImpact());
                  final router = GoRouter.maybeOf(context);
                  Navigator.of(context).pop();
                  if (router != null) {
                    unawaited(router.push('/akun'));
                  }
                },
              ),
              const SizedBox(height: 10),
              HiqeoButton(
                key: const ValueKey<String>('piko-gateway-plus'),
                label: 'Lihat Paket Hiqeo Plus',
                variant: HiqeoButtonVariant.secondary,
                onPressed: () {
                  unawaited(HapticFeedback.lightImpact());
                  Navigator.of(context).pop();
                  openPlusPaywall(
                    context,
                    notice:
                        'Masuk akun Hiqeo terlebih dahulu agar langganan Hiqeo Plus aktif untuk mengunduh lebih dari 1 peta offline.',
                  );
                },
              ),
            ] else ...<Widget>[
              HiqeoButton(
                key: const ValueKey<String>('piko-gateway-plus'),
                label: 'Tingkatkan ke Hiqeo Plus',
                onPressed: () {
                  unawaited(HapticFeedback.lightImpact());
                  Navigator.of(context).pop();
                  openPlusPaywall(
                    context,
                    notice:
                        'Tingkatkan ke Hiqeo Plus untuk menyimpan banyak peta offline sekaligus tanpa batas.',
                  );
                },
              ),
            ],
            if (onManageSavedMaps != null) ...<Widget>[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: TextButton(
                  key: const ValueKey<String>('piko-gateway-manage-maps'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onManageSavedMaps!.call();
                  },
                  child: const Text('Kelola atau Hapus Peta Sebelumnya'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
