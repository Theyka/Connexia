import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connexia/core/ssh/tunnel_service.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';

class _Channel implements SSHForwardChannel {
  _Channel() {
    // Like a real channel, finished once both sides have closed.
    Future.wait([incoming.done, outgoing.done]).then((_) => destroy());
  }

  final incoming = StreamController<Uint8List>();
  final outgoing = StreamController<List<int>>();
  final _done = Completer<void>();

  @override
  Stream<Uint8List> get stream => incoming.stream;
  @override
  StreamSink<List<int>> get sink => outgoing.sink;
  @override
  Future<void> get done => _done.future;
  @override
  void destroy() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TunnelForward forwardTo(int port) => TunnelForward(
    id: 't',
    type: 'remote',
    bindAddress: '127.0.0.1',
    targetHost: '127.0.0.1',
    targetPort: port,
  );

  test('a remote forward connects incoming channels to the target', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) {
      socket.listen(
        (data) => socket.add(utf8.encode('echo ${utf8.decode(data)}')),
        onDone: socket.close,
      );
    });
    final connections = StreamController<SSHForwardChannel>();
    final forward = forwardTo(server.port)..serveRemote(connections.stream);
    addTearDown(forward.close);

    final channel = _Channel();
    connections.add(channel);
    channel.incoming.add(utf8.encode('hi'));
    expect(utf8.decode(await channel.outgoing.stream.first), 'echo hi');
    expect(forward.activeConnections, 1);

    await channel.incoming.close();
    await channel.done.timeout(const Duration(seconds: 3));
    expect(forward.activeConnections, 0);
  });

  test('an unreachable target is reported and the channel closed', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    final error = Completer<Object>();
    final channel = _Channel();
    forwardTo(
      port,
    ).serveRemote(Stream.value(channel), onError: (e, _) => error.complete(e));
    expect(await error.future, isA<SocketException>());
    await channel.done.timeout(const Duration(seconds: 3));
  });
}
