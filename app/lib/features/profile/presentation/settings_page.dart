import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/config/hiqeo_api_config.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/utils/safe_url_launcher.dart';
import '../../../design/background/app_background.dart';
import '../../../design/gooey/gooey_switch.dart';
import '../../../design/layout.dart';
import '../../../design/theme_mode_controller.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/hiqeo_logo.dart';
import '../../../infrastructure/cache/hiqeo_media_cache_service.dart';
import '../../auth/application/account_controller.dart';
import '../../debug/glass_diagnostics_page.dart';
import '../../onboarding/permission_service.dart';
import '../application/body_metrics_store.dart';
import '../application/profile_privacy_service.dart';
import '../application/storage_settings_service.dart';

/// Ringkasan ukuran cache peta offline dan data sementara.
class CacheUsageSummary {
  const CacheUsageSummary({
    required this.mapCacheBytes,
    required this.tempCacheBytes,
  });

  final int mapCacheBytes;
  final int tempCacheBytes;

  String get mapLabel => _formatMegabytes(mapCacheBytes);
  String get tempLabel => _formatMegabytes(tempCacheBytes);

  static String _formatMegabytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb < 0.1) return '< 0,1 MB';
    if (mb >= 10 || (mb - mb.round()).abs() < 0.05) {
      return '${mb.round()} MB';
    }
    return '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
  }
}

/// Bagian Pengaturan berbentuk dropdown akordeon tunggal (maksimal 1 terbuka).
enum SettingsDropdownSection {
  privacyVisibility,
  theme,
  privacyPolicy,
  clearCache,
}

