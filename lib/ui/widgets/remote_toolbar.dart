import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/host_protocol.dart';
import '../../core/remote/remote_session.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import 'kit.dart';
import 'line_icon.dart';

/// The buttons of a remote desktop. They float over its picture, so after a
/// moment they make room and only a small handle stays.
class RemoteToolbar extends StatefulWidget {
  const RemoteToolbar({
    super.key,
    required this.session,
    required this.snippetsOpen,
    required this.typeTextOpen,
    required this.keyboardLocked,
    required this.onSnippets,
    required this.onTypeText,
    required this.onCtrlAltDel,
    required this.onKeyboardLock,
    required this.onResize,
    required this.onClose,
  });

  final RemoteSession session;
  final bool snippetsOpen;
  final bool typeTextOpen;
  final bool keyboardLocked;
  final VoidCallback onSnippets;
  final VoidCallback onTypeText;
  final VoidCallback onCtrlAltDel;
  final VoidCallback onKeyboardLock;
  final void Function(int width, int height) onResize;
  final VoidCallback onClose;

  @override
  State<RemoteToolbar> createState() => _RemoteToolbarState();
}

class _RemoteToolbarState extends State<RemoteToolbar> {
  static const _stay = Duration(seconds: 4);

  /// The toolbar looks the same in both themes: the picture below it does not
  /// follow the theme either.
  static const _back = Color(0xF2101428);
  static const _fore = Color(0xFFEEF2F0);

  bool _shown = true;
  bool _menuOpen = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _hideLater();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _hideLater() {
    _timer?.cancel();
    _timer = Timer(_stay, () {
      if (!_menuOpen) setState(() => _shown = false);
    });
  }

  void _show() {
    if (!_shown) setState(() => _shown = true);
    _hideLater();
  }

  Future<void> _pickSize(BuildContext button) async {
    final box = button.findRenderObject()! as RenderBox;
    final current = (
      widget.session.requestedWidth,
      widget.session.requestedHeight,
    );
    _menuOpen = true;
    final size = await showContextMenuAt<(int, int)>(
      context: context,
      globalPosition: box.localToGlobal(
        box.size.bottomLeft(const Offset(0, 10)),
      ),
      offset: Offset.zero,
      items: [
        const AppMenuHeading('Another size connects again'),
        for (final size in _sizes)
          AppMenuItem(
            value: size,
            icon: size == current ? Icons.check : null,
            label: _name(size),
          ),
      ],
    );
    _menuOpen = false;
    if (!mounted) return;
    _hideLater();
    if (size != null) widget.onResize(size.$1, size.$2);
  }

  static String _name((int, int) size) => '${size.$1} × ${size.$2}';

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final edge = phone ? 1.0 : -1.0;
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: phone ? Alignment.bottomCenter : Alignment.topCenter,
        child: Listener(
          onPointerDown: (_) => _show(),
          child: MouseRegion(
            cursor: SystemMouseCursors.basic,
            onEnter: (_) {
              _show();
              _timer?.cancel();
            },
            onExit: (_) => _hideLater(),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (child, leaving) => Stack(
                alignment: phone ? Alignment.bottomCenter : Alignment.topCenter,
                children: [
                  for (final old in leaving) IgnorePointer(child: old),
                  ?child,
                ],
              ),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(0, edge),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: _shown
                  ? _buttons(phone, labels: constraints.maxWidth > 860)
                  : _handle(phone),
            ),
          ),
        ),
      ),
    );
  }

  Widget _handle(bool phone) {
    const round = Radius.circular(10);
    return Semantics(
      key: const ValueKey('handle'),
      button: true,
      label: 'Show the toolbar',
      child: Container(
        width: 64,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _back,
          borderRadius: phone
              ? const BorderRadius.vertical(top: round)
              : const BorderRadius.vertical(bottom: round),
        ),
        child: widget.keyboardLocked
            ? const LineIcon(LineShape.lock, size: 13, color: AppColors.brand)
            : RotatedBox(
                quarterTurns: phone ? 2 : 0,
                child: const LineIcon(
                  LineShape.chevronDown,
                  size: 14,
                  color: _fore,
                ),
              ),
      ),
    );
  }

  Widget _buttons(bool phone, {required bool labels}) {
    final session = widget.session;
    final systemKeys = switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => 'the Command key',
      TargetPlatform.windows => 'the Windows key and Alt+Tab',
      _ => 'system shortcuts',
    };
    return Padding(
      key: const ValueKey('buttons'),
      padding: phone
          ? const EdgeInsets.fromLTRB(8, 0, 8, 14)
          : const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _back,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppColors.popShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                _Button(
                  shape: LineShape.code,
                  label: labels ? 'Snippets' : null,
                  tooltip: widget.snippetsOpen
                      ? 'Hide snippets'
                      : 'Show snippets',
                  pressed: widget.snippetsOpen,
                  onTap: widget.onSnippets,
                ),
                _Button(
                  shape: LineShape.keyboard,
                  label: labels ? 'Type text' : null,
                  tooltip:
                      'Type text for you, also where pasting does not work, '
                      'such as on the login screen',
                  pressed: widget.typeTextOpen,
                  onTap: widget.onTypeText,
                ),
                _Button(
                  shape: LineShape.power,
                  label: labels ? 'Ctrl+Alt+Del' : null,
                  tooltip: 'Send Ctrl+Alt+Del',
                  onTap: widget.onCtrlAltDel,
                ),
                _Button(
                  shape: LineShape.lock,
                  label: !labels
                      ? null
                      : widget.keyboardLocked
                      ? 'Keyboard locked'
                      : 'Lock keyboard',
                  tooltip: widget.keyboardLocked
                      ? 'Use $systemKeys on this computer again'
                      : 'Send all keys to the remote computer, also '
                            '$systemKeys',
                  pressed: widget.keyboardLocked,
                  onTap: widget.onKeyboardLock,
                ),
                if (session.protocol == HostProtocol.rdp)
                  Builder(
                    builder: (context) => _Button(
                      shape: LineShape.monitor,
                      label: labels
                          ? _name((
                              session.requestedWidth,
                              session.requestedHeight,
                            ))
                          : null,
                      tooltip: 'Screen size',
                      onTap: () => _pickSize(context),
                    ),
                  ),
                _Button(
                  shape: LineShape.close,
                  label: labels ? 'Disconnect' : null,
                  tooltip: 'Disconnect',
                  color: const Color(0xFFFF9187),
                  onTap: widget.onClose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Common desktop sizes.
const List<(int, int)> _sizes = [
  (1280, 720),
  (1280, 800),
  (1366, 768),
  (1600, 900),
  (1920, 1080),
  (1920, 1200),
  (2560, 1440),
  (3840, 2160),
];

class _Button extends StatelessWidget {
  const _Button({
    required this.shape,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.pressed = false,
    this.color = _RemoteToolbarState._fore,
  });

  final LineShape shape;
  final String? label;
  final String tooltip;
  final VoidCallback onTap;
  final bool pressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          // The keyboard stays with the remote desktop.
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(11),
          hoverColor: Colors.white.withValues(alpha: 0.12),
          child: Ink(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: pressed ? Colors.white.withValues(alpha: 0.18) : null,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                LineIcon(shape, color: color),
                if (label != null)
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                      color: color,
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
