import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/remote/remote_session.dart';
import '../../core/ssh/session_manager.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../utils/context_menu.dart';
import '../utils/host_icons.dart';
import '../widgets/kit.dart';
import '../widgets/new_output_dot.dart';
import '../widgets/session_tab.dart';

enum ActiveConnectionKind { terminals, remotes }

/// On a phone: every open session, or only those of one [kind]. Tapping one
/// opens it.
class ActiveConnectionsScreen extends ConsumerStatefulWidget {
  const ActiveConnectionsScreen({super.key, this.kind});

  final ActiveConnectionKind? kind;

  @override
  ConsumerState<ActiveConnectionsScreen> createState() =>
      _ActiveConnectionsScreenState();
}

class _ActiveConnectionsScreenState
    extends ConsumerState<ActiveConnectionsScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(List<String> values) {
    final q = _query.text.trim().toLowerCase();
    return values.any((value) => value.toLowerCase().contains(q));
  }

  void _openTerminal(TerminalSession session) {
    ref.read(sessionManagerProvider).activeSessionId = session.id;
    ref.read(appSectionProvider.notifier).state = AppSection.terminals;
    ref.read(liveSessionViewProvider.notifier).state = true;
  }

  void _openRemote(RemoteSession session) {
    ref.read(remoteManagerProvider).setActive(session.id);
    ref.read(appSectionProvider.notifier).state = AppSection.remotes;
    ref.read(liveSessionViewProvider.notifier).state = true;
  }

  Future<void> _menu(
    Offset position, {
    required VoidCallback onOpen,
    required VoidCallback onReconnect,
    required VoidCallback onClose,
  }) async {
    final action = await showContextMenuAt<VoidCallback>(
      context: context,
      globalPosition: position,
      items: [
        AppMenuItem(value: onOpen, icon: Icons.open_in_new, label: 'Open'),
        AppMenuItem(
          value: onReconnect,
          icon: Icons.refresh,
          label: 'Reconnect',
        ),
        const PopupMenuDivider(),
        AppMenuItem(
          value: onClose,
          icon: Icons.close,
          label: 'Close',
          danger: true,
        ),
      ],
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final rows = <Widget>[];
    var total = 0;

    if (kind != ActiveConnectionKind.remotes) {
      final manager = ref.watch(sessionManagerProvider);
      for (final session in manager.sessions) {
        if (session.isClosed) continue;
        total++;
        final request = session.request;
        if (!_matches([
          session.label,
          request.username,
          request.address,
          request.displayName,
        ])) {
          continue;
        }
        rows.add(
          _SessionCard(
            icon: session.os == null ? Icons.terminal : osIcon(session.os),
            title: session.label,
            sub: request.username.isEmpty
                ? request.address
                : '${request.username}@${request.address}',
            status: terminalTabStatus(session.status),
            newOutput: session.hasUnseenOutput,
            onTap: () => _openTerminal(session),
            onMenu: (position) => _menu(
              position,
              onOpen: () => _openTerminal(session),
              onReconnect: () => manager.reconnect(session),
              onClose: () => manager.closeSession(session),
            ),
          ),
        );
      }
    }
    if (kind != ActiveConnectionKind.terminals) {
      final manager = ref.watch(remoteManagerProvider);
      for (final session in manager.sessions) {
        total++;
        final username = session.username ?? '';
        if (!_matches([session.title, username, session.address])) continue;
        rows.add(
          _SessionCard(
            icon: remoteTabIcon(session),
            title: session.title,
            sub: username.isEmpty
                ? session.address
                : '$username@${session.address}',
            status: remoteTabStatus(session.status),
            onTap: () => _openRemote(session),
            onMenu: (position) => _menu(
              position,
              onOpen: () => _openRemote(session),
              onReconnect: () => manager.reconnect(session.id),
              onClose: () => manager.close(session.id),
            ),
          ),
        );
      }
    }

    return AppPage(
      title: 'Sessions',
      sub: total == 0 ? null : '$total open',
      search: total == 0
          ? null
          : SearchBox(
              controller: _query,
              onChanged: (_) => setState(() {}),
              hint: 'Search sessions',
            ),
      slivers: [
        if (total == 0)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyPage(
              icon: Icons.terminal,
              title: 'No active connections',
              message: 'Choose a host to connect to it. It then shows up here.',
              action: FilledButton(
                onPressed: () => ref.read(appSectionProvider.notifier).state =
                    AppSection.hosts,
                child: const Text('Go to Hosts'),
              ),
            ),
          )
        else if (rows.isEmpty)
          const SliverToBoxAdapter(child: NoResults())
        else
          SliverPadding(
            padding: AppPage.padding(context),
            sliver: SliverGrid(
              gridDelegate: const CardGridDelegate(minWidth: 258, height: 72),
              delegate: SliverChildListDelegate(rows),
            ),
          ),
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.icon,
    required this.title,
    required this.sub,
    required this.status,
    this.newOutput = false,
    required this.onTap,
    required this.onMenu,
  });

  final IconData icon;
  final String title;
  final String sub;
  final TabStatus status;
  final bool newOutput;
  final VoidCallback onTap;
  final void Function(Offset position) onMenu;

  @override
  Widget build(BuildContext context) {
    return HoverCard(
      onTap: onTap,
      onMenu: onMenu,
      padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
      builder: (context, _) => Row(
        children: [
          IconTile(icon),
          const SizedBox(width: 12),
          Expanded(
            child: CardText(
              title,
              sub,
              trailing: newOutput ? const NewOutputDot() : null,
            ),
          ),
          const SizedBox(width: 8),
          switch (status) {
            TabStatus.connected => const Pill('Connected', kind: PillKind.ok),
            TabStatus.connecting => const Pill(
              'Connecting',
              kind: PillKind.warn,
            ),
            TabStatus.lost => const Pill('Lost', kind: PillKind.bad),
          },
          MoreButton(onOpen: onMenu),
        ],
      ),
    );
  }
}
