import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../crypto/vault.dart';
import '../debug_log.dart';
import 'android_tunnel_keepalive.dart';
import 'host_key_store.dart';
import 'ssh_service.dart';
import 'tunnel_service.dart';

enum TunnelStatus { stopped, connecting, running, error }

typedef UnknownServer = ({
  String address,
  int port,
  String keyType,
  String fingerprint,
});

class RunningTunnel {
  final String id;

  final Tunnel config;

  TunnelStatus status = TunnelStatus.stopped;
  String? error;

  /// Set while the tunnel waits for an answer to "do you trust this server?".
  UnknownServer? unknownServer;

  int? actualBindPort;

  SSHClient? client;
  TunnelForward? forward;

  int activeConnections = 0;
  int totalConnections = 0;
  DateTime? connectedAt;

  RunningTunnel(this.id, this.config);
}

class TunnelManager extends ChangeNotifier {
  final AppDatabase _db;
  final Vault _vault;
  final SshService _ssh;
  final HostKeyStore _hostKeyStore;

  final Map<String, RunningTunnel> _running = {};

  final Map<String, Future<void>> _reconnectInFlight = {};

  final Map<String, Completer<bool>> _pendingVerifications = {};

  TunnelManager({
    required this._db,
    required this._vault,
    required this._ssh,
    required this._hostKeyStore,
  });

  List<RunningTunnel> get all => _running.values.toList(growable: false);

  RunningTunnel? statusOf(String id) => _running[id];

  Future<void> startAllAuto() async {
    final tunnels = await _db.allTunnels();
    // A remote forward opens this device's network to others. Another member of
    // a workspace must not be able to have that happen unasked.
    final auto = tunnels
        .where(
          (t) => t.autoStart && !(t.type == 'remote' && t.workspaceId != null),
        )
        .toList(growable: false);
    if (auto.isEmpty) return;
    writeDebugLog('tunnel: auto-starting ${auto.length} tunnel(s)');
    for (final t in auto) {
      if (!_running.containsKey(t.id)) {
        unawaited(start(t));
      }
    }
  }

  Future<void> start(Tunnel tunnel) async {
    final existing = _running[tunnel.id];
    if (existing != null &&
        existing.status != TunnelStatus.error &&
        existing.status != TunnelStatus.stopped) {
      return;
    }
    final rt = RunningTunnel(tunnel.id, tunnel)
      ..status = TunnelStatus.connecting;
    _running[tunnel.id] = rt;
    unawaited(
      _logEvent(
        tunnel,
        'info',
        'Starting ${tunnel.type} forward on ${tunnel.bindAddress}:'
            '${tunnel.bindPort ?? '(auto)'}',
      ),
    );
    notifyListeners();

    try {
      final creds = await _resolveCredentialsForTunnel(tunnel);
      if (creds == null) {
        throw StateError(
          tunnel.hostId != null
              ? 'The host of this tunnel has no way to sign in. Give it a '
                    'username and a password or key.'
              : 'This tunnel has no way to sign in. Give it a server '
                    'address, a username and a password or key.',
        );
      }

      unawaited(
        _logEvent(
          tunnel,
          'info',
          'Connecting to ${creds.address}:${creds.port} as '
              '"${creds.username}" (${creds.authType} auth)'
              '${tunnel.hostId != null ? ", host-linked" : ", standalone"}',
        ),
      );

      final keyMaterial = await _loadKeyMaterial(creds.keyId);

      final client = await _ssh.connectClient(
        host: creds.address,
        port: creds.port,
        username: creds.username,
        password: creds.password,
        privateKeys: keyMaterial.$1,
        passphrase: keyMaterial.$2,
        onVerifyHostKey: (type, fingerprint) => _verifyHostKey(
          tunnel.id,
          creds.address,
          creds.port,
          type,
          fingerprint,
        ),
      );

      rt.client = client;
      _ensureCurrent(rt);

      switch (tunnel.type) {
        case 'local':
          await _startLocal(rt, client, tunnel);
          break;
        case 'dynamic':
          await _startDynamic(rt, client, tunnel);
          break;
        case 'remote':
          await _startRemote(rt, client, tunnel);
          break;
        default:
          throw StateError('Unknown tunnel type: ${tunnel.type}');
      }
      _ensureCurrent(rt);

      rt.status = TunnelStatus.running;
      rt.connectedAt = DateTime.now();
      _watch(rt, client);
      _syncKeepAlive();
      unawaited(
        _logEvent(
          tunnel,
          'info',
          'Running: ${tunnel.type} ${tunnel.bindAddress}:'
              '${rt.actualBindPort} via ${creds.address}:${creds.port}',
        ),
      );
      notifyListeners();
    } catch (e, st) {
      if (_running[tunnel.id] != rt) {
        // Stopped (or restarted) while starting: nothing refers to this run
        // any more, so release whatever it had already opened.
        await _release(rt);
        return;
      }
      rt.error = _friendlyError(e);
      rt.status = TunnelStatus.error;
      unawaited(
        _logEvent(
          tunnel,
          'error',
          '${_friendlyError(e)}\n\nDetails: $e\n\nStack trace:\n$st',
        ),
      );
      await _release(rt);
      notifyListeners();
      _syncKeepAlive();
    }
  }

