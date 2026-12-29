import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:path/path.dart' as p;

import '../ssh/sftp_transfer.dart';

class FileItem {
  const FileItem({
    required this.name,
    this.isDir = false,
    this.size,
    this.changed,
    this.mode,
  });

  final String name;
  final bool isDir;
  final int? size;
  final DateTime? changed;

  /// The permission bits, e.g. `0o644`. Only known on a server.
  final int? mode;
}

class FileReader {
  const FileReader({required this.stream, required this.close, this.size});

  final Stream<List<int>> stream;
  final int? size;
  final Future<void> Function() close;
}

/// Somewhere with files: this device or a server.
abstract class FilePlace {
  p.Context get paths;

  Future<List<FileItem>> list(String path);
  Future<void> makeFolder(String path);
  Future<void> rename(String from, String to);
  Future<void> delete(String path, {required bool isDir});
  Future<String> home();
  Future<FileReader> open(String path);

  /// Saves [source] as [path]. When it fails or is cancelled, no half written
  /// file stays behind.
  Future<void> save(
    String path,
    Stream<List<int>> source, {
    required bool Function() isCancelled,
    void Function(int bytes)? onProgress,
  });

  String join(String folder, String name) => paths.join(folder, name);

  String parentOf(String path) => paths.dirname(path);

  bool isRoot(String path) => parentOf(path) == path;

