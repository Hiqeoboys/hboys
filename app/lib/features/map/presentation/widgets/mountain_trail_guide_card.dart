import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../../core/utils/safe_url_launcher.dart';
import '../../../../design/tokens.dart';
import '../../domain/map_package.dart';
import '../../domain/mountain_trail_guide.dart';

/// Bagian inline "INFORMASI JALUR" bergaya Open Canvas High-Tech & Sporty
/// pada halaman Detail Gunung (tanpa kotak border/tonal surface pembungkus).
class MountainTrailGuideCard extends StatefulWidget {
  const MountainTrailGuideCard({
    super.key,
    required this.guide,
    this.isLoading = false,
    this.onLaunchUrl,
    this.availableTrails = const <MapTrail>[],
    this.selectedTrailId,
    this.onSelectTrail,
  });

  final MountainTrailGuide guide;
  final bool isLoading;
  final Future<bool> Function(Uri uri)? onLaunchUrl;
  final List<MapTrail> availableTrails;
  final String? selectedTrailId;
  final ValueChanged<MapTrail>? onSelectTrail;

  @override
  State<MountainTrailGuideCard> createState() => _MountainTrailGuideCardState();
}

class _MountainTrailGuideCardState extends State<MountainTrailGuideCard> {
  bool _waypointsExpanded = false;