  /// Throws when [rt] was stopped or replaced while it was still starting.
  void _ensureCurrent(RunningTunnel rt) {
    if (_running[rt.id] != rt) throw const SshConnectCancelled();
  }

  Future<void> _release(RunningTunnel rt) async {
    final forward = rt.forward;
    final client = rt.client;
    rt.forward = null;
    rt.client = null;
    try {
      await forward?.close();
    } catch (_) {}
    try {
      client?.close();
    } catch (_) {}
  }

  void _abandonVerification(String id) {
    _running[id]?.unknownServer = null;
    final completer = _pendingVerifications.remove(id);
    if (completer != null && !completer.isCompleted) completer.complete(false);
  }

  Future<void> stop(String id) async {
    final rt = _running.remove(id);
    if (rt == null) return;
    _abandonVerification(id);
    unawaited(
      _logEvent(
        rt.config,
        'info',
        'Stopped (was ${rt.status.name}, '
            '${rt.totalConnections} connection(s) served)',
      ),
    );
    try {
      if (rt.forward?.remoteForwardHandle != null) {
        // No reply comes if the connection is already dead.
        await rt.client
            ?.cancelForwardRemote(rt.forward!.remoteForwardHandle!)
            .timeout(const Duration(seconds: 2));
      }
    } catch (_) {}
    await _release(rt);
    notifyListeners();
    _syncKeepAlive();
  }

  Future<void> restart(Tunnel tunnel) async {
    await stop(tunnel.id);
    await start(tunnel);
  }

  Future<void> stopAll() async {
    final ids = _running.keys.toList();
    for (final id in ids) {
      await stop(id);
    }
  }

  void _watch(RunningTunnel rt, SSHClient client) {
    unawaited(
      client.done.whenComplete(() {
        if (!_identicalTo(rt.id, rt, client)) return;
        unawaited(_onClientLost(rt));
      }),
    );
  }

  bool _identicalTo(String id, RunningTunnel rt, SSHClient client) =>
      _running[id] == rt && rt.client == client;

