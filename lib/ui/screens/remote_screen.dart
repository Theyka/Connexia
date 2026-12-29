import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/host_protocol.dart';
import '../../core/remote/key_mapping.dart';
import '../../core/remote/remote_session.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../widgets/kit.dart';
import '../widgets/remote_toolbar.dart';
import '../widgets/session_cover.dart';
import '../widgets/side_panel.dart';
import '../widgets/snippets_sidebar.dart';
import '../widgets/typed_text.dart';

class RemoteScreen extends ConsumerWidget {
  const RemoteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(remoteManagerProvider);
    final sessions = manager.sessions;

    if (sessions.isEmpty) {
      return const Center(
        child: EmptyPage(
          icon: Icons.desktop_windows_outlined,
          title: 'No remote desktops open',
          message: 'Connect to an RDP or VNC host and its screen shows here.',
        ),
      );
    }

    final active = manager.active ?? sessions.last;

    // Session tabs live in the window title bar, so the viewport fills the
    // whole section.
    return _RemoteViewport(
      key: ValueKey(active.id),
      session: active,
      onClose: () => manager.close(active.id),
      onReconnect: () => manager.reconnect(active.id),
      onResize: (width, height) => manager.resize(active.id, width, height),
    );
  }
}

class _RemoteViewport extends ConsumerStatefulWidget {
  const _RemoteViewport({
    super.key,
    required this.session,
    required this.onClose,
    required this.onReconnect,
    required this.onResize,
  });

  final RemoteSession session;
  final VoidCallback onClose;
  final VoidCallback onReconnect;
  final void Function(int width, int height) onResize;

  @override
  ConsumerState<_RemoteViewport> createState() => _RemoteViewportState();
}

