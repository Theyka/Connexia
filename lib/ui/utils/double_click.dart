import 'package:flutter/services.dart';

/// Tells the second click of a double click from a single one. The first click
/// counts at once, so selecting something never waits.
class DoubleClick {
  /// What Windows uses unless it is changed in the mouse settings.
  static const limit = Duration(milliseconds: 500);

  Object? _target;
  DateTime? _at;

  bool isSecond(Object target) {
    final now = DateTime.now();
    final at = _at;
    if (target == _target && at != null && now.difference(at) <= limit) {
      _target = null;
      _at = null;
      return true;
    }
    _target = target;
    _at = now;
    return false;
  }
}

bool get ctrlHeld =>
    HardwareKeyboard.instance.isControlPressed ||
    HardwareKeyboard.instance.isMetaPressed;

/// Enter on something that has the focus opens it, like a double click.
bool get enterHeld {
  final keys = HardwareKeyboard.instance.logicalKeysPressed;
  return keys.contains(LogicalKeyboardKey.enter) ||
      keys.contains(LogicalKeyboardKey.numpadEnter);
}