  Future<void> _onClientLost(RunningTunnel rt) async {
    rt.status = TunnelStatus.connecting;
    rt.error = null;
    rt.connectedAt = null;
    notifyListeners();
    _syncKeepAlive();
    unawaited(
      _logEvent(
        rt.config,
        'error',
        'Connection lost — reconnecting automatically',
      ),
    );

    for (final delay in [
      Duration.zero,
      const Duration(seconds: 5),
      const Duration(seconds: 15),
      const Duration(seconds: 60),
    ]) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (_running[rt.id] != rt) return;
      try {
        await _reconnectOnce(rt);
        return;
      } catch (_) {}
    }
    if (_running[rt.id] != rt) return;
    rt.status = TunnelStatus.error;
    rt.error =
        'Connection lost and could not be re-established. Check the '
        'network, then start the tunnel again. (It also heals itself the '
        'next time something connects to it.)';
    notifyListeners();
    _syncKeepAlive();
    unawaited(
      _logEvent(
        rt.config,
        'error',
        'Reconnect failed after repeated attempts; tunnel marked as error',
      ),
    );
  }

  Future<void> _reconnectOnce(RunningTunnel rt) {
    final pending = _reconnectInFlight[rt.id];
    if (pending != null) return pending;
    final completer = Completer<void>();
    _reconnectInFlight[rt.id] = completer.future;
    () async {
      try {
        final current = rt.client;
        if (current == null || current.isClosed) await _reconnectNow(rt);
        completer.complete();
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        _reconnectInFlight.remove(rt.id);
      }
    }();
    return completer.future;
  }

  Future<void> _reconnectNow(RunningTunnel rt) async {
    if (_running[rt.id] != rt) return;
    final tunnel = rt.config;
    final creds = await _resolveCredentialsForTunnel(tunnel);
    if (creds == null) {
      throw StateError(
        'The sign-in of "${tunnel.name}" is no longer available.',
      );
    }
    final keyMaterial = await _loadKeyMaterial(creds.keyId);
    final client = await _ssh.connectClient(
      host: creds.address,
      port: creds.port,
      username: creds.username,
      password: creds.password,
      privateKeys: keyMaterial.$1,
      passphrase: keyMaterial.$2,
      onVerifyHostKey: (type, fingerprint) => _verifyHostKey(
        tunnel.id,
        creds.address,
        creds.port,
        type,
        fingerprint,
      ),
    );
    if (_running[rt.id] != rt) {
      client.close();
      return;
    }
    final old = rt.client;
    rt.client = client;
    try {
      old?.close();
    } catch (_) {}

    switch (tunnel.type) {
      case 'local':
        break;
      case 'dynamic':
      case 'remote':
        try {
          await rt.forward?.close();
        } catch (_) {}
        rt.forward = null;
        if (tunnel.type == 'dynamic') {
          await _startDynamic(rt, client, tunnel);
        } else {
          await _startRemote(rt, client, tunnel);
        }
        break;
      default:
        break;
    }
    if (_running[rt.id] != rt) {
      await _release(rt);
      return;
    }

    rt.status = TunnelStatus.running;
    rt.error = null;
    rt.connectedAt = DateTime.now();
    _watch(rt, client);
    _syncKeepAlive();
    notifyListeners();
    unawaited(
      _logEvent(
        tunnel,
        'info',
        'Reconnected: ${tunnel.type} ${tunnel.bindAddress}:'
            '${rt.actualBindPort} via ${creds.address}:${creds.port}',
      ),
    );
  }

  Future<SSHForwardChannel> _openHealedLocalChannel(
    RunningTunnel rt, {
    required String remoteHost,
    required int remotePort,
  }) async {
    var client = rt.client;
    if (client == null || client.isClosed) {
      await _reconnectOnce(rt);
      client = rt.client;
    }
    try {
      return await _ssh.openForwardLocalChannel(
        client!,
        remoteHost: remoteHost,
        remotePort: remotePort,
      );
    } on SSHStateError {
      await _reconnectOnce(rt);
      return await _ssh.openForwardLocalChannel(
        rt.client!,
        remoteHost: remoteHost,
        remotePort: remotePort,
      );
    }
  }

  void _syncKeepAlive() {
    final active = _running.values.any(
      (rt) =>
          rt.status == TunnelStatus.running ||
          rt.status == TunnelStatus.connecting,
    );
    if (active) {
      unawaited(AndroidTunnelKeepAlive.activate());
    } else {
      unawaited(AndroidTunnelKeepAlive.deactivate());
    }
  }

  void resolveHostKeyVerification(String tunnelId, {required bool accept}) {
    final completer = _pendingVerifications.remove(tunnelId);
    if (completer == null) return;
    final rt = _running[tunnelId]?..unknownServer = null;
    if (accept) {
      rt?.error = null;
      notifyListeners();
    } else {
      if (rt != null) {
        rt.error = 'Stopped, because you did not trust the server.';
        rt.status = TunnelStatus.error;
        notifyListeners();
      }
    }
    completer.complete(accept);
  }

  bool _disposed = false;

  /// Tunnels are torn down asynchronously, so notifications can still arrive
  /// after [dispose].
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stopAll());
    super.dispose();
  }

  Future<void> _logEvent(Tunnel tunnel, String level, String message) async {
    writeDebugLog('tunnel[${tunnel.id}] $level: $message');
    try {
      await _db.insertTunnelLog(
        TunnelLogsCompanion.insert(
          id: const Uuid().v4(),
          tunnelId: tunnel.id,
          tunnelName: tunnel.name,
          tunnelType: tunnel.type,
          level: level,
          message: message,
          createdAt: drift.Value(DateTime.now()),
        ),
      );
    } catch (_) {}
  }

  Future<_ResolvedCreds?> _resolveCredentialsForTunnel(Tunnel tunnel) async {
    if (tunnel.hostId != null) {
      return _resolveFromHost(tunnel);
    }
    return _resolveStandalone(tunnel);
  }

  Future<_ResolvedCreds?> _resolveFromHost(Tunnel tunnel) async {
    final host = await _db.findHostById(tunnel.hostId!);
    if (host == null) return null;

    Group? group;
    if (host.groupId != null) {
      final groups = await _db.allGroups();
      for (final g in groups) {
        if (g.id == host.groupId) {
          group = g;
          break;
        }
      }
    }

    final username = host.username.isNotEmpty
        ? host.username
        : (group?.username ?? '');
    final authType = host.authType.isNotEmpty
        ? host.authType
        : (group?.authType ?? '');

    String? password;
    String? keyId;
    if (authType == 'key') {
      keyId = host.keyId ?? group?.keyId;
    } else {
      final encrypted = host.encryptedPassword ?? group?.encryptedPassword;
      if (encrypted != null) {
        try {
          password = await _vault.decrypt(encrypted);
        } catch (_) {
          password = null;
        }
      }
    }

    if (username.isEmpty) return null;
    if (keyId == null && (password == null || password.isEmpty)) {
      return null;
    }

    return _ResolvedCreds(
      address: host.address,
      port: host.port,
      username: username,
      authType: keyId != null ? 'key' : 'password',
      password: password,
      keyId: keyId,
    );
  }

  Future<_ResolvedCreds?> _resolveStandalone(Tunnel tunnel) async {
    final address = tunnel.address ?? '';
    final username = tunnel.username ?? '';
    if (address.isEmpty || username.isEmpty) return null;

    String? password;
    String? keyId;
    if (tunnel.authType == 'key') {
      keyId = tunnel.keyId;
    } else if (tunnel.encryptedPassword != null) {
      try {
        password = await _vault.decrypt(tunnel.encryptedPassword!);
      } catch (_) {
        password = null;
      }
    } else {
      keyId = tunnel.keyId;
    }

    if (keyId == null && (password == null || password.isEmpty)) {
      return null;
    }

    return _ResolvedCreds(
      address: address,
      port: tunnel.port,
      username: username,
      authType: keyId != null ? 'key' : 'password',
      password: password,
      keyId: keyId,
    );
  }

  Future<(List<String>, String?)> _loadKeyMaterial(String? identityId) async {
    if (identityId == null) return (const <String>[], null);
    final identity = await _db.findIdentityById(identityId);
    if (identity == null) return (const <String>[], null);
    final pem = await _vault.decrypt(identity.encryptedKeyPem);
    String? passphrase;
    if (identity.encryptedPassphrase != null) {
      passphrase = await _vault.decrypt(identity.encryptedPassphrase!);
    }
    return ([pem], passphrase);
  }

  Future<bool> _verifyHostKey(
    String tunnelId,
    String address,
    int port,
    String type,
    String fingerprint,
  ) async {
    try {
      final trusted = await _hostKeyStore.isTrusted(
        address: address,
        port: port,
        keyType: type,
        fingerprint: fingerprint,
      );
      if (trusted) return true;
    } on HostKeyMismatchError catch (e) {
      final rt = _running[tunnelId];
      if (rt != null) {
        rt.error = 'Host key mismatch — refusing to connect.';
        rt.status = TunnelStatus.error;
        notifyListeners();
        unawaited(
          _logEvent(
            rt.config,
            'error',
            'Host key mismatch for $address:$port: $e',
          ),
        );
      }
      return false;
    }

    final autoAccept = await _db.getSetting('autoAcceptHostKeys') == 'true';
    if (autoAccept) {
      await _hostKeyStore.trust(
        address: address,
        port: port,
        keyType: type,
        fingerprint: fingerprint,
      );
      return true;
    }

    final rt = _running[tunnelId];
    // Stopped while the lookup was running: nobody is left to ask.
    if (rt == null) return false;
    _abandonVerification(tunnelId);
    final completer = Completer<bool>();
    _pendingVerifications[tunnelId] = completer;
    rt.status = TunnelStatus.connecting;
    rt.unknownServer = (
      address: address,
      port: port,
      keyType: type,
      fingerprint: fingerprint,
    );
    notifyListeners();
    return completer.future.then((accepted) {
      if (accepted) {
        return _hostKeyStore
            .trust(
              address: address,
              port: port,
              keyType: type,
              fingerprint: fingerprint,
            )
            .then((_) => true);
      }
      return false;
    });
  }

  Future<void> _startLocal(
    RunningTunnel rt,
    SSHClient client,
    Tunnel tunnel,
  ) async {
    final forward = TunnelForward(
      id: tunnel.id,
      type: 'local',
      bindAddress: tunnel.bindAddress,
      requestedBindPort: tunnel.bindPort,
      targetHost: tunnel.targetHost ?? 'localhost',
      targetPort: tunnel.targetPort ?? 0,
    );
    final boundPort = await forward.bindLocal(
      (clientSocket) => _openHealedLocalChannel(
        rt,
        remoteHost: forward.targetHost!,
        remotePort: forward.targetPort!,
      ),
      onError: (e, st) {
        unawaited(
          _logEvent(tunnel, 'error', 'Forward error: $e\n\nStack trace:\n$st'),
        );
      },
    );
    rt.actualBindPort = boundPort;
    rt.forward = forward;
  }

  Future<void> _startDynamic(
    RunningTunnel rt,
    SSHClient client,
    Tunnel tunnel,
  ) async {
    final forward = TunnelForward(
      id: tunnel.id,
      type: 'dynamic',
      bindAddress: tunnel.bindAddress,
      requestedBindPort: tunnel.bindPort,
    );
    final dyn = await client.forwardDynamic(
      bindHost: tunnel.bindAddress,
      bindPort: tunnel.bindPort,
    );
    forward.attachDynamic(dyn);
    rt.actualBindPort = dyn.port;
    rt.forward = forward;
  }

  Future<void> _startRemote(
    RunningTunnel rt,
    SSHClient client,
    Tunnel tunnel,
  ) async {
    final targetPort = tunnel.targetPort;
    if (targetPort == null) {
      throw StateError('This tunnel has no target port. Edit it to set one.');
    }
    final forward = TunnelForward(
      id: tunnel.id,
      type: 'remote',
      bindAddress: tunnel.bindAddress,
      requestedBindPort: tunnel.bindPort,
      targetHost: tunnel.targetHost ?? 'localhost',
      targetPort: targetPort,
    );
    final rf = await client.forwardRemote(
      host: tunnel.bindAddress == '127.0.0.1'
          ? 'localhost'
          : tunnel.bindAddress,
      port: tunnel.bindPort,
    );
    if (rf == null) {
      throw StateError(
        'Server refused remote-forward on '
        '${tunnel.bindAddress}:${tunnel.bindPort}',
      );
    }
    forward.attachRemote(
      rf,
      onError: (e, st) {
        unawaited(
          _logEvent(tunnel, 'error', 'Forward error: $e\n\nStack trace:\n$st'),
        );
      },
    );
    rt.actualBindPort = rf.port;
    rt.forward = forward;
  }
}

class _ResolvedCreds {
  final String address;
  final int port;
  final String username;
  final String authType;
  final String? password;
  final String? keyId;

  const _ResolvedCreds({
    required this.address,
    required this.port,
    required this.username,
    required this.authType,
    this.password,
    this.keyId,
  });
}

String _friendlyError(Object e) {
  if (e is SSHAuthFailError) {
    return 'Authentication failed — the server rejected every method '
        '(key, password). Check the username and the password/key '
        'configured on the tunnel or its linked host. If the server only '
        'accepts interactive logins, try re-entering the password.';
  }
  if (e is SocketException) {
    final target = e.address?.host ?? '';
    final suffix = target.isEmpty ? '' : ' to $target';
    return 'Could not connect$suffix — ${e.message}. '
        'Check the host address, port and your network.';
  }
  if (e is StateError) return e.message;
  return e.toString();
}
