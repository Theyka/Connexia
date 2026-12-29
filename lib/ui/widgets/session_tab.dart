import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/host_protocol.dart';
import '../../core/remote/remote_session.dart';
import '../../core/ssh/session_manager.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../utils/host_icons.dart';
import 'app_menu.dart';
import 'new_output_dot.dart';

enum TabStatus { connected, connecting, lost }

TabStatus terminalTabStatus(SessionStatus status) => switch (status) {
  SessionStatus.connecting ||
  SessionStatus.verifyingHostKey => TabStatus.connecting,
  SessionStatus.connected => TabStatus.connected,
  SessionStatus.error || SessionStatus.disconnected => TabStatus.lost,
};

TabStatus remoteTabStatus(RemoteStatus status) => switch (status) {
  RemoteStatus.connecting => TabStatus.connecting,
  RemoteStatus.connected => TabStatus.connected,
  RemoteStatus.error || RemoteStatus.disconnected => TabStatus.lost,
};

Color tabStatusColor(TabStatus status) => switch (status) {
  TabStatus.connected => AppColors.successDot,
  TabStatus.connecting => AppColors.warningDot,
  TabStatus.lost => AppColors.dangerDot,
};

Color sessionStatusColor(SessionStatus status) =>
    tabStatusColor(terminalTabStatus(status));

IconData remoteTabIcon(RemoteSession session) => switch (session.protocol) {
  HostProtocol.vnc => Icons.monitor_outlined,
  _ => Icons.desktop_windows_outlined,
};

/// The context menu of terminal and remote desktop tabs.
///
/// [inWorkspace] is `null` for sessions that cannot be tiled: the workspace
/// only holds terminals, so the entry is shown disabled for remote desktops.
Future<String?> showTabMenu(
  BuildContext context,
  Offset position, {
  required bool? inWorkspace,
}) => showContextMenuAt<String>(
  context: context,
  globalPosition: position,
  items: [
    const AppMenuItem(
      value: 'reconnect',
      icon: Icons.refresh,
      label: 'Reconnect',
    ),
    const AppMenuItem(
      value: 'duplicate',
      icon: Icons.content_copy_outlined,
      label: 'Duplicate',
    ),
    const AppMenuItem(
      value: 'rename',
      icon: Icons.drive_file_rename_outline,
      label: 'Rename',
    ),
    AppMenuItem(
      value: 'workspace',
      icon: Icons.grid_view_outlined,
      label: inWorkspace == true
          ? 'Take out of split view'
          : 'Show in split view',
      enabled: inWorkspace != null,
    ),
    const PopupMenuDivider(),
    const AppMenuItem(
      value: 'close',
      icon: Icons.close,
      label: 'Close',
      danger: true,
    ),
  ],
);

/// How a tab looks. The line below it shows its state: connected, connecting
/// or lost. The system icon turns into an x when the pointer is on it.
class TabView extends StatefulWidget {
  const TabView({
    super.key,
    required this.icon,
    required this.label,
    required this.status,
    required this.selected,
    required this.onTap,
    required this.onClose,
    required this.onRename,
    required this.onMenu,
    this.tooltip,
    this.newOutput = false,
  });

  final IconData icon;
  final String label;
  final TabStatus status;
  final bool selected;
  final bool newOutput;
  final String? tooltip;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final ValueChanged<String> onRename;

  /// Shows the menu. `rename` starts editing the name in the tab.
  final Future<void> Function(Offset position, VoidCallback rename) onMenu;

  static const double height = 42;

  @override
  State<TabView> createState() => _TabViewState();
}

class _TabViewState extends State<TabView> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _editing = false;
  bool _hovered = false;
  DateTime? _lastLabelTap;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleLabelTap() {
    final now = DateTime.now();
    final previous = _lastLabelTap;
    if (previous != null &&
        now.difference(previous) < const Duration(milliseconds: 320)) {
      _lastLabelTap = null;
      _startRename();
      return;
    }
    _lastLabelTap = now;
    widget.onTap();
  }

  void _startRename() {
    _controller.text = widget.label;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
  }

  void _menuBelow() {
    final box = context.findRenderObject()! as RenderBox;
    widget.onMenu(box.localToGlobal(Offset(0, box.size.height)), _startRename);
  }

  void _commit() {
    if (!_editing) return;
    widget.onRename(_controller.text);
    setState(() => _editing = false);
  }

  void _cancel() {
    if (_editing) setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.selected || _hovered
        ? AppColors.textPrimary
        : AppColors.textSecondary;
    final labelStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 13.5,
      height: 1.2,
      fontWeight: FontWeight.w500,
      color: color,
    );
    final tab = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerDown: (event) {
          if (event.buttons == kMiddleMouseButton) widget.onClose();
        },
        child: InkWell(
          onTap: _editing ? null : widget.onTap,
          onSecondaryTapDown: _editing
              ? null
              : (details) =>
                    widget.onMenu(details.globalPosition, _startRename),
          onLongPress: isDesktop || _editing ? null : _menuBelow,
          hoverColor: Colors.transparent,
          child: Container(
            height: TabView.height,
            decoration: BoxDecoration(
              color: widget.selected
                  ? AppColors.active
                  : _hovered
                  ? AppColors.glass
                  : Colors.transparent,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(10),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(9, 2, 14, 0),
                    child: TapRegion(
                      onTapOutside: (_) => _commit(),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _CloseIcon(
                            icon: widget.icon,
                            color: color,
                            onTap: widget.onClose,
                          ),
                          const SizedBox(width: 5),
                          if (_editing)
                            _editor(labelStyle)
                          else
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _handleLabelTap,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 150,
                                ),
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: labelStyle,
                                ),
                              ),
                            ),
                          if (widget.newOutput && !widget.selected) ...[
                            const SizedBox(width: 8),
                            const NewOutputDot(),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final withLine = IntrinsicWidth(
      child: Stack(
        children: [
          tab,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 2,
            child: TabStatusLine(widget.status),
          ),
        ],
      ),
    );
    if (widget.tooltip == null) return withLine;
    return Tooltip(message: widget.tooltip, child: withLine);
  }

  Widget _editor(TextStyle style) {
    return Focus(
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _cancel();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          _commit();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Container(
        width: 130,
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: AppColors.field,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: AppColors.hi),
        ),
        child: EditableText(
          controller: _controller,
          focusNode: _focusNode,
          style: style,
          cursorColor: AppColors.hi,
          backgroundCursorColor: AppColors.textFaint,
          selectionColor: AppColors.hi.withValues(alpha: 0.28),
          maxLines: 1,
          onSubmitted: (_) => _commit(),
        ),
      ),
    );
  }
}

