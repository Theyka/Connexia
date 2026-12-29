import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../ui/state/rust_engine.dart';
import '../host_protocol.dart';
import 'framebuffer.dart';
import 'key_mapping.dart';
import 'rfb_client.dart';

enum RemoteStatus { connecting, connected, disconnected, error }

/// Protocol-agnostic input sink for a graphical session.
abstract class RemoteClient {
  void sendKey(RemoteKeyEvent event, bool down);
  void sendPointer(int buttons, int x, int y);
  void sendWheel(int buttons, int x, int y, int delta) {}
  void sendClipboard(String text);

  /// Aborts an in-flight clipboard file transfer.
  void cancelClipboardTransfer() {}

  /// Whether this session is currently on screen. Background sessions may
  /// suppress framebuffer delivery to avoid saturating the UI isolate.
  void setVisible(bool visible) {}
  void close();
}

/// Progress of a clipboard file transfer, shown as an overlay over the session.
class ClipboardTransferInfo {
  const ClipboardTransferInfo({
    required this.sending,
    required this.fileName,
    required this.index,
    required this.fileCount,
    required this.transferred,
    required this.total,
    required this.complete,
  });

  /// `true` when local files are being sent to the remote.
  final bool sending;
  final String fileName;
  final int index;
  final int fileCount;
  final int transferred;
  final int total;
  final bool complete;

  double get fraction =>
      total > 0 ? (transferred / total).clamp(0.0, 1.0) : 0.0;
}

class RemoteSession extends ChangeNotifier {
  RemoteSession({
    required this.id,
    required this.title,
    required this.protocol,
    required int width,
    required int height,
  }) : framebuffer = Framebuffer(width, height),
       desktopWidth = width,
       desktopHeight = height;

  final String id;
  String title;
  final HostProtocol protocol;
  final Framebuffer framebuffer;

  int desktopWidth;
  int desktopHeight;
  RemoteStatus status = RemoteStatus.connecting;
  String? error;

  String address = '';
  int port = 0;
  String? username;
  String? password;
  String? domain;
  int requestedWidth = 1920;
  int requestedHeight = 1080;

  /// Latest clipboard text received from the remote host.
  String? remoteClipboard;

  /// Active clipboard file transfer, if any. Cleared shortly after completion.
  ClipboardTransferInfo? clipboardTransfer;

  /// Smoothed transfer rate in bytes/second, or `null` when idle/unknown.
  double? clipboardTransferSpeed;
  Timer? _clipboardTransferClear;
  DateTime? _lastTransferSample;
  int _lastTransferBytes = 0;
  String? _lastTransferFile;

  RemoteClient? _client;

  bool _disposed = false;

