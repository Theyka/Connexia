import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/ssh/tunnel_manager.dart';
import '../../core/sync/team_providers.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../utils/host_icons.dart';
import '../widgets/band_selection.dart';
import '../widgets/card_picking.dart';
import '../widgets/kit.dart';
import '../widgets/multi_select_bar.dart';
import '../widgets/side_panel.dart';
import '../widgets/slide_panel.dart';
import '../widgets/tunnel_details_panel.dart';

class TunnelsScreen extends ConsumerStatefulWidget {
  const TunnelsScreen({super.key});

  @override
  ConsumerState<TunnelsScreen> createState() => _TunnelsScreenState();
}

class _TunnelsScreenState extends ConsumerState<TunnelsScreen>
    with BandSelection, CardPicking {
  final _search = TextEditingController();
  String _query = '';

  String? _editId;
  bool _creating = false;

  List<Tunnel> _tunnels = const [];
  List<Host> _hosts = const [];

  TunnelManager get _manager => ref.read(tunnelManagerProvider);

  @override
  AppSection get pickSection => AppSection.tunnels;

  @override
  List<MultiSelectAction> pickActions() => [
    MultiSelectAction(
      icon: Icons.play_arrow,
      label: 'Start',
      onTap: () => _picked.forEach(_start),
    ),
    MultiSelectAction(
      icon: Icons.stop,
      label: 'Stop',
      onTap: () => _picked.forEach(_stop),
    ),
    MultiSelectAction(
      icon: Icons.refresh,
      label: 'Restart',
      onTap: () {
        for (final tunnel in _picked) {
          unawaited(_manager.restart(tunnel));
        }
      },
    ),
    MultiSelectAction(
      icon: Icons.delete_outline,
      label: 'Delete',
      danger: true,
      onTap: _deletePicked,
    ),
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Tunnel> get _picked => [
    for (final tunnel in _tunnels)
      if (multiSelected.contains(tunnel.id)) tunnel,
  ];

  void _open(String? id) => setState(() {
    _editId = id;
    _creating = id == null;
  });

  void _close() => setState(() {
    _editId = null;
    _creating = false;
  });

  Host? _hostOf(Tunnel tunnel) =>
      _hosts.where((host) => host.id == tunnel.hostId).firstOrNull;

  bool _isOn(Tunnel tunnel) => switch (_manager.statusOf(tunnel.id)?.status) {
    TunnelStatus.running || TunnelStatus.connecting => true,
    _ => false,
  };

  void _start(Tunnel tunnel) => unawaited(_manager.start(tunnel));

  void _stop(Tunnel tunnel) => unawaited(_manager.stop(tunnel.id));

  @override
  Widget build(BuildContext context) {
    ref.listen(tunnelEditRequestProvider, (_, next) {
      if (next == null) return;
      ref.read(tunnelEditRequestProvider.notifier).state = null;
      _open(next);
    });
    ref.watch(tunnelManagerProvider);
    _hosts = ref.watch(scopedHostsProvider).valueOrNull ?? const [];
    final loaded = ref.watch(scopedTunnelsProvider);
    if (loaded.hasError) {
      return EmptyPage(
        icon: Icons.error_outline,
        title: 'Could not load your tunnels',
        message: '${loaded.error}',
      );
    }
    if (!loaded.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    _tunnels = loaded.requireValue;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final tunnel in _tunnels)
        if ([
          tunnel.name,
          tunnelTypeName(tunnel.type),
          tunnel.bindAddress,
          tunnel.targetHost,
          tunnel.address,
          tunnel.notes,
          _hostOf(tunnel)?.name,
        ].any((text) => (text ?? '').toLowerCase().contains(q)))
          tunnel,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    syncPicked([for (final tunnel in shown) tunnel.id]);

    final editing = _tunnels
        .where((tunnel) => tunnel.id == _editId)
        .firstOrNull;
    final running = _tunnels.where(_isOn).length;
    final newButton = FilledButton.icon(
      onPressed: () => _open(null),
      icon: const Icon(Icons.add, size: 18),
      label: const Text('New tunnel'),
    );

    return PanelHost(
      onClose: _close,
      panel: !_creating && editing == null
          ? null
          : TunnelDetailsPanel(
              key: ValueKey(_editId),
              tunnel: editing,
              onClose: _close,
              onDelete: editing == null ? null : () => _delete(editing),
            ),
      child: pickArea(
        AppPage(
          controller: pageScroll,
          physics: bandScrollPhysics,
          title: 'Tunnels',
          sub: running == 0
              ? 'Use services that only your servers can reach'
              : '$running of ${_tunnels.length} running',
          actions: [newButton],
          search: SearchBox(
            controller: _search,
            hint: 'Search tunnels',
            onChanged: (value) => setState(() => _query = value),
          ),
          slivers: [
            if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _tunnels.isEmpty
                    ? EmptyPage(
                        icon: Icons.lan_outlined,
                        title: 'No tunnels yet',
                        message:
                            'A tunnel lets you use a service that only the '
                            'server can reach, like a database, as if it ran '
                            'on your own computer.',
                        action: newButton,
                      )
                    : const NoResults(),
              )
            else
              SliverPadding(
                padding: AppPage.padding(context),
                sliver: SliverList.separated(
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _card(shown[index]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(Tunnel tunnel) {
    final state = _manager.statusOf(tunnel.id);
    return HoverCard(
      key: bandCardKey(tunnel.id),
      selected:
          multiSelected.contains(tunnel.id) ||
          (multiSelected.isEmpty && _editId == tunnel.id),
      padding: const EdgeInsets.fromLTRB(15, 13, 12, 15),
      onTap: () => tapCard(tunnel.id, () => _open(tunnel.id)),
      onMenu: (at) => _menu(tunnel, at),
      onHover: (hovered) {
        final target = HoveredEditTarget(HoveredEditKind.tunnel, tunnel.id);
        final notifier = ref.read(hoveredEditTargetProvider.notifier);
        if (hovered) {
          notifier.state = target;
        } else if (notifier.state == target) {
          notifier.state = null;
        }
      },
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: CardText(
                  tunnel.name,
                  '${tunnelTypeName(tunnel.type)}'
                  '${tunnel.autoStart ? ', starts with the app' : ''}',
                ),
              ),
              const SizedBox(width: 8),
              ToolButton(
                icon: Icons.content_copy_outlined,
                tooltip: 'Copy the address',
                onTap: () => _copyAddress(tunnel),
              ),
              MoreButton(onOpen: (at) => _menu(tunnel, at)),
              const SizedBox(width: 8),
              Tooltip(
                message: _isOn(tunnel) ? 'Stop' : 'Start',
                child: AppSwitch(
                  value: _isOn(tunnel),
                  onChanged: (on) => on ? _start(tunnel) : _stop(tunnel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          _Route(
            running: state?.status == TunnelStatus.running,
            stops: _stops(tunnel, state?.actualBindPort),
          ),
          if (state?.unknownServer case final server?)
            _TrustQuestion(
              server: server,
              onAnswer: (trust) =>
                  _manager.resolveHostKeyVerification(tunnel.id, accept: trust),
            )
          else if (state != null && state.status != TunnelStatus.stopped) ...[
            const SizedBox(height: 12),
            _StatusLine(state: state),
          ],
          if (tunnel.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 11),
            Text(
              tunnel.notes,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  /// Your computer, the server and the service, in the order the traffic goes.
  List<_Stop> _stops(Tunnel tunnel, int? actualPort) {
    String at(String? address, int? port) =>
        '${address == null || address.isEmpty || address == '127.0.0.1' ? 'localhost' : address}'
        ':${port ?? 'any port'}';
    final host = _hostOf(tunnel);
    final serverName = host?.name ?? tunnel.address ?? 'Missing host';
    final entry = at(tunnel.bindAddress, actualPort ?? tunnel.bindPort);
    final server = _Stop(
      host == null ? Icons.dns_outlined : hostIcon(host),
      serverName,
    );
    final target = at(tunnel.targetHost, tunnel.targetPort);
    return switch (tunnel.type) {
      'remote' => [
        _Stop(
          Icons.language,
          '$serverName:${actualPort ?? tunnel.bindPort ?? 'any port'}',
        ),
        _Stop(Icons.computer_outlined, target),
      ],
      'dynamic' => [
        _Stop(Icons.computer_outlined, entry),
        server,
        const _Stop(Icons.language, 'Any address'),
      ],
      _ => [
        _Stop(Icons.computer_outlined, entry),
        server,
        _Stop(Icons.storage_outlined, target),
      ],
    };
  }

  Future<void> _copyAddress(Tunnel tunnel) async {
    final port =
        _manager.statusOf(tunnel.id)?.actualBindPort ?? tunnel.bindPort;
    if (port == null) {
      showMessage(context, 'This tunnel gets a free port when it starts');
      return;
    }
    final text = '${tunnel.bindAddress}:$port';
    await copyText(context, text, 'Copied $text');
  }

  Future<void> _menu(Tunnel tunnel, Offset at) async {
    final on = _isOn(tunnel);
    final action = await showContextMenuAt<String>(
      context: context,
      globalPosition: at,
      items: [
        AppMenuItem(
          value: 'toggle',
          icon: on ? Icons.stop : Icons.play_arrow,
          label: on ? 'Stop' : 'Start',
        ),
        if (on)
          const AppMenuItem(
            value: 'restart',
            icon: Icons.refresh,
            label: 'Restart',
          ),
        const AppMenuItem(
          value: 'edit',
          icon: Icons.edit_outlined,
          label: 'Edit',
        ),
        const AppMenuItem(
          value: 'copy',
          icon: Icons.content_copy_outlined,
          label: 'Copy the address',
        ),
        CardPicking.selectMenuItem,
        const PopupMenuDivider(),
        const AppMenuItem(
          value: 'delete',
          icon: Icons.delete_outline,
          label: 'Delete',
          danger: true,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'toggle':
        on ? _stop(tunnel) : _start(tunnel);
      case 'restart':
        unawaited(_manager.restart(tunnel));
      case 'edit':
        _open(tunnel.id);
      case 'copy':
        await _copyAddress(tunnel);
      case 'select':
        togglePicked(tunnel.id);
      case 'delete':
        await _delete(tunnel);
    }
  }

  Future<void> _delete(Tunnel tunnel) async {
    final confirmed = await confirmDanger(
      context,
      title: 'Delete tunnel?',
      message:
          'Delete "${tunnel.name}"? '
          '${_isOn(tunnel) ? 'It is running and will be stopped. ' : ''}'
          'This cannot be undone.',
    );
    if (!confirmed) return;
    await _manager.stop(tunnel.id);
    await ref.read(appDatabaseProvider).deleteTunnel(tunnel.id);
  }

  Future<void> _deletePicked() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    final confirmed = await confirmDanger(
      context,
      title: 'Delete tunnels?',
      message:
          'Delete ${plural(picked.length, 'tunnel')}? Running tunnels will be '
          'stopped. This cannot be undone.',
    );
    if (!confirmed) return;
    final manager = _manager;
    final db = ref.read(appDatabaseProvider);
    for (final tunnel in picked) {
      await manager.stop(tunnel.id);
      await db.deleteTunnel(tunnel.id);
    }
    if (mounted) clearPicked();
  }
}

class _Stop {
  const _Stop(this.icon, this.text);

  final IconData icon;
  final String text;
}

/// The places a tunnel connects, with dashed lines between them.
class _Route extends StatelessWidget {
  const _Route({required this.stops, required this.running});

  final List<_Stop> stops;
  final bool running;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 520;
        final line = CustomPaint(
          size: narrow ? const Size(2, 12) : const Size(46, 2),
          painter: _DashPainter(
            running ? AppColors.hi : AppColors.borderStrong,
          ),
        );
        return Flex(
          direction: narrow ? Axis.vertical : Axis.horizontal,
          mainAxisSize: narrow ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: narrow
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < stops.length; i++) ...[
              if (i > 0)
                narrow
                    ? Padding(
                        padding: const EdgeInsets.only(left: 19),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: line,
                        ),
                      )
                    : line,
              narrow ? _stop(stops[i]) : Flexible(child: _stop(stops[i])),
            ],
          ],
        );
      },
    );
  }

  Widget _stop(_Stop stop) => Container(
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: AppColors.code,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(stop.icon, size: 15, color: AppColors.textSecondary),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            stop.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: 12.5,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final vertical = size.height > size.width;
    final length = vertical ? size.height : size.width;
    for (var at = vertical ? 1.0 : 3.0; at < length - 1; at += 8) {
      final end = (at + 5).clamp(0.0, length);
      canvas.drawLine(
        vertical ? Offset(1, at) : Offset(at, 1),
        vertical ? Offset(1, end) : Offset(end, 1),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.state});

  final RunningTunnel state;

  @override
  Widget build(BuildContext context) {
    final (label, kind, text) = switch (state.status) {
      TunnelStatus.running => (
        'Running',
        PillKind.ok,
        [
          if (state.connectedAt case final at?)
            'started ${timeAgo(at).toLowerCase()}',
          plural(state.activeConnections, 'open connection'),
        ].join(', '),
      ),
      TunnelStatus.connecting => ('Connecting', PillKind.warn, ''),
      TunnelStatus.error => (
        'Failed',
        PillKind.bad,
        state.error ?? 'Could not start',
      ),
      TunnelStatus.stopped => ('Stopped', PillKind.plain, ''),
    };
    return Row(
      children: [
        Pill(label, kind: kind),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Shown when the tunnel reaches a server for the first time.
class _TrustQuestion extends StatelessWidget {
  const _TrustQuestion({required this.server, required this.onAnswer});

  final UnknownServer server;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 13),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Do you trust this server?',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'This is the first connection to ${server.address}:${server.port}. '
            'Its ${server.keyType} key is:',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(
            server.fingerprint,
            style: TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: 12,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                style: smallButtonStyle(),
                onPressed: () => onAnswer(true),
                child: const Text('Trust and connect'),
              ),
              OutlinedButton(
                style: smallButtonStyle(),
                onPressed: () => onAnswer(false),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
