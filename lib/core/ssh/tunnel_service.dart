import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

class TunnelForward {
  final String id;
  final String type;
  final String bindAddress;
  final int? requestedBindPort;

  final String? targetHost;
  final int? targetPort;

  ServerSocket? _serverSocket;
  SSHDynamicForward? _dynamicForward;
  SSHRemoteForward? _remoteForward;
  StreamSubscription<SSHForwardChannel>? _remoteConnections;

  int activeConnections = 0;
  int totalConnections = 0;

  bool get isClosed => _closed;
  bool _closed = false;

  TunnelForward({
    required this.id,
    required this.type,
    required this.bindAddress,
    this.requestedBindPort,
    this.targetHost,
    this.targetPort,
  }) {
    if (type == 'local' || type == 'remote') {
      assert(targetHost != null && targetPort != null);
    }
  }

  Future<int> bindLocal(
    Future<SSHForwardChannel> Function(Socket client) openChannel, {
    void Function(Object error, StackTrace stack)? onError,
  }) async {
    final socket = await ServerSocket.bind(bindAddress, requestedBindPort ?? 0);
    if (_closed) {
      await socket.close();
      throw StateError('Tunnel closed while binding');
    }
    _serverSocket = socket;
    socket.listen(
      (client) => _handleLocalClient(client, openChannel, onError),
      onError: (e, st) => onError?.call(e, st),
      cancelOnError: false,
    );
    return socket.port;
  }

  Future<void> _handleLocalClient(
    Socket client,
    Future<SSHForwardChannel> Function(Socket) openChannel,
    void Function(Object, StackTrace)? onError,
  ) async {
    // Until the channel is open nothing else observes the socket's errors.
    unawaited(client.done.then((_) {}, onError: (_) {}));
    try {
      final channel = await openChannel(client);
      if (_closed) {
        channel.destroy();
        client.destroy();
        return;
      }
      _pipe(client, channel);
    } catch (e, st) {
      onError?.call(e, st);
      try {
        client.destroy();
      } catch (_) {}
    }
  }

  void _pipe(Socket client, SSHForwardChannel channel) {
    activeConnections++;
    totalConnections++;

    var finished = false;
    // Tears down both directions, so an abrupt reset on one side cannot leave
    // the peer (and its file descriptor) half open.
    void finish([Object? _]) {
      if (finished) return;
      finished = true;
      activeConnections = (activeConnections - 1).clamp(0, 1 << 30);
      try {
        channel.destroy();
      } catch (_) {}
      try {
        client.destroy();
      } catch (_) {}
    }

    client.listen(
      channel.sink.add,
      onError: finish,
      onDone: () {
        try {
          channel.sink.close();
        } catch (_) {}
      },
    );
    channel.stream.listen(
      client.add,
      onError: finish,
      onDone: () {
        try {
          unawaited(client.close().then((_) {}, onError: finish));
        } catch (_) {}
      },
    );
    unawaited(client.done.then((_) {}, onError: finish));
    unawaited(channel.done.then(finish, onError: finish));
  }

  void attachDynamic(SSHDynamicForward forward) {
    _dynamicForward = forward;
  }

  /// Connects everything that arrives on the server's port to the target.
  void attachRemote(
    SSHRemoteForward forward, {
    void Function(Object error, StackTrace stack)? onError,
  }) {
    _remoteForward = forward;
    serveRemote(forward.connections, onError: onError);
  }

  @visibleForTesting
  void serveRemote(
    Stream<SSHForwardChannel> connections, {
    void Function(Object error, StackTrace stack)? onError,
  }) {
    _remoteConnections = connections.listen(
      (channel) => _handleRemoteChannel(channel, onError),
    );
  }

  Future<void> _handleRemoteChannel(
    SSHForwardChannel channel,
    void Function(Object, StackTrace)? onError,
  ) async {
    try {
      final target = await Socket.connect(
        targetHost!,
        targetPort!,
        timeout: const Duration(seconds: 15),
      );
      if (_closed) {
        target.destroy();
        channel.destroy();
        return;
      }
      _pipe(target, channel);
    } catch (e, st) {
      onError?.call(e, st);
      try {
        channel.destroy();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _serverSocket?.close();
    } catch (_) {}
    try {
      await _dynamicForward?.close();
    } catch (_) {}
    unawaited(_remoteConnections?.cancel());
    _remoteConnections = null;
    _serverSocket = null;
    _dynamicForward = null;
    _remoteForward = null;
  }

  SSHRemoteForward? get remoteForwardHandle => _remoteForward;
}