class _RemoteViewportState extends ConsumerState<_RemoteViewport>
    with SnippetEditorHost {
  final FocusNode _focusNode = FocusNode();
  int _buttons = 0;
  bool _keyboardLocked = false;
  bool _nativeLocked = false;
  bool _typeTextOpen = false;

  /// System keys from the Windows runner that are down on the remote host.
  final Set<LogicalKeyboardKey> _heldSystemKeys = {};

  /// Accumulated two-finger scroll distance, in logical pixels.
  double _scrollAccum = 0;

  /// Accumulated macOS trackpad scroll distance, delivered as pan/zoom events.
  double _trackpadAccum = 0;

  /// Virtual remote cursor position, in desktop pixels, for touch input. It
  /// only changes by the finger's delta so the pointer does not jump under the
  /// finger the way an absolute pointer would.
  (double, double)? _cursorDesktop;
  (int, int) _cursorSize = (0, 0);
  Offset? _lastFocalLocal;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_syncNativeKeyboardLock);
    widget.session.addListener(_syncNativeKeyboardLock);
    ref.listenManual(appSectionProvider, (_, _) => _syncNativeKeyboardLock());
  }

  @override
  void didUpdateWidget(_RemoteViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.session, widget.session)) return;
    oldWidget.session.removeListener(_syncNativeKeyboardLock);
    widget.session.addListener(_syncNativeKeyboardLock);
  }

  @override
  void dispose() {
    _setNativeKeyboardLock(false);
    widget.session.removeListener(_syncNativeKeyboardLock);
    _focusNode.dispose();
    super.dispose();
  }

  RemoteSession get _session => widget.session;

  void _sendPointer(Offset local, Size size) {
    final desktop = _toDesktop(local, size);
    if (desktop == null) return;
    _session.sendPointer(_buttons, desktop.$1, desktop.$2);
  }

  (int, int)? _toDesktop(Offset local, Size size) {
    final dw = _session.desktopWidth;
    final dh = _session.desktopHeight;
    if (dw <= 0 || dh <= 0) return null;
    final scale = _scaleFor(size, dw, dh);
    final drawW = dw * scale;
    final drawH = dh * scale;
    final offsetX = (size.width - drawW) / 2;
    final offsetY = (size.height - drawH) / 2;
    final x = ((local.dx - offsetX) / scale).round().clamp(0, dw - 1);
    final y = ((local.dy - offsetY) / scale).round().clamp(0, dh - 1);
    return (x, y);
  }

  double _scaleFor(Size size, int dw, int dh) {
    final scaleX = size.width / dw;
    final scaleY = size.height / dh;
    return scaleX < scaleY ? scaleX : scaleY;
  }

  int _maskFromButtons(int buttons) {
    var mask = 0;
    if (buttons & kPrimaryMouseButton != 0) mask |= 1;
    if (buttons & kSecondaryMouseButton != 0) mask |= 2;
    if (buttons & kMiddleMouseButton != 0) mask |= 4;
    return mask;
  }

  bool get _isApple =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Touch devices get a trackpad-style gesture layer instead of the raw
  /// mouse listener: tap = left click, hold = right click, one-finger drag =
  /// move the cursor (no button), two-finger drag = scroll.
  bool get _isTouch =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  void _handlePointerSignal(PointerSignalEvent event, Size size) {
    if (event is! PointerScrollEvent) return;
    final desktop = _toDesktop(event.localPosition, size);
    if (desktop == null) return;
    final delta = event.scrollDelta.dy > 0 ? -1 : 1;
    _session.sendWheel(_buttons, desktop.$1, desktop.$2, delta);
  }

  /// macOS delivers two-finger trackpad scrolling as pan/zoom events rather
  /// than [PointerScrollEvent]; translate the vertical pan into wheel notches.
  /// This follows natural scrolling: fingers down scroll toward the top.
  void _handleTrackpadPanZoom(PointerPanZoomUpdateEvent event, Size size) {
    final desktop = _toDesktop(event.localPosition, size);
    if (desktop == null) return;
    final dy = event.localPanDelta.dy;
    if (dy == 0) return;
    const step = 24.0;
    _trackpadAccum += dy;
    while (_trackpadAccum >= step) {
      _trackpadAccum -= step;
      _session.sendWheel(0, desktop.$1, desktop.$2, 1);
    }
    while (_trackpadAccum <= -step) {
      _trackpadAccum += step;
      _session.sendWheel(0, desktop.$1, desktop.$2, -1);
    }
  }

  /// The remote cursor for touch input, created at the desktop centre and
  /// reset whenever the desktop size changes.
  (double, double) _ensureCursor() {
    final dw = _session.desktopWidth;
    final dh = _session.desktopHeight;
    if (_cursorDesktop == null || _cursorSize != (dw, dh)) {
      _cursorSize = (dw, dh);
      _cursorDesktop = (dw / 2, dh / 2);
    }
    return _cursorDesktop!;
  }

  (int, int) _cursorPoint() {
    final cursor = _ensureCursor();
    final x = cursor.$1.round().clamp(0, _session.desktopWidth - 1);
    final y = cursor.$2.round().clamp(0, _session.desktopHeight - 1);
    return (x, y);
  }

  /// A full press-and-release at the cursor: tap (left) or hold (right).
  void _touchClick(int button) {
    final point = _cursorPoint();
    _session.sendPointer(button, point.$1, point.$2);
    _session.sendPointer(0, point.$1, point.$2);
  }

  /// Moves the cursor by the finger's delta instead of jumping to it.
  void _touchMoveBy(Offset local, Size size) {
    final last = _lastFocalLocal;
    _lastFocalLocal = local;
    if (last == null) return;
    final dw = _session.desktopWidth;
    final dh = _session.desktopHeight;
    if (dw <= 0 || dh <= 0) return;
    final scale = _scaleFor(size, dw, dh);
    if (scale <= 0) return;
    final cursor = _ensureCursor();
    final x = (cursor.$1 + (local.dx - last.dx) / scale).clamp(
      0.0,
      (dw - 1).toDouble(),
    );
    final y = (cursor.$2 + (local.dy - last.dy) / scale).clamp(
      0.0,
      (dh - 1).toDouble(),
    );
    _cursorDesktop = (x, y);
    _session.sendPointer(0, x.round(), y.round());
  }

  void _touchPress() {
    final point = _cursorPoint();
    _session.sendPointer(2, point.$1, point.$2);
  }

  void _touchRelease() {
    final point = _cursorPoint();
    _session.sendPointer(0, point.$1, point.$2);
  }

  /// Right click is a press at the cursor; release wherever it currently is.
  void _releaseRight() => _touchRelease();

  void _touchScroll(double dy) {
    if (dy == 0) return;
    final point = _cursorPoint();
    const step = 24.0;
    _scrollAccum += dy;
    while (_scrollAccum >= step) {
      _scrollAccum -= step;
      _session.sendWheel(0, point.$1, point.$2, 1);
    }
    while (_scrollAccum <= -step) {
      _scrollAccum += step;
      _session.sendWheel(0, point.$1, point.$2, -1);
    }
  }

  Widget _desktopInput(Size size, Widget child) {
    return Listener(
      onPointerDown: (event) {
        _focusNode.requestFocus();
        var mask = _maskFromButtons(event.buttons);
        // Some embedders report no buttons on the down event; assume the
        // primary button so clicks work.
        if (mask == 0) mask = 1;
        _buttons |= mask;
        _sendPointer(event.localPosition, size);
      },
      onPointerMove: (event) {
        final mask = _maskFromButtons(event.buttons);
        // Keep a held button during a drag even if the platform reports an
        // empty mask mid-move.
        if (mask != 0 || _buttons == 0) _buttons = mask;
        _sendPointer(event.localPosition, size);
      },
      onPointerUp: (event) {
        final remaining = _maskFromButtons(event.buttons);
        // If the platform still reports the released bit, nothing changed, so
        // clear the buttons outright.
        _buttons = remaining == _buttons ? 0 : remaining;
        _sendPointer(event.localPosition, size);
      },
      onPointerHover: (event) {
        _buttons = 0;
        _sendPointer(event.localPosition, size);
      },
      onPointerSignal: (event) => _handlePointerSignal(event, size),
      onPointerPanZoomStart: (_) => _trackpadAccum = 0,
      onPointerPanZoomUpdate: (event) => _handleTrackpadPanZoom(event, size),
      onPointerPanZoomEnd: (_) => _trackpadAccum = 0,
      child: child,
    );
  }

  Widget _touchInput(Size size, Widget child) {
    final connected = _session.status == RemoteStatus.connected;
    return Listener(
      onPointerDown: (_) => _focusNode.requestFocus(),
      onPointerSignal: (event) => _handlePointerSignal(event, size),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: connected ? (_) => _touchClick(1) : null,
        onLongPressStart: connected ? (_) => _touchPress() : null,
        onLongPressEnd: connected ? (_) => _releaseRight() : null,
        onLongPressCancel: connected ? _releaseRight : null,
        onScaleStart: connected
            ? (details) {
                _scrollAccum = 0;
                _lastFocalLocal = details.localFocalPoint;
              }
            : null,
        onScaleUpdate: connected
            ? (details) {
                if (details.pointerCount >= 2) {
                  _touchScroll(details.focalPointDelta.dy);
                } else {
                  _touchMoveBy(details.localFocalPoint, size);
                }
              }
            : null,
        onScaleEnd: connected
            ? (_) {
                _lastFocalLocal = null;
                _scrollAccum = 0;
              }
            : null,
        child: child,
      ),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final locked = _keyboardLocked;
    final meta = HardwareKeyboard.instance.isMetaPressed;
    final ctrl = HardwareKeyboard.instance.isControlPressed;

    // Type-through is always on. While the keyboard is NOT locked, macOS
    // Command shortcuts stay on this computer instead of being forwarded.
    if (!locked && meta) return KeyEventResult.ignored;

    // Locked VNC: intercept paste so the local clipboard is typed into the
    // remote. RDP uses CLIPRDR, which keeps the remote clipboard in sync
    // (including files), so Ctrl+V is forwarded untouched.
    if (locked &&
        _session.protocol == HostProtocol.vnc &&
        (ctrl || meta) &&
        event.logicalKey == LogicalKeyboardKey.keyV) {
      if (event is KeyDownEvent) _pasteFromClipboard();
      return KeyEventResult.handled;
    }

    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      _session.sendKey(mapKey(_remoteKey(event.logicalKey, locked)), true);
    } else if (event is KeyUpEvent) {
      _session.sendKey(mapKey(_remoteKey(event.logicalKey, locked)), false);
    } else {
      return KeyEventResult.ignored;
    }

    // Consume the event so it does not also drive local focus navigation;
    // while locked this additionally blocks local shortcuts (Command, etc.),
    // which are sent to the remote host instead.
    return KeyEventResult.handled;
  }

  /// While the keyboard is locked, the Mac's Command modifier stands in for
  /// the remote's Control modifier (⌘C → Ctrl+C, …), so map the Command key
  /// events to Control before translating to protocol scancodes/keysyms.
  LogicalKeyboardKey _remoteKey(LogicalKeyboardKey key, bool locked) {
    if (!locked || !_isApple) return key;
    if (key == LogicalKeyboardKey.metaLeft) {
      return LogicalKeyboardKey.controlLeft;
    }
    if (key == LogicalKeyboardKey.metaRight) {
      return LogicalKeyboardKey.controlRight;
    }
    return key;
  }

  static const MethodChannel _keyboardChannel = MethodChannel(
    'connexia/keyboard',
  );

  void _toggleKeyboardLock() {
    setState(() => _keyboardLocked = !_keyboardLocked);
    if (_keyboardLocked) _focusNode.requestFocus();
    _syncNativeKeyboardLock();
  }

  void _typeSnippet(String text) {
    if (_session.status != RemoteStatus.connected) {
      showMessage(context, 'This session is not connected');
      return;
    }
    // On a phone the snippets cover the remote desktop.
    if (isPhone(context)) {
      ref.read(terminalSnippetsOpenProvider.notifier).state = false;
    }
    _focusNode.requestFocus();
    unawaited(_session.typeTextPaced(text));
  }

  void _toggleTypeText() {
    setState(() => _typeTextOpen = !_typeTextOpen);
    if (!_typeTextOpen) _focusNode.requestFocus();
  }

  void _closeTypeText() {
    setState(() => _typeTextOpen = false);
    _focusNode.requestFocus();
  }

  /// Some shortcuts never reach Flutter because the system handles them first:
  /// menu key equivalents on macOS (⌘Q, ⌘W, ⌘H, …), and the Windows key,
  /// Alt+Tab, Ctrl+Shift+Esc and similar on Windows. While locked, the native
  /// window keeps the system from acting on them.
  ///
  /// On Windows they are taken from the whole system, so this is limited to
  /// when the remote desktop really has the keyboard.
  void _syncNativeKeyboardLock() {
    _setNativeKeyboardLock(switch (defaultTargetPlatform) {
      TargetPlatform.macOS => _keyboardLocked,
      TargetPlatform.windows =>
        _keyboardLocked &&
            _focusNode.hasFocus &&
            _session.status == RemoteStatus.connected &&
            ref.read(appSectionProvider) == AppSection.remotes,
      _ => false,
    });
  }

  void _setNativeKeyboardLock(bool locked) {
    if (locked == _nativeLocked) return;
    _nativeLocked = locked;
    if (locked) {
      _keyboardChannel.setMethodCallHandler(_onNativeCall);
    } else {
      _keyboardChannel.setMethodCallHandler(null);
      for (final key in _heldSystemKeys) {
        _session.sendKey(mapKey(key), false);
      }
      _heldSystemKeys.clear();
    }
    unawaited(
      _keyboardChannel
          .invokeMethod<void>('setLocked', locked)
          .catchError((Object _) {}),
    );
  }

  static const _systemKeys = {
    0x09: LogicalKeyboardKey.tab,
    0x1B: LogicalKeyboardKey.escape,
    0x5B: LogicalKeyboardKey.metaLeft,
    0x5C: LogicalKeyboardKey.metaRight,
    0x73: LogicalKeyboardKey.f4,
  };

  /// A key the Windows runner held back from the system.
  Future<void> _onNativeCall(MethodCall call) async {
    if (call.method != 'systemKey') return;
    final arguments = call.arguments as Map;
    final key = _systemKeys[arguments['key']];
    if (key == null) return;
    final down = arguments['down'] == true;
    if (down) {
      _heldSystemKeys.add(key);
    } else if (!_heldSystemKeys.remove(key)) {
      return;
    }
    _session.sendKey(mapKey(key), down);
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _session.typeText(text);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final snippetEditor = watchSnippetEditor(AppSection.remotes);
    final viewport = Container(
      color: const Color(0xFF0B0C10),
      padding: EdgeInsets.all(isPhone(context) ? 0 : 8),
      child: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          return LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final content = Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      isPhone(context) ? 0 : 12,
                    ),
                    child: _FramebufferView(session: session),
                  ),
                  if (session.clipboardTransfer != null)
                    _ClipboardTransferOverlay(
                      transfer: session.clipboardTransfer!,
                      speed: session.clipboardTransferSpeed,
                      onCancel: session.clipboardTransfer!.sending
                          ? () => session.cancelClipboardTransfer()
                          : null,
                    ),
                  if (session.status != RemoteStatus.connected)
                    _RemoteStatusOverlay(
                      session: session,
                      onReconnect: widget.onReconnect,
                      onClose: widget.onClose,
                    ),
                ],
              );
              final input = Focus(
                focusNode: _focusNode,
                autofocus: true,
                onKeyEvent: _onKey,
                child: MouseRegion(
                  cursor: session.status == RemoteStatus.connected
                      ? SystemMouseCursors.none
                      : SystemMouseCursors.basic,
                  child: _isTouch
                      ? _touchInput(size, content)
                      : _desktopInput(size, content),
                ),
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  TypedText(
                    focusNode: _focusNode,
                    onText: session.typeText,
                    child: input,
                  ),
                  if (session.status == RemoteStatus.connected)
                    RemoteToolbar(
                      session: session,
                      snippetsOpen: ref.watch(terminalSnippetsOpenProvider),
                      typeTextOpen: _typeTextOpen,
                      keyboardLocked: _keyboardLocked,
                      onSnippets: () => ref
                          .read(terminalSnippetsOpenProvider.notifier)
                          .update((open) => !open),
                      onTypeText: _toggleTypeText,
                      onCtrlAltDel: () {
                        session.sendCtrlAltDel();
                        _focusNode.requestFocus();
                      },
                      onKeyboardLock: _toggleKeyboardLock,
                      onResize: widget.onResize,
                      onClose: widget.onClose,
                    ),
                  if (_typeTextOpen && session.status == RemoteStatus.connected)
                    Positioned(
                      top: 64,
                      right: 12,
                      child: _TypeTextPanel(
                        onClose: _closeTypeText,
                        onType: session.typeTextPaced,
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: BesideSnippets(
            sidebar: !ref.watch(terminalSnippetsOpenProvider)
                ? null
                : SnippetsSidebar(
                    actions: [
                      SnippetAction(
                        icon: Icons.keyboard_outlined,
                        label: 'Type on the remote computer',
                        button: 'Type',
                        onSelected: (snippet) => _typeSnippet(snippet.command),
                      ),
                      SnippetAction(
                        icon: Icons.keyboard_return,
                        label: 'Type and press Enter',
                        button: 'Type + Enter',
                        onSelected: (snippet) =>
                            _typeSnippet('${snippet.command}\n'),
                      ),
                    ],
                  ),
            child: viewport,
          ),
        ),
        snippetEditorLayer(snippetEditor),
      ],
    );
  }
}

