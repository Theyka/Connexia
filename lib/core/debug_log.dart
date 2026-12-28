import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

/// An append-only log file with a size cap.
///
/// Once the file exceeds [maxBytes] it is rotated to `<name>.old`, so at most
/// two generations are kept on disk.
class CappedLogFile {
  CappedLogFile(this.file, {this.maxBytes = 1024 * 1024});

  final File file;
  final int maxBytes;

  final StringBuffer _pending = StringBuffer();
  Future<void>? _writing;

  /// Queues [text]. Writes never overlap: whatever arrives while one is in
  /// flight is batched into the next, so at most one file descriptor is open.
  void append(String text) {
    _pending.write(text);
    _writing ??= _drain().whenComplete(() => _writing = null);
  }

  /// Completes once everything queued so far has been written.
  Future<void> flush() async => _writing;

  Future<void> _drain() async {
    // Let messages logged in the same event-loop turn share one write.
    await Future<void>.delayed(Duration.zero);
    while (_pending.isNotEmpty) {
      final chunk = _pending.toString();
      _pending.clear();
      try {
        _rotateIfNeeded();
        await file.writeAsString(chunk, mode: FileMode.append);
      } catch (_) {
        // Logging must never affect the app.
      }
    }
  }

  /// Writes [text] before returning, so it survives an imminent crash.
  void appendSync(String text) {
    try {
      _rotateIfNeeded();
      file.writeAsStringSync(text, mode: FileMode.append, flush: true);
    } catch (_) {
      // Logging must never affect the app, least of all from an error handler.
    }
  }

  void _rotateIfNeeded() {
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.file || stat.size < maxBytes) return;
    final old = File('${file.path}.old');
    if (old.existsSync()) old.deleteSync();
    file.renameSync(old.path);
  }
}

final CappedLogFile _debugLog = CappedLogFile(
  File(p.join(Directory.systemTemp.path, 'connexia_debug.log')),
);

void writeDebugLog(String message) =>
    _debugLog.append('${DateTime.now().toIso8601String()} $message\n');
