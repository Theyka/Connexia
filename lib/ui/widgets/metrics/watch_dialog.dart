import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/host_protocol.dart';
import '../../../core/ssh/metrics_controller.dart';
import '../../../core/sync/team_providers.dart';
import '../../state/providers.dart';
import '../../theme/app_colors.dart';
import '../../utils/host_icons.dart';
import '../kit.dart';
import 'metric_parts.dart';

/// Chooses which hosts the metrics page watches.
Future<void> showWatchDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _WatchDialog());

class _WatchDialog extends ConsumerStatefulWidget {
  const _WatchDialog();

  @override
  ConsumerState<_WatchDialog> createState() => _WatchDialogState();
}

class _WatchDialogState extends ConsumerState<_WatchDialog> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _setWatched(List<Host> hosts, bool watched) async {
    final controller = ref.read(metricsControllerProvider);
    for (final host in hosts) {
      if (controller.watchlist.contains(host.id) != watched) {
        await controller.toggleWatch(host.id);
      }
    }
  }

  /// "Production / Web" for a group inside another one.
  String _path(Group group, List<Group> groups) {
    final names = <String>[];
    final seen = <String>{};
    Group? at = group;
    while (at != null && seen.add(at.id)) {
      names.insert(0, at.name);
      final parent = at.parentId;
      at = groups.where((other) => other.id == parent).firstOrNull;
    }
    return names.join(' / ');
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(metricsControllerProvider);
    final groups =
        ref.watch(scopedGroupsProvider).valueOrNull ?? const <Group>[];
    final all = [
      for (final host
          in ref.watch(scopedHostsProvider).valueOrNull ?? const <Host>[])
        if (HostProtocol.fromId(host.protocol) == HostProtocol.ssh) host,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final query = _search.text.trim().toLowerCase();

    final sections = <(String, List<Host>)>[];
    void section(String name, bool Function(Host) belongs) {
      final hosts = [
        for (final host in all)
          if (belongs(host) &&
              '$name ${host.name} ${host.address} ${host.username} ${host.tags}'
                  .toLowerCase()
                  .contains(query))
            host,
      ];
      if (hosts.isNotEmpty) sections.add((name, hosts));
    }

    final named = [for (final group in groups) (_path(group, groups), group.id)]
      ..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
    for (final (name, id) in named) {
      section(name, (host) => host.groupId == id);
    }
    final known = {for (final group in groups) group.id};
    section(
      sections.isEmpty ? '' : 'Not in a group',
      (host) => !known.contains(host.groupId),
    );

    final rows = <Widget Function()>[
      for (final (name, hosts) in sections) ...[
        if (name.isNotEmpty) () => _groupRow(name, hosts, controller),
        for (final host in hosts) () => _hostRow(host, groups, controller),
      ],
    ];
    final watched = all
        .where((host) => controller.watchlist.contains(host.id))
        .length;

    return OnCard(
      child: AlertDialog(
        title: const Text('Watch servers'),
        content: SizedBox(
          width: 470,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Connexia signs in over SSH and reads their numbers. Nothing '
                'is installed.',
              ),
              const SizedBox(height: 14),
              SearchBox(
                controller: _search,
                hint: 'Search hosts and groups',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: rows.isEmpty
                    ? NoResults(
                        all.isEmpty
                            ? 'Add a host on the Hosts page first'
                            : 'Nothing matches your search',
                      )
                    : SizedBox(
                        height: 420,
                        child: ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, index) => rows[index](),
                        ),
                      ),
              ),
            ],
          ),
        ),
        actions: [
          Text('$watched of ${all.length} watched', style: smallText),
          const SizedBox(width: 6),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _groupRow(
    String name,
    List<Host> hosts,
    MetricsController controller,
  ) {
    final watched = hosts
        .where((host) => controller.watchlist.contains(host.id))
        .length;
    final all = watched == hosts.length;
    return InkWell(
      onTap: () => _setWatched(hosts, !all),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 12, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            _tick(
              watched == 0
                  ? false
                  : all
                  ? true
                  : null,
              'All in $name',
              () => _setWatched(hosts, !all),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hostRow(Host host, List<Group> groups, MetricsController controller) {
    return InkWell(
      onTap: () => controller.toggleWatch(host.id),
      borderRadius: BorderRadius.circular(12),
      hoverColor: AppColors.surfaceAlt,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
        child: Row(
          children: [
            IconTile(
              hostIcon(host),
              color: hostColor(host, groups),
              small: true,
            ),
            const SizedBox(width: 12),
            Expanded(child: CardText(host.name, hostLogin(host))),
            _tick(
              controller.watchlist.contains(host.id),
              host.name,
              () => controller.toggleWatch(host.id),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tick(bool? value, String label, VoidCallback onChanged) =>
      SizedBox.square(
        dimension: 22,
        child: Checkbox(
          tristate: true,
          semanticLabel: label,
          value: value,
          onChanged: (_) => onChanged(),
        ),
      );
}