/// While connecting, a light runs along the line.
class TabStatusLine extends StatefulWidget {
  const TabStatusLine(this.status, {super.key});

  final TabStatus status;

  @override
  State<TabStatusLine> createState() => _TabStatusLineState();
}

class _TabStatusLineState extends State<TabStatusLine>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(TabStatusLine old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.status == TabStatus.connecting) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = tabStatusColor(widget.status);
    if (widget.status != TabStatus.connecting) return ColoredBox(color: color);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final x = -1.6 + _controller.value * 3.2;
        final none = color.withValues(alpha: 0);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(x - 0.6, 0),
              end: Alignment(x + 0.6, 0),
              colors: [none, color, none],
            ),
          ),
        );
      },
    );
  }
}

class _CloseIcon extends StatefulWidget {
  const _CloseIcon({
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  State<_CloseIcon> createState() => _CloseIconState();
}

class _CloseIconState extends State<_CloseIcon> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Close',
      child: InkWell(
        onTap: widget.onTap,
        onHover: (value) => setState(() => _hovered = value),
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hovered ? AppColors.danger.withValues(alpha: 0.2) : null,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            _hovered || !isDesktop ? Icons.close : widget.icon,
            size: 15,
            color: _hovered ? AppColors.danger : widget.color,
          ),
        ),
      ),
    );
  }
}

/// A terminal's tab.
class SessionTab extends ConsumerWidget {
  const SessionTab({
    super.key,
    required this.session,
    required this.selected,
    required this.onTap,
    required this.onClose,
    required this.onReconnect,
    required this.onDuplicate,
    required this.onRename,
  });

  final TerminalSession session;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final VoidCallback onReconnect;
  final VoidCallback onDuplicate;
  final ValueChanged<String> onRename;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TabView(
      icon: session.os == null ? Icons.terminal : osIcon(session.os),
      label: session.label,
      status: terminalTabStatus(session.status),
      selected: selected,
      newOutput: session.hasUnseenOutput,
      onTap: onTap,
      onClose: onClose,
      onRename: onRename,
      onMenu: (position, rename) async {
        final ids = ref.read(workspaceSessionIdsProvider);
        final inWorkspace = ids.contains(session.id);
        final action = await showTabMenu(
          context,
          position,
          inWorkspace: inWorkspace,
        );
        if (!context.mounted) return;
        switch (action) {
          case 'reconnect':
            onReconnect();
          case 'duplicate':
            onDuplicate();
          case 'rename':
            rename();
          case 'workspace':
            _toggleWorkspace(ref, inWorkspace);
          case 'close':
            onClose();
        }
      },
    );
  }

  void _toggleWorkspace(WidgetRef ref, bool inWorkspace) {
    final current = ref.read(workspaceSessionIdsProvider);
    if (inWorkspace) {
      ref.read(workspaceSessionIdsProvider.notifier).state = [
        for (final id in current)
          if (id != session.id) id,
      ];
      if (current.length <= 1) {
        ref.read(workspaceOpenProvider.notifier).state = false;
      }
    } else {
      ref.read(workspaceSessionIdsProvider.notifier).state = [
        ...current,
        session.id,
      ];
      ref.read(workspaceOpenProvider.notifier).state = true;
    }
  }
}

/// A remote desktop's tab.
class RemoteTab extends StatelessWidget {
  const RemoteTab({
    super.key,
    required this.session,
    required this.selected,
    required this.onTap,
    required this.onClose,
    required this.onReconnect,
    required this.onDuplicate,
    required this.onRename,
  });

  final RemoteSession session;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final VoidCallback onReconnect;
  final VoidCallback onDuplicate;
  final ValueChanged<String> onRename;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final error = session.error;
        return TabView(
          icon: remoteTabIcon(session),
          label: session.title,
          tooltip: error == null || error.isEmpty ? null : error,
          status: remoteTabStatus(session.status),
          selected: selected,
          onTap: onTap,
          onClose: onClose,
          onRename: onRename,
          onMenu: (position, rename) async {
            final action = await showTabMenu(
              context,
              position,
              inWorkspace: null,
            );
            if (!context.mounted) return;
            switch (action) {
              case 'reconnect':
                onReconnect();
              case 'duplicate':
                onDuplicate();
              case 'rename':
                rename();
              case 'close':
                onClose();
            }
          },
        );
      },
    );
  }
}
