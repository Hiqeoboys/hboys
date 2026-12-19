import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/share_card_config.dart';

enum ShareCardColorSlot { text, accent }

enum _ColorPickerTab { grid, curated, sliders }

/// Sheet kustomisasi warna teks dan warna aksen preset terinspirasi
/// `color_customize.jpg`: 3-tab (`Grid` 12x10, `Palet` kurasi, `Slider` HSL),
/// update live secara real-time, dan reset instan ke warna bawaan preset.
class ShareCardColorSheet extends StatefulWidget {
  const ShareCardColorSheet({
    super.key,
    required this.initialTextColor,
    required this.initialAccentColor,
    required this.defaultTextColor,
    required this.defaultAccentColor,
    required this.onTextColorChanged,
    required this.onAccentColorChanged,
    required this.onResetColors,
  });

  final Color initialTextColor;
  final Color initialAccentColor;
  final Color defaultTextColor;
  final Color defaultAccentColor;
  final ValueChanged<Color> onTextColorChanged;
  final ValueChanged<Color> onAccentColorChanged;
  final VoidCallback onResetColors;

  @override
  State<ShareCardColorSheet> createState() => _ShareCardColorSheetState();
}

class _ShareCardColorSheetState extends State<ShareCardColorSheet> {
  static final List<Color> _matrix12x10 = buildColorPickerMatrix12x10();

  ShareCardColorSlot _slot = ShareCardColorSlot.text;
  _ColorPickerTab _tab = _ColorPickerTab.grid;
  late Color _textColor;
  late Color _accentColor;

  @override
  void initState() {
    super.initState();
    _textColor = widget.initialTextColor;
    _accentColor = widget.initialAccentColor;
  }

  Color get _activeColor =>
      _slot == ShareCardColorSlot.text ? _textColor : _accentColor;

