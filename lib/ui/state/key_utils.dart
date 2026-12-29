import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:path/path.dart' as p;

/// The fingerprint of an OpenSSH public key line, as ssh-keygen shows it.
Future<String?> publicKeyFingerprint(String publicKey) async {
  final parts = publicKey.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  try {
    final digest = await Sha256().hash(
      base64.decode(base64.normalize(parts[1])),
    );
    return 'SHA256:${base64.encode(digest.bytes).replaceAll('=', '')}';
  } catch (_) {
    return null;
  }
}

/// `ssh-ed25519 AAAA...` gives ED25519.
String keyTypeOf(String publicKey) {
  final type = publicKey.trim().split(RegExp(r'\s+')).first;
  if (type.contains('ed25519')) return 'ED25519';
  if (type.startsWith('ecdsa')) return 'ECDSA';
  if (type.contains('rsa')) return 'RSA';
  return type.toUpperCase();
}

String? publicKeyFromPem(String pemText, {String comment = ''}) {
  try {
    final pairs = SSHKeyPair.fromPem(pemText, '');
    if (pairs.isEmpty) return null;
    final pub = pairs.first.toPublicKey();
    final blob = pub.encode();
    final type = pairs.first.type;
    final encoded = base64.encode(blob);
    final suffix = comment.isEmpty ? '' : ' $comment';
    return '$type $encoded$suffix';
  } catch (_) {
    return null;
  }
}

enum GenKeyType {
  ed25519('ED25519', 'ed25519', 'The best choice for almost every server.'),
  ecdsa('ECDSA', 'ecdsa', 'For servers that do not accept ED25519.'),
  rsa('RSA', 'rsa', 'For old servers and network devices.'),
  mlDsa(
    'ML-DSA',
    'ml-dsa-87',
    'Safe against quantum computers. Only very new servers accept it.',
  );

  const GenKeyType(this.label, this.sshFlag, this.info);

  final String label;
  final String sshFlag;
  final String info;
}

const genKeyCiphers = [
  (label: 'AES-256', sshName: 'aes256-ctr'),
  (label: 'AES-128', sshName: 'aes128-ctr'),
  (label: '3DES', sshName: '3des-cbc'),
  (label: 'DES', sshName: 'des-cbc'),
];

class GeneratedKey {
  final String privatePem;
  final String publicKey;

  const GeneratedKey({required this.privatePem, required this.publicKey});
}

String? _findSshKeygen() {
  final candidates = [
    if (Platform.isWindows) ...const [
      r'C:\Windows\System32\OpenSSH\ssh-keygen.exe',
      r'C:\Program Files\OpenSSH\bin\ssh-keygen.exe',
      r'C:\Program Files (x86)\OpenSSH\bin\ssh-keygen.exe',
    ] else ...const [
      // Homebrew first: the version bundled with macOS lacks newer key types.
      '/opt/homebrew/bin/ssh-keygen',
      '/usr/local/bin/ssh-keygen',
      '/usr/bin/ssh-keygen',
    ],
    // Anywhere else on the PATH. Apps started from the macOS Finder only get a
    // minimal one, so it cannot be relied on alone.
    for (final dir in (Platform.environment['PATH'] ?? '').split(
      Platform.isWindows ? ';' : ':',
    ))
      if (dir.isNotEmpty)
        p.join(dir, Platform.isWindows ? 'ssh-keygen.exe' : 'ssh-keygen'),
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

Future<GeneratedKey> generateSshKey({
  required GenKeyType type,
  int? bitSize,
  int? rounds,
  String? passphrase,
  required String cipher,
  String? comment,
}) async {
  final sshKeygen = _findSshKeygen();
  if (sshKeygen == null) {
    throw GenKeyException(
      'OpenSSH is not installed. Install the '
      '${Platform.isWindows ? 'Windows OpenSSH' : 'OpenSSH'} client to '
      'generate keys, or import a key instead.',
    );
  }

  final dir = await Directory.systemTemp.createTemp('connexia_keygen');
  final keyPath = '${dir.path}${Platform.pathSeparator}id_key';

  final args = <String>['-q', '-t', type.sshFlag, '-f', keyPath];
  args.add('-N');
  args.add(passphrase ?? '');
  if (bitSize != null) {
    args.addAll(['-b', '$bitSize']);
  }
  if (rounds != null) {
    args.addAll(['-a', '$rounds']);
  }
  args.add('-o');
  if (passphrase != null && passphrase.isNotEmpty) {
    args.addAll(['-Z', cipher]);
  }
  if (comment != null && comment.isNotEmpty) {
    args.addAll(['-C', comment]);
  }

  try {
    final result = await Process.run(sshKeygen, args);
    if (result.exitCode != 0) {
      throw GenKeyException(
        'ssh-keygen could not create a ${type.label} key'
        '${type == GenKeyType.mlDsa ? '. ML-DSA requires OpenSSH 9.9 or newer.' : ''}'
        '\n\n${(result.stderr as String).trim()}',
      );
    }

    final privateFile = File(keyPath);
    final pubFile = File('$keyPath.pub');
    if (!privateFile.existsSync() || !pubFile.existsSync()) {
      throw GenKeyException('ssh-keygen did not produce a key file.');
    }

    return GeneratedKey(
      privatePem: await privateFile.readAsString(),
      publicKey: (await pubFile.readAsString()).trim(),
    );
  } on GenKeyException {
    rethrow;
  } catch (e) {
    throw GenKeyException('Could not run ssh-keygen: $e');
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}

class GenKeyException implements Exception {
  final String message;

  const GenKeyException(this.message);

  @override
  String toString() => message;
}
