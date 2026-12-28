import 'dart:async';
import 'dart:typed_data';

/// Streams [source] into [write] with up to [maxInFlight] writes pending.
///
/// Replaces dartssh2's `SftpFile.write`, whose `done` future never completes
/// when a write fails. This one throws the first error, after every pending
/// write has settled and [source] has been closed.
///
/// Returns early, without an error, once [isCancelled] reports `true`.
Future<void> writeSftpStream({
  required Stream<List<int>> source,
  required Future<void> Function(Uint8List data, int offset) write,
  required bool Function() isCancelled,
  void Function(int bytesWritten)? onProgress,
  int maxInFlight = 16,
}) async {
  final inFlight = <Future<void>>{};
  Object? failure;
  StackTrace? failureStack;
  var offset = 0;
  var written = 0;

  Future<void> send(Uint8List data, int at) async {
    try {
      await write(data, at);
      written += data.length;
      onProgress?.call(written);
    } catch (e, st) {
      failure ??= e;
      failureStack ??= st;
    }
  }

  try {
    await for (final chunk in source) {
      if (failure != null || isCancelled()) break;
      final data = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      late final Future<void> pending;
      pending = send(data, offset).whenComplete(() => inFlight.remove(pending));
      inFlight.add(pending);
      offset += data.length;
      if (inFlight.length >= maxInFlight) await Future.any(inFlight);
    }
  } finally {
    await Future.wait(inFlight.toList());
  }

  if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
}
