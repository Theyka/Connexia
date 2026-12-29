import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/remote/remote_session.dart';
import '../../core/ssh/session_manager.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import 'command_palette.dart';
import 'kit.dart';
import 'line_icon.dart';
import 'window_icon.dart';
import 'session_tab.dart';

/// The top of the window: the open sessions, search and the window buttons.
class WindowTitleBar extends ConsumerStatefulWidget {
  const WindowTitleBar({super.key});

  @override
  ConsumerState<WindowTitleBar> createState() => _WindowTitleBarState();
}

class _WindowTitleBarState extends ConsumerState<WindowTitleBar>
    with WindowListener {
  static const _sizeKey = 'windowSize';
  static const _positionKey = 'windowPosition';
  static const _maximizedKey = 'windowMaximized';

  bool _maximized = false;
  Timer? _saveTimer;

  static const double _barHeight = 56;

  int? _dropIndex;
  double _dropGlobalX = 0;

  final Map<String, GlobalKey> _tabKeys = {};
  final Map<String, GlobalKey> _remoteTabKeys = {};
  final GlobalKey _stripKey = GlobalKey();
  final GlobalKey _workspaceTabKey = GlobalKey();

  GlobalKey _tabKey(String sessionId) =>
      _tabKeys.putIfAbsent(sessionId, GlobalKey.new);

  GlobalKey _remoteTabKey(String sessionId) =>
      _remoteTabKeys.putIfAbsent(sessionId, GlobalKey.new);

  final ScrollController _stripScroll = ScrollController();

  double _lastTabRight = 0;
  bool showWorkspaceTabRef = false;

  @override
  void initState() {
    super.initState();
    if (isDesktop) windowManager.addListener(this);
    _stripScroll.addListener(_measureStrip);
    if (isDesktop) _refreshMaximized();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (isDesktop) windowManager.removeListener(this);
    _stripScroll.dispose();
    super.dispose();
  }

  void _measureStrip() {
    if (!mounted) return;
    final stripBox = _stripKey.currentContext?.findRenderObject() as RenderBox?;
    if (stripBox == null || (_tabOrder.isEmpty && !showWorkspaceTabRef)) {
      _setLastTabRight(0);
      return;
    }
    final stripWidth = stripBox.size.width;
    if (_stripScroll.hasClients &&
        _stripScroll.position.maxScrollExtent > 0.5) {
      _setLastTabRight(stripWidth);
      return;
    }
    double right = -1;
    void consider(GlobalKey key) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) return;
      final value = stripBox
          .globalToLocal(box.localToGlobal(Offset(box.size.width, 0)))
          .dx;
      if (value > right) right = value;
    }

    if (_tabOrder.isNotEmpty) consider(_keyFor(_tabOrder.last));
    if (showWorkspaceTabRef) consider(_workspaceTabKey);
    if (right < 0) {
      _setLastTabRight(stripWidth);
      return;
    }
    _setLastTabRight(right.clamp(0.0, stripWidth));
  }

  /// Creation time encoded in a session id. Terminal ids are
  /// `<micros>-<counter>`, remote ids are the raw `<micros>`.
  int _creationTime(String id) => int.tryParse(id.split('-').first) ?? 0;

  /// Stable display order shared by terminal and remote tabs (keys are
  /// `t:<id>` / `r:<id>`). New tabs are appended in creation order, and drag
  /// reordering mutates this list, so both kinds of tab behave identically.
  final List<String> _tabOrder = [];

  String _idOf(String tabKey) => tabKey.substring(2);

  bool _isRemoteKey(String tabKey) => tabKey.startsWith('r:');

  GlobalKey _keyFor(String tabKey) => _isRemoteKey(tabKey)
      ? _remoteTabKey(_idOf(tabKey))
      : _tabKey(_idOf(tabKey));

  /// Adds newly opened tabs and drops closed ones, keeping existing positions.
  void _reconcileTabOrder(
    List<TerminalSession> terminals,
    List<RemoteSession> remotes,
  ) {
    final keys = <String>{
      for (final terminal in terminals) 't:${terminal.id}',
      for (final remote in remotes) 'r:${remote.id}',
    };
    // A reconnected session gets a new id but keeps its place.
    for (final terminal in terminals) {
      final index = _tabOrder.indexOf('t:${terminal.replacesId}');
      if (index >= 0 && !_tabOrder.contains('t:${terminal.id}')) {
        _tabOrder[index] = 't:${terminal.id}';
      }
    }
    _tabOrder.removeWhere((key) => !keys.contains(key));
    _tabKeys.removeWhere((id, _) => !keys.contains('t:$id'));
    _remoteTabKeys.removeWhere((id, _) => !keys.contains('r:$id'));
    final missing = keys.where((key) => !_tabOrder.contains(key)).toList()
      ..sort(
        (a, b) => _creationTime(_idOf(a)).compareTo(_creationTime(_idOf(b))),
      );
    _tabOrder.addAll(missing);
  }

  void _setLastTabRight(double value) {
    final clamped = value.clamp(0.0, double.maxFinite);
    if (_lastTabRight != clamped) {
      setState(() => _lastTabRight = clamped);
    }
  }

  @override
  void onWindowResize() {
    _scheduleWindowSave();
  }

  @override
  void onWindowMove() {
    _scheduleWindowSave();
  }

  @override
  void onWindowMaximize() {
    if (!mounted) return;
    setState(() => _maximized = true);
    _scheduleWindowSave();
  }

  @override
  void onWindowUnmaximize() {
    if (!mounted) return;
    setState(() => _maximized = false);
    _scheduleWindowSave();
  }

  void _scheduleWindowSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () async {
      if (!mounted) return;
      final db = ref.read(appDatabaseProvider);
      if (await windowManager.isMaximized()) {
        await db.setSetting(_maximizedKey, 'true');
        return;
      }
      final bounds = await windowManager.getBounds();
      await db.setSetting(
        _sizeKey,
        '${bounds.width.round()}x${bounds.height.round()}',
      );
      await db.setSetting(
        _positionKey,
        '${bounds.left.round()},${bounds.top.round()}',
      );
      await db.setSetting(_maximizedKey, 'false');
    });
  }

  Future<void> _refreshMaximized() async {
    final maximized = await windowManager.isMaximized();
    if (mounted && maximized != _maximized) {
      setState(() => _maximized = maximized);
    }
  }

  void _updateDropIndex(Offset globalPos) {
    if (_tabOrder.isEmpty) return;
    var index = _tabOrder.length;
    var dropX = 0.0;
    var found = false;
    for (var i = 0; i < _tabOrder.length; i++) {
      final box =
          _keyFor(_tabOrder[i]).currentContext?.findRenderObject()
              as RenderBox?;
      if (box == null) continue;
      final left = box.localToGlobal(Offset.zero).dx;
      final right = left + box.size.width;
      if (globalPos.dx < right) {
        final before = globalPos.dx < left + box.size.width / 2;
        index = before ? i : i + 1;
        dropX = before ? left : right;
        found = true;
        break;
      }
    }
    if (!found) {
      final lastBox =
          _keyFor(_tabOrder.last).currentContext?.findRenderObject()
              as RenderBox?;
      if (lastBox != null) {
        index = _tabOrder.length;
        dropX = lastBox.localToGlobal(Offset(lastBox.size.width, 0)).dx;
      }
    }
    if (index != _dropIndex || dropX != _dropGlobalX) {
      setState(() {
        _dropIndex = index;
        _dropGlobalX = dropX;
      });
    }
  }

  void _commitStripDrop(String draggedId) {
    final wsIds = ref.read(workspaceSessionIdsProvider);
    final dropIndex = _dropIndex;

    if (wsIds.contains(draggedId)) {
      ref.read(workspaceSessionIdsProvider.notifier).state = wsIds
          .where((id) => id != draggedId)
          .toList();
      setState(() {
        _dropIndex = null;
        _dropGlobalX = 0;
      });
      return;
    }

    final dragKey = _tabOrder.contains('r:$draggedId')
        ? 'r:$draggedId'
        : 't:$draggedId';
    if (dropIndex != null && _tabOrder.contains(dragKey)) {
      final from = _tabOrder.indexOf(dragKey);
      var to = dropIndex.clamp(0, _tabOrder.length);
      _tabOrder.removeAt(from);
      if (to > from) to -= 1;
      _tabOrder.insert(to.clamp(0, _tabOrder.length), dragKey);
    }
    setState(() {
      _dropIndex = null;
      _dropGlobalX = 0;
    });
  }

  double _indicatorLeft(BuildContext context) {
    final stripBox = _stripKey.currentContext?.findRenderObject() as RenderBox?;
    if (stripBox == null) return 0;
    return stripBox.globalToLocal(Offset(_dropGlobalX, 0)).dx;
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(sessionManagerProvider);
    final sessions = manager.sessions;
    final activeId = manager.activeSessionId;
    final section = ref.watch(appSectionProvider);
    final inTerminals = section == AppSection.terminals;
    final wsOpen = ref.watch(workspaceOpenProvider);
    final wsIds = ref.watch(workspaceSessionIdsProvider);
    final remoteManager = ref.watch(remoteManagerProvider);
    final remoteSessions = remoteManager.sessions;

    WidgetsBinding.instance.addPostFrameCallback((_) => _measureStrip());

    final visible = [
      for (final s in sessions)
        if (!wsIds.contains(s.id)) s,
    ];

    final showWorkspaceTab = sessions.any(
      (s) => !s.isClosed && wsIds.contains(s.id),
    );
    showWorkspaceTabRef = showWorkspaceTab;

    _reconcileTabOrder(visible, remoteSessions);
    final terminalsById = {
      for (final session in visible) 't:${session.id}': session,
    };
    final remotesById = {
      for (final session in remoteSessions) 'r:${session.id}': session,
    };

    Widget tab(String key) {
      final remote = remotesById[key];
      if (remote != null) {
        return _DraggableTab(
          key: _remoteTabKey(remote.id),
          id: remote.id,
          child: RemoteTab(
            session: remote,
            selected:
                section == AppSection.remotes &&
                remoteManager.activeId == remote.id,
            onTap: () => _selectRemote(remoteManager, remote.id),
            onClose: () => remoteManager.close(remote.id),
            onReconnect: () => remoteManager.reconnect(remote.id),
            onDuplicate: () => remoteManager.duplicate(remote.id),
            onRename: (title) => remoteManager.rename(remote.id, title),
          ),
        );
      }
      final session = terminalsById[key]!;
      return _DraggableTab(
        key: _tabKey(session.id),
        id: session.id,
        child: SessionTab(
          session: session,
          selected: inTerminals && !wsOpen && session.id == activeId,
          onTap: () => _selectSession(manager, session.id),
          onClose: () => manager.closeSession(session),
          onReconnect: () => manager.reconnect(session),
          onDuplicate: () => manager.duplicateSession(session),
          onRename: (label) => manager.renameSession(session, label),
        ),
      );
    }

    final tabCount = _tabOrder.length + (showWorkspaceTab ? 1 : 0);
    final width = MediaQuery.sizeOf(context).width;

    return SizedBox(
      height: _barHeight,
      child: Padding(
        padding: EdgeInsets.only(
          left: isPhone(context) ? 0 : 4,
          right: isDesktop && !Platform.isMacOS ? 8 : 12,
        ),
        child: Row(
          children: [
            // Without the sidebar the buttons of a Mac window are drawn here.
            if (Platform.isMacOS && isPhone(context))
              const WindowDragRegion(child: SizedBox(width: 76)),
            Expanded(
              child: DragTarget<String>(
                onWillAcceptWithDetails: (_) => true,
                onMove: (details) => _updateDropIndex(details.offset),
                onAcceptWithDetails: (details) =>
                    _commitStripDrop(details.data),
                onLeave: (_) {
                  if (_dropIndex != null) {
                    setState(() {
                      _dropIndex = null;
                      _dropGlobalX = 0;
                    });
                  }
                },
                builder: (context, candidateData, rejectedData) {
                  final showIndicator =
                      _dropIndex != null && candidateData.isNotEmpty;
                  return Stack(
                    key: _stripKey,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: TabView.height,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(
                            context,
                          ).copyWith(scrollbars: false),
                          child: Listener(
                            onPointerSignal: _scrollStrip,
                            child: ListView.separated(
                              controller: _stripScroll,
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.only(left: 14),
                              itemCount: tabCount,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 2),
                              itemBuilder: (context, index) =>
                                  index < _tabOrder.length
                                  ? tab(_tabOrder[index])
                                  : _WorkspaceTab(
                                      key: _workspaceTabKey,
                                      open: wsOpen && inTerminals,
                                      onTap: _openWorkspace,
                                    ),
                            ),
                          ),
                        ),
                      ),
                      if (showIndicator)
                        Positioned(
                          left: _indicatorLeft(context) - 1,
                          bottom: 8,
                          height: 28,
                          width: 2,
                          child: IgnorePointer(
                            child: ColoredBox(color: AppColors.hi),
                          ),
                        ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: _barHeight - TabView.height,
                        child: const WindowDragRegion(child: SizedBox.expand()),
                      ),
                      Positioned(
                        left: _lastTabRight,
                        right: 0,
                        top: 0,
                        bottom: 0,
                        child: const WindowDragRegion(child: SizedBox.expand()),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            const _SnippetsToggle(),
            _FindButton(wide: width >= 1100),
            if (isDesktop && !Platform.isMacOS) ...[
              const SizedBox(width: 8),
              HoverButton(
                width: 36,
                icon: (color) => WindowIcon(WindowShape.minimize, color: color),
                tooltip: 'Minimize',
                onTap: () => windowManager.minimize(),
              ),
              HoverButton(
                width: 36,
                icon: (color) => WindowIcon(
                  _maximized ? WindowShape.restore : WindowShape.maximize,
                  color: color,
                ),
                tooltip: _maximized ? 'Restore' : 'Maximize',
                onTap: () => _toggleMaximize(),
              ),
              HoverButton(
                width: 36,
                icon: (color) => WindowIcon(WindowShape.close, color: color),
                tooltip: 'Close',
                onTap: () => windowManager.close(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The mouse wheel moves the tabs sideways.
  void _scrollStrip(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_stripScroll.hasClients) return;
    final position = _stripScroll.position;
    if (position.maxScrollExtent <= 0) return;
    _stripScroll.jumpTo(
      (position.pixels + event.scrollDelta.dy).clamp(
        0.0,
        position.maxScrollExtent,
      ),
    );
  }

  void _openWorkspace() {
    ref.read(workspaceOpenProvider.notifier).state = true;
    ref.read(appSectionProvider.notifier).state = AppSection.terminals;
    ref.read(liveSessionViewProvider.notifier).state = true;
  }

  void _selectSession(SessionManager manager, String id) {
    manager.activeSessionId = id;
    ref.read(workspaceOpenProvider.notifier).state = false;
    ref.read(appSectionProvider.notifier).state = AppSection.terminals;
    ref.read(liveSessionViewProvider.notifier).state = true;
  }

  void _selectRemote(RemoteSessionManager manager, String id) {
    manager.setActive(id);
    ref.read(workspaceOpenProvider.notifier).state = false;
    ref.read(appSectionProvider.notifier).state = AppSection.remotes;
    ref.read(liveSessionViewProvider.notifier).state = true;
  }

  Future<void> _toggleMaximize() async {
    if (_maximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }
}

/// Moves the window. Does nothing on a phone.
class WindowDragRegion extends StatelessWidget {
  final Widget child;

  const WindowDragRegion({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) return IgnorePointer(child: child);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => windowManager.startDragging(),
      child: child,
    );
  }
}

class WindowResizeHandles extends StatefulWidget {
  const WindowResizeHandles({super.key});

  static const double _strip = 6;
  static const double _corner = 10;

  @override
  State<WindowResizeHandles> createState() => _WindowResizeHandlesState();
}

class _WindowResizeHandlesState extends State<WindowResizeHandles>
    with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _refreshMaximized();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _maximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _maximized = false);
  }

  Future<void> _refreshMaximized() async {
    final maximized = await windowManager.isMaximized();
    if (mounted && maximized != _maximized) {
      setState(() => _maximized = maximized);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_maximized) return const SizedBox.shrink();
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: WindowResizeHandles._strip,
          child: _ResizeHandle(
            edge: ResizeEdge.top,
            cursor: SystemMouseCursors.resizeUpDown,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          width: WindowResizeHandles._corner,
          height: WindowResizeHandles._corner,
          child: _ResizeHandle(
            edge: ResizeEdge.topLeft,
            cursor: SystemMouseCursors.resizeUpLeftDownRight,
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          width: WindowResizeHandles._corner,
          height: WindowResizeHandles._corner,
          child: _ResizeHandle(
            edge: ResizeEdge.topRight,
            cursor: SystemMouseCursors.resizeUpRightDownLeft,
          ),
        ),
      ],
    );
  }
}

class _ResizeHandle extends StatelessWidget {
  final ResizeEdge edge;
  final MouseCursor cursor;

  const _ResizeHandle({required this.edge, required this.cursor});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: cursor,
      child: Listener(
        onPointerDown: (_) => windowManager.startResizing(edge),
        behavior: HitTestBehavior.opaque,
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _DraggableTab extends StatelessWidget {
  const _DraggableTab({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Draggable<String>(
      data: id,
      feedback: Material(
        color: Colors.transparent,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            boxShadow: AppColors.popShadow,
          ),
          child: child,
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: child),
      child: child,
    );
  }
}

/// Opens the snippets next to a session.
class _SnippetsToggle extends ConsumerWidget {
  const _SnippetsToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(appSectionProvider);
    // The toolbar of a remote desktop has its own button.
    if (section != AppSection.terminals) {
      return const SizedBox.shrink();
    }
    final open = ref.watch(terminalSnippetsOpenProvider);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: LineButton(
        shape: LineShape.code,
        selected: open,
        tooltip: open ? 'Hide snippets' : 'Show snippets',
        onTap: () =>
            ref.read(terminalSnippetsOpenProvider.notifier).state = !open,
      ),
    );
  }
}

class _FindButton extends ConsumerStatefulWidget {
  const _FindButton({required this.wide});

  final bool wide;

  @override
  ConsumerState<_FindButton> createState() => _FindButtonState();
}

class _FindButtonState extends ConsumerState<_FindButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => showCommandPalette(ref),
      onHover: (value) => setState(() => _hovered = value),
      hoverColor: Colors.transparent,
      customBorder: const StadiumBorder(),
      child: Container(
        width: widget.wide ? 270 : 190,
        height: 36,
        padding: const EdgeInsets.only(left: 13, right: 8),
        decoration: ShapeDecoration(
          color: _hovered ? AppColors.card : AppColors.glass,
          shape: const StadiumBorder(),
        ),
        child: Row(
          children: [
            LineIcon(LineShape.search, color: AppColors.textSecondary),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Search or connect',
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            if (widget.wide) KeyHint(Platform.isMacOS ? '⌘ K' : 'Ctrl K'),
          ],
        ),
      ),
    );
  }
}

/// Several terminals next to each other.
class _WorkspaceTab extends ConsumerWidget {
  final bool open;
  final VoidCallback onTap;

  const _WorkspaceTab({super.key, required this.open, required this.onTap});

  Future<void> _showMenu(
    BuildContext context,
    WidgetRef ref,
    Offset position,
  ) async {
    final columns = ref.read(workspaceColumnsProvider);
    final action = await showContextMenuAt<int>(
      context: context,
      globalPosition: position,
      items: [
        for (final n in const [1, 2, 3, 4])
          AppMenuItem(
            value: n,
            label: plural(n, 'column'),
            icon: n == columns
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
          ),
        const PopupMenuDivider(),
        const AppMenuItem(
          value: 0,
          icon: Icons.close_fullscreen,
          label: 'Close split view',
        ),
      ],
    );
    if (action == null || !context.mounted) return;
    if (action > 0) {
      ref.read(workspaceColumnsProvider.notifier).state = action;
    } else {
      ref.read(workspaceSessionIdsProvider.notifier).state = const [];
      ref.read(workspaceOpenProvider.notifier).state = false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      workspaceSessionIdsProvider.select((ids) => ids.length),
    );
    final color = open ? AppColors.textPrimary : AppColors.textSecondary;
    return InkWell(
      onTap: onTap,
      onSecondaryTapDown: (details) =>
          _showMenu(context, ref, details.globalPosition),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 0, 5, 0),
        decoration: BoxDecoration(
          color: open ? AppColors.active : null,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.grid_view_outlined, size: 15, color: color),
            const SizedBox(width: 9),
            Text(
              'Split view · $count',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
            const SizedBox(width: 4),
            MoreButton(
              icon: Icons.expand_more,
              tooltip: 'Columns',
              size: 26,
              onOpen: (position) => _showMenu(context, ref, position),
            ),
          ],
        ),
      ),
    );
  }
}