  /// Protocol callbacks can still arrive after the tab was closed; notifying a
  /// disposed session would throw.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _clipboardTransferClear?.cancel();
    super.dispose();
  }

  void setRemoteClipboard(String text) {
    if (text == remoteClipboard) return;
    remoteClipboard = text;
    notifyListeners();
  }

  void setClipboardTransfer(ClipboardTransferInfo info) {
    _clipboardTransferClear?.cancel();

    // Reset the rate baseline when a different file starts (byte counters are
    // per file).
    if (_lastTransferFile != info.fileName) {
      _lastTransferFile = info.fileName;
      _lastTransferSample = null;
      _lastTransferBytes = 0;
      clipboardTransferSpeed = null;
    }

    final now = DateTime.now();
    final previous = _lastTransferSample;
    if (!info.complete && previous != null) {
      final seconds = now.difference(previous).inMicroseconds / 1e6;
      final delta = info.transferred - _lastTransferBytes;
      if (seconds > 0 && delta > 0) {
        final instant = delta / seconds;
        clipboardTransferSpeed = clipboardTransferSpeed == null
            ? instant
            : clipboardTransferSpeed! * 0.6 + instant * 0.4;
      }
    }
    _lastTransferSample = info.complete ? null : now;
    _lastTransferBytes = info.transferred;
    if (info.complete) clipboardTransferSpeed = null;

    clipboardTransfer = info;
    notifyListeners();

    // Keep the completed state visible briefly so the user sees 100% / "Done".
    if (info.complete) {
      _clipboardTransferClear = Timer(const Duration(milliseconds: 1500), () {
        clipboardTransfer = null;
        notifyListeners();
      });
    }
  }

  void attachClient(RemoteClient client) {
    _client = client;
  }

  void rename(String newTitle) {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty || trimmed == title) return;
    title = trimmed;
    notifyListeners();
  }

  void markConnected() {
    status = RemoteStatus.connected;
    error = null;
    notifyListeners();
  }

  void markDisconnected(String? reason) {
    if (status == RemoteStatus.disconnected || status == RemoteStatus.error) {
      return;
    }
    status = RemoteStatus.disconnected;
    error = reason;
    notifyListeners();
  }

  void markError(String message) {
    status = RemoteStatus.error;
    error = message;
    notifyListeners();
  }

  void updateDesktopSize(int width, int height) {
    desktopWidth = width;
    desktopHeight = height;
    framebuffer.resize(width, height);
    notifyListeners();
  }

  /// Marks whether this session is the one currently on screen. Hidden
  /// sessions keep running but stop forwarding pixel data to the UI.
  void setVisible(bool visible) {
    framebuffer.setVisible(visible);
    _client?.setVisible(visible);
  }

  void sendKey(RemoteKeyEvent event, bool down) {
    if (event.isEmpty) return;
    _client?.sendKey(event, down);
  }

  /// The local system always keeps this combination for itself.
  void sendCtrlAltDel() {
    final keys = [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.delete,
    ].map(mapKey).toList();
    for (final key in keys) {
      sendKey(key, true);
    }
    for (final key in keys.reversed) {
      sendKey(key, false);
    }
  }

  void sendPointer(int buttons, int x, int y) {
    _client?.sendPointer(buttons, x, y);
  }

  void sendWheel(int buttons, int x, int y, int delta) {
    _client?.sendWheel(buttons, x, y, delta);
  }

  void sendClipboard(String text) {
    _client?.sendClipboard(text);
  }

  /// Aborts the active clipboard file transfer, if any.
  void cancelClipboardTransfer() {
    _client?.cancelClipboardTransfer();
    _clipboardTransferClear?.cancel();
    clipboardTransfer = null;
    clipboardTransferSpeed = null;
    notifyListeners();
  }

  void typeText(String text) {
    final client = _client;
    if (client == null) return;
    for (final rune in text.runes) {
      _typeRune(client, rune);
    }
  }

  /// Types [text] into the remote host one character at a time, pacing the
  /// keystrokes so login screens and other sensitive inputs do not drop them.
  ///
  /// Texts are typed one after the other, so starting a second one early does
  /// not mix up their characters.
  Future<void> typeTextPaced(
    String text, {
    Duration delay = const Duration(milliseconds: 30),
  }) {
    final client = _client;
    if (client == null) return Future.value();
    final previous = _typing;
    return _typing = () async {
      try {
        await previous;
      } catch (_) {}
      await _typePaced(client, text.replaceAll('\r\n', '\n'), delay);
    }();
  }

  Future<void> _typing = Future.value();

  Future<void> _typePaced(
    RemoteClient client,
    String text,
    Duration delay,
  ) async {
    for (final rune in text.runes) {
      if (_client != client) return;
      _typeRune(client, rune);
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
    }
  }

  void _typeRune(RemoteClient client, int rune) {
    // Keysym and scancode of the characters that are really keys.
    final key = switch (rune) {
      0x08 => (0xFF08, 0x0E),
      0x09 => (0xFF09, 0x0F),
      0x0A || 0x0D => (0xFF0D, 0x1C),
      _ => null,
    };
    if (key != null) {
      final event = RemoteKeyEvent(
        keysym: key.$1,
        scancode: key.$2,
        extended: false,
        unicode: null,
      );
      client.sendKey(event, true);
      client.sendKey(event, false);
      return;
    }
    final event = RemoteKeyEvent(
      keysym: rune >= 0x20 && rune <= 0x7E ? rune : 0x01000000 | rune,
      scancode: null,
      extended: false,
      unicode: rune,
    );
    client.sendKey(event, true);
    client.sendKey(event, false);
  }

  void closeClient() {
    _client?.close();
    _client = null;
  }

  void close() {
    _clipboardTransferClear?.cancel();
    closeClient();
    framebuffer.dispose();
  }
}

