import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'kit.dart';

/// Lies over a terminal or remote desktop that cannot be used right now.
class SessionCover extends StatelessWidget {
  const SessionCover({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: child,
        ),
      ),
    );
  }
}

/// A [SessionCover] that says what is going on. Without an [icon] it shows a
/// spinner.
class SessionMessage extends StatelessWidget {
  const SessionMessage({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    required this.text,
    required this.actions,
  });

  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SessionCover(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon == null)
              const SizedBox.square(
                dimension: 30,
                child: CircularProgressIndicator(strokeWidth: 3),
              )
            else
              Icon(icon, size: 40, color: iconColor),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.36,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            SelectableText(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}

/// Floats above a terminal without hiding what it says.
class FloatChip extends StatelessWidget {
  const FloatChip({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 42),
      padding: const EdgeInsets.fromLTRB(16, 5, 6, 5),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.popShadow,
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: children,
        ),
      ),
    );
  }
}

/// A box with a title that floats above a session.
class FloatCard extends StatelessWidget {
  const FloatCard({super.key, required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: width,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
          boxShadow: AppColors.popShadow,
        ),
        child: OnCard(child: child),
      ),
    );
  }
}

/// Asks whether to go on with a server that is new, or whose key changed.
class HostKeyCard extends StatelessWidget {
  const HostKeyCard({
    super.key,
    required this.address,
    required this.keyType,
    required this.fingerprint,
    this.changed = false,
    this.oldKeyType,
    this.oldFingerprint,
    required this.onAnswer,
  });

  final String address;
  final String keyType;
  final String fingerprint;

  /// Whether another key was saved for this address.
  final bool changed;
  final String? oldKeyType;
  final String? oldFingerprint;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 12.5, color: AppColors.textSecondary);
    return SessionCover(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
          boxShadow: AppColors.cardShadow,
        ),
        child: OnCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                changed
                    ? 'This server has a new key'
                    : 'Do you trust this server?',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.36,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                changed
                    ? 'The key of $address is not the one you trusted before. '
                          'This happens when a server is installed again, but '
                          'it can also mean that someone is listening in.'
                    : 'This is the first time you connect to $address. If you '
                          'know its fingerprint, check that it matches.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              if (changed) ...[
                Text(
                  'Fingerprint you trusted, ${oldKeyType ?? 'unknown type'}',
                  style: small,
                ),
                const SizedBox(height: 5),
                CodeBox(child: SelectableText(oldFingerprint ?? '')),
                const SizedBox(height: 12),
              ],
              Text(
                changed
                    ? 'Fingerprint it has now, $keyType'
                    : 'Fingerprint, $keyType',
                style: small,
              ),
              const SizedBox(height: 5),
              CodeBox(
                child: SelectableText(
                  fingerprint,
                  style: changed ? TextStyle(color: AppColors.danger) : null,
                ),
              ),
              const SizedBox(height: 12),
              if (changed)
                const Notice(
                  'Go on only if you know why the key changed. The new key '
                  'replaces the old one.',
                  kind: PillKind.bad,
                )
              else
                Text(
                  'You are asked only once. Connexia warns you if the server '
                  'looks different later.',
                  style: small,
                ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => onAnswer(false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    style: changed ? dangerButtonStyle() : null,
                    onPressed: () => onAnswer(true),
                    child: Text(
                      changed ? 'Trust the new key' : 'Trust and connect',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
