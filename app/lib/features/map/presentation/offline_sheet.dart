import 'package:flutter/material.dart';

import '../../../design/tokens.dart';
import '../../../design/typography.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/hiqeo_sheet.dart';
import '../../../design/widgets/line_icons.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/plus_dependencies.dart';
import '../../plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import '../application/offline_download_controller.dart';
import '../application/offline_map_access_guard.dart';
import '../application/offline_map_service.dart';
import '../application/offline_pack_service.dart';
import '../domain/map_package.dart';

/// Membuka sheet pengelolaan paket offline di atas layar peta.
Future<void> showOfflineMapSheet(
  BuildContext context, {
  required MapPackageCatalog? catalog,
  required bool loading,
  required String? error,
  required OfflineDownloadController controller,
  required bool mapAvailable,
  required ValueChanged<MountainMapPackage> onSelect,
  required VoidCallback onRetry,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.74,
      minChildSize: 0.42,
      maxChildSize: 0.92,
      builder: (context, scrollController) => OfflineSheetBody(
        catalog: catalog,
        loading: loading,
        error: error,
        controller: controller,
        mapAvailable: mapAvailable,
        onSelect: onSelect,
        onRetry: onRetry,
        scrollController: scrollController,
      ),
    ),
  );
}

class OfflineSheetBody extends StatelessWidget {
  const OfflineSheetBody({
    super.key,
    required this.catalog,
    required this.loading,
    required this.error,
    required this.controller,
    required this.mapAvailable,
    required this.onSelect,
    required this.onRetry,
    this.scrollController,
  });

