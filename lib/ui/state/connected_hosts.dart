import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/remote/remote_session.dart';
import '../../core/sync/team_providers.dart';
import 'providers.dart';

/// A session does not know which saved host it was opened from, so hosts are
/// matched by where the session goes.
final _connectedKeyProvider = Provider<String>((ref) {
  String place(String protocol, String address, int port, String user) =>
      '$protocol $address $port $user';
  final open = {
    for (final session in ref.watch(sessionManagerProvider).sessions)
      if (session.isConnected) ...[
        place(
          session.request.protocol,
          session.request.address,
          session.request.port,
          session.request.username,
        ),
        place(
          session.request.protocol,
          session.request.address,
          session.request.port,
          '',
        ),
      ],
    for (final session in ref.watch(remoteManagerProvider).sessions)
      if (session.status == RemoteStatus.connected) ...[
        place(
          session.protocol.id,
          session.address,
          session.port,
          session.username ?? '',
        ),
        place(session.protocol.id, session.address, session.port, ''),
      ],
  };
  if (open.isEmpty) return '';
  final hosts = ref.watch(scopedHostsProvider).valueOrNull ?? const [];
  return [
    for (final host in hosts)
      if (open.contains(
        place(host.protocol, host.address, host.port, host.username),
      ))
        host.id,
  ].join(' ');
});

/// The ids of the hosts that have a working terminal or remote desktop open.
final connectedHostIdsProvider = Provider<Set<String>>((ref) {
  final key = ref.watch(_connectedKeyProvider);
  return key.isEmpty ? const {} : key.split(' ').toSet();
});