  /// The folders that lead to [path], starting with the root.
  List<String> crumbs(String path) => [
    for (final part in paths.split(paths.normalize(path)))
      part.replaceAll(r'\', '/'),
  ];

  String crumbPath(String path, int index) =>
      paths.joinAll(paths.split(paths.normalize(path)).sublist(0, index + 1));

  /// Where typing [input] while in [current] leads to.
  Future<String> resolve(String current, String input) async {
    final path = input.trim();
    if (path == '~' || path.startsWith('~/') || path.startsWith(r'~\')) {
      final rest = path.length > 2 ? path.substring(2) : '';
      return paths.normalize(paths.join(await home(), rest));
    }
    return paths.normalize(paths.join(current, path));
  }
}

class LocalPlace extends FilePlace {
  @override
  p.Context get paths => p.context;

  static String startFolder() {
    final env = Platform.environment;
    if (Platform.isAndroid) {
      // The one shared folder where Android lets an app save files.
      const downloads = '/storage/emulated/0/Download';
      if (Directory(downloads).existsSync()) return downloads;
      return '/storage/emulated/0';
    }
    if (Platform.isWindows) return env['USERPROFILE'] ?? r'C:\';
    return env['HOME'] ?? '/';
  }

  @override
  Future<String> home() async => startFolder();

  @override
  Future<List<FileItem>> list(String path) async {
    final entries = await Directory(path).list().toList();
    return Future.wait([
      for (final entry in entries)
        entry.stat().then((stat) {
          final known = stat.type != FileSystemEntityType.notFound;
          final isDir = known
              ? stat.type == FileSystemEntityType.directory
              : entry is Directory;
          return FileItem(
            name: p.basename(entry.path),
            isDir: isDir,
            size: known && !isDir ? stat.size : null,
            changed: known ? stat.modified : null,
          );
        }),
    ]);
  }

  @override
  Future<void> makeFolder(String path) => Directory(path).create();

  @override
  Future<void> rename(String from, String to) async {
    if (await FileSystemEntity.type(to) != FileSystemEntityType.notFound &&
        !await FileSystemEntity.identical(from, to)) {
      throw FileSystemException('${p.basename(to)} already exists');
    }
    final entity = await FileSystemEntity.isDirectory(from)
        ? Directory(from)
        : File(from);
    await entity.rename(to);
  }

  @override
  Future<void> delete(String path, {required bool isDir}) =>
      isDir ? Directory(path).delete(recursive: true) : File(path).delete();

  @override
  Future<FileReader> open(String path) async {
    final file = File(path);
    return FileReader(
      stream: file.openRead(),
      size: await file.length(),
      close: () async {},
    );
  }

  @override
  Future<void> save(
    String path,
    Stream<List<int>> source, {
    required bool Function() isCancelled,
    void Function(int bytes)? onProgress,
  }) async {
    // Written next to it first, so a file that was already there survives a
    // transfer that breaks off.
    final part = File('$path.connexia-part');
    final out = await part.open(mode: FileMode.write);
    var finished = false;
    try {
      var written = 0;
      await for (final chunk in source) {
        if (isCancelled()) return;
        await out.writeFrom(chunk);
        written += chunk.length;
        onProgress?.call(written);
      }
      if (isCancelled()) return;
      await out.close();
      await part.rename(path);
      finished = true;
    } finally {
      if (!finished) {
        try {
          await out.close();
        } catch (_) {
          // Already closed.
        }
        try {
          await part.delete();
        } catch (_) {
          // Nothing was written.
        }
      }
    }
  }
}

class RemotePlace extends FilePlace {
  RemotePlace(this.sftp);

  final SftpClient sftp;

  @override
  p.Context get paths => p.posix;

  @override
  Future<String> home() => sftp.absolute('.');

  @override
  Future<List<FileItem>> list(String path) async {
    final names = await sftp.listdir(path);
    return [
      for (final entry in names)
        if (entry.filename != '.' && entry.filename != '..')
          _item(entry.filename, entry.attr),
    ];
  }

  FileItem _item(String name, SftpFileAttrs attr) {
    final mode = attr.mode?.value;
    final time = attr.modifyTime;
    return FileItem(
      name: name,
      isDir: attr.isDirectory,
      size: attr.isDirectory ? null : attr.size,
      changed: time == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(time * 1000),
      mode: mode == null ? null : mode & 0xFFF,
    );
  }

  Future<void> setMode(String path, int mode) =>
      sftp.setStat(path, SftpFileAttrs(mode: SftpFileMode.value(mode)));

  @override
  Future<void> makeFolder(String path) => sftp.mkdir(path);

  @override
  Future<void> rename(String from, String to) => sftp.rename(from, to);

  @override
  Future<void> delete(String path, {required bool isDir}) =>
      isDir ? sftp.rmdir(path) : sftp.remove(path);

  @override
  Future<FileReader> open(String path) async {
    final file = await sftp.open(path, mode: SftpFileOpenMode.read);
    try {
      return FileReader(
        stream: file.read(chunkSize: 64 * 1024, maxPendingRequests: 128),
        size: (await file.stat()).size,
        close: () => _closeQuietly(file),
      );
    } catch (_) {
      await _closeQuietly(file);
      rethrow;
    }
  }

  @override
  Future<void> save(
    String path,
    Stream<List<int>> source, {
    required bool Function() isCancelled,
    void Function(int bytes)? onProgress,
  }) async {
    final file = await sftp.open(
      path,
      mode:
          SftpFileOpenMode.create |
          SftpFileOpenMode.write |
          SftpFileOpenMode.truncate,
    );
    var finished = false;
    try {
      await writeSftpStream(
        source: source,
        write: (data, offset) => file.writeBytes(data, offset: offset),
        isCancelled: isCancelled,
        onProgress: onProgress,
      );
      if (isCancelled()) return;
      // Some servers only report a full disk when the file is closed.
      await file.close();
      finished = true;
    } finally {
      if (!finished) {
        await _closeQuietly(file);
        try {
          await sftp.remove(path);
        } catch (_) {
          // The connection is gone, or the server does not allow it.
        }
      }
    }
  }

  Future<void> _closeQuietly(SftpFile file) async {
    try {
      await file.close();
    } catch (_) {
      // The connection is gone, and the open file with it.
    }
  }
}

/// Folders first, then by name.
int compareFiles(FileItem a, FileItem b) {
  if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// [error] from a [FilePlace] as something to show.
String fileErrorText(Object error) {
  if (error is SftpStatusError) {
    return switch (error.code) {
      SftpStatusCode.noSuchFile => 'It does not exist',
      SftpStatusCode.permissionDenied => 'You do not have permission',
      _ => error.message.isEmpty ? 'The server refused it' : error.message,
    };
  }
  if (error is FileSystemException) {
    final reason = error.osError?.message ?? '';
    return reason.isEmpty ? error.message : reason;
  }
  if (error is SftpError) return error.message;
  if (error is StateError) return error.message;
  return '$error';
}

/// 1.4 MB
String formatSize(int? bytes) {
  if (bytes == null || bytes < 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
