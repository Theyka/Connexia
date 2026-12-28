import 'dart:io';
import 'dart:typed_data';

import 'package:connexia/core/debug_log.dart';
import 'package:connexia/core/ssh/sftp_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('writeSftpStream', () {
    Stream<List<int>> chunks(int count) =>
        Stream.fromIterable(List.generate(count, (i) => [i, i]));

    test('writes every chunk at its offset', () async {
      final written = <int, List<int>>{};
      var progress = 0;
      await writeSftpStream(
        source: chunks(5),
        write: (data, offset) async => written[offset] = data,
        isCancelled: () => false,
        onProgress: (bytes) => progress = bytes,
        maxInFlight: 2,
      );
      expect(written, {
        for (var i = 0; i < 5; i++) i * 2: Uint8List.fromList([i, i]),
      });
      expect(progress, 10);
    });

    test('a failed write is reported instead of hanging', () async {
      await expectLater(
        writeSftpStream(
          source: chunks(50),
          write: (data, offset) async {
            if (offset == 4) throw StateError('disk full');
          },
          isCancelled: () => false,
          maxInFlight: 2,
        ).timeout(const Duration(seconds: 3)),
        throwsStateError,
      );
    });

    test('stops when cancelled', () async {
      var writes = 0;
      await writeSftpStream(
        source: chunks(50),
        write: (data, offset) async => writes++,
        isCancelled: () => writes >= 3,
        maxInFlight: 1,
      );
      expect(writes, 3);
    });
  });

  group('CappedLogFile', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('connexia_log'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps a burst of messages in order', () async {
      final file = File('${dir.path}/a.log');
      final log = CappedLogFile(file);
      final lines = [for (var i = 0; i < 500; i++) 'line $i\n'];
      lines.forEach(log.append);
      await log.flush();
      expect(file.readAsStringSync(), lines.join());
    });

    test('rotates instead of growing without limit', () {
      final file = File('${dir.path}/a.log');
      final log = CappedLogFile(file, maxBytes: 100);
      for (var i = 0; i < 100; i++) {
        log.appendSync('0123456789');
      }
      expect(file.lengthSync(), lessThanOrEqualTo(100));
      expect(File('${file.path}.old').lengthSync(), 100);
      expect(dir.listSync(), hasLength(2));
    });
  });
}
