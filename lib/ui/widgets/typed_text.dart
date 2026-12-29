import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Hands over text that reaches Windows without a key press, while
/// [focusNode] has the focus. Remote control apps such as RustDesk type like
/// this when the text comes from the keyboard of a phone, and so do the emoji
/// panel and input methods.
///
/// Real keys do not come here as long as their key events are handled.
class TypedText extends StatefulWidget {
  const TypedText({
    super.key,
    required this.focusNode,
    required this.onText,
    this.enabled,
    required this.child,
  });

  final FocusNode focusNode;
  final ValueChanged<String> onText;

  /// Only on Windows unless set.
  final bool? enabled;
  final Widget child;

  @override
  State<TypedText> createState() => _TypedTextState();
}

class _TypedTextState extends State<TypedText> with TextInputClient {
  static const _quiet = Duration(seconds: 2);

  TextInputConnection? _connection;
  Timer? _reset;

  /// The text that was handed over already. The system keeps adding to it, so
  /// it is emptied only after a pause: doing it earlier could lose letters
  /// that are on their way.
  String _seen = '';

  bool get _enabled =>
      widget.enabled ?? defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onFocus();
  }

  @override
  void didUpdateWidget(TypedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
      _onFocus();
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    _close();
    super.dispose();
  }

  void _onFocus() {
    // Not hasFocus: a text field further down has its own connection.
    if (_enabled && widget.focusNode.hasPrimaryFocus) {
      if (_connection?.attached ?? false) return;
      _seen = '';
      _connection =
          TextInput.attach(
              this,
              TextInputConfiguration(
                viewId: View.of(context).viewId,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
              ),
            )
            ..setEditingState(TextEditingValue.empty)
            ..show();
    } else {
      _close();
    }
  }

  void _close() {
    _reset?.cancel();
    _reset = null;
    if (_connection?.attached ?? false) _connection!.close();
    _connection = null;
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    // An input method is still putting the word together.
    if (value.isComposingRangeValid && !value.composing.isCollapsed) return;
    final text = value.text;
    var same = 0;
    while (same < text.length &&
        same < _seen.length &&
        text.codeUnitAt(same) == _seen.codeUnitAt(same)) {
      same++;
    }
    _seen = text;
    if (same < text.length) widget.onText(text.substring(same));
    _reset?.cancel();
    _reset = Timer(_quiet, () {
      _seen = '';
      if (_connection?.attached ?? false) {
        _connection!.setEditingState(TextEditingValue.empty);
      }
    });
  }

  @override
  TextEditingValue get currentTextEditingValue => TextEditingValue(
    text: _seen,
    selection: TextSelection.collapsed(offset: _seen.length),
  );

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() => _connection = null;

  @override
  Widget build(BuildContext context) => widget.child;
}
