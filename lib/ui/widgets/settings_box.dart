import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'kit.dart';

/// Settings in a rounded box, one [SettingsRow] below the other.
class SettingsBox extends StatelessWidget {
  const SettingsBox({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      OnCard(child: ListBox(children: children));
}

/// A setting: what it is on the left, its control on the right.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    this.leading,
    required this.title,
    this.note,
    this.trailing = const [],
    this.wide = false,
    this.onTap,
  });

  final Widget? leading;
  final String title;
  final String? note;
  final List<Widget> trailing;

  /// The control needs its own line on a phone.
  final bool wide;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            fontWeight: mediumWeight,
            color: AppColors.textPrimary,
          ),
        ),
        if (note != null && note!.isNotEmpty)
          Text(
            note!,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
      ],
    );
    final controls = [
      for (final (index, control) in trailing.indexed) ...[
        if (index > 0) const SizedBox(width: 8),
        control,
      ],
    ];
    return LayoutBuilder(
      builder: (context, constraints) => ListRow(
        minHeight: onTap == null ? 62 : 50,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        onTap: onTap,
        child: wide && constraints.maxWidth < 480
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text,
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: controls),
                  ),
                ],
              )
            : Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 12)],
                  Expanded(child: text),
                  const SizedBox(width: 12),
                  ...controls,
                ],
              ),
      ),
    );
  }
}