class _FramebufferView extends StatelessWidget {
  const _FramebufferView({required this.session});

  final RemoteSession session;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _FramebufferPainter(session),
      size: Size.infinite,
    );
  }
}

class _FramebufferPainter extends CustomPainter {
  _FramebufferPainter(this.session) : super(repaint: session.framebuffer);

  final RemoteSession session;

  @override
  void paint(Canvas canvas, Size size) {
    final image = session.framebuffer.image;
    if (image == null) return;
    final dw = session.desktopWidth.toDouble();
    final dh = session.desktopHeight.toDouble();
    if (dw <= 0 || dh <= 0) return;
    final scaleX = size.width / dw;
    final scaleY = size.height / dh;
    final scale = scaleX < scaleY ? scaleX : scaleY;
    final drawW = dw * scale;
    final drawH = dh * scale;
    final dst = Rect.fromLTWH(
      (size.width - drawW) / 2,
      (size.height - drawH) / 2,
      drawW,
      drawH,
    );
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _FramebufferPainter oldDelegate) =>
      oldDelegate.session != session;
}

/// Card shown over the session while clipboard files are being transferred, so
/// the wait is visible instead of a bare busy cursor.
class _ClipboardTransferOverlay extends StatelessWidget {
  const _ClipboardTransferOverlay({
    required this.transfer,
    this.speed,
    this.onCancel,
  });