class RemoteSessionManager extends ChangeNotifier {
  final List<RemoteSession> _sessions = [];
  String? _activeId;

  /// Monotonic suffix appended to every session id so ids stay unique even when
  /// several sessions are opened within the same clock tick (e.g. "connect to
  /// all hosts"), which otherwise produced colliding ids and dropped sessions.
  int _sessionCounter = 0;

  List<RemoteSession> get sessions => List.unmodifiable(_sessions);
  bool get hasSessions => _sessions.isNotEmpty;

  String? get activeId => _activeId;

  RemoteSession? get active {
    if (_sessions.isEmpty) return null;
    for (final session in _sessions) {
      if (session.id == _activeId) return session;
    }
    return _sessions.last;
  }

  RemoteSession open({
    required String title,
    required HostProtocol protocol,
    required String address,
    required int port,
    String? username,
    String? password,
    String? domain,
    int width = 1920,
    int height = 1080,
  }) {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_sessionCounter++}';
    final session = RemoteSession(
      id: id,
      title: title,
      protocol: protocol,
      width: protocol == HostProtocol.vnc ? 1024 : width,
      height: protocol == HostProtocol.vnc ? 768 : height,
    );
    session
      ..address = address
      ..port = port
      ..username = username
      ..password = password
      ..domain = domain
      ..requestedWidth = width
      ..requestedHeight = height;

    _sessions.add(session);
    _activeId = id;
    _start(session, protocol);
    // Run after the client is attached so the freshly started (or background)
    // session gets the correct visibility state.
    _syncVisibility();
    notifyListeners();
    return session;
  }

  /// Adds an already-constructed session without starting a connection.
  /// Intended for tests only.
  @visibleForTesting
  void addSessionForTesting(RemoteSession session) {
    _sessions.add(session);
    _activeId = session.id;
    notifyListeners();
  }

  /// Only the active session is rendered, so background sessions must not
  /// decode their framebuffers. Without this, each additional open remote
  /// session decodes full frames on the UI isolate and the app freezes.
  void _syncVisibility() {
    final current = active;
    for (final session in _sessions) {
      session.setVisible(identical(session, current));
    }
  }

  void _start(RemoteSession session, HostProtocol protocol) {
    if (protocol == HostProtocol.rdp) {
      if (!RustEngine.available) {
        session.markError('RDP support is not available on this device.');
        return;
      }
      session.status = RemoteStatus.connecting;
      session.error = null;
      final adapter = RdpClientAdapter(session);
      session.attachClient(adapter);
      adapter.start(
        RdpConnectOptions(
          host: session.address,
          port: session.port,
          username: session.username ?? '',
          password: session.password ?? '',
          domain: session.domain,
          width: session.requestedWidth,
          height: session.requestedHeight,
          acceptInvalidCertificates: true,
        ),
      );
    } else if (protocol == HostProtocol.vnc) {
      session.status = RemoteStatus.connecting;
      session.error = null;
      final adapter = RfbClientAdapter(session);
      session.attachClient(adapter);
      adapter.start(session.address, session.port, session.password ?? '');
    }
  }

  void reconnect(String id) {
    final index = _sessions.indexWhere((session) => session.id == id);
    if (index < 0) return;
    final session = _sessions[index];
    session.closeClient();
    _start(session, session.protocol);
    _syncVisibility();
    notifyListeners();
  }

  /// Reconnects an RDP session at a new desktop size. The server negotiates
  /// the desktop dimensions during connection, so a resize is a reconnect.
  void resize(String id, int width, int height) {
    if (width <= 0 || height <= 0) return;
    final index = _sessions.indexWhere((session) => session.id == id);
    if (index < 0) return;
    final session = _sessions[index];
    if (session.protocol != HostProtocol.rdp) return;
    if (session.requestedWidth == width && session.requestedHeight == height) {
      return;
    }
    session.requestedWidth = width;
    session.requestedHeight = height;
    session.closeClient();
    _start(session, session.protocol);
    _syncVisibility();
    notifyListeners();
  }

  void setActive(String id) {
    if (_activeId == id) return;
    _activeId = id;
    _syncVisibility();
    notifyListeners();
  }

  void rename(String id, String title) {
    final index = _sessions.indexWhere((session) => session.id == id);
    if (index < 0) return;
    _sessions[index].rename(title);
    notifyListeners();
  }

  RemoteSession? duplicate(String id) {
    final index = _sessions.indexWhere((session) => session.id == id);
    if (index < 0) return null;
    final source = _sessions[index];
    return open(
      title: source.title,
      protocol: source.protocol,
      address: source.address,
      port: source.port,
      username: source.username,
      password: source.password,
      domain: source.domain,
      width: source.requestedWidth,
      height: source.requestedHeight,
    );
  }

  void close(String id) {
    final index = _sessions.indexWhere((session) => session.id == id);
    if (index < 0) return;
    final session = _sessions.removeAt(index);
    session.close();
    session.dispose();
    if (_activeId == id) {
      _activeId = _sessions.isEmpty ? null : _sessions.last.id;
    }
    _syncVisibility();
    notifyListeners();
  }

  @override
  void dispose() {
    for (final session in List.of(_sessions)) {
      session.close();
      session.dispose();
    }
    _sessions.clear();
    super.dispose();
  }
}