  final MapPackageCatalog? catalog;
  final bool loading;
  final String? error;
  final OfflineDownloadController controller;
  final bool mapAvailable;
  final ValueChanged<MountainMapPackage> onSelect;
  final VoidCallback onRetry;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return HiqeoSheet(
      title: 'Peta offline',
      subtitle: 'Unduh area sebelum berangkat',
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: <Widget>[
            Text(
              'Data offline tidak diperbarui otomatis dan harus diunduh ulang '
              'setelah peta berubah.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            if (!mapAvailable) ...<Widget>[
              const SizedBox(height: HiqeoSpacing.md),
              const _Notice(
                title: 'Peta offline belum siap',
                body: 'Daftar paket tetap bisa dilihat, tetapi unduhan peta '
                    'offline hanya tersedia di Android dan iOS.',
              ),
            ],
            const SizedBox(height: HiqeoSpacing.lg),
            if (loading)
              const _LoadingCatalog()
            else if (error != null)
              _CatalogError(message: error!, onRetry: onRetry)
            else if (catalog == null || catalog!.isEmpty)
              const _EmptyCatalog()
            else ...<Widget>[
              Text(
                'PAKET TERSEDIA',
                style: HiqeoTypography.overline(colors.textSecondary),
              ),
              const SizedBox(height: HiqeoSpacing.sm),
              for (final package in catalog!.packages)
                Padding(
                  padding: const EdgeInsets.only(bottom: HiqeoSpacing.md),
                  child: _PackCard(
                    package: package,
                    selected: controller.package?.id == package.id,
                    onTap: () => onSelect(package),
                  ),
                ),
              if (controller.package != null) ...<Widget>[
                const SizedBox(height: HiqeoSpacing.xs),
                _SelectedPackage(
                  controller: controller,
                  mapAvailable: mapAvailable,
                ),
              ],
            ],
            const SizedBox(height: HiqeoSpacing.xl),
            _FooterNotes(),
          ],
        ),
      ),
    );
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({
    required this.package,
    required this.selected,
    required this.onTap,
  });

  final MountainMapPackage package;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final plan = OfflinePlan.evaluate(package.offline);
    final area = plan.areaKm2.toStringAsFixed(1).replaceAll('.', ',');
    final subtitle =
        'Versi ${package.version} · diperbarui ${_formatDate(package.dataDateUtc)}'
        '\nArea $area km²';
    return Semantics(
      button: true,
      selected: selected,
      label: '${package.name}, ${selected ? 'dipilih' : 'pilih paket'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(HiqeoSpacing.md),
          decoration: BoxDecoration(
            color: selected
                ? colors.secondary.withValues(alpha: 0.5)
                : colors.surface.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(HiqeoRadius.floating),
            border: Border.all(
              color: selected ? colors.primary : colors.hairline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              HiqeoIcon(
                HiqeoIcons.mountain,
                color: colors.textPrimary,
                size: 22,
              ),
              const SizedBox(width: HiqeoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: HiqeoSpacing.sm,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          package.name,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        _VerifiedBadge(verified: package.verified),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VerifiedBadge extends StatelessWidget {
  const _VerifiedBadge({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final color = verified ? colors.textSecondary : colors.warningText;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        HiqeoIcon(
          verified ? HiqeoIcons.check : HiqeoIcons.warning,
          size: 13,
          strokeWidth: 2,
          color: color,
        ),
        const SizedBox(width: 4),
        Text(
          verified ? 'Terverifikasi' : 'Belum terverifikasi',
          style: theme.textTheme.bodySmall?.copyWith(
            color: color,
            fontWeight: HiqeoTypography.medium,
          ),
        ),
      ],
    );
  }
}

class _SelectedPackage extends StatelessWidget {
  const _SelectedPackage({required this.controller, required this.mapAvailable});

  final OfflineDownloadController controller;
  final bool mapAvailable;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final status = controller.status;
    final phase = controller.phase;

    final String statusText;
    var statusReady = false;
    if (status == null) {
      statusText = 'Status penyimpanan belum terbaca dari perangkat.';
    } else if (status.ready) {
      statusReady = true;
      statusText = 'Siap dipakai tanpa sinyal.';
    } else if (status.hasRegion) {
      statusText = 'Unduhan peta belum selesai sepenuhnya. '
          'Lanjutkan unduhan sebelum berangkat.';
    } else {
      statusText = 'Belum diunduh di perangkat ini.';
    }

    final estimate = controller.estimate;
    final progress = controller.progress;

    return Container(
      padding: const EdgeInsets.all(HiqeoSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(HiqeoRadius.floating),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              HiqeoIcon(
                statusReady ? HiqeoIcons.check : HiqeoIcons.map,
                size: 18,
                color: statusReady ? colors.textPrimary : colors.textSecondary,
              ),
              const SizedBox(width: HiqeoSpacing.sm),
              Expanded(
                child: Text(
                  statusText,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: statusReady ? colors.textPrimary : colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: HiqeoSpacing.sm),
          if (controller.plan != null && !controller.plan!.canDownload)
            for (final violation in controller.plan!.violations)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  violation.message,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colors.warningText),
                ),
              ),
          if (estimate != null)
            Text(
              'Perkiraan ukuran unduhan: ${_formatBytes(estimate.transferBytes)} '
              '(ruang penyimpanan ${_formatBytes(estimate.storageBytes)}).',
              style: theme.textTheme.bodySmall,
            )
          else if (!statusReady && controller.plan?.canDownload == true)
            Text(
              switch (phase) {
                OfflineDownloadPhase.estimating => 'Menghitung perkiraan ukuran…',
                OfflineDownloadPhase.error => 'Perkiraan ukuran belum tersedia.',
                _ => 'Perkiraan ukuran belum dihitung.',
              },
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          if (controller.error != null) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.xs),
            Text(
              controller.error!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.warningText),
            ),
          ],
          if (phase == OfflineDownloadPhase.downloading) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(HiqeoRadius.pill),
              child: LinearProgressIndicator(
                value: progress?.fraction,
                minHeight: 6,
                backgroundColor: colors.hairline,
              ),
            ),
            const SizedBox(height: HiqeoSpacing.xs),
            Text(
              progress == null
                  ? 'Menyiapkan unduhan…'
                  : '${progress.phase == OfflinePhase.stylePack ? 'Mengunduh gaya peta' : 'Mengunduh area peta'}: '
                      '${_formatBytes(progress.completedBytes)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (phase == OfflineDownloadPhase.downloaded) ...<Widget>[
            const SizedBox(height: HiqeoSpacing.sm),
            Text(
              'Unduhan selesai. Peta kini bisa dibuka tanpa sinyal.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: HiqeoSpacing.md),
          HiqeoButton(
            label: !mapAvailable
                ? 'Unduhan hanya di Android & iOS'
                : switch (phase) {
                    OfflineDownloadPhase.estimating => 'Menghitung…',
                    OfflineDownloadPhase.downloading => 'Mengunduh…',
                    OfflineDownloadPhase.downloaded => 'Selesai diunduh',
                    OfflineDownloadPhase.error => 'Coba lagi',
                    _ => 'Unduh paket',
                  },
            onPressed: mapAvailable && controller.canDownload
                ? () => _onDownloadTap(context)
                : null,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed:
                  mapAvailable && !controller.isBusy ? controller.estimateDownload : null,
              child: const Text('Hitung ulang'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onDownloadTap(BuildContext context) async {
    final pkg = controller.package;
    if (pkg != null) {
      final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
      final identity = OfflineMapAccessGuard.resolveIdentity(
        context: context,
        plusController: plus,
      );
      final occupied = await OfflinePackService.instance.getOccupiedPackIds();
      final decision = await OfflineMapAccessGuard.instance.evaluateDownload(
        routeId: pkg.id,
        routeName: pkg.name,
        identity: identity,
        occupiedIdsOverride: occupied,
      );
      if (!decision.allowed) {
        if (!context.mounted) return;
        await showOfflineMapAccessGateway(context, decision: decision);
        return;
      }
    }
    await controller.download();
  }
}

class _EmptyCatalog extends StatelessWidget {
  const _EmptyCatalog();

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(HiqeoSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(HiqeoRadius.floating),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              HiqeoIcon(HiqeoIcons.mountain, color: colors.textPrimary),
              const SizedBox(width: HiqeoSpacing.md),
              Expanded(
                child: Text(
                  'Belum ada paket gunung',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: HiqeoSpacing.sm),
          Text(
            'Daftar paket gunung belum tersedia. Sambungkan ke internet lalu '
            'muat ulang untuk melihat peta yang bisa diunduh.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingCatalog extends StatelessWidget {
  const _LoadingCatalog();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: HiqeoSpacing.md),
        Text('Memuat katalog paket…', style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

class _CatalogError extends StatelessWidget {
  const _CatalogError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _Notice(
      title: 'Katalog paket tidak terbaca',
      body: message,
      onRetry: onRetry,
      isError: true,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.title,
    required this.body,
    this.onRetry,
    this.isError = false,
  });

  final String title;
  final String body;
  final VoidCallback? onRetry;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(HiqeoSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(HiqeoRadius.floating),
        border: Border.all(
          color: isError ? colors.warning : colors.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: isError ? colors.warningText : colors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            body,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (onRetry != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onRetry,
                child: const Text('Muat ulang'),
              ),
            ),
        ],
      ),
    );
  }
}

class _FooterNotes extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Ukuran akhir unduhan dapat sedikit berbeda dari perkiraan awal, '
          'tergantung detail kontur di area gunung.',
          style: style,
        ),
        const SizedBox(height: HiqeoSpacing.sm),
        Text(
          'Penyimpanan peta offline dibatasi agar memori perangkat tidak '
          'penuh. Peta yang sudah diunduh tidak diperbarui otomatis.',
          style: style,
        ),
        const SizedBox(height: HiqeoSpacing.sm),
        Text(
          'Mengunduh tanpa Wi-Fi akan memakai kuota data seluler. Atribusi '
          'Mapbox dan OpenStreetMap tetap ditampilkan saat memakai peta offline.',
          style: style,
        ),
      ],
    );
  }
}

String _formatDate(DateTime date) {
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1).replaceAll('.', ',')} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
  return '${(mb / 1024).toStringAsFixed(2).replaceAll('.', ',')} GB';
}
