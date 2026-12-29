import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class MultiSelectAction {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  const MultiSelectAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.danger = false,
  });
}

/// What can be done with the picked cards; floats above the page.
class MultiSelectBar extends StatelessWidget {
  final int count;
  final List<MultiSelectAction> actions;
  final VoidCallback onClose;

  const MultiSelectBar({
    super.key,
    required this.count,
    required this.actions,
    required this.onClose,
  });

  static const _text = Color(0xFFEEF2F0);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 6, 6, 6),
      decoration: ShapeDecoration(
        color: AppColors.isDark
            ? const Color(0xFF343B4C)
            : const Color(0xFF1D212C),
        shape: const StadiumBorder(),
        shadows: AppColors.popShadow,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$count selected',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: _text,
              ),
            ),
            const SizedBox(width: 10),
            for (final action in actions) _button(action),
            _button(
              MultiSelectAction(icon: Icons.close, label: '', onTap: onClose),
              tooltip: 'Clear selection',
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(MultiSelectAction action, {String? tooltip}) {
    final color = action.danger ? const Color(0xFFFFAAA2) : _text;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(34, 34)),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? color.withValues(alpha: 0.4)
            : color,
      ),
      overlayColor: const WidgetStatePropertyAll(Color(0x24FFFFFF)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: action.label.isEmpty ? 0 : 13),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
    if (action.label.isEmpty) {
      return IconButton(
        tooltip: tooltip,
        onPressed: action.onTap,
        icon: Icon(action.icon, size: 17),
        style: style,
      );
    }
    return TextButton.icon(
      onPressed: action.onTap,
      icon: Icon(action.icon, size: 16),
      label: Text(action.label),
      style: style,
    );
  }
}