  final ClipboardTransferInfo transfer;

  /// Smoothed rate in bytes/second, when known.
  final double? speed;

  /// Invoked when the user aborts the transfer; `null` when not cancellable.
  final VoidCallback? onCancel;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final digits = value >= 10 || unit == 0 ? 0 : 1;
    return '${value.toStringAsFixed(digits)} ${units[unit]}';
  }

  String? _formatSpeed(double? bytesPerSecond) {
    if (bytesPerSecond == null || bytesPerSecond <= 0) return null;
    const units = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
    var value = bytesPerSecond;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final digits = value >= 10 ? 1 : 2;
    return '${value.toStringAsFixed(digits)} ${units[unit]}';
  }

  @override
  Widget build(BuildContext context) {
    final sending = transfer.sending;
    final percent = (transfer.fraction * 100).round();
    final speedLabel = transfer.complete ? null : _formatSpeed(speed);
    final fileLabel = transfer.fileCount > 1
        ? '${transfer.fileName} (${transfer.index} of ${transfer.fileCount})'
        : transfer.fileName;

    final details = [
      if (transfer.total > 0)
        '${_formatBytes(transfer.transferred)} of '
            '${_formatBytes(transfer.total)}',
      ?speedLabel,
    ];
    final small = TextStyle(fontSize: 12.5, color: AppColors.textSecondary);

    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FloatCard(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    sending ? Icons.file_upload : Icons.file_download,
                    size: 18,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      sending
                          ? 'Sending to the remote computer'
                          : 'Getting from the remote computer',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(transfer.complete ? 'Done' : '$percent%', style: small),
                  if (onCancel != null && !transfer.complete) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      style: smallButtonStyle(),
                      onPressed: onCancel,
                      child: const Text('Cancel'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: transfer.complete ? 1.0 : transfer.fraction,
                  minHeight: 7,
                  backgroundColor: AppColors.track,
                  color: AppColors.chart,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                fileLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              ),
              if (details.isNotEmpty) Text(details.join(', '), style: small),
            ],
          ),
        ),
      ),
    );
  }
}

