import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

class SshConnection {
  final SSHClient client;
  final SSHSession shell;

  SshConnection({required this.client, required this.shell});
}

/// Thrown by [SshService.connectClient] when the caller cancels an in-flight
/// connection attempt. Callers should treat this as an intentional abort, not
/// a connection failure.
class SshConnectCancelled implements Exception {
  const SshConnectCancelled();
}

List<String> unlockKeyPems(List<Object?> args) {
  final pems = (args[0] as List).cast<String>();
  final passphrase = args[1] as String;
  final result = <String>[];
  for (final pem in pems) {
    final pairs = SSHKeyPair.fromPem(
      pem,
      passphrase.isEmpty ? null : passphrase,
    );
    for (final pair in pairs) {
      result.add(pair.toPem());
    }
  }
  return result;
}

/// Closes an [SSHClient] when a connection attempt is cancelled.
///
/// The cancel future can outlive the attempt by a long time (callers keep the
/// completer around for the lifetime of a screen), so the client is released as
/// soon as the attempt settles. Otherwise it would be retained by the future's
/// callback, and a later cancel would kill an established connection.
class _CancelGuard {
  _CancelGuard(this._client);

  SSHClient? _client;

  void fire() => _client?.close();
  void release() => _client = null;
}

class SshService {
  static const Duration socketTimeout = Duration(seconds: 15);
  static const Duration handshakeTimeout = Duration(seconds: 25);
  static const Duration authTimeout = Duration(seconds: 12);

  static const int _maxCachedIdentities = 8;

  /// Parsed keys by a digest of their PEM and passphrase, least recently used
  /// first. The digest keeps the raw secrets out of the map keys.
  final Map<String, List<SSHKeyPair>> _identityCache = {};

  static Future<String> _identityCacheKey(
    List<String> pems,
    String? passphrase,
  ) async {
    final digest = await Sha256().hash(
      utf8.encode(jsonEncode([pems, passphrase])),
    );
    return base64Encode(digest.bytes);
  }

  Future<List<SSHKeyPair>> _parseIdentities(
    List<String> pems,
    String? passphrase,
  ) async {
    if (pems.isEmpty) return const [];
    final cacheKey = await _identityCacheKey(pems, passphrase);
    final cached = _identityCache.remove(cacheKey);
    if (cached != null) {
      _identityCache[cacheKey] = cached;
      return cached;
    }

    final needsIsolate = pems.any((p) => SSHKeyPair.isEncryptedPem(p));
    final identities = needsIsolate
        ? await _unlockInIsolate(pems, passphrase)
        : [for (final p in pems) ...SSHKeyPair.fromPem(p, null)];
    _identityCache[cacheKey] = identities;
    if (_identityCache.length > _maxCachedIdentities) {
      _identityCache.remove(_identityCache.keys.first);
    }
    return identities;
  }

  Future<List<SSHKeyPair>> _unlockInIsolate(
    List<String> pems,
    String? passphrase,
  ) async {
    final unlocked = await compute(unlockKeyPems, [pems, passphrase ?? '']);

    return [for (final pem in unlocked) ...SSHKeyPair.fromPem(pem, null)];
  }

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
    bool isCancelled() => cancel?.isCompleted ?? false;

    if (isCancelled()) throw const SshConnectCancelled();

    final socket = await SSHSocket.connect(host, port, timeout: socketTimeout);
    if (isCancelled()) {
      socket.destroy();
      throw const SshConnectCancelled();
    }

    final List<SSHKeyPair> identities;
    try {
      identities = await _parseIdentities(privateKeys, passphrase);
    } catch (_) {
      socket.destroy();
      rethrow;
    }
    if (isCancelled()) {
      socket.destroy();
      throw const SshConnectCancelled();
    }

    final client = SSHClient(
      socket,
      username: username,
      identities: identities.isEmpty ? null : identities,
      onPasswordRequest: () => password,

      onUserInfoRequest: password == null
          ? null
          : (request) async => [for (final _ in request.prompts) password],
      onVerifyHostKey: (type, fingerprintBytes) async {
        final fingerprint = utf8.decode(fingerprintBytes);
        return onVerifyHostKey(type, fingerprint);
      },
      handshakeTimeout: handshakeTimeout,
      authTimeout: authTimeout,
    );

    if (isCancelled()) {
      client.close();
      throw const SshConnectCancelled();
    }

    // Closing the client makes the pending authentication future fail, so a
    // cancel that arrives while we're waiting is observed here as well.
    final guard = _CancelGuard(client);
    if (cancel != null) {
      unawaited(cancel.future.whenComplete(guard.fire));
    }

    try {
      await client.authenticated;
    } catch (_) {
      client.close();
      if (isCancelled()) throw const SshConnectCancelled();
      rethrow;
    } finally {
      guard.release();
    }
    if (isCancelled()) {
      client.close();
      throw const SshConnectCancelled();
    }
    return client;
  }

  Future<SshConnection> connect({
    required String host,
    required int port,
    required String username,
    String? password,
    List<String> privateKeys = const [],
    String? passphrase,
    required Future<bool> Function(String keyType, String fingerprint)
    onVerifyHostKey,
    int terminalWidth = 80,
    int terminalHeight = 24,
    Completer<void>? cancel,
  }) async {
    final client = await connectClient(
      host: host,
      port: port,
      username: username,
      password: password,
      privateKeys: privateKeys,
      passphrase: passphrase,
      onVerifyHostKey: onVerifyHostKey,
      cancel: cancel,
    );

    final guard = _CancelGuard(client);
    if (cancel != null) {
      unawaited(cancel.future.whenComplete(guard.fire));
    }

    try {
      final shell = await client.shell(
        pty: SSHPtyConfig(
          type: 'xterm-256color',
          width: terminalWidth,
          height: terminalHeight,
        ),
      );
      return SshConnection(client: client, shell: shell);
    } catch (_) {
      client.close();
      if (cancel?.isCompleted ?? false) throw const SshConnectCancelled();
      rethrow;
    } finally {
      guard.release();
    }
  }

  Future<SSHForwardChannel> openForwardLocalChannel(
    SSHClient client, {
    required String remoteHost,
    required int remotePort,
  }) {
    return client.forwardLocal(remoteHost, remotePort);
  }
}
