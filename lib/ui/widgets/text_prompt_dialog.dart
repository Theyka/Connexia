import 'package:flutter/material.dart';

/// Asks for a single line of text. Returns `null` when dismissed.
Future<String?> showTextPrompt(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? hint,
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
    return AlertDialog(
      icon: widget.icon,
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: widget.obscure,
        keyboardType: widget.keyboardType,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