class _RemoteStatusOverlay extends StatelessWidget {
  const _RemoteStatusOverlay({
    required this.session,
    required this.onReconnect,
    required this.onClose,
  });

  final RemoteSession session;
  final VoidCallback onReconnect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    if (session.status == RemoteStatus.connecting) {
      return SessionMessage(
        title: 'Connecting to ${session.title}',
        text: 'This can take a few seconds',
        actions: [
          OutlinedButton(onPressed: onClose, child: const Text('Cancel')),
        ],
      );
    }

    final failed = session.status == RemoteStatus.error;
    final error = session.error;
    return SessionMessage(
      icon: failed ? Icons.error_outline : Icons.link_off,
      iconColor: failed ? AppColors.danger : AppColors.textSecondary,
      title: failed
          ? 'Could not connect to ${session.title}'
          : 'Disconnected from ${session.title}',
      text:
          error ??
          (failed ? 'The connection failed' : 'The session was closed'),
      actions: [
        OutlinedButton(onPressed: onClose, child: const Text('Close')),
        if (error != null)
          OutlinedButton(
            onPressed: () => copyText(context, error, 'Message copied'),
            child: const Text('Copy message'),
          ),
        FilledButton.icon(
          onPressed: onReconnect,
          icon: const Icon(Icons.refresh, size: 17),
          label: Text(failed ? 'Try again' : 'Reconnect'),
        ),
      ],
    );
  }
}