  void _selectColor(Color color) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_slot == ShareCardColorSlot.text) {
        _textColor = color;
      } else {
        _accentColor = color;
      }
    });
    if (_slot == ShareCardColorSlot.text) {
      widget.onTextColorChanged(color);
    } else {
      widget.onAccentColorChanged(color);
    }
  }

  void _resetAll() {
    HapticFeedback.lightImpact();
    setState(() {
      _textColor = widget.defaultTextColor;
      _accentColor = widget.defaultAccentColor;
    });
    widget.onResetColors();
  }

  String _hexLabel(Color c) {
    final argb = c.toARGB32() & 0x00FFFFFF;
    return '#${argb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    const sheetSurface = Color(0xFF1C1C1E);
    const trackSurface = Color(0xFF2C2C2E);
    const thumbSurface = Color(0xFF5A5A5E);

    return Container(
      key: const ValueKey<String>('share-card-color-sheet'),
      decoration: const BoxDecoration(
        color: sheetSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + safeBottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Semantics(
                button: true,
                label: 'Reset warna bawaan',
                child: InkWell(
                  key: const ValueKey<String>('color-sheet-reset'),
                  onTap: _resetAll,
                  borderRadius: BorderRadius.circular(8),
                  child: const SizedBox(
                    height: 44,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Center(
                        child: Text(
                          'Reset',
                          style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const Expanded(
                child: Text(
                  'Warna Kartu',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Tutup pemilih warna',
                child: IconButton(
                  key: const ValueKey<String>('color-sheet-close'),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Colors.white, size: 20),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Pemilih target warna: Teks vs Aksen Preset
          Row(
            children: <Widget>[
              Expanded(
                child: _SlotChip(
                  key: const ValueKey<String>('color-slot-text'),
                  label: 'Warna Teks',
                  color: _textColor,
                  selected: _slot == ShareCardColorSlot.text,
                  onTap: () => setState(() => _slot = ShareCardColorSlot.text),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _SlotChip(
                  key: const ValueKey<String>('color-slot-accent'),
                  label: 'Warna Aksen',
                  color: _accentColor,
                  selected: _slot == ShareCardColorSlot.accent,
                  onTap: () =>
                      setState(() => _slot = ShareCardColorSlot.accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 3-segment switcher: Grid | Palet | Slider
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: trackSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: <Widget>[
                for (final entry in const <(_ColorPickerTab, String)>[
                  (_ColorPickerTab.grid, 'Grid'),
                  (_ColorPickerTab.curated, 'Palet'),
                  (_ColorPickerTab.sliders, 'Slider'),
                ])
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: _tab == entry.$1,
                      label: 'Mode warna ${entry.$2}',
                      child: InkWell(
                        key: ValueKey<String>('color-tab-${entry.$1.name}'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _tab = entry.$1),
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _tab == entry.$1
                                ? thumbSurface
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            entry.$2,
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: 13.5,
                              fontWeight: _tab == entry.$1
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AnimatedSize(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: switch (_tab) {
              _ColorPickerTab.grid => _buildGridMatrix(),
              _ColorPickerTab.curated => _buildCuratedPalettes(),
              _ColorPickerTab.sliders => _buildHslSliders(),
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: _activeColor,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.45),
                    width: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _slot == ShareCardColorSlot.text
                    ? 'Teks aktif: ${_hexLabel(_activeColor)}'
                    : 'Aksen aktif: ${_hexLabel(_activeColor)}',
                style: const TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFD1D5DB),
                ),
              ),
            ],
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildGridMatrix() {
    final activeArgb = _activeColor.toARGB32();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340, maxHeight: 284),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 12 / 10,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 12,
                mainAxisSpacing: 0,
                crossAxisSpacing: 0,
                childAspectRatio: 1.0,
              ),
              itemCount: _matrix12x10.length,
              itemBuilder: (context, index) {
                final swatch = _matrix12x10[index];
                final selected = swatch.toARGB32() == activeArgb;
                final frameColor = swatch.computeLuminance() > 0.45
                    ? const Color(0xFF0E131B)
                    : Colors.white;
                return GestureDetector(
                  key: ValueKey<String>('color-grid-$index'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _selectColor(swatch),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: swatch,
                      border: selected
                          ? Border.all(color: frameColor, width: 2.5)
                          : null,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCuratedPalettes() {
    final swatches = _slot == ShareCardColorSlot.text
        ? kShareCardCuratedTextColors
        : kShareCardCuratedAccentColors;
    final activeArgb = _activeColor.toARGB32();

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: <Widget>[
        for (var i = 0; i < swatches.length; i++)
          Semantics(
            button: true,
            selected: swatches[i].toARGB32() == activeArgb,
            label: 'Pilih warna ${_hexLabel(swatches[i])}',
            child: InkWell(
              key: ValueKey<String>('color-curated-$i'),
              onTap: () => _selectColor(swatches[i]),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: swatches[i],
                  border: Border.all(
                    color: swatches[i].toARGB32() == activeArgb
                        ? const Color(0xFF2DD4BF)
                        : Colors.white.withValues(alpha: 0.25),
                    width: swatches[i].toARGB32() == activeArgb ? 3.0 : 1.0,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildHslSliders() {
    final hsl = HSLColor.fromColor(_activeColor);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _HslRow(
          label: 'Hue',
          valueText: '${hsl.hue.round()}°',
          value: hsl.hue,
          min: 0,
          max: 360,
          activeColor: HSLColor.fromAHSL(1, hsl.hue, 0.9, 0.55).toColor(),
          onChanged: (v) => _selectColor(hsl.withHue(v).toColor()),
        ),
        _HslRow(
          label: 'Saturasi',
          valueText: '${(hsl.saturation * 100).round()}%',
          value: hsl.saturation,
          min: 0,
          max: 1,
          activeColor: _activeColor,
          onChanged: (v) => _selectColor(hsl.withSaturation(v).toColor()),
        ),
        _HslRow(
          label: 'Terang',
          valueText: '${(hsl.lightness * 100).round()}%',
          value: hsl.lightness,
          min: 0.05,
          max: 0.98,
          activeColor: Colors.white,
          onChanged: (v) => _selectColor(hsl.withLightness(v).toColor()),
        ),
      ],
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFF343438)
                : const Color(0xFF252528),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? Colors.white.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.12),
              width: 1.2,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: color,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.4),
                    width: 1,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: Colors.white,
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

class _HslRow extends StatelessWidget {
  const _HslRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFFD1D5DB),
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: activeColor,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
              thumbColor: Colors.white,
              trackHeight: 4,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}