  @override
  void didUpdateWidget(MountainTrailGuideCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.guide.trailId != oldWidget.guide.trailId) {
      _waypointsExpanded = false;
    }
  }

  List<String> _orderedStopSequence(MountainTrailGuide guide) {
    final names = guide.waypointNames;
    if (names.isEmpty) {
      if (guide.distanceKm != null ||
          guide.maxElevationM != null ||
          guide.elevationGainM != null) {
        return const <String>['Basecamp', 'Puncak'];
      }
      return const <String>[];
    }
    final firstLower = names.first.toLowerCase();
    final startsAtBasecamp = firstLower.contains('basecamp') ||
        firstLower.contains('gerbang') ||
        firstLower.contains('pintu');
    if (startsAtBasecamp) {
      return names;
    }
    return <String>['Basecamp', ...names];
  }

  /// Mendeteksi apakah pos memiliki sumber air dari nama pos atau info sumber air.
  bool _stopHasWaterSource(String stopName, String? waterSourceInfo) {
    final lower = stopName.toLowerCase();
    const directHints = <String>[
      'air',
      'mata air',
      'sumber',
      'sungai',
      'kali',
      'sendang',
      'danau',
      'ranu',
      'telaga',
      'curug',
      'cibereum',
      'kalimati',
      'kandang badak',
      'segar',
    ];
    for (final hint in directHints) {
      if (lower.contains(hint)) return true;
    }
    final info = waterSourceInfo?.toLowerCase().trim() ?? '';
    if (info.isEmpty) return false;
    // Cocokkan nomor pos (mis. "pos 2", "pos 3") atau nama spesifik yang disebut di waterSourceInfo.
    final posMatch = RegExp(r'pos\s*(\d+)').firstMatch(lower);
    if (posMatch != null) {
      final numToken = posMatch.group(1)!;
      if (RegExp('pos\\s*$numToken\\b').hasMatch(info)) return true;
    }
    final cleanTokens = lower
        .split(RegExp(r'[\s/\-,]+'))
        .where((w) => w.length >= 4 && w != 'basecamp' && w != 'puncak');
    for (final token in cleanTokens) {
      if (info.contains(token)) return true;
    }
    return false;
  }

  int _difficultyBarCount(MountainTrailGuide guide) {
    switch (guide.difficultyLevel) {
      case 'pemula':
        return 1;
      case 'menengah':
        final gain = guide.elevationGainM ?? 0;
        return gain >= 1100 ? 3 : 2;
      case 'mahir':
        return 4;
    }
    if (guide.beginnerFriendly == true) return 1;
    final gain = guide.elevationGainM ?? 0;
    if (gain >= 1400) return 4;
    if (gain >= 900) return 3;
    if (gain >= 450) return 2;
    return 1;
  }

  String _formatBookingLinkText(String? rawLabel) {
    final trimmed = rawLabel?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return 'Booking Online Resmi';
    }
    if (trimmed.toLowerCase().startsWith('booking')) {
      return trimmed;
    }
    return 'Booking Online $trimmed';
  }

  Future<void> _openBookingUrl(String rawUrl) async {
    unawaited(HapticFeedback.selectionClick());
    final uri = Uri.tryParse(rawUrl.trim());
    final launcher = widget.onLaunchUrl ?? launchSafeExternalUrl;
    var opened = false;
    final isSafeHttps = uri != null &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
    if (isSafeHttps) {
      try {
        opened = await launcher(uri);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tautan resmi belum bisa dibuka di perangkat ini.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final guide = widget.guide;
    final hairline = colors.hairline;
    final statusDotColor = switch (guide.trailStatus) {
      'closed' => colors.warning,
      'restricted' => HiqeoAnalyticsColors.of(context).zoneClimb,
      _ => colors.success,
    };
    final statusTextColor = prism.textPrimary;

    final difficultyBars = _difficultyBarCount(guide);
    final difficultyText = guide.difficultyLabel ??
        switch (difficultyBars) {
          1 => 'Pemula',
          2 => 'Menengah',
          3 => 'Menengah+',
          _ => 'Mahir',
        };
    final difficultyColor = prism.textPrimary;

    final guidePolicyText = guide.guidePolicyShortLabel ?? 'Opsional';
    final guidePolicyColor = prism.textPrimary;
    final ticketTypeText = guide.bookingTypeShortLabel ?? 'Di Lokasi';

    final hasHtmBlock = guide.htmEstimate != null ||
        guide.htmNote != null ||
        guide.bookingUrl != null;
    final hasRequirements = guide.requirements.isNotEmpty;
    final hasFieldConditions = guide.hasFieldNotesSection;
    final stops = _orderedStopSequence(guide);
    final hasFooter = guide.verifiedAtUtc != null || !guide.hasAdminCuration;

    final sections = <Widget>[];

    if (guide.trailStatusNote != null) {
      sections.add(
        Padding(
          key: const ValueKey<String>('guide-status-note-banner'),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: statusDotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  guide.trailStatusNote!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: prism.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Metadata 3 kolom: Tingkat Kesulitan (4-bar visual) | Pemandu | Tiket
    sections.add(
      Padding(
        key: const ValueKey<String>('guide-metadata-strip'),
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                flex: 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      'TINGKAT',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: prism.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        _DifficultySignalBars(
                          key: const ValueKey<String>(
                            'guide-difficulty-4bars',
                          ),
                          level: difficultyBars,
                          activeColor: difficultyColor,
                          inactiveColor: hairline,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            difficultyText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: difficultyColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              VerticalDivider(width: 18, thickness: 0.75, color: hairline),
              Expanded(
                flex: 9,
                child: _MetadataColumn(
                  label: 'PEMANDU',
                  value: guidePolicyText,
                  valueColor: guidePolicyColor,
                  prism: prism,
                ),
              ),
              VerticalDivider(width: 18, thickness: 0.75, color: hairline),
              Expanded(
                flex: 9,
                child: _MetadataColumn(
                  label: 'TIKET',
                  value: ticketTypeText,
                  valueColor: prism.textPrimary,
                  prism: prism,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (hasHtmBlock) {
      final linkColor = prism.textPrimary;
      final normalizedHtm = guide.htmEstimate != null
          ? normalizeHtmEstimate(guide.htmEstimate!)
          : null;
      sections.add(
        Padding(
          key: const ValueKey<String>('guide-htm-section'),
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _BlockOverline(label: 'ESTIMASI HTM', color: prism.textSecondary),
              if (normalizedHtm != null && normalizedHtm.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  normalizedHtm,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    height: 1.2,
                    color: prism.textPrimary,
                    fontFeatures: const <ui.FontFeature>[
                      ui.FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Estimasi, dapat berubah sewaktu-waktu',
                  style: TextStyle(
                    fontSize: 12,
                    color: prism.textSecondary,
                  ),
                ),
              ],
              if (guide.htmNote != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  guide.htmNote!,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: prism.textSecondary,
                  ),
                ),
              ],
              if (guide.bookingUrl != null) ...<Widget>[
                const SizedBox(height: 12),
                Material(
                  color: Colors.transparent,
                  shape: StadiumBorder(
                    side: BorderSide(color: linkColor.withValues(alpha: 0.5)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey<String>('mountain-info-booking-button'),
                    onTap: () => unawaited(_openBookingUrl(guide.bookingUrl!)),
                    customBorder: const StadiumBorder(),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                _formatBookingLinkText(guide.bookingLabel),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: linkColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              LucideIcons.arrowUpRight,
                              size: 16,
                              color: linkColor,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (hasRequirements) {
      sections.add(
        Padding(
          key: const ValueKey<String>('guide-requirements-section'),
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _BlockOverline(label: 'SYARAT UTAMA', color: prism.textSecondary),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: guide.requirements
                    .map(
                      (req) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: hairline, width: 0.9),
                        ),
                        child: Text(
                          req,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: prism.textPrimary,
                          ),
                        ),
                      ),
                    )
                    .toList(growable: false),
              ),
            ],
          ),
        ),
      );
    }

    if (hasFieldConditions) {
      final fieldItems = <Widget>[];
      if (guide.waterSourceInfo != null) {
        fieldItems.add(
          _FieldConditionRow(
            icon: LucideIcons.droplets,
            iconColor: prism.accentTeal,
            title: 'Sumber Air',
            body: guide.waterSourceInfo!,
            prism: prism,
          ),
        );
      }
      if (guide.facilitiesInfo != null) {
        fieldItems.add(
          _FieldConditionRow(
            icon: LucideIcons.tent,
            iconColor: prism.textPrimary,
            title: 'Fasilitas & Basecamp',
            body: guide.facilitiesInfo!,
            prism: prism,
          ),
        );
      }
      if (guide.safetyNotes != null) {
        fieldItems.add(
          _FieldConditionRow(
            key: const ValueKey<String>('guide-safety-callout'),
            icon: LucideIcons.triangleAlert,
            iconColor: colors.warningText,
            title: 'Catatan Keselamatan',
            titleColor: prism.textPrimary,
            body: guide.safetyNotes!,
            prism: prism,
          ),
        );
      }

      sections.add(
        Padding(
          key: const ValueKey<String>('guide-field-conditions-section'),
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _BlockOverline(
                label: 'KONDISI LAPANGAN',
                color: prism.textSecondary,
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < fieldItems.length; i++) ...<Widget>[
                fieldItems[i],
                if (i < fieldItems.length - 1) const SizedBox(height: 14),
              ],
            ],
          ),
        ),
      );
    }

    // Timeline vertikal Daftar Pos Jalur (dapat dibuka-tutup + penanda sumber air)
    if (stops.isNotEmpty) {
      sections.add(
        Column(
          key: const ValueKey<String>('guide-waypoints-accordion'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey<String>('guide-waypoints-toggle'),
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  setState(() => _waypointsExpanded = !_waypointsExpanded);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          LucideIcons.mapPin,
                          size: 16,
                          color: prism.textPrimary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Daftar Pos Jalur (${stops.length} titik)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: prism.textPrimary,
                              fontFeatures: kHiqeoTabularFigures,
                            ),
                          ),
                        ),
                        Icon(
                          _waypointsExpanded
                              ? LucideIcons.chevronUp
                              : LucideIcons.chevronDown,
                          size: 18,
                          color: prism.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_waypointsExpanded)
              Padding(
                key: const ValueKey<String>('guide-waypoints-stepper'),
                padding: const EdgeInsets.fromLTRB(4, 2, 0, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (var i = 0; i < stops.length; i++)
                      _WaypointStepperRow(
                        name: stops[i],
                        isFirst: i == 0,
                        isLast: i == stops.length - 1,
                        hasWaterSource: _stopHasWaterSource(
                          stops[i],
                          guide.waterSourceInfo,
                        ),
                        dotColor: _dotColorForStop(
                          name: stops[i],
                          index: i,
                          total: stops.length,
                        ),
                        waterColor: prism.accentTeal,
                        railColor: hairline,
                        textColor: prism.textPrimary,
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    if (hasFooter) {
      sections.add(
        Padding(
          key: const ValueKey<String>('guide-verification-footer'),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(
                guide.verifiedAtUtc != null
                    ? LucideIcons.badgeCheck
                    : LucideIcons.info,
                size: 14,
                color: guide.verifiedAtUtc != null
                    ? prism.accentTeal
                    : prism.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  guide.verifiedAtUtc != null
                      ? 'Diverifikasi Hiqeo · ${formatVerifiedMonthYearId(guide.verifiedAtUtc!)}'
                      : 'Info tiket & syarat jalur ini sedang dalam proses verifikasi Hiqeo.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    color: prism.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final showTrailSelector =
        widget.availableTrails.length > 1 && widget.onSelectTrail != null;

    return Column(
      key: const ValueKey<String>('mountain-info-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'INFORMASI JALUR',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: prism.textSecondary,
                ),
              ),
            ),
            Container(
              key: const ValueKey<String>('mountain-info-status-badge'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusDotColor.withValues(
                  alpha: prism.isDark ? 0.14 : 0.10,
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: statusDotColor.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: statusDotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    guide.trailStatusShortLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: statusTextColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (showTrailSelector) ...<Widget>[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (var i = 0; i < widget.availableTrails.length; i++) ...<Widget>[
                  _TrailFilterChip(
                    trail: widget.availableTrails[i],
                    selected: widget.availableTrails[i].id ==
                        (widget.selectedTrailId ?? guide.trailId),
                    prism: prism,
                    hairline: hairline,
                    onTap: () =>
                        widget.onSelectTrail!(widget.availableTrails[i]),
                  ),
                  if (i < widget.availableTrails.length - 1)
                    const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
        if (widget.isLoading && !guide.hasAdminCuration) ...<Widget>[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            minHeight: 2,
            color: prism.accentTeal,
            backgroundColor: hairline,
          ),
        ],
        const SizedBox(height: 6),
        Column(
          key: const ValueKey<String>('mountain-trail-guide-card'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var i = 0; i < sections.length; i++) ...<Widget>[
              sections[i],
              if (i < sections.length - 1)
                Divider(height: 1, thickness: 0.75, color: hairline),
            ],
          ],
        ),
      ],
    );
  }

  static Color _dotColorForStop({
    required String name,
    required int index,
    required int total,
  }) {
    final lower = name.toLowerCase();
    if (index == 0 ||
        lower.contains('basecamp') ||
        lower.contains('gerbang') ||
        lower.contains('pintu')) {
      return const Color(0xFF22C55E);
    }
    if (index == total - 1 ||
        lower.contains('puncak') ||
        lower.contains('summit') ||
        lower.contains('kawah')) {
      return const Color(0xFFEF4444);
    }
    return const Color(0xFFF59E0B);
  }
}

/// Indikator visual tingkat kesulitan 4 batang vertikal progresif (sporty & high-tech).
class _DifficultySignalBars extends StatelessWidget {
  const _DifficultySignalBars({
    super.key,
    required this.level,
    required this.activeColor,
    required this.inactiveColor,
  });

  final int level; // 1..4
  final Color activeColor;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    const heights = <double>[6, 9, 12, 15];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (var i = 0; i < 4; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 2.5),
          Container(
            width: 3.5,
            height: heights[i],
            decoration: BoxDecoration(
              color: i < level ? activeColor : inactiveColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ],
    );
  }
}

class _TrailFilterChip extends StatelessWidget {
  const _TrailFilterChip({
    required this.trail,
    required this.selected,
    required this.prism,
    required this.hairline,
    required this.onTap,
  });

  final MapTrail trail;
  final bool selected;
  final HiqeoPrismTheme prism;
  final Color hairline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey<String>('guide-trail-chip-${trail.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        unawaited(HapticFeedback.selectionClick());
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? prism.ctaBackground : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected ? prism.ctaBackground : hairline,
              ),
            ),
            child: Text(
              trail.name,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? prism.ctaForeground : prism.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetadataColumn extends StatelessWidget {
  const _MetadataColumn({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.prism,
  });

  final String label;
  final String value;
  final Color valueColor;
  final HiqeoPrismTheme prism;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: prism.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            height: 1.25,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}

class _BlockOverline extends StatelessWidget {
  const _BlockOverline({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.0,
        color: color,
      ),
    );
  }
}

class _FieldConditionRow extends StatelessWidget {
  const _FieldConditionRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    this.titleColor,
    required this.body,
    required this.prism,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final Color? titleColor;
  final String body;
  final HiqeoPrismTheme prism;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: titleColor ?? prism.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: prism.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WaypointStepperRow extends StatelessWidget {
  const _WaypointStepperRow({
    required this.name,
    required this.isFirst,
    required this.isLast,
    required this.hasWaterSource,
    required this.dotColor,
    required this.waterColor,
    required this.railColor,
    required this.textColor,
  });

  final String name;
  final bool isFirst;
  final bool isLast;
  final bool hasWaterSource;
  final Color dotColor;
  final Color waterColor;
  final Color railColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 18,
            child: Column(
              children: <Widget>[
                Expanded(
                  child: Container(
                    width: 1.5,
                    color: isFirst ? Colors.transparent : railColor,
                  ),
                ),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 1.5,
                    color: isLast ? Colors.transparent : railColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: (isFirst || isLast)
                            ? FontWeight.w700
                            : FontWeight.w500,
                        height: 1.35,
                        color: textColor,
                      ),
                    ),
                  ),
                  if (hasWaterSource) ...<Widget>[
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          LucideIcons.droplets,
                          size: 13,
                          color: waterColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Air',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: waterColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