class _TypeTextPanel extends StatefulWidget {
  const _TypeTextPanel({required this.onClose, required this.onType});

  final VoidCallback onClose;
  final Future<void> Function(String text) onType;

  @override
  State<_TypeTextPanel> createState() => _TypeTextPanelState();
}

class _TypeTextPanelState extends State<_TypeTextPanel> {
  final _controller = TextEditingController();
  bool _hide = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text;
    if (text.isEmpty) return;
    await widget.onType(text);
  }

  @override
  Widget build(BuildContext context) {
    return FloatCard(
      width: 340,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Type on the remote computer',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ToolButton(
                icon: Icons.close,
                tooltip: 'Close',
                size: 28,
                onTap: widget.onClose,
              ),
            ],
          ),
          const SizedBox(height: 4),
          const NoteText(
            'Sent key by key, so it also works on the login screen. A new '
            'line presses Enter.',
          ),
          const SizedBox(height: 12),
          if (_hide)
            AppTextField(
              key: const ValueKey('hidden'),
              hint: 'Text to type',
              controller: _controller,
              autofocus: true,
              secret: true,
              onSubmitted: (_) => _submit(),
            )
          else
            AppTextField(
              key: const ValueKey('shown'),
              hint: 'Text to type',
              controller: _controller,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: CheckRow(
                  label: 'Hide text',
                  value: _hide,
                  onChanged: (hide) => setState(() => _hide = hide),
                ),
              ),
              FilledButton(onPressed: _submit, child: const Text('Type')),
            ],
          ),
        ],
      ),
    );
  }
}