/// Halaman Pengaturan yang diakses dari Profil.
///
/// Berisi: Izin & baterai, serta 3 menu dropdown akordeon (Tema Aplikasi,
/// Kebijakan privasi, dan Hapus cache). Keluar, ganti akun, dan hapus akun
/// berada di halaman Akun agar tidak duplikat.
///
/// TIDAK ada sakelar efek kaca di Pengaturan. Pada build debug (atau
/// `--dart-define=ENABLE_GLASS_DIAGNOSTICS=true`), tekan lama label versi
/// aplikasi di bagian bawah untuk membuka layar diagnostik "Uji kaca".
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.accountController,
    this.themeController,
    this.permissionLoader,
    this.onOpenSystemSettings,
    this.onRequestBatteryException,
    this.cacheLoader,
    this.onClearCache,
    this.onClearAllLocalData,
    this.onOpenExternalUrl,
    this.onSaveStatsVisibility,
  });

  final AccountController? accountController;
  final ThemeModeController? themeController;
  final Future<PermissionReport> Function()? permissionLoader;
  final Future<bool> Function()? onOpenSystemSettings;
  final Future<bool> Function()? onRequestBatteryException;
  final Future<CacheUsageSummary> Function()? cacheLoader;
  final Future<void> Function()? onClearCache;
  final Future<void> Function()? onClearAllLocalData;
  final Future<bool> Function(String url)? onOpenExternalUrl;
  final Future<void> Function(ProfileStatsVisibility next)?
      onSaveStatsVisibility;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final ThemeModeController _theme;
  late final Listenable _settingsListenable;
  final BodyMetricsStore _bodyMetrics = BodyMetricsStore.instance;

  PermissionReport? _permissions;
  bool _permissionsLoading = true;

  CacheUsageSummary _cache = const CacheUsageSummary(
    mapCacheBytes: 0,
    tempCacheBytes: 0,
  );
  bool _cacheLoading = true;
  bool _clearingCache = false;
  bool _wifiOnlyDownload = true;
  ProfileStatsVisibility _statsVisibility = ProfileStatsVisibility.everyone;
  bool _savingPrivacy = false;
  SettingsDropdownSection? _expandedSection;

  void _toggleSection(SettingsDropdownSection section) {
    HapticFeedback.selectionClick();
    setState(() {
      _expandedSection = _expandedSection == section ? null : section;
    });
  }

  @override
  void initState() {
    super.initState();
    _theme = widget.themeController ?? ThemeModeController.instance;
    _settingsListenable = Listenable.merge(<Listenable>[_theme, _bodyMetrics]);
    unawaited(_bodyMetrics.load());
    unawaited(_loadPermissions());
    unawaited(_loadCacheUsage());
    unawaited(_loadWifiOnlySetting());
    unawaited(_loadStatsPrivacy());
  }

  Future<void> _loadStatsPrivacy() async {
    final cached = await ProfilePrivacyService.instance.loadCached();
    if (mounted && _statsVisibility != cached) {
      setState(() => _statsVisibility = cached);
    }
    final synced = await ProfilePrivacyService.instance.syncFromServer();
    if (mounted && _statsVisibility != synced) {
      setState(() => _statsVisibility = synced);
    }
  }

  Future<void> _onSelectStatsVisibility(ProfileStatsVisibility next) async {
    if (_savingPrivacy) return;
    unawaited(HapticFeedback.selectionClick());
    if (_expandedSection == SettingsDropdownSection.privacyVisibility) {
      setState(() => _expandedSection = null);
    }
    if (_statsVisibility == next) return;
    final previous = _statsVisibility;
    setState(() {
      _statsVisibility = next;
      _savingPrivacy = true;
    });
    try {
      if (widget.onSaveStatsVisibility != null) {
        await widget.onSaveStatsVisibility!(next);
      } else {
        await ProfilePrivacyService.instance.saveVisibility(next);
      }
      if (!mounted) return;
      setState(() => _savingPrivacy = false);
      _showNotice('Pengaturan privasi disimpan.');
    } catch (e) {
      debugPrint('SettingsPage save stats_visibility failed: $e');
      if (!mounted) return;
      setState(() {
        _statsVisibility = previous;
        _savingPrivacy = false;
      });
      _showNotice(
        'Gagal menyimpan pengaturan privasi. Periksa koneksi lalu coba lagi.',
      );
    }
  }

  Future<void> _loadWifiOnlySetting() async {
    final val = await StorageSettingsService.instance.loadSettings();
    if (!mounted) return;
    setState(() => _wifiOnlyDownload = val);
  }

  Future<void> _loadPermissions() async {
    setState(() => _permissionsLoading = true);
    try {
      final loader = widget.permissionLoader;
      final report = loader != null
          ? await loader()
          : await const PermissionService().check();
      if (!mounted) return;
      setState(() {
        _permissions = report;
        _permissionsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _permissions = const PermissionReport(
          notificationGranted: false,
          locationWhileInUse: false,
          locationAlways: false,
          locationServiceEnabled: false,
          preciseLocation: false,
          ignoringBatteryOptimizations: false,
          activityRecognitionGranted: false,
        );
        _permissionsLoading = false;
      });
    }
  }

  Future<void> _loadCacheUsage() async {
    setState(() => _cacheLoading = true);
    try {
      final loader = widget.cacheLoader;
      final summary =
          loader != null ? await loader() : await _computeDeviceCache();
      if (!mounted) return;
      setState(() {
        _cache = summary;
        _cacheLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _cacheLoading = false);
    }
  }

  static const List<String> _supportMediaCacheDirs = <String>[
    'hiqeo_media_cache_v1',
    'avatar_cache',
    'community_video_thumbs',
  ];

  Future<CacheUsageSummary> _computeDeviceCache() async {
    var tempBytes = 0;
    var mapBytes = 0;
    try {
      final tempDir = await getTemporaryDirectory();
      tempBytes = await _directorySizeBytes(tempDir);
    } catch (_) {
      tempBytes = 0;
    }
    try {
      final supportDir = await getApplicationSupportDirectory();
      final mapDir = Directory('${supportDir.path}/offline_maps');
      if (await mapDir.exists()) {
        mapBytes = await _directorySizeBytes(mapDir);
      }
      for (final subDirName in _supportMediaCacheDirs) {
        final subDir = Directory('${supportDir.path}/$subDirName');
        if (await subDir.exists()) {
          tempBytes += await _directorySizeBytes(subDir);
        }
      }
    } catch (_) {
      mapBytes = 0;
    }
    return CacheUsageSummary(
      mapCacheBytes: mapBytes,
      tempCacheBytes: tempBytes,
    );
  }

  Future<int> _directorySizeBytes(Directory dir) async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  Future<void> _handleOpenSystemSettings() async {
    final opener = widget.onOpenSystemSettings;
    if (opener != null) {
      await opener();
    } else {
      await const PermissionService().openSettings();
    }
    if (mounted) await _loadPermissions();
  }

  Future<void> _handleRequestBatteryException() async {
    final requester = widget.onRequestBatteryException;
    if (requester != null) {
      await requester();
    } else {
      await const PermissionService().requestIgnoreBatteryOptimization();
    }
    if (mounted) await _loadPermissions();
  }

  Future<void> _openExternalUrl(String url) async {
    final customOpener = widget.onOpenExternalUrl;
    var launched = false;
    if (customOpener != null) {
      launched = await customOpener(url);
    } else {
      try {
        final uri = Uri.tryParse(url);
        launched = uri != null ? await launchSafeExternalUrl(uri) : false;
      } catch (_) {
        launched = false;
      }
    }
    if (!mounted) return;
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      _showNotice('Tidak bisa membuka browser, tautan disalin');
    }
  }

  void _showNotice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmClearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bersihkan cache?'),
        content: const Text(
          'Tindakan ini hanya menghapus data peta sementara dan berkas '
          'cache. Riwayat pendakian yang tersimpan di HP ini tidak akan '
          'dihapus.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          TextButton(
            key: const ValueKey<String>('settings-confirm-clear-cache'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Bersihkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _clearingCache = true);
    try {
      final clearer = widget.onClearCache;
      if (clearer != null) {
        await clearer();
      } else {
        await _clearDeviceCacheFiles();
      }
      if (!mounted) return;
      setState(() {
        _cache = const CacheUsageSummary(
          mapCacheBytes: 0,
          tempCacheBytes: 0,
        );
        _clearingCache = false;
      });
      _showNotice('Cache peta dan data sementara berhasil dibersihkan.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _clearingCache = false);
      _showNotice('Gagal membersihkan sebagian cache perangkat.');
    }
  }

  Future<void> _clearDeviceCacheFiles() async {
    try {
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
    try {
      final supportDir = await getApplicationSupportDirectory();
      final mapDir = Directory('${supportDir.path}/offline_maps');
      if (await mapDir.exists()) {
        await mapDir.delete(recursive: true);
      }
      for (final subDirName in _supportMediaCacheDirs) {
        final subDir = Directory('${supportDir.path}/$subDirName');
        if (await subDir.exists()) {
          await subDir.delete(recursive: true);
        }
      }
    } catch (_) {}
    try {
      HiqeoMediaCacheService.instance.clearMemoryCache();
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}
  }

  void _openGlassDiagnostics() {
    if (!kEnableGlassDiagnostics) return;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(kGlassDiagnosticsRoute);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const GlassDiagnosticsPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);

    return AppBackground(
      page: AppBackgroundPage.pengaturan,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: const HiqeoBackButton(inAppBar: true),
          leadingWidth: HiqeoBackButton.appBarWidth,
          title: Text(
            'Pengaturan',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: _settingsListenable,
            builder: (context, _) {
              return RepaintBoundary(
                key: const ValueKey<String>('settings-scroll-boundary'),
                child: ListView(
                  clipBehavior: Clip.hardEdge,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    12,
                    16,
                    AppLayout.bottomInset(context),
                  ),
                  children: <Widget>[
                    // 1. Izin & baterai
                    _buildPermissionsAndBatterySection(theme, colors),
                    const SizedBox(height: 12),

                    // 2. Privasi (visibilitas statistik & riwayat)
                    _buildPrivacyVisibilitySection(theme, colors),
                    const SizedBox(height: 12),

                    // 3. Tema (dropdown)
                    _buildThemeSection(theme, colors),
                    const SizedBox(height: 12),

                    // 4. Kebijakan privasi (dropdown)
                    _buildPrivacyPolicySection(theme, colors),
                    const SizedBox(height: 12),

                    // 5. Hapus cache (dropdown)
                    _buildClearCacheSection(theme, colors),

                    const SizedBox(height: 24),
                    Center(
                      child: GestureDetector(
                        key: const ValueKey<String>('settings-app-version'),
                        onLongPress: kEnableGlassDiagnostics
                            ? _openGlassDiagnostics
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const HiqeoLogo(size: 18),
                              const SizedBox(width: 8),
                              Text(
                                'Hiqeo v1.0.0',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPermissionsAndBatterySection(
    ThemeData theme,
    HiqeoColors colors,
  ) {
    final report = _permissions;
    final String locationLabel;
    if (_permissionsLoading || report == null) {
      locationLabel = 'Memeriksa…';
    } else if (report.locationAlways) {
      locationLabel = 'Selalu';
    } else if (report.locationWhileInUse) {
      locationLabel = 'Saat digunakan';
    } else {
      locationLabel = 'Belum diizinkan';
    }

    final notificationLabel = _permissionsLoading || report == null
        ? 'Memeriksa…'
        : (report.notificationGranted ? 'Aktif' : 'Belum diizinkan');
    final activityLabel = _permissionsLoading || report == null
        ? 'Memeriksa…'
        : (report.activityRecognitionGranted ? 'Aktif' : 'Belum diizinkan');
    final batteryLabel = _permissionsLoading || report == null
        ? 'Memeriksa…'
        : (report.ignoringBatteryOptimizations
            ? 'Tidak dibatasi'
            : 'Dibatasi sistem');

    final anyPermissionMissing = report == null ||
        !report.locationAlways ||
        !report.notificationGranted ||
        !report.activityRecognitionGranted;

    return _SectionCard(
      key: const ValueKey<String>('settings-section-permissions'),
      title: 'Izin & baterai',
      subtitle: 'Status akses latar belakang dan sensor pendakian',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _StatusRow(label: 'Lokasi', value: locationLabel),
          const SizedBox(height: 8),
          _StatusRow(label: 'Notifikasi', value: notificationLabel),
          const SizedBox(height: 8),
          _StatusRow(label: 'Sensor aktivitas fisik', value: activityLabel),
          if (anyPermissionMissing) ...<Widget>[
            const SizedBox(height: 12),
            HiqeoButton(
              key: const ValueKey<String>('settings-open-system-permissions'),
              label: 'Buka pengaturan sistem',
              variant: HiqeoButtonVariant.secondary,
              onPressed: _handleOpenSystemSettings,
            ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1),
          ),
          _StatusRow(label: 'Optimasi baterai', value: batteryLabel),
          const SizedBox(height: 4),
          Text(
            report?.ignoringBatteryOptimizations == true
                ? 'Aplikasi diizinkan berjalan di latar belakang tanpa dibatasi sistem.'
                : 'Sistem dapat menghentikan pelacakan saat layar mati jika optimasi baterai aktif.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          HiqeoButton(
            key: const ValueKey<String>(
              'settings-request-battery-optimization',
            ),
            label: 'Minta pengecualian optimasi baterai',
            variant: HiqeoButtonVariant.secondary,
            onPressed: _handleRequestBatteryException,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1),
          ),
          _StatusRow(
            label: 'Data fisik (kalori & langkah)',
            value:
                '${_bodyMetrics.effectiveWeightKg.round()} kg · ${_bodyMetrics.effectiveHeightCm.round()} cm',
          ),
          const SizedBox(height: 8),
          HiqeoButton(
            key: const ValueKey<String>('settings-edit-body-metrics'),
            label: 'Ubah berat & tinggi badan',
            variant: HiqeoButtonVariant.secondary,
            onPressed: () => unawaited(
              showBodyMetricsDialog(context, store: _bodyMetrics),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrivacyVisibilitySection(
    ThemeData theme,
    HiqeoColors colors,
  ) {
    return _PrivacyVisibilityDropdownCard(
      key: const ValueKey<String>('settings-section-privacy-visibility'),
      activeVisibility: _statsVisibility,
      expanded: _expandedSection == SettingsDropdownSection.privacyVisibility,
      saving: _savingPrivacy,
      onToggle: () => _toggleSection(SettingsDropdownSection.privacyVisibility),
      onSelect: (next) => unawaited(_onSelectStatsVisibility(next)),
    );
  }

  Widget _buildThemeSection(ThemeData theme, HiqeoColors colors) {
    final isDark = _theme.mode == ThemeMode.dark;
    return _SettingsAccordionCard(
      key: const ValueKey<String>('settings-section-theme'),
      headerKey: const ValueKey<String>('settings-dropdown-theme'),
      chevronKey: const ValueKey<String>('settings-chevron-theme'),
      icon: LucideIcons.palette,
      title: 'Tema Aplikasi',
      subtitle: isDark ? 'Obsidian (Gelap)' : 'Alpine Frost (Terang)',
      expanded: _expandedSection == SettingsDropdownSection.theme,
      onToggle: () => _toggleSection(SettingsDropdownSection.theme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Ketuk untuk beralih antara Alpine Frost dan Obsidian secara langsung.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          _AnimatedThemeTogglePill(
            isDark: isDark,
            onSelectLight: () => unawaited(_theme.setMode(ThemeMode.light)),
            onSelectDark: () => unawaited(_theme.setMode(ThemeMode.dark)),
          ),
        ],
      ),
    );
  }

  Widget _buildPrivacyPolicySection(ThemeData theme, HiqeoColors colors) {
    return _SettingsAccordionCard(
      key: const ValueKey<String>('settings-section-privacy'),
      headerKey: const ValueKey<String>('settings-dropdown-privacy'),
      chevronKey: const ValueKey<String>('settings-chevron-privacy'),
      icon: LucideIcons.shieldCheck,
      title: 'Kebijakan privasi',
      subtitle: 'Penyimpanan lokal & kendali data',
      expanded: _expandedSection == SettingsDropdownSection.privacyPolicy,
      onToggle: () => _toggleSection(SettingsDropdownSection.privacyPolicy),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _PrivacyPoint(
            text:
                'Jejak pendakian, statistik, dan peta offline tersimpan lokal di HP ini.',
          ),
          const SizedBox(height: 6),
          const _PrivacyPoint(
            text:
                'Koordinat SOS darurat hanya dibagikan saat kamu menggeser pemicu SOS ke kontak darurat dan pendaki terdekat (radius 5 km).',
          ),
          const SizedBox(height: 6),
          const _PrivacyPoint(
            text:
                'Keluar, ganti akun, dan hapus data akun tersedia penuh melalui halaman Akun.',
          ),
          const SizedBox(height: 12),
          HiqeoButton(
            key: const ValueKey<String>('settings-open-privacy-policy'),
            label: 'Buka kebijakan privasi lengkap',
            variant: HiqeoButtonVariant.secondary,
            onPressed: () => unawaited(_openExternalUrl(kPrivacyPolicyUrl)),
          ),
        ],
      ),
    );
  }

  Widget _buildClearCacheSection(ThemeData theme, HiqeoColors colors) {
    final usageText = _cacheLoading
        ? 'Menghitung ukuran cache…'
        : 'Cache peta: ${_cache.mapLabel}, Data sementara: ${_cache.tempLabel}';

    return _SettingsAccordionCard(
      key: const ValueKey<String>('settings-section-cache'),
      headerKey: const ValueKey<String>('settings-dropdown-cache'),
      chevronKey: const ValueKey<String>('settings-chevron-cache'),
      icon: Icons.cleaning_services_outlined,
      title: 'Hapus cache',
      subtitle: usageText,
      expanded: _expandedSection == SettingsDropdownSection.clearCache,
      onToggle: () => _toggleSection(SettingsDropdownSection.clearCache),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _StatusRow(
            label: 'Cache peta offline',
            value: _cacheLoading ? 'Menghitung…' : _cache.mapLabel,
          ),
          const SizedBox(height: 6),
          _StatusRow(
            label: 'Data sementara',
            value: _cacheLoading ? 'Menghitung…' : _cache.tempLabel,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1),
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Unduh hanya lewat Wi-Fi',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Hemat kuota data seluler saat mengunduh paket peta offline',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              GooeySwitch(
                key: const ValueKey<String>('settings-wifi-only-switch'),
                value: _wifiOnlyDownload,
                semanticsLabel: 'Unduh hanya lewat Wi-Fi',
                onChanged: (val) async {
                  setState(() => _wifiOnlyDownload = val);
                  await StorageSettingsService.instance
                      .setWifiOnlyDownload(val);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(color: colors.hairline, height: 1),
          const SizedBox(height: 12),
          Text(
            'Membersihkan cache hanya menghapus data peta sementara dan berkas '
            'cache, tanpa menghapus riwayat pendakian di HP ini.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          HiqeoButton(
            key: const ValueKey<String>('settings-clear-cache-button'),
            label: _clearingCache ? 'Membersihkan…' : 'Hapus Cache',
            variant: HiqeoButtonVariant.secondary,
            onPressed: _clearingCache ? null : _confirmClearCache,
          ),
        ],
      ),
    );
  }
}

IconData _privacyIconFor(ProfileStatsVisibility value) => switch (value) {
      ProfileStatsVisibility.everyone => LucideIcons.globe,
      ProfileStatsVisibility.friends => LucideIcons.users,
      ProfileStatsVisibility.none => LucideIcons.lock,
    };

class _PrivacyVisibilityDropdownCard extends StatelessWidget {
  const _PrivacyVisibilityDropdownCard({
    super.key,
    required this.activeVisibility,
    required this.expanded,
    required this.saving,
    required this.onToggle,
    required this.onSelect,
  });

  final ProfileStatsVisibility activeVisibility;
  final bool expanded;
  final bool saving;
  final VoidCallback onToggle;
  final ValueChanged<ProfileStatsVisibility> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);

    return RepaintBoundary(
      child: HiqeoTelemetrySurface(
        borderRadius: 24,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              button: true,
              expanded: expanded,
              label:
                  'Visibilitas Statistik & Riwayat, ${activeVisibility.label}',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey<String>(
                    'settings-privacy-dropdown-trigger',
                  ),
                  borderRadius: BorderRadius.circular(24),
                  onTap: onToggle,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: <Widget>[
                          ExcludeSemantics(
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                _privacyIconFor(activeVisibility),
                                size: 18,
                                color: colors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  'Visibilitas Statistik & Riwayat',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  activeVisibility.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (saving)
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.primary,
                              ),
                            )
                          else
                            AnimatedRotation(
                              key: const ValueKey<String>(
                                'settings-chevron-privacy-visibility',
                              ),
                              turns: expanded ? 0.5 : 0.0,
                              duration: duration,
                              curve: Curves.easeInOutCubic,
                              child: Icon(
                                LucideIcons.chevronDown,
                                size: 20,
                                color: colors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ClipRect(
              child: AnimatedSize(
                duration: duration,
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                child: expanded
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Divider(color: colors.hairline, height: 1),
                            const SizedBox(height: 10),
                            for (var i = 0;
                                i < ProfileStatsVisibility.values.length;
                                i++) ...<Widget>[
                              () {
                                final option = ProfileStatsVisibility.values[i];
                                final selected = activeVisibility == option;
                                return Semantics(
                                  button: true,
                                  selected: selected,
                                  label:
                                      '${option.label}: ${option.description}',
                                  child: Material(
                                    color: selected
                                        ? colors.primary.withValues(alpha: 0.10)
                                        : Colors.transparent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      side: BorderSide(
                                        color: selected
                                            ? colors.primary
                                            : Colors.transparent,
                                        width: 1.2,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      key: ValueKey<String>(
                                        'settings-privacy-${option.dbValue}',
                                      ),
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: saving
                                          ? null
                                          : () => onSelect(option),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: 48,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          child: Row(
                                            children: <Widget>[
                                              Icon(
                                                _privacyIconFor(option),
                                                size: 17,
                                                color: selected
                                                    ? colors.primary
                                                    : colors.textSecondary,
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: <Widget>[
                                                    Text(
                                                      option.label,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: theme
                                                          .textTheme.bodyMedium
                                                          ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            colors.textPrimary,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      option.description,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: theme
                                                          .textTheme.bodySmall
                                                          ?.copyWith(
                                                        color: colors
                                                            .textSecondary,
                                                        height: 1.3,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              if (selected) ...<Widget>[
                                                const SizedBox(width: 8),
                                                Icon(
                                                  LucideIcons.check,
                                                  size: 17,
                                                  color: colors.primary,
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }(),
                              if (i < ProfileStatsVisibility.values.length - 1)
                                const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedThemeTogglePill extends StatelessWidget {
  const _AnimatedThemeTogglePill({
    required this.isDark,
    required this.onSelectLight,
    required this.onSelectDark,
  });

  final bool isDark;
  final VoidCallback onSelectLight;
  final VoidCallback onSelectDark;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 280);
    return Container(
      key: const ValueKey<String>('settings-theme-toggle'),
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.secondary.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(HiqeoRadius.pill),
        border: Border.all(color: colors.hairline),
      ),
      child: Stack(
        children: <Widget>[
          AnimatedAlign(
            alignment: isDark ? Alignment.centerRight : Alignment.centerLeft,
            duration: duration,
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                ),
              ),
            ),
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  button: true,
                  selected: !isDark,
                  label: 'Alpine Frost (Terang)',
                  child: GestureDetector(
                    key: const ValueKey<String>('settings-theme-light'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onSelectLight,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            LucideIcons.sun,
                            size: 16,
                            color: !isDark
                                ? colors.onPrimary
                                : colors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Alpine Frost',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: !isDark
                                    ? colors.onPrimary
                                    : colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: isDark,
                  label: 'Obsidian (Gelap)',
                  child: GestureDetector(
                    key: const ValueKey<String>('settings-theme-dark'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onSelectDark,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            LucideIcons.moon,
                            size: 16,
                            color: isDark
                                ? colors.onPrimary
                                : colors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Obsidian',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? colors.onPrimary
                                    : colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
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

class _SettingsAccordionCard extends StatelessWidget {
  const _SettingsAccordionCard({
    super.key,
    required this.headerKey,
    required this.chevronKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final Key headerKey;
  final Key chevronKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);

    return RepaintBoundary(
      child: HiqeoTelemetrySurface(
        borderRadius: 24,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              button: true,
              expanded: expanded,
              label: '$title, $subtitle',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: headerKey,
                  borderRadius: BorderRadius.circular(24),
                  onTap: onToggle,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: <Widget>[
                          ExcludeSemantics(
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                icon,
                                size: 18,
                                color: colors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          AnimatedRotation(
                            key: chevronKey,
                            turns: expanded ? 0.5 : 0.0,
                            duration: duration,
                            curve: Curves.easeInOutCubic,
                            child: Icon(
                              LucideIcons.chevronDown,
                              size: 20,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ClipRect(
              child: duration == Duration.zero
                  ? (expanded
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Divider(color: colors.hairline, height: 1),
                              const SizedBox(height: 12),
                              child,
                            ],
                          ),
                        )
                      : const SizedBox.shrink())
                  : AnimatedSize(
                      duration: duration,
                      curve: Curves.easeInOutCubic,
                      alignment: Alignment.topCenter,
                      child: expanded
                          ? _AccordionReveal(
                              duration: duration,
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Divider(color: colors.hairline, height: 1),
                                    const SizedBox(height: 12),
                                    child,
                                  ],
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccordionReveal extends StatelessWidget {
  const _AccordionReveal({required this.duration, required this.child});

  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: duration,
      curve: Curves.easeInOutCubic,
      builder: (context, opacity, inner) =>
          opacity >= 1.0 ? inner! : Opacity(opacity: opacity, child: inner),
      child: child,
    );
  }
}

class _PrivacyPoint extends StatelessWidget {
  const _PrivacyPoint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 6, right: 8),
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: colors.textSecondary,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return HiqeoTelemetrySurface(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