/// Drives an RDP session through the Rust engine.
class RdpClientAdapter implements RemoteClient {
  /// Each connection attempt gets a unique Rust session id. Reusing the
  /// session id on reconnect/resize races with the old engine thread's cleanup,
  /// which removes the registry entry keyed by that id and would cancel input
  /// (including pointer updates) for the new connection.
  static int _attemptCounter = 0;

  RdpClientAdapter(RemoteSession session)
    : _session = session,
      _sessionId =
          '${session.id}:${DateTime.now().microsecondsSinceEpoch}-${_attemptCounter++}';

  final RemoteSession _session;
  final String _sessionId;
  StreamSubscription<RdpEvent>? _subscription;

  void start(RdpConnectOptions options) {
    _subscription = RustEngine.startRdp(sessionId: _sessionId, options: options)
        .listen(
          _onEvent,
          onError: (Object error) => _session.markError('$error'),
          onDone: () {
            if (_session.status == RemoteStatus.connected ||
                _session.status == RemoteStatus.connecting) {
              _session.markDisconnected('Session ended');
            }
          },
        );
  }

  void _onEvent(RdpEvent event) {
    switch (event) {
      case RdpEvent_Connected(:final width, :final height):
        _session.updateDesktopSize(width, height);
        _session.markConnected();
      case RdpEvent_FrameUpdate(
        :final x,
        :final y,
        :final width,
        :final height,
        :final pixels,
      ):
        _session.framebuffer.apply(x, y, width, height, pixels);
        _session.framebuffer.flush();
      case RdpEvent_Clipboard(:final text):
        _session.setRemoteClipboard(text);
      case RdpEvent_ClipboardTransfer(
        :final sending,
        :final fileName,
        :final index,
        :final fileCount,
        :final transferred,
        :final total,
        :final complete,
      ):
        _session.setClipboardTransfer(
          ClipboardTransferInfo(
            sending: sending,
            fileName: fileName,
            index: index,
            fileCount: fileCount,
            transferred: transferred.toInt(),
            total: total.toInt(),
            complete: complete,
          ),
        );
      case RdpEvent_Disconnected(:final reason):
        _session.markDisconnected(reason);
      case RdpEvent_Error(:final message):
        _session.markError(message);
    }
  }

  @override
  void sendKey(RemoteKeyEvent event, bool down) {
    final scancode = event.scancode;
    if (scancode != null) {
      RustEngine.sendKey(
        sessionId: _sessionId,
        scancode: scancode,
        pressed: down,
        extended: event.extended,
      );
    } else if (event.unicode != null) {
      // RDP sends UTF-16, so emoji and the like take two events.
      for (final unit in String.fromCharCode(event.unicode!).codeUnits) {
        RustEngine.sendUnicode(
          sessionId: _sessionId,
          codepoint: unit,
          pressed: down,
        );
      }
    }
  }

