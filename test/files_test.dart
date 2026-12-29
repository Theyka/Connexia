import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:connexia/core/files/file_place.dart';
import 'package:connexia/core/files/transfer_queue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/fake_sftp.dart';

void main() {
  late Directory dir;
  late FakeSftp server;
  late TransferQueue queue;
  final local = LocalPlace();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('connexia_files');
    server = FakeSftp({
      '/etc/': Uint8List(0),
      '/etc/hosts': Uint8List(10),
      '/notes.txt': Uint8List.fromList(List.generate(100, (i) => i)),
    });
    queue = TransferQueue(maxRunning: 1);
  });

  tearDown(() async {
    queue.dispose();
    await dir.delete(recursive: true);
  });

  Transfer download(String name) => Transfer(
    name: name,
    to: 'to this device',
    from: RemotePlace(server),
    fromPath: '/$name',
    target: local,
    targetPath: p.join(dir.path, name),
  );

  Transfer upload(String name) => Transfer(
    name: name,
    to: 'to the server',
    from: local,
    fromPath: p.join(dir.path, name),
    target: RemotePlace(server),
    targetPath: '/$name',
  );

  Future<void> idle() async {
    while (queue.working > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  test('lists folders first, with size and time', () async {
    final items = (await RemotePlace(server).list('/'))..sort(compareFiles);
    expect(items.map((item) => item.name), ['etc', 'notes.txt']);
    expect(items.first.isDir, isTrue);
    expect(items.last.size, 100);
    expect(items.last.mode, 420);
    expect(items.last.changed, isNotNull);
  });

  test('downloads and uploads a file', () async {
    queue.add(download('notes.txt'));
    await idle();
    expect(queue.items.single.state, TransferState.done);
    final file = File(p.join(dir.path, 'notes.txt'));
    expect(await file.readAsBytes(), server.files['/notes.txt']);

    await file.writeAsBytes([1, 2, 3]);
    queue.add(upload('notes.txt'));
    await idle();
    expect(server.files['/notes.txt'], [1, 2, 3]);
  });

  test('a cancelled download keeps the file that was there', () async {
    final file = File(p.join(dir.path, 'notes.txt'));
    await file.writeAsString('mine');
    server.hold = Completer<void>();
    final transfer = download('notes.txt');
    queue.add(transfer);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    queue.cancel(transfer);
    server.hold!.complete();
    await idle();
    expect(transfer.state, TransferState.canceled);
    expect(await file.readAsString(), 'mine');
    expect(await dir.list().length, 1);
  });

  test('a cancelled upload leaves no half file on the server', () async {
    await File(p.join(dir.path, 'big.bin')).writeAsBytes(Uint8List(300000));
    final transfer = upload('big.bin');
    queue.add(transfer);
    while (!server.files.containsKey('/big.bin')) {
      await Future<void>.delayed(Duration.zero);
    }
    queue.cancel(transfer);
    await idle();
    expect(server.files.containsKey('/big.bin'), isFalse);
  });

  test('one fails, the next one still runs, and it can be retried', () async {
    final missing = download('missing.txt');
    queue
      ..add(missing)
      ..add(download('notes.txt'));
    expect(queue.items.last.state, TransferState.waiting);
    await idle();
    expect(missing.state, TransferState.failed);
    expect(missing.error, 'It does not exist');
    expect(queue.items.last.state, TransferState.done);

    server.files['/missing.txt'] = Uint8List(4);
    await queue.retry(missing);
    await idle();
    expect(missing.state, TransferState.done);

    queue.clearFinished();
    expect(queue.items, isEmpty);
  });

  test('paths', () async {
    final remote = RemotePlace(server);
    expect(remote.crumbs('/var/www'), ['/', 'var', 'www']);
    expect(remote.crumbPath('/var/www', 1), '/var');
    expect(await remote.resolve('/var', 'www/../log'), '/var/log');
    expect(await remote.resolve('/var', '/etc'), '/etc');
    expect(remote.isRoot('/'), isTrue);
    expect(local.crumbs(dir.path).last, p.basename(dir.path));
    expect(local.crumbPath(dir.path, 0), p.rootPrefix(dir.path));
  });

  test('renaming does not replace another file', () async {
    final a = File(p.join(dir.path, 'a'))..writeAsStringSync('a');
    final b = File(p.join(dir.path, 'b'))..writeAsStringSync('b');
    await expectLater(local.rename(a.path, b.path), throwsA(anything));
    expect(b.readAsStringSync(), 'b');
  });
}
