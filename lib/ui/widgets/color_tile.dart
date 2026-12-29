import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/popover.dart';
import 'kit.dart';
import 'side_panel.dart';

/// The icon at the top of the form for a host or a group. A click on it picks
/// its color.
class ColorTile extends StatefulWidget {
  const ColorTile({
    super.key,
    required this.icon,
    required this.shown,
    required this.value,
    required this.noneLabel,
    required this.onChanged,
  });

  final IconData icon;

  /// The color the icon has now, which can come from somewhere else than
  /// [value].
  final Color? shown;
  final int? value;

  /// What it means to pick no color.
  final String noneLabel;
  final ValueChanged<int?> onChanged;

  @override
  State<ColorTile> createState() => _ColorTileState();
}

class _ColorTileState extends State<ColorTile> {
  bool _hovered = false;
  bool _open = false;

  Future<void> _pick() async {
    setState(() => _open = true);
    final choice = await showPopover<_Choice>(
      context: context,
      anchor: context,
      width: 224,
      builder: (_) =>
          _Palette(value: widget.value, noneLabel: widget.noneLabel),
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (choice == null) return;
    if (!choice.custom) return widget.onChanged(choice.color);
    final picked = await showDialog<Color>(
      context: context,
      builder: (_) =>
          _ColorDialog(initial: widget.shown ?? hostColorOptions[2]),
    );
    if (picked != null && mounted) widget.onChanged(picked.toARGB32());
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Change color',
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: _pick,
          onHover: (value) => setState(() => _hovered = value),
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(15),
          child: SizedBox.square(
            dimension: 48,
            child: Stack(
              children: [
                // A ring with a gap, so it shows around every color.
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        width: 1.5,
                        color: _open
                            ? AppColors.hi
                            : _hovered
                            ? AppColors.textSecondary
                            : Colors.transparent,
                      ),
                    ),
                  ),
                ),
                Center(
                  child: IconTile(widget.icon, color: widget.shown, size: 40),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 19,
                    height: 19,
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.surface, width: 2),
                    ),
                    child: Icon(
                      Icons.palette,
                      size: 10,
                      color: AppColors.surface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Choice = ({int? color, bool custom});

const _names = [
  'Orange',
  'Pink',
  'Blue',
  'Purple',
  'Green',
  'Cyan',
  'Amber',
  'Gray',
];

class _Palette extends StatelessWidget {
  const _Palette({required this.value, required this.noneLabel});

  final int? value;
  final String noneLabel;

  @override
  Widget build(BuildContext context) {
    void choose(int? color, {bool custom = false}) =>
        Navigator.of(context).pop((color: color, custom: custom));
    final custom =
        value != null &&
        !hostColorOptions.any((color) => color.toARGB32() == value);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(6),
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              crossAxisCount: 4,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.2,
              children: [
                for (final (index, color) in hostColorOptions.indexed)
                  _Swatch(
                    name: index < _names.length
                        ? _names[index]
                        : _colorCode(color),
                    color: color,
                    selected: color.toARGB32() == value,
                    onTap: () => choose(color.toARGB32()),
                  ),
              ],
            ),
          ),
          Divider(height: 13, color: AppColors.border),
          _line(
            icon: Icon(
              Icons.format_color_reset_outlined,
              size: 17,
              color: AppColors.textSecondary,
            ),
            label: noneLabel,
            selected: value == null,
            onTap: () => choose(null),
          ),
          _line(
            icon: custom
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(value!),
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 16),
                  )
                : Icon(
                    Icons.colorize,
                    size: 17,
                    color: AppColors.textSecondary,
                  ),
            label: 'Custom color',
            selected: custom,
            onTap: () => choose(null, custom: true),
          ),
        ],
      ),
    );
  }

  Widget _line({
    required Widget icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    hoverColor: AppColors.cardHover,
    child: SizedBox(
      height: 36,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Row(
          children: [
            SizedBox(width: 18, child: Center(child: icon)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (selected) Icon(Icons.check, size: 16, color: AppColors.accent),
          ],
        ),
      ),
    ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: name,
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: selected
              ? BorderSide(color: AppColors.textPrimary, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: Colors.white.withValues(alpha: 0.18),
          child: selected
              ? const Icon(Icons.check, size: 18, color: Colors.white)
              : null,
        ),
      ),
    );
  }
}

String _colorCode(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

class _ColorDialog extends StatefulWidget {
  const _ColorDialog({required this.initial});

  final Color initial;

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late HSVColor _color = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: _colorCode(widget.initial));

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _slide(HSVColor next) => setState(() {
    _color = next;
    _hex.text = _colorCode(next.toColor());
  });

  void _typed(String text) {
    final digits = text.trim().replaceFirst('#', '');
    final value = int.tryParse(digits, radix: 16);
    if (digits.length != 6 || value == null) return;
    setState(() => _color = HSVColor.fromColor(Color(0xFF000000 | value)));
  }

  @override
  Widget build(BuildContext context) {
    Widget slider(
      String name,
      double value,
      double max,
      void Function(double) set,
    ) => Row(
      children: [
        SizedBox(width: 78, child: Text(name)),
        Expanded(
          child: Slider(value: value, max: max, onChanged: set),
        ),
      ],
    );
    return OnCard(
      child: AlertDialog(
        title: const Text('Choose a color'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 44,
                decoration: BoxDecoration(
                  color: _color.toColor(),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(height: 10),
              slider(
                'Color',
                _color.hue,
                360,
                (v) => _slide(_color.withHue(v)),
              ),
              slider(
                'Strength',
                _color.saturation,
                1,
                (v) => _slide(_color.withSaturation(v)),
              ),
              slider(
                'Brightness',
                _color.value,
                1,
                (v) => _slide(_color.withValue(v)),
              ),
              const SizedBox(height: 6),
              AppTextField(
                label: 'Color code',
                controller: _hex,
                mono: true,
                onChanged: _typed,
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_color.toColor()),
            child: const Text('Use color'),
          ),
        ],
      ),
    );
  }
}
