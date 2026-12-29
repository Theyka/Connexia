import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xterm/xterm.dart';

import '../../core/debug_log.dart';
import '../../core/shortcuts.dart';
import '../../core/ssh/session_manager.dart';
import '../../core/terminal/scrollback_search.dart';
import '../../core/terminal/themes.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../widgets/kit.dart';
import '../widgets/session_cover.dart';
import '../widgets/session_tab.dart';
import '../widgets/snippets_sidebar.dart';
import '../widgets/typed_text.dart';

/// Whether typing happens on a keyboard on the screen.
bool get _isTouch =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class TerminalScreen extends ConsumerStatefulWidget {
  const TerminalScreen({super.key});

  @override
  ConsumerState<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends ConsumerState<TerminalScreen>
    with SnippetEditorHost {
  bool _showSearch = false;
  final _searchController = TextEditingController();
  final Map<String, ScrollbackSearch> _searches = {};
  final Map<String, FocusNode> _paneFocusNodes = {};
  final GlobalKey _terminalAreaKey = GlobalKey();
  String? _loggedTheme;

  final Map<String, double> _sessionFontSize = {};

  /// The keyboard was put away on purpose. It stays away until the terminal
  /// gets the focus again.
  bool _keyboardHidden = false;

  FocusNode _focusNodeFor(TerminalSession session) =>
      _paneFocusNodes.putIfAbsent(session.id, () {
        final node = FocusNode();
        node.addListener(() {
          if (node.hasFocus) _keyboardHidden = false;
        });
        return node;
      });

  void _hideKeyboard() {
    _keyboardHidden = true;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  double _fontSizeFor(TerminalSession session, double global) =>
      _sessionFontSize[session.id] ?? global;

  void _pruneFocusNodes(List<TerminalSession> sessions) {
    final live = sessions.map((s) => s.id).toSet();
    final stale = _paneFocusNodes.keys
        .where((id) => !live.contains(id))
        .toList();
    for (final id in stale) {
      _paneFocusNodes.remove(id)!.dispose();
    }
    _sessionFontSize.removeWhere((id, _) => !live.contains(id));
    // Each search holds on to its terminal and thus the whole scrollback.
    _searches.removeWhere((id, _) => !live.contains(id));
  }

  @override
  void dispose() {
    _searchController.dispose();
    for (final node in _paneFocusNodes.values) {
      node.dispose();
    }
    _searches.clear();
    super.dispose();
  }

  TerminalSession? _activeSession(List<TerminalSession> sessions) {
    if (sessions.isEmpty) return null;
    final activeId = ref.read(sessionManagerProvider).activeSessionId;
    if (activeId != null) {
      for (final session in sessions) {
        if (session.id == activeId) return session;
      }
    }
    return sessions.first;
  }

  ScrollbackSearch _searchFor(TerminalSession session) {
    final existing = _searches[session.id];
    if (existing != null) return existing;
    final search = ScrollbackSearch(
      terminal: session.terminal,
      controller: session.controller,
    );
    _searches[session.id] = search;
    return search;
  }

  Widget _buildPane(
    TerminalSession session,
    TerminalTheme theme,
    double globalFontSize,
    SessionManager manager,
    String activeId, {
    VoidCallback? onActivate,
    Map<ShortcutActivator, Intent>? shortcuts,
    bool visible = true,
  }) {
    return _TerminalPane(
      key: ValueKey(session.id),
      session: session,
      visible: visible,
      theme: theme,
      fontSize: _fontSizeFor(session, globalFontSize),
      focusNode: _focusNodeFor(session),
      isActive: session.id == activeId,
      search: _searchFor(session),
      showSearch: _showSearch && session.id == activeId,
      onToggleSearch: () => setState(() => _showSearch = !_showSearch),
      onHideKeyboard: _hideKeyboard,
      onKeyEvent: (node, event) => _handleKeyEvent(session, node, event),
      onZoom: (delta) => _zoomBy(delta, session),
      onZoomReset: () => _zoomReset(session),
      onResolveHostKey: (accept) =>
          manager.resolveHostKey(session, accept: accept),
      onReconnect: () => manager.reconnect(session),
      onStopAutoRetry: () => manager.stopAutoRetry(session),
      onCloseSession: () => _closeWorkspaceSession(manager, session),
      onActivate: onActivate,
      shortcuts: shortcuts,
    );
  }

  Map<ShortcutActivator, Intent> _xtermShortcuts() {
    final custom = ref
        .read(settingsControllerProvider)
        .settings
        .customShortcuts;
    final copyChord = resolveShortcut(custom, 'copy');
    final pasteChord = resolveShortcut(custom, 'paste');
    return {
      if (copyChord != null)
        copyChord.toActivator(): CopySelectionTextIntent.copy,
      if (pasteChord != null)
        pasteChord.toActivator(): const PasteTextIntent(
          SelectionChangedCause.keyboard,
        ),
    };
  }

  Widget _terminalContent(
    List<TerminalSession> sessions,
    TerminalSession active,
    TerminalTheme theme,
    double fontSize,
    SessionManager manager,
  ) {
    final wsIds = ref.watch(workspaceSessionIdsProvider);
    final wsOpen = ref.watch(workspaceOpenProvider);
    final byId = {for (final s in sessions) s.id: s};
    final wsSessions = [
      for (final id in wsIds)
        if (byId[id] != null) byId[id]!,
    ];
    if (!wsOpen || wsSessions.isEmpty) {
      final xtermShortcuts = _xtermShortcuts();
      return IndexedStack(
        index: sessions.indexWhere((s) => s.id == active.id),
        children: [
          for (final session in sessions)
            _buildPane(
              session,
              theme,
              fontSize,
              manager,
              active.id,
              shortcuts: xtermShortcuts,
              visible: session.id == active.id,
            ),
        ],
      );
    }

    final columns = ref.watch(workspaceColumnsProvider);
    final cols = columns.clamp(1, wsSessions.length).toInt();
    final rows = (wsSessions.length + cols - 1) ~/ cols;
    final xtermShortcuts = _xtermShortcuts();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            children: [
              for (var r = 0; r < rows; r++)
                Expanded(
                  child: Row(
                    children: [
                      for (var c = 0; c < cols; c++)
                        Expanded(
                          child: Container(
                            margin: EdgeInsets.only(
                              right: c < cols - 1 ? 1.0 : 0,
                              bottom: r < rows - 1 ? 1.0 : 0,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                right: c < cols - 1
                                    ? BorderSide(
                                        color: AppColors.border,
                                        width: 1,
                                      )
                                    : BorderSide.none,
                                bottom: r < rows - 1
                                    ? BorderSide(
                                        color: AppColors.border,
                                        width: 1,
                                      )
                                    : BorderSide.none,
                              ),
                            ),
                            child: _workspaceCell(
                              wsSessions,
                              r * cols + c,
                              theme,
                              fontSize,
                              manager,
                              active.id,
                              shortcuts: xtermShortcuts,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _workspaceCell(
    List<TerminalSession> wsSessions,
    int index,
    TerminalTheme theme,
    double fontSize,
    SessionManager manager,
    String activeId, {
    Map<ShortcutActivator, Intent>? shortcuts,
  }) {
    if (index >= wsSessions.length) return const SizedBox.shrink();
    final session = wsSessions[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 40,
          child: SessionTab(
            session: session,
            selected: session.id == activeId,
            onTap: () => manager.activeSessionId = session.id,
            onClose: () => _closeWorkspaceSession(manager, session),
            onReconnect: () => manager.reconnect(session),
            onDuplicate: () => manager.duplicateSession(session),
            onRename: (label) => manager.renameSession(session, label),
          ),
        ),
        Expanded(
          child: _buildPane(
            session,
            theme,
            fontSize,
            manager,
            activeId,
            onActivate: () => manager.activeSessionId = session.id,
            shortcuts: shortcuts,
          ),
        ),
      ],
    );
  }

  void _closeWorkspaceSession(SessionManager manager, TerminalSession session) {
    final current = ref.read(workspaceSessionIdsProvider);
    ref.read(workspaceSessionIdsProvider.notifier).state = current
        .where((id) => id != session.id)
        .toList();
    if (current.length <= 1) {
      ref.read(workspaceOpenProvider.notifier).state = false;
    }
    manager.closeSession(session);
  }

  KeyEventResult _handleKeyEvent(
    TerminalSession session,
    FocusNode node,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final hk = HardwareKeyboard.instance;
    final ctrl = hk.isControlPressed;
    final alt = hk.isAltPressed;
    final shift = hk.isShiftPressed;
    final key = event.logicalKey;

    final altGr =
        alt &&
        !hk.logicalKeysPressed.contains(LogicalKeyboardKey.altLeft) &&
        event.character != null &&
        event.character!.isNotEmpty;
    if (altGr) {
      session.terminal.textInput(event.character!);
      return KeyEventResult.handled;
    }

    final custom = ref
        .read(settingsControllerProvider)
        .settings
        .customShortcuts;

    bool binding(String id, bool Function() defaultCheck) {
      final chord = resolveShortcut(custom, id);
      if (chord != null) return chord.matches(hk, key);
      return defaultCheck();
    }

    if (binding(
      'search',
      () => ctrl && shift && key == LogicalKeyboardKey.keyF,
    )) {
      setState(() => _showSearch = !_showSearch);
      return KeyEventResult.handled;
    }
    if (binding(
      'paste',
      () => ctrl && shift && key == LogicalKeyboardKey.keyV,
    )) {
      Clipboard.getData(Clipboard.kTextPlain).then((data) {
        if (data?.text != null) {
          session.terminal.paste(SessionManager.normalizePaste(data!.text!));
        }
      });
      return KeyEventResult.handled;
    }

    if (binding(
      'zoomIn',
      () =>
          ctrl &&
          !alt &&
          (key == LogicalKeyboardKey.equal ||
              key == LogicalKeyboardKey.numpadAdd),
    )) {
      _zoomBy(1, session);
      return KeyEventResult.handled;
    }
    if (binding(
      'zoomOut',
      () =>
          ctrl &&
          !alt &&
          (key == LogicalKeyboardKey.minus ||
              key == LogicalKeyboardKey.numpadSubtract),
    )) {
      _zoomBy(-1, session);
      return KeyEventResult.handled;
    }
    if (binding(
      'zoomReset',
      () => ctrl && !alt && key == LogicalKeyboardKey.digit0,
    )) {
      _zoomReset(session);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  static const double _minFontSize = 6;
  static const double _maxFontSize = 28;
  static const double _defaultFontSize = 14;

  static const int _minTuiCols = 80;
  static const int _minTuiRows = 24;

  Terminal? _sizeBadgeTerminal;
  DateTime? _sizeBadgeUntil;

  void _zoomBy(int delta, [TerminalSession? session]) {
    final controller = ref.read(settingsControllerProvider);
    if (session == null) {
      final current = controller.settings.fontSize;
      final next = (current + delta).clamp(_minFontSize, _maxFontSize);
      if (next == current) return;
      controller.update(controller.settings.copyWith(fontSize: next));
      return;
    }
    final current =
        _sessionFontSize[session.id] ?? controller.settings.fontSize;
    final next = (current + delta).clamp(_minFontSize, _maxFontSize);
    if (next == current) {
      _showSizeBadge(session.terminal);
      return;
    }
    if (delta > 0) {
      final predicted = (session.terminal.viewWidth * current / next).floor();
      final predictedRows = (session.terminal.viewHeight * current / next)
          .floor();
      final tooNarrow =
          session.terminal.viewWidth >= _minTuiCols && predicted < _minTuiCols;
      final tooShort =
          session.terminal.viewHeight >= _minTuiRows &&
          predictedRows < _minTuiRows;
      if (tooNarrow || tooShort) {
        _showSizeBadge(session.terminal);
        return;
      }
    }
    setState(() => _sessionFontSize[session.id] = next);
    _showSizeBadge(session.terminal);
  }

  void _showSizeBadge(Terminal terminal) {
    _sizeBadgeTerminal = terminal;
    _sizeBadgeUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    setState(() {});
  }

  void _zoomReset([TerminalSession? session]) {
    if (session == null) {
      final controller = ref.read(settingsControllerProvider);
      if (controller.settings.fontSize == _defaultFontSize) return;
      controller.update(
        controller.settings.copyWith(fontSize: _defaultFontSize),
      );
      return;
    }
    if (_sessionFontSize.remove(session.id) != null) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(sessionManagerProvider);
    final sessions = manager.sessions;
    final active = _activeSession(sessions);
    final settings = ref.watch(settingsControllerProvider).settings;
    final theme = terminalThemeByName(settings.terminalTheme).theme;
    if (settings.terminalTheme != _loggedTheme) {
      _loggedTheme = settings.terminalTheme;
      writeDebugLog(
        'TerminalScreen build: theme -> '
        '${settings.terminalTheme} (${theme.background})',
      );
    }

    final snippetEditor = watchSnippetEditor(AppSection.terminals);

    if (active == null) {
      return const SizedBox.shrink();
    }

    _pruneFocusNodes(sessions);

    final inTerminals = ref.watch(appSectionProvider) == AppSection.terminals;
    if (inTerminals && snippetEditor == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_keyboardHidden && !_isTypingHere()) {
          _paneFocusNodes[active.id]?.requestFocus();
        }
      });
    }

    final snippetsOpen = ref.watch(terminalSnippetsOpenProvider);

    Widget terminalArea = BesideSnippets(
      sidebar: !snippetsOpen
          ? null
          : SnippetsSidebar(
              headerActions: [
                ToolButton(
                  icon: Icons.search,
                  tooltip: 'Find in terminal (Ctrl+Shift+F)',
                  onTap: () {
                    _hideSnippetsOnPhone();
                    setState(() => _showSearch = !_showSearch);
                  },
                ),
              ],
              actions: [
                SnippetAction(
                  icon: Icons.play_arrow,
                  label: 'Run',
                  button: 'Run',
                  onSelected: (snippet) => _withSnippet(
                    manager.runInActiveSession(snippet.command),
                    manager,
                  ),
                ),
                SnippetAction(
                  icon: Icons.playlist_play,
                  label: 'Run in all sessions',
                  onSelected: (snippet) {
                    final count = manager.runInAllConnected(snippet.command);
                    showMessage(
                      context,
                      count == 0
                          ? 'No open sessions'
                          : 'Sent to ${plural(count, 'session')}',
                    );
                  },
                ),
                SnippetAction(
                  icon: Icons.content_paste,
                  label: 'Paste without running',
                  button: 'Paste',
                  onSelected: (snippet) => _withSnippet(
                    manager.pasteToActiveSession(snippet.command),
                    manager,
                  ),
                ),
              ],
              footer: _TextSizeBar(
                fontSize: settings.fontSize,
                onZoom: _zoomBy,
                onReset: _zoomReset,
              ),
            ),
      child: KeyedSubtree(
        key: _terminalAreaKey,
        child: _TileDropZone(
          terminalAreaKey: _terminalAreaKey,
          child: _terminalContent(
            sessions,
            active,
            theme,
            settings.fontSize,
            manager,
          ),
        ),
      ),
    );

    final sizeBadgeVisible =
        _sizeBadgeUntil != null && _sizeBadgeUntil!.isAfter(DateTime.now());

    terminalArea = Stack(
      children: [
        Positioned.fill(child: terminalArea),
        if (sizeBadgeVisible)
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: _TerminalSizeBadge(
                  terminal: _sizeBadgeTerminal!,
                  until: _sizeBadgeUntil!,
                ),
              ),
            ),
          ),
        snippetEditorLayer(snippetEditor),
      ],
    );

    return Scaffold(backgroundColor: AppColors.background, body: terminalArea);
  }

  /// Whether a text field next to or above the terminal has the keyboard.
  bool _isTypingHere() {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        focused.findAncestorWidgetOfExactType<EditableText>() != null &&
        identical(
          focused.findAncestorStateOfType<_TerminalScreenState>(),
          this,
        );
  }

  /// On a phone the snippets cover the terminal.
  void _hideSnippetsOnPhone() {
    if (isPhone(context)) {
      ref.read(terminalSnippetsOpenProvider.notifier).state = false;
    }
  }

  void _withSnippet(bool sent, SessionManager manager) {
    if (!sent) {
      showMessage(context, 'This session is not connected');
      return;
    }
    _hideSnippetsOnPhone();
    _paneFocusNodes[manager.activeSessionId]?.requestFocus();
  }
}

class _TerminalPane extends StatefulWidget {
  final TerminalSession session;
  final TerminalTheme theme;
  final double fontSize;
  final FocusNode focusNode;
  final bool isActive;
  final bool visible;
  final ScrollbackSearch search;
  final bool showSearch;
  final VoidCallback onToggleSearch;
  final VoidCallback onHideKeyboard;
  final FocusOnKeyEventCallback onKeyEvent;
  final ValueChanged<int> onZoom;
  final VoidCallback onZoomReset;
  final ValueChanged<bool> onResolveHostKey;
  final VoidCallback onReconnect;
  final VoidCallback onStopAutoRetry;

  final VoidCallback onCloseSession;

  final VoidCallback? onActivate;

  final Map<ShortcutActivator, Intent>? shortcuts;

  const _TerminalPane({
    super.key,
    required this.session,
    required this.theme,
    required this.fontSize,
    required this.focusNode,
    required this.isActive,
    this.visible = true,
    required this.search,
    required this.showSearch,
    required this.onToggleSearch,
    required this.onHideKeyboard,
    required this.onKeyEvent,
    required this.onZoom,
    required this.onZoomReset,
    required this.onResolveHostKey,
    required this.onReconnect,
    required this.onStopAutoRetry,
    required this.onCloseSession,
    this.onActivate,
    this.shortcuts,
  });

  @override
  State<_TerminalPane> createState() => _TerminalPaneState();
}

class _TerminalPaneState extends State<_TerminalPane> {
  static const double _gap = 12;

  Size? _lastSentPixels;

  Timer? _resizeDebounce;
  int? _pendingCols;
  int? _pendingRows;
  int? _pendingPixelWidth;
  int? _pendingPixelHeight;
  bool _hasAppliedResize = false;

  final ScrollController _terminalScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _requestFocusWhenActive();

    for (final delay in const [60, 250, 800]) {
      Future.delayed(Duration(milliseconds: delay), () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _resizeDebounce?.cancel();
    _terminalScrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _TerminalPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.theme != widget.theme) {
      writeDebugLog(
        'Pane didUpdateWidget: theme -> ${widget.theme.background} '
        '(was ${oldWidget.theme.background})',
      );
    }
    final becameActive = widget.isActive && !oldWidget.isActive;
    final wasConnected = oldWidget.session.status == SessionStatus.connected;
    final nowConnected = widget.session.status == SessionStatus.connected;
    if (becameActive || (!wasConnected && nowConnected)) {
      _requestFocusWhenActive();
    }
    if (oldWidget.visible && !widget.visible) {
      _resizeDebounce?.cancel();
      _resizeDebounce = null;
    }
  }

  void _typeText(String text) {
    final terminal = widget.session.terminal;
    // Line ends, tabs and backspaces have to arrive as those keys.
    text
        .replaceAll('\r\n', '\r')
        .splitMapJoin(
          RegExp('[\r\n\t\b]'),
          onMatch: (match) {
            terminal.keyInput(switch (match[0]) {
              '\t' => TerminalKey.tab,
              '\b' => TerminalKey.backspace,
              _ => TerminalKey.enter,
            });
            return '';
          },
          onNonMatch: (part) {
            if (part.isNotEmpty) terminal.textInput(part);
            return '';
          },
        );
    _scrollToBottom();
  }

  void _scrollToBottom() {
    if (_terminalScrollController.hasClients) {
      _terminalScrollController.jumpTo(
        _terminalScrollController.position.maxScrollExtent,
      );
    }
  }

  void _requestFocusWhenActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive) widget.focusNode.requestFocus();
    });
  }

  void _syncViewportSize(BuildContext context, Size size) {
    final terminal = widget.session.terminal;

    final painter = TerminalPainter(
      theme: widget.theme,
      textStyle: TerminalStyle(
        fontSize: widget.fontSize,
        fontFamily: 'JetBrainsMono',
        height: 1.15,
      ),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final cell = painter.cellSize;

    if (!cell.width.isFinite ||
        !cell.height.isFinite ||
        cell.width <= 0 ||
        cell.height <= 0) {
      return;
    }
    if (!size.isFinite) return;

    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final viewportWidth = size.width - _gap * 2;
    final viewportHeight = size.height - _gap * 2 - bottomInset;
    final cols = (viewportWidth / cell.width).floor().clamp(1, 100000);
    final rows = (viewportHeight / cell.height).floor().clamp(1, 100000);

    final pixels = Size(
      (cols * cell.width).round().toDouble(),
      (rows * cell.height).round().toDouble(),
    );
    if (terminal.viewWidth != cols ||
        terminal.viewHeight != rows ||
        _lastSentPixels != pixels) {
      _lastSentPixels = pixels;
      _pendingCols = cols;
      _pendingRows = rows;
      _pendingPixelWidth = pixels.width.round();
      _pendingPixelHeight = pixels.height.round();
      _resizeDebounce?.cancel();
      if (!_hasAppliedResize) {
        _applyPendingResize();
      } else {
        _resizeDebounce = Timer(
          const Duration(milliseconds: 90),
          _applyPendingResize,
        );
      }
    }
  }

  void _applyPendingResize() {
    _resizeDebounce?.cancel();
    _resizeDebounce = null;
    final cols = _pendingCols;
    final rows = _pendingRows;
    final pixelWidth = _pendingPixelWidth;
    final pixelHeight = _pendingPixelHeight;
    if (cols == null ||
        rows == null ||
        pixelWidth == null ||
        pixelHeight == null) {
      return;
    }
    if (!mounted) return;
    _hasAppliedResize = true;
    try {
      widget.session.terminal.resize(cols, rows, pixelWidth, pixelHeight);
    } catch (e, st) {
      writeDebugLog('terminal resize failed: $e\n$st');
    }
  }

  Widget _withPinchZoom(bool enabled, Widget child) {
    if (!enabled) return child;
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _PinchZoomGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<_PinchZoomGestureRecognizer>(
              () => _PinchZoomGestureRecognizer(
                debugOwner: this,
                supportedDevices: const {PointerDeviceKind.touch},
                onZoomStep: widget.onZoom,
              ),
              (_) {},
            ),
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final address = '${session.request.address}:${session.request.port}';
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = _isTouch;
        final terminalSize = isMobile
            ? Size(
                constraints.maxWidth,
                constraints.maxHeight - _MobileKeyToolbar.kHeight,
              )
            : constraints.biggest;
        if (widget.visible) {
          _syncViewportSize(context, terminalSize);
        }

        Widget terminalArea = Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent &&
                HardwareKeyboard.instance.isControlPressed) {
              final dy = event.scrollDelta.dy;
              if (dy != 0) {
                widget.onZoom(dy < 0 ? 1 : -1);
              }
            }
          },
          child: TerminalView(
            session.terminal,
            controller: session.controller,
            theme: widget.theme,
            padding: const EdgeInsets.all(_gap),

            autoResize: false,
            scrollController: _terminalScrollController,
            textStyle: TerminalStyle(
              fontSize: widget.fontSize,
              fontFamily: 'JetBrainsMono',
              height: 1.15,
            ),

            shortcuts:
                widget.shortcuts ??
                {
                  SingleActivator(
                    LogicalKeyboardKey.keyC,
                    control: true,
                    shift: true,
                  ): CopySelectionTextIntent.copy,
                  SingleActivator(
                    LogicalKeyboardKey.keyV,
                    control: true,
                    shift: true,
                  ): const PasteTextIntent(
                    SelectionChangedCause.keyboard,
                  ),
                },
            backgroundOpacity: 1,
            autofocus: widget.isActive,
            focusNode: widget.focusNode,

            hardwareKeyboardOnly: !isMobile,
            deleteDetection: defaultTargetPlatform == TargetPlatform.iOS,
            onKeyEvent: widget.onKeyEvent,
            onTapUp: (_, _) {
              widget.focusNode.requestFocus();
              widget.onActivate?.call();
            },
            onSecondaryTapDown: (details, _) {
              _showContextMenu(context, details.globalPosition);
            },
          ),
        );
        return Stack(
          children: [
            Positioned.fill(
              child: MediaQuery.removePadding(
                context: context,

                removeTop: true,
                child: Column(
                  children: [
                    Expanded(
                      child: Scrollbar(
                        controller: _terminalScrollController,
                        thumbVisibility: !isMobile,

                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(
                            context,
                          ).copyWith(scrollbars: false),

                          child: TypedText(
                            focusNode: widget.focusNode,
                            onText: _typeText,
                            child: _withPinchZoom(isMobile, terminalArea),
                          ),
                        ),
                      ),
                    ),
                    if (isMobile)
                      _MobileKeyToolbar(
                        session: session,
                        focusNode: widget.focusNode,
                        onCopy: _copy,
                        onPaste: _paste,
                        onHideKeyboard: widget.onHideKeyboard,
                      ),
                  ],
                ),
              ),
            ),
            if (session.status == SessionStatus.connecting)
              Positioned.fill(
                child: SessionMessage(
                  title:
                      '${session.autoRetry ? 'Reconnecting' : 'Connecting'} to '
                      '${session.label}',
                  text: address,
                  actions: [
                    OutlinedButton(
                      onPressed: widget.onCloseSession,
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ),
            if (session.status == SessionStatus.verifyingHostKey)
              Positioned.fill(
                child: HostKeyCard(
                  address: address,
                  keyType: session.acceptedKeyType ?? 'unknown type',
                  fingerprint: session.acceptedFingerprint ?? '',
                  changed: session.hostKeyMismatch,
                  oldKeyType: session.mismatchExpectedType,
                  oldFingerprint: session.mismatchExpectedFingerprint,
                  onAnswer: widget.onResolveHostKey,
                ),
              ),
            if (session.status == SessionStatus.error)
              Positioned.fill(
                child: SessionMessage(
                  icon: Icons.error_outline,
                  iconColor: AppColors.danger,
                  title: 'Could not connect to ${session.label}',
                  text: session.error ?? 'The connection failed',
                  actions: [
                    OutlinedButton(
                      onPressed: widget.onCloseSession,
                      child: const Text('Close'),
                    ),
                    if (session.error case final error?)
                      OutlinedButton(
                        onPressed: () =>
                            copyText(context, error, 'Message copied'),
                        child: const Text('Copy message'),
                      ),
                    FilledButton.icon(
                      onPressed: widget.onReconnect,
                      icon: const Icon(Icons.refresh, size: 17),
                      label: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            if (session.status == SessionStatus.disconnected ||
                (session.autoRetry && session.status == SessionStatus.error))
              Positioned(
                left: 16,
                right: 16,
                bottom: isMobile ? _MobileKeyToolbar.kHeight + 16 : 16,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (session.status == SessionStatus.disconnected)
                      FloatChip(
                        children: [
                          const Text('Disconnected'),
                          FilledButton.icon(
                            style: smallButtonStyle(),
                            onPressed: widget.onReconnect,
                            icon: const Icon(Icons.refresh, size: 15),
                            label: const Text('Reconnect'),
                          ),
                        ],
                      ),
                    if (session.autoRetry)
                      _RetryChip(
                        session: session,
                        onStop: widget.onStopAutoRetry,
                      ),
                  ],
                ),
              ),
            if (widget.showSearch)
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Align(
                  alignment: Alignment.topRight,
                  child: _FindBar(
                    search: widget.search,
                    onClose: widget.onToggleSearch,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The selected text, also when new output has moved it.
  String? _selectedText() {
    final controller = widget.session.controller;
    final text = controller.selectionText;
    if (text != null && text.isNotEmpty) return text;
    final terminal = widget.session.terminal;
    final range =
        controller.effectiveFrozenRange(
          terminal.buffer.lines.absoluteStartIndex,
        ) ??
        controller.selection;
    return range == null ? null : terminal.buffer.getText(range);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text ?? '';
    if (text.isEmpty) return showMessage(context, 'Nothing to paste');
    widget.session.terminal.paste(SessionManager.normalizePaste(text));
    _scrollToBottom();
  }

  void _copy() {
    final text = _selectedText();
    if (text == null || text.isEmpty) return;
    // No message: it would cover the bar, and the selection goes away.
    Clipboard.setData(ClipboardData(text: text));
    widget.session.controller.clearSelection();
  }

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final selected = _selectedText();
    final run = await showContextMenuAt<VoidCallback>(
      context: context,
      globalPosition: position,
      items: [
        AppMenuItem(
          value: () {
            Clipboard.setData(ClipboardData(text: selected!));
            widget.session.controller.clearSelection();
          },
          enabled: selected != null && selected.isNotEmpty,
          icon: Icons.copy_outlined,
          label: 'Copy',
        ),
        AppMenuItem(value: _paste, icon: Icons.content_paste, label: 'Paste'),
        AppMenuItem(
          value: widget.onToggleSearch,
          icon: Icons.search,
          label: 'Find',
        ),
      ],
    );
    if (run != null && mounted) run();
  }
}

class _RetryChip extends StatelessWidget {
  const _RetryChip({required this.session, required this.onStop});

  final TerminalSession session;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final wait = session.nextRetryAt?.difference(DateTime.now());
    final seconds = ((wait?.inMilliseconds ?? 0) / 1000).ceil();
    return FloatChip(
      children: [
        const SizedBox.square(
          dimension: 15,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        Text('Trying again in ${seconds < 1 ? 1 : seconds} s'),
        TextButton(
          style: smallButtonStyle(),
          onPressed: onStop,
          child: const Text('Stop'),
        ),
      ],
    );
  }
}

/// Looks for text in everything the terminal still remembers.
class _FindBar extends StatefulWidget {
  const _FindBar({required this.search, required this.onClose});

  final ScrollbackSearch search;
  final VoidCallback onClose;

  @override
  State<_FindBar> createState() => _FindBarState();
}

class _FindBarState extends State<_FindBar> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    // The terminal has the keyboard, so autofocus would do nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    widget.search.clear();
    super.dispose();
  }

  void _move(int by) {
    final search = widget.search;
    if (search.total > 0) {
      setState(() => search.moveTo(search.currentIndex + by));
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = widget.search;
    final found = search.total > 0;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Container(
        constraints: const BoxConstraints(maxWidth: 400),
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: AppColors.border),
          boxShadow: AppColors.popShadow,
        ),
        child: OnCard(
          child: Row(
            children: [
              Expanded(
                child: SearchBox(
                  controller: _controller,
                  focusNode: _focusNode,
                  hint: 'Find in terminal',
                  onChanged: (value) => setState(() => search.search(value)),
                  onSubmitted: (_) {
                    _move(1);
                    _focusNode.requestFocus();
                  },
                ),
              ),
              if (_controller.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    found
                        ? '${search.currentIndex + 1} of ${search.total}'
                        : 'Not found',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              ToolButton(
                icon: Icons.keyboard_arrow_up,
                iconSize: 19,
                tooltip: 'Previous match',
                onTap: found ? () => _move(-1) : null,
              ),
              ToolButton(
                icon: Icons.keyboard_arrow_down,
                iconSize: 19,
                tooltip: 'Next match',
                onTap: found ? () => _move(1) : null,
              ),
              ToolButton(
                icon: Icons.close,
                tooltip: 'Close (Esc)',
                onTap: widget.onClose,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextSizeBar extends StatelessWidget {
  const _TextSizeBar({
    required this.fontSize,
    required this.onZoom,
    required this.onReset,
  });

  final double fontSize;
  final ValueChanged<int> onZoom;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.borderStrong)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Text size',
              style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
            ),
          ),
          ToolButton(
            icon: Icons.remove,
            iconSize: 16,
            tooltip: 'Smaller (Ctrl -)',
            onTap: fontSize > _TerminalScreenState._minFontSize
                ? () => onZoom(-1)
                : null,
          ),
          Tooltip(
            message: 'Normal size (Ctrl 0)',
            child: InkWell(
              onTap: onReset,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 46,
                height: 32,
                child: Center(
                  child: Text(
                    '${(fontSize / _TerminalScreenState._defaultFontSize * 100).round()}%',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ToolButton(
            icon: Icons.add,
            iconSize: 16,
            tooltip: 'Larger (Ctrl +)',
            onTap: fontSize < _TerminalScreenState._maxFontSize
                ? () => onZoom(1)
                : null,
          ),
        ],
      ),
    );
  }
}

/// The keys that a phone's keyboard does not have. They scroll sideways; what
/// is needed all the time stays at the right.
class _MobileKeyToolbar extends StatefulWidget {
  const _MobileKeyToolbar({
    required this.session,
    required this.focusNode,
    required this.onCopy,
    required this.onPaste,
    required this.onHideKeyboard,
  });

  static const double kHeight = 46;

  final TerminalSession session;

  /// Has the focus while the keyboard is open.
  final FocusNode focusNode;
  final VoidCallback onCopy;
  final VoidCallback onPaste;
  final VoidCallback onHideKeyboard;

  @override
  State<_MobileKeyToolbar> createState() => _MobileKeyToolbarState();
}

class _MobileKeyToolbarState extends State<_MobileKeyToolbar> {
  static const _arrows = <(String, IconData, TerminalKey)>[
    ('Up', Icons.keyboard_arrow_up, TerminalKey.arrowUp),
    ('Down', Icons.keyboard_arrow_down, TerminalKey.arrowDown),
    ('Left', Icons.keyboard_arrow_left, TerminalKey.arrowLeft),
    ('Right', Icons.keyboard_arrow_right, TerminalKey.arrowRight),
  ];

  static const _navKeys = <(String, TerminalKey)>[
    ('Esc', TerminalKey.escape),
    ('Tab', TerminalKey.tab),
    ('Home', TerminalKey.home),
    ('End', TerminalKey.end),
    ('PgUp', TerminalKey.pageUp),
    ('PgDn', TerminalKey.pageDown),
    ('Ins', TerminalKey.insert),
    ('Del', TerminalKey.delete),
  ];

  /// Runs while another tap on [_lastTapped] makes a double tap.
  Timer? _doubleTap;
  ValueNotifier<KeyLatch>? _lastTapped;
  bool _lastTurnedOn = false;

  TerminalSession get _session => widget.session;

  @override
  void dispose() {
    _doubleTap?.cancel();
    super.dispose();
  }

  void _sendKey(TerminalKey key) {
    final session = _session;
    final ctrl = session.ctrlLatch.value != KeyLatch.off;
    final alt = session.altLatch.value != KeyLatch.off;
    session.releaseLatches();
    session.terminal.keyInput(key, ctrl: ctrl, alt: alt);
  }

  /// A tap turns the key on for one key press, or off. A double tap locks it.
  /// The first tap counts at once instead of waiting for a second one.
  void _tapModifier(ValueNotifier<KeyLatch> latch) {
    final isOn = latch.value != KeyLatch.off;
    // When a key was sent in between, this is a new tap: quick Ctrl+C twice.
    final isSecond =
        identical(_lastTapped, latch) &&
        (_doubleTap?.isActive ?? false) &&
        isOn == _lastTurnedOn;
    _doubleTap?.cancel();
    if (isSecond) {
      // A double tap on a locked key only unlocks it.
      if (isOn) latch.value = KeyLatch.locked;
      return;
    }
    latch.value = isOn ? KeyLatch.off : KeyLatch.once;
    _lastTapped = latch;
    _lastTurnedOn = !isOn;
    _doubleTap = Timer(kDoubleTapTimeout, () {});
  }

  /// Also when new output has moved the selected text.
  bool get _hasSelection {
    final controller = _session.controller;
    return controller.selection != null ||
        controller.effectiveFrozenRange(controller.frozenAbsoluteStartIndex) !=
            null;
  }

  Widget _modifier(String label, ValueNotifier<KeyLatch> latch) {
    return ValueListenableBuilder(
      valueListenable: latch,
      builder: (context, value, _) => _KeyChip(
        label: label,
        highlighted: value != KeyLatch.off,
        locked: value == KeyLatch.locked,
        onTap: () => _tapModifier(latch),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Focus(
      canRequestFocus: false,
      child: Container(
        height: _MobileKeyToolbar.kHeight,
        decoration: BoxDecoration(
          color: AppColors.canvas,
          border: Border(top: BorderSide(color: AppColors.borderStrong)),
        ),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    _modifier('Ctrl', session.ctrlLatch),
                    const SizedBox(width: 4),
                    _modifier('Alt', session.altLatch),
                    const _KeyChipDivider(),
                    for (final (label, icon, key) in _arrows) ...[
                      _KeyChip(
                        icon: icon,
                        label: label,
                        iconOnly: true,
                        onTap: () => _sendKey(key),
                      ),
                      const SizedBox(width: 4),
                    ],
                    const _KeyChipDivider(),
                    for (final (label, key) in _navKeys) ...[
                      _KeyChip(label: label, onTap: () => _sendKey(key)),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
            ),
            Container(width: 1, color: AppColors.borderStrong),
            const SizedBox(width: 6),
            ListenableBuilder(
              listenable: session.controller,
              builder: (context, _) => !_hasSelection
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: _KeyChip(
                        icon: Icons.copy_outlined,
                        label: 'Copy',
                        iconOnly: true,
                        onTap: widget.onCopy,
                      ),
                    ),
            ),
            _KeyChip(
              icon: Icons.content_paste,
              label: 'Paste',
              iconOnly: true,
              onTap: widget.onPaste,
            ),
            const SizedBox(width: 4),
            ListenableBuilder(
              listenable: widget.focusNode,
              builder: (context, _) => widget.focusNode.hasFocus
                  ? _KeyChip(
                      icon: Icons.keyboard_hide_outlined,
                      label: 'Hide keyboard',
                      iconOnly: true,
                      onTap: widget.onHideKeyboard,
                    )
                  : _KeyChip(
                      icon: Icons.keyboard_outlined,
                      label: 'Show keyboard',
                      iconOnly: true,
                      onTap: widget.focusNode.requestFocus,
                    ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

class _KeyChipDivider extends StatelessWidget {
  const _KeyChipDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: AppColors.border,
    );
  }
}

class _KeyChip extends StatelessWidget {
  const _KeyChip({
    required this.label,
    this.icon,
    this.iconOnly = false,
    this.highlighted = false,
    this.locked = false,
    required this.onTap,
  });

  final String label;
  final IconData? icon;

  /// Leaves [label] to screen readers.
  final bool iconOnly;
  final bool highlighted;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = highlighted ? AppColors.accent : AppColors.textPrimary;
    return Semantics(
      button: true,
      label: iconOnly ? label : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 34,
          constraints: const BoxConstraints(minWidth: 38),
          padding: EdgeInsets.symmetric(horizontal: iconOnly ? 0 : 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: highlighted ? AppColors.tint : AppColors.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: highlighted ? AppColors.navLine : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 18, color: color),
              if (icon != null && !iconOnly) const SizedBox(width: 3),
              if (!iconOnly)
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              if (locked) ...[
                const SizedBox(width: 4),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TileDropZone extends ConsumerStatefulWidget {
  final Widget child;
  final GlobalKey terminalAreaKey;

  const _TileDropZone({required this.child, required this.terminalAreaKey});

  @override
  ConsumerState<_TileDropZone> createState() => _TileDropZoneState();
}

class _TileDropZoneState extends ConsumerState<_TileDropZone> {
  bool _hovering = false;
  String? _draggedId;
  Offset _lastGlobalPos = Offset.zero;

  List<String> _prospectiveMembers() {
    final current = [...ref.read(workspaceSessionIdsProvider)];
    final activeId = ref.read(sessionManagerProvider).activeSessionId;
    final result = <String>[];
    for (final id in [activeId, _draggedId]) {
      if (id != null && !result.contains(id)) result.add(id);
    }
    for (final id in current) {
      if (!result.contains(id)) result.add(id);
    }
    return result;
  }

  int _dropCellFromPosition(Offset globalPos) {
    final box =
        widget.terminalAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return -1;
    final local = box.globalToLocal(globalPos);
    final size = box.size;
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > size.width ||
        local.dy > size.height) {
      return -1;
    }
    final members = _prospectiveMembers();
    if (members.isEmpty) return 0;
    final columns = ref
        .read(workspaceColumnsProvider)
        .clamp(1, members.length)
        .toInt();
    final cellW = size.width / columns;
    final cellH = size.height / ((members.length + columns - 1) ~/ columns);
    final col = (local.dx / cellW).floor();
    final row = (local.dy / cellH).floor();
    return row * columns + col;
  }

  Widget _buildPreview(BuildContext context) {
    final draggedId = _draggedId;
    final prospective = _prospectiveMembers();
    if (prospective.isEmpty || draggedId == null) {
      return const SizedBox.shrink();
    }

    final finalMembers = prospective.where((x) => x != draggedId).toList();
    final dropIndex = _dropCellFromPosition(_lastGlobalPos);
    if (dropIndex >= 0) {
      finalMembers.insert(dropIndex.clamp(0, finalMembers.length), draggedId);
    } else {
      finalMembers.insert(0, draggedId);
    }

    final sessions = ref.read(sessionManagerProvider).sessions;
    final byId = {for (final s in sessions) s.id: s};
    final labels = {for (final id in finalMembers) id: byId[id]?.label ?? id};
    final columns = ref.read(workspaceColumnsProvider);
    final cols = columns.clamp(1, finalMembers.length).toInt();
    final rows = (finalMembers.length + cols - 1) ~/ cols;

    return FloatCard(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            finalMembers.length == 1
                ? 'Drop here to show this terminal'
                : 'Drop here to show ${finalMembers.length} terminals side by '
                      'side',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 140,
            child: Column(
              children: [
                for (var r = 0; r < rows; r++)
                  Expanded(
                    child: Row(
                      children: [
                        for (var c = 0; c < cols; c++)
                          Expanded(
                            child: _PreviewCell(
                              label: (r * cols + c) < finalMembers.length
                                  ? labels[finalMembers[r * cols + c]]!
                                  : '',
                              highlighted:
                                  (r * cols + c) < finalMembers.length &&
                                  finalMembers[r * cols + c] == draggedId,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          !ref.read(workspaceSessionIdsProvider).contains(details.data),
      onAcceptWithDetails: (details) {
        final id = details.data;

        final prospective = _prospectiveMembers();
        final result = prospective.where((x) => x != id).toList();
        final dropIndex = _dropCellFromPosition(_lastGlobalPos);
        if (dropIndex >= 0) {
          result.insert(dropIndex.clamp(0, result.length), id);
        } else {
          result.insert(0, id);
        }
        ref.read(workspaceSessionIdsProvider.notifier).state = result;
        ref.read(workspaceOpenProvider.notifier).state = true;
        setState(() {
          _hovering = false;
          _draggedId = null;
          _lastGlobalPos = Offset.zero;
        });
      },
      onMove: (details) {
        setState(() {
          _hovering = true;
          _draggedId = details.data;
          _lastGlobalPos = details.offset;
        });
      },
      onLeave: (_) {
        setState(() {
          _hovering = false;
          _draggedId = null;
          _lastGlobalPos = Offset.zero;
        });
      },
      builder: (context, candidateData, rejectedData) {
        final show = _hovering && candidateData.isNotEmpty;
        return Stack(
          children: [
            widget.child,
            if (show)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: AppColors.accent.withValues(alpha: 0.10),
                    child: Center(child: _buildPreview(context)),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PreviewCell extends StatelessWidget {
  final String label;
  final bool highlighted;

  const _PreviewCell({required this.label, required this.highlighted});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.picked
            : label.isEmpty
            ? Colors.transparent
            : AppColors.cardHover,
        border: Border.all(
          color: highlighted
              ? AppColors.hi
              : label.isEmpty
              ? AppColors.border
              : AppColors.borderStrong,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: highlighted ? AppColors.accent : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _TerminalSizeBadge extends StatefulWidget {
  const _TerminalSizeBadge({required this.terminal, required this.until});

  final Terminal terminal;

  final DateTime until;

  @override
  State<_TerminalSizeBadge> createState() => _TerminalSizeBadgeState();
}

class _TerminalSizeBadgeState extends State<_TerminalSizeBadge> {
  Timer? _timer;

  bool get _visible => DateTime.now().isBefore(widget.until);

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted) return;
      if (!_visible) timer.cancel();
      setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(_TerminalSizeBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.until != oldWidget.until) _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.popShadow,
      ),
      child: Text(
        '${widget.terminal.viewWidth} × ${widget.terminal.viewHeight}',
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontSize: 12.5,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _PinchZoomGestureRecognizer extends OneSequenceGestureRecognizer {
  _PinchZoomGestureRecognizer({
    required this.onZoomStep,
    super.debugOwner,
    super.supportedDevices,
  });

  final ValueChanged<int> onZoomStep;

  static const double _step = 0.12;

  final Map<int, Offset> _pointers = {};
  double? _referenceSpan;
  double _accumulated = 0;

  double get _span {
    final positions = _pointers.values.toList(growable: false);
    return (positions.first - positions.last).distance;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _pointers[event.pointer] = event.position;

    if (_pointers.length == 2) {
      final span = _span;
      if (span > 0) {
        _referenceSpan = span;
        _accumulated = 0;
        resolve(GestureDisposition.accepted);
      }
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      if (!_pointers.containsKey(event.pointer)) return;
      _pointers[event.pointer] = event.position;
      final reference = _referenceSpan;
      if (reference == null || reference <= 0 || _pointers.length < 2) {
        return;
      }
      final span = _span;
      if (span <= 0) return;
      _accumulated += (span - reference) / reference;
      _referenceSpan = span;
      while (_accumulated >= _step) {
        _accumulated -= _step;
        onZoomStep(1);
      }
      while (_accumulated <= -_step) {
        _accumulated += _step;
        onZoomStep(-1);
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _forgetPointer(event.pointer);
      stopTrackingIfPointerNoLongerDown(event);
    }
  }

  void _forgetPointer(int pointer) {
    _pointers.remove(pointer);

    if (_pointers.length < 2) {
      _referenceSpan = null;
      _accumulated = 0;
    }
  }

  @override
  void rejectGesture(int pointer) {
    _forgetPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointers.clear();
    _referenceSpan = null;
    _accumulated = 0;
  }

  @override
  void dispose() {
    _pointers.clear();
    super.dispose();
  }

  @override
  String get debugDescription => '_PinchZoomGestureRecognizer';
}
