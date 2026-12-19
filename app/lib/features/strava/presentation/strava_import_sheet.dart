import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/utils/safe_url_launcher.dart';
import '../../../design/tokens.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/plus_dependencies.dart';
import '../../plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import '../../tracking/domain/tracking_session.dart';
import '../application/strava_import_service.dart';

Future<TrackingSession?> showStravaImportSheet(
  BuildContext context, {
  DriftTrackingRepository? repository,
}) {
  return showModalBottomSheet<TrackingSession?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _StravaImportSheet(repository: repository),
  );
}

class _StravaImportSheet extends StatefulWidget {
  const _StravaImportSheet({this.repository});

  final DriftTrackingRepository? repository;

  @override
  State<_StravaImportSheet> createState() => _StravaImportSheetState();
}

class _StravaImportSheetState extends State<_StravaImportSheet> {
  static const Color _stravaAccent = Color(0xFFC23800);

  StravaQuotaStatus? _quota;
  List<StravaRemoteActivitySummary> _remoteActivities =
      const <StravaRemoteActivitySummary>[];
  bool _loadingStatus = true;
  bool _busy = false;
  bool _loadingActivities = false;
  String? _error;
  TrackingSession? _importedSession;
  bool _duplicateImport = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStatus());
  }

  bool get _hasPlus {
    final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
    return plus.hasPlus;
  }

  Future<void> _refreshStatus() async {
    setState(() {
      _loadingStatus = true;
      _error = null;
    });
    final status = await StravaImportService.instance.fetchStatus(
      hasPlus: _hasPlus,
    );
    if (!mounted) return;
    setState(() {
      _quota = status;
      _loadingStatus = false;
    });
    if (status.oauthConfigured && status.oauthConnected) {
      unawaited(_loadRemoteActivities());
    }
  }

  Future<void> _loadRemoteActivities() async {
    setState(() {
      _loadingActivities = true;
      _error = null;
    });
    try {
      final list = await StravaImportService.instance.fetchRemoteActivities();
      if (!mounted) return;
      setState(() {
        _remoteActivities = list;
        _loadingActivities = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingActivities = false;
        _error = 'Daftar aktivitas akun Strava belum dapat dimuat.';
      });
    }
  }

  Future<void> _pickAndImportFile() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _importedSession = null;
    });
    try {
      final outcome = await StravaImportService.instance.pickAndImportFile(
        hasPlus: _hasPlus,
        repositoryOverride: widget.repository,
      );
      if (!mounted) return;
      _handleOutcome(outcome);
    } finally {
      if (mounted && _busy) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _connectStravaOAuth() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final authUrl = await StravaImportService.instance.getOAuthAuthorizeUrl();
      if (!mounted) return;
      if (authUrl == null || authUrl.isEmpty) {
        setState(() {
          _busy = false;
          _error = 'Tautan otorisasi Strava tidak tersedia.';
        });
        return;
      }
      await launchSafeExternalUrl(Uri.parse(authUrl));
      if (!mounted) return;
      setState(() => _busy = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Koneksi Strava OAuth di server belum aktif. Gunakan impor file .gpx, .tcx, atau .fit.';
      });
    }
  }

  Future<void> _importRemoteActivity(StravaRemoteActivitySummary item) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _importedSession = null;
    });
    try {
      final outcome = await StravaImportService.instance.importRemoteActivity(
        activityId: item.activityId,
        hasPlus: _hasPlus,
        repositoryOverride: widget.repository,
      );
      if (!mounted) return;
      _handleOutcome(outcome);
    } finally {
      if (mounted && _busy) {
        setState(() => _busy = false);
      }
    }
  }

  void _handleOutcome(StravaImportOutcome outcome) {
    switch (outcome) {
      case StravaImportSuccess(:final session, :final quota, :final duplicate):
        setState(() {
          _busy = false;
          _quota = quota;
          _importedSession = session;
          _duplicateImport = duplicate;
          _error = null;
        });
      case StravaImportQuotaExceeded(:final quota, :final message):
        setState(() {
          _busy = false;
          _quota = quota;
        });
        final notice = message ??
            'Kuota impor Strava paket Gratis (maksimal 3x) telah habis. Tingkatkan ke Hiqeo Plus untuk impor tanpa batas.';
        final hostContext = Navigator.of(context, rootNavigator: true).context;
        Navigator.of(context).pop();
        unawaited(
          showPikoPlusFeatureGateway(
            hostContext,
            featureName: 'Impor Strava Tanpa Batas',
            featureSummary: notice,
          ),
        );
      case StravaImportCancelled():
        setState(() => _busy = false);
      case StravaImportError(:final message):
        setState(() {
          _busy = false;
          _error = message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final quota = _quota;

    return Container(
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
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _stravaAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    LucideIcons.activity,
                    size: 19,
                    color: _stravaAccent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Impor Riwayat Strava',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: prism.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Simpan ke Riwayat dan buat Kartu Pendakian',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: prism.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Kuota status pill
            if (_loadingStatus)
              const LinearProgressIndicator(minHeight: 2)
            else if (quota != null)
              Container(
                key: const ValueKey<String>('strava-quota-banner'),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: prism.cardSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: prism.cardBorderSubtle),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      quota.isUnlimited ? LucideIcons.infinity : LucideIcons.gauge,
                      size: 16,
                      color: quota.isLimitReached ? prism.crimson : _stravaAccent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        quota.isUnlimited
                            ? 'Hiqeo Plus aktif: Impor riwayat Strava tanpa batas'
                            : 'Kuota Paket Gratis: tersisa ${quota.remaining ?? 0} dari ${StravaQuotaStatus.freeLimit} impor',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: quota.isLimitReached
                              ? prism.crimson
                              : prism.textPrimary,
                        ),
                      ),
                    ),
                    if (quota.isLimitReached)
                      TextButton(
                        onPressed: () {
                          final hostContext =
                              Navigator.of(context, rootNavigator: true)
                                  .context;
                          Navigator.of(context).pop();
                          unawaited(
                            showPikoPlusFeatureGateway(
                              hostContext,
                              featureName: 'Impor Strava Tanpa Batas',
                              featureSummary:
                                  'Kuota impor Strava paket Gratis (3x) sudah habis. Tingkatkan ke Hiqeo Plus untuk impor tanpa batas.',
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Upgrade'),
                      ),
                  ],
                ),
              ),

            const SizedBox(height: 14),

            // File Import CTA (.gpx, .tcx, .fit)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: FilledButton.icon(
                key: const ValueKey<String>('strava-import-file-button'),
                onPressed: _busy ? null : () => unawaited(_pickAndImportFile()),
                style: FilledButton.styleFrom(
                  backgroundColor: _stravaAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.upload, size: 18),
                label: Text(
                  _busy
                      ? 'Mengimpor...'
                      : 'Pilih File Ekspor Strava (.gpx, .tcx, .fit)',
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Ekspor aktivitas dari Strava (.gpx / .tcx / .fit), lalu pilih filenya di sini. Data tidak memengaruhi validasi leaderboard Hiqeo.',
              style: TextStyle(
                fontSize: 11.5,
                color: prism.textSecondary,
                height: 1.35,
              ),
            ),

            if (quota != null && quota.oauthConfigured) ...<Widget>[
              const SizedBox(height: 14),
              if (!quota.oauthConnected)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => unawaited(_connectStravaOAuth()),
                  icon: const Icon(LucideIcons.link, size: 16),
                  label: const Text('Hubungkan Akun Strava (OAuth)'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                )
              else ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Terhubung: ${quota.athleteName ?? 'Atlet Strava'}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: prism.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _loadingActivities
                          ? null
                          : () => unawaited(_loadRemoteActivities()),
                      child: const Text('Muat ulang'),
                    ),
                  ],
                ),
                if (_loadingActivities)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_remoteActivities.isEmpty)
                  Text(
                    'Belum ada aktivitas terbaru di akun Strava.',
                    style: TextStyle(fontSize: 12, color: prism.textSecondary),
                  )
                else
                  for (final act in _remoteActivities.take(5))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        act.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: prism.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${(act.distanceM / 1000).toStringAsFixed(1)} km · +${act.elevationGainM.round()} m',
                        style: TextStyle(
                          fontSize: 12,
                          color: prism.textSecondary,
                        ),
                      ),
                      trailing: TextButton(
                        onPressed:
                            _busy ? null : () => unawaited(_importRemoteActivity(act)),
                        child: const Text('Impor'),
                      ),
                    ),
              ],
            ],

            if (_error != null) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: prism.crimson.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: prism.crimson.withValues(alpha: 0.35)),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: prism.crimson,
                  ),
                ),
              ),
            ],

            if (_importedSession != null) ...<Widget>[
              const SizedBox(height: 14),
              Container(
                key: const ValueKey<String>('strava-import-success-card'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: prism.cardSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: prism.cardBorderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      _duplicateImport
                          ? 'Aktivitas sudah ada di Riwayat'
                          : 'Berhasil diimpor ke Riwayat!',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_importedSession!.trailName ?? 'Aktivitas Strava'} · '
                      '${(_importedSession!.distanceM / 1000).toStringAsFixed(1)} km',
                      style: TextStyle(
                        fontSize: 13,
                        color: prism.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                Navigator.of(context).pop(_importedSession),
                            child: const Text('Lihat Riwayat'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              final session = _importedSession!;
                              final router = GoRouter.maybeOf(context);
                              Navigator.of(context).pop(session);
                              if (router != null) {
                                unawaited(
                                  router.push(
                                    '/kartu?sesi=${Uri.encodeComponent(session.id)}',
                                  ),
                                );
                              }
                            },
                            child: const Text('Buat Kartu'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
