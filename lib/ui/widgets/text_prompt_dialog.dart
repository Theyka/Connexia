import 'package:flutter/material.dart';

import 'kit.dart';
import 'side_panel.dart';

/// Asks for a single line of text. Returns `null` when dismissed.
Future<String?> showTextPrompt(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? hint,
  String? helper,
  String confirmLabel = 'OK',
  Widget? icon,
  bool obscure = false,
  bool requireText = false,
  TextInputType? keyboardType,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _TextPromptDialog(
      title: title,
      label: label,
      initial: initial,
      hint: hint,
      helper: helper,
      confirmLabel: confirmLabel,
      icon: icon,
      obscure: obscure,
      requireText: requireText,
      keyboardType: keyboardType,
    ),
  );
}

/// Owns its controller, so it is disposed together with the dialog. Callers
/// cannot do that themselves: the text field is still being built during the
/// exit animation, after `showDialog` has already returned.
class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.hint,
    required this.helper,
    required this.confirmLabel,
    required this.icon,
    required this.obscure,
    required this.requireText,
    required this.keyboardType,
  });

  final String title;
  final String label;
  final String initial;
  final String? hint;
  final String? helper;
  final String confirmLabel;
  final Widget? icon;
  final bool obscure;
  final bool requireText;
  final TextInputType? keyboardType;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.requireText && _controller.text.isEmpty) return;
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return OnCard(
      child: AlertDialog(
        icon: widget.icon,
        title: Text(widget.title),
        content: SizedBox(
          width: 360,
          child: AppTextField(
            label: widget.label,
            hint: widget.hint,
            helper: widget.helper,
            controller: _controller,
            autofocus: true,
            secret: widget.obscure,
            keyboardType: widget.keyboardType,
            onSubmitted: (_) => _submit(),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
        ],
      ),
    );
  }
}
