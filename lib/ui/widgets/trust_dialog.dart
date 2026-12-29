import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'kit.dart';

/// Asks whether the server at [address], seen for the first time, is the
/// right one.
Future<bool> askToTrust(
  BuildContext context, {
  required String address,
  required String keyType,
  required String fingerprint,
}) async {
  final trusted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Do you trust this server?'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'This is the first time you connect to $address. If you know '
              'its fingerprint, check that it matches.',
            ),
            const SizedBox(height: 14),
            Text(
              keyType,
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 6),
            CodeBox(child: SelectableText(fingerprint)),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Trust and connect'),
        ),
      ],
    ),
  );
  return trusted ?? false;
}
