import 'dart:async';

import 'package:flutter/foundation.dart';

import 'file_place.dart';

enum TransferState { waiting, active, done, failed, canceled }

/// One file on its way from one place to another.
class Transfer {
  Transfer({
    required this.name,
    required this.to,
    required this.from,
    required this.fromPath,
    required this.target,
    required this.targetPath,
    this.toLeft = false,
    this.total = 0,
    this.onDone,
  });

  final String name;

  /// Where it goes, for people: "to web-01, /var/www".
  final String to;
  final FilePlace from;
  final String fromPath;
  final FilePlace target;
  final String targetPath;

  /// Whether it moves to the left side of the screen.
  final bool toLeft;
  final VoidCallback? onDone;

  int total;
  int sent = 0;
  TransferState state = TransferState.waiting;
  String? error;
  DateTime _startedAt = DateTime.now();
  DateTime? _lastTick;
  Future<void> _ended = Future.value();

  bool get isWorking =>
      state == TransferState.waiting || state == TransferState.active;

  double get share {
    if (state == TransferState.done) return 1;
    return total > 0 ? (sent / total).clamp(0, 1).toDouble() : 0;
  }

  /// In bytes a second; 0 until there is something to go by.
  int get speed {
    final ms = DateTime.now().difference(_startedAt).inMilliseconds;
    return ms > 500 ? sent * 1000 ~/ ms : 0;
  }
}

/// Copies files, a few at the same time and the others after them.
class TransferQueue extends ChangeNotifier {
  TransferQueue({this.maxRunning = 3});

  final int maxRunning;
  final List<Transfer> items = [];
  bool _disposed = false;

  int get working => items.where((item) => item.isWorking).length;

  void add(Transfer transfer) {
    items.add(transfer);
    _startNext();
    notifyListeners();
  }

  void cancel(Transfer transfer) {
    if (!transfer.isWorking) return;
    // The copy notices at its next piece and cleans up after itself.
    transfer.state = TransferState.canceled;
    _startNext();
    _changed();
  }

  void cancelWhere(bool Function(Transfer) test) {
    items
        .where((item) => item.isWorking && test(item))
        .toList()
        .forEach(cancel);
  }

  Future<void> retry(Transfer transfer) async {
    // A cancelled one may still be removing its unfinished file.
    await transfer._ended;
    if (_disposed || transfer.isWorking || !items.contains(transfer)) return;
    transfer
      ..state = TransferState.waiting
      ..sent = 0
      ..error = null;
    _startNext();
    _changed();
  }

  void remove(Transfer transfer) {
    if (transfer.isWorking) return;
    items.remove(transfer);
    _changed();
  }

  void clearFinished() {
    items.removeWhere((item) => !item.isWorking);
    _changed();
  }

  void _startNext() {
    if (_disposed) return;
    var running = items
        .where((item) => item.state == TransferState.active)
        .length;
    for (final item in items) {
      if (running >= maxRunning) return;
      if (item.state != TransferState.waiting) continue;
      running++;
      item._ended = _run(item);
    }
  }

  Future<void> _run(Transfer item) async {
    item
      ..state = TransferState.active
      .._startedAt = DateTime.now()
      .._lastTick = null;
    bool stopped() => item.state != TransferState.active;
    FileReader? reader;
    try {
      reader = await item.from.open(item.fromPath);
      if (stopped()) return;
      if ((reader.size ?? 0) > 0) item.total = reader.size!;
      await item.target.save(
        item.targetPath,
        reader.stream,
        isCancelled: stopped,
        onProgress: (bytes) => _progress(item, bytes),
      );
      if (stopped()) return;
      item
        ..state = TransferState.done
        ..sent = item.total;
    } catch (e) {
      if (stopped()) return;
      item
        ..state = TransferState.failed
        ..error = fileErrorText(e);
    } finally {
      await reader?.close();
      if (!_disposed) item.onDone?.call();
      _startNext();
      _changed();
    }
  }

  void _progress(Transfer item, int bytes) {
    item.sent = bytes;
    final now = DateTime.now();
    final last = item._lastTick;
    if (last != null && now.difference(last).inMilliseconds < 200) return;
    item._lastTick = now;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    for (final item in items) {
      if (item.isWorking) item.state = TransferState.canceled;
    }
    _disposed = true;
    super.dispose();
  }
}