  @override
  void sendPointer(int buttons, int x, int y) {
    RustEngine.sendPointer(
      sessionId: _sessionId,
      x: x,
      y: y,
      buttons: buttons,
      wheel: 0,
    );
  }

  @override
  void sendWheel(int buttons, int x, int y, int delta) {
    // RDP expresses wheel motion in WHEEL_DELTA units (120 per notch).
    RustEngine.sendPointer(
      sessionId: _sessionId,
      x: x,
      y: y,
      buttons: buttons,
      wheel: delta * 120,
    );
  }

  @override
  void sendClipboard(String text) {
    // RFB clipboard (text) is forwarded elsewhere; files are RDP-only.
  }

  @override
  void cancelClipboardTransfer() {
    RustEngine.cancelRdpClipboardTransfer(sessionId: _sessionId);
  }

  @override
  void setVisible(bool visible) {
    RustEngine.setVisible(sessionId: _sessionId, visible: visible);
  }

  @override
  void close() {
    _subscription?.cancel();
    _subscription = null;
    RustEngine.closeRdp(sessionId: _sessionId);
  }
}

/// [RemoteClient] uses 1=left, 2=right, 4=middle; RFB uses 1=left, 2=middle,
/// 4=right. Remaps so secondary clicks land on the right button.
@visibleForTesting
int rfbButtonMask(int buttons) =>
    (buttons & 1) | (buttons & 2) << 1 | (buttons & 4) >> 1;

/// Drives a VNC session using the pure-Dart RFB client.
class RfbClientAdapter implements RemoteClient {
  RfbClientAdapter(this._session);

  final RemoteSession _session;
  RfbClient? _client;

  /// Set once the tab was closed or this attempt was replaced by a reconnect.
  /// Late results must not touch the session (or the newer attempt) then.
  bool _closed = false;

  void start(String host, int port, String password) {
    void ifOpen(void Function() action) {
      if (!_closed) action();
    }

    final client = RfbClient(
      onFramebufferUpdate: (x, y, w, h, pixels) => ifOpen(() {
        _session.framebuffer.apply(x, y, w, h, pixels);
        _session.framebuffer.flush();
      }),
      onDesktopResize: (width, height) =>
          ifOpen(() => _session.updateDesktopSize(width, height)),
      onClipboard: (text) => ifOpen(() => _session.setRemoteClipboard(text)),
      onClosed: () =>
          ifOpen(() => _session.markDisconnected('Connection closed')),
      onError: (message) => ifOpen(() => _session.markError(message)),
      readRegion: (x, y, w, h) => _session.framebuffer.copyRegion(x, y, w, h),
    );
    _client = client;
    client
        .connect(host, port, password)
        .then(
          (_) => ifOpen(_session.markConnected),
          onError: (Object error) => ifOpen(() => _session.markError('$error')),
        );
  }

  @override
  void sendKey(RemoteKeyEvent event, bool down) {
    final keysym = event.keysym;
    if (keysym != null) _client?.sendKey(keysym, down);
  }

  @override
  void sendPointer(int buttons, int x, int y) {
    final rfb = rfbButtonMask(buttons);
    _client?.sendPointer(rfb, x, y);
  }

  @override
  void sendWheel(int buttons, int x, int y, int delta) {
    final client = _client;
    if (client == null) return;
    // RFB exposes scrolling through the classic mouse buttons 4 (up) / 5
    // (down), bits 3 and 4 of the mask: press then release while the pointer
    // stays put and the real buttons keep their state.
    final held = rfbButtonMask(buttons);
    client.sendPointer(held | (delta > 0 ? 1 << 3 : 1 << 4), x, y);
    client.sendPointer(held, x, y);
  }

  @override
  void sendClipboard(String text) {
    _client?.sendClipboard(text);
  }

  @override
  void cancelClipboardTransfer() {}

  @override
  void setVisible(bool visible) {
    // Framebuffer decode is already gated per-session, which is enough for the
    // pure-Dart RFB path.
  }

  @override
  void close() {
    _closed = true;
    _client?.close();
    _client = null;
  }
}
