import 'dart:async';
import 'dart:typed_data';

import 'package:connexia/core/ssh/ssh_service.dart';
import 'package:dartssh2/dartssh2.dart';

/// Connects to a [FakeSftp] instead of a server.
class FakeSshService extends SshService {
  FakeSshService(this.sftp);

  final FakeSftp sftp;
  final List<FakeSshClient> clients = [];

  @override
  Future<SSHClient> connectClient({
    required String host,
    required int port,
    required String username,
    String? password,
    List<String> privateKeys = const [],
    String? passphrase,
    required Future<bool> Function(String keyType, String fingerprint)
    onVerifyHostKey,
    Completer<void>? cancel,
  }) async {
    if (!await onVerifyHostKey('ssh-ed25519', 'SHA256:abc')) {
      throw SSHHostkeyError('not trusted');
    }
    final client = FakeSshClient(sftp);
    clients.add(client);
    return client;
  }
}

class FakeSshClient implements SSHClient {
  FakeSshClient(this._sftp);

  final FakeSftp _sftp;
  final _done = Completer<void>();

  @override
  Future<void> get done => _done.future;

  @override
  Future<SftpClient> sftp() async => _sftp;

  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A server with [files] by path; the ones that end with a slash are folders.
class FakeSftp implements SftpClient {
  FakeSftp(this.files);

  final Map<String, Uint8List> files;

  /// Reading waits for this, to see a transfer while it runs.
  Completer<void>? hold;

  @override
  Future<List<SftpName>> listdir(String path) async {
    final folder = path.endsWith('/') ? path : '$path/';
    return [
      for (final MapEntry(:key, :value) in files.entries)
        if (key != folder && key.startsWith(folder))
          if (!key.substring(folder.length, key.length - 1).contains('/'))
            _name(key.substring(folder.length), value.length),
    ];
  }

  SftpName _name(String name, int size) {
    final isDir = name.endsWith('/');
    return SftpName(
      filename: isDir ? name.substring(0, name.length - 1) : name,
      longname: name,
      attr: SftpFileAttrs(
        size: size,
        mode: SftpFileMode.value(isDir ? 0x41ED : 0x81A4),
        accessTime: 1780000000,
        modifyTime: 1780000000,
      ),
    );
  }

  @override
  Future<SftpFile> open(
    String filename, {
    SftpFileOpenMode mode = SftpFileOpenMode.read,
  }) async {
    if (mode == SftpFileOpenMode.read) {
      if (!files.containsKey(filename)) {
        throw SftpStatusError(SftpStatusCode.noSuchFile, 'No such file');
      }
    } else {
      files[filename] = Uint8List(0);
    }
    return _FakeFile(this, filename);
  }

  @override
  Future<void> remove(String filename) async => files.remove(filename);

  @override
  Future<void> mkdir(String path, [SftpFileAttrs? attrs]) async =>
      files['$path/'] = Uint8List(0);

  @override
  Future<void> rename(String oldPath, String newPath) async =>
      files[newPath] = files.remove(oldPath)!;

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFile implements SftpFile {
  _FakeFile(this._sftp, this._path);

  final FakeSftp _sftp;
  final String _path;

  @override
  Future<SftpFileAttrs> stat() async =>
      SftpFileAttrs(size: _sftp.files[_path]!.length);

  @override
  Stream<Uint8List> read({
    int? length,
    int offset = 0,
    void Function(int bytesRead)? onProgress,
    int chunkSize = 0,
    int maxPendingRequests = 0,
  }) async* {
    final data = _sftp.files[_path]!;
    final half = data.length ~/ 2;
    yield Uint8List.sublistView(data, 0, half);
    await _sftp.hold?.future;
    yield Uint8List.sublistView(data, half);
  }

  @override
  Future<void> writeBytes(Uint8List data, {int offset = 0}) async {
    final old = _sftp.files[_path]!;
    final end = offset + data.length;
    final next = Uint8List(end > old.length ? end : old.length)
      ..setAll(0, old)
      ..setAll(offset, data);
    _sftp.files[_path] = next;
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
