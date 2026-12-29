import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// One line of a menu.
class AppMenuItem<T> extends PopupMenuEntry<T> {
  const AppMenuItem({
    super.key,
    required this.value,
    required this.label,
    this.icon,
    this.danger = false,
    this.enabled = true,
    this.trailing,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool danger;
  final bool enabled;
  final Widget? trailing;

  @override
  double get height => 36;

  @override
  bool represents(T? value) => value == this.value;

  @override
  State<AppMenuItem<T>> createState() => _AppMenuItemState<T>();
}

class _AppMenuItemState<T> extends State<AppMenuItem<T>> {
  @override
  Widget build(BuildContext context) {
    final color = !widget.enabled
        ? AppColors.textFaint.withValues(alpha: 0.6)
        : widget.danger
        ? AppColors.danger
        : AppColors.textPrimary;
    return InkWell(
      onTap: widget.enabled
          ? () => Navigator.of(context).pop<T>(widget.value)
          : null,
      borderRadius: BorderRadius.circular(10),
      hoverColor: AppColors.cardHover,
      focusColor: AppColors.cardHover,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36, minWidth: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 17,
              child: widget.icon == null
                  ? null
                  : Icon(
                      widget.icon,
                      size: 17,
                      color: widget.enabled && !widget.danger
                          ? AppColors.textSecondary
                          : color,
                    ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: 12),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// A line of small text at the top of a menu.
class AppMenuHeading extends PopupMenuEntry<Never> {
  const AppMenuHeading(this.text, {super.key});

  final String text;

  @override
  double get height => 30;

  @override
  bool represents(Object? value) => false;

  @override
  State<AppMenuHeading> createState() => _AppMenuHeadingState();
}

class _AppMenuHeadingState extends State<AppMenuHeading> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(11, 7, 11, 6),
      child: Text(
        widget.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12.5,
          color: AppColors.textFaint,
        ),
      ),
    );
  }
}

/// The three dots. [onOpen] gets where the menu should appear.
class MoreButton extends StatelessWidget {
  const MoreButton({
    super.key,
    required this.onOpen,
    this.tooltip = 'More',
    this.icon = Icons.more_horiz,
    this.size = 32,
  });

  final void Function(Offset globalPosition) onOpen;
  final String tooltip;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) => IconButton(
        tooltip: tooltip,
        icon: Icon(icon, size: 18),
        style: IconButton.styleFrom(
          fixedSize: Size.square(size),
          minimumSize: Size.square(size),
        ),
        onPressed: () {
          final box = context.findRenderObject()! as RenderBox;
          onOpen(box.localToGlobal(Offset(box.size.width, box.size.height)));
        },
      ),
    );
  }
}
