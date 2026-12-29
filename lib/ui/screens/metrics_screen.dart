import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/host_protocol.dart';
import '../../core/ssh/metrics_controller.dart';
import '../../core/ssh/metrics_service.dart';
import '../../core/sync/team_providers.dart';
import '../state/connection_helpers.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../utils/host_icons.dart';
import '../utils/metrics_text.dart';
import '../widgets/kit.dart';
import '../widgets/metrics/details.dart';
import '../widgets/metrics/manage.dart';
import '../widgets/metrics/metric_parts.dart';
import '../widgets/metrics/overview.dart';
import '../widgets/metrics/watch_dialog.dart';

enum _Tab {
  overview('Overview'),
  services('Services'),
  tasks('Tasks'),
  ports('Ports'),
  signIns('Sign-ins'),
  about('This server');

  const _Tab(this.label);

  final String label;
}

class MetricsScreen extends ConsumerStatefulWidget {
  const MetricsScreen({super.key});

  @override
  ConsumerState<MetricsScreen> createState() => _MetricsScreenState();
}

class _MetricsScreenState extends ConsumerState<MetricsScreen> {
  /// Stays the same when switching between servers.
  _Tab _tab = _Tab.overview;

  Future<void> _showMenu(Host host, Offset position) async {
    final controller = ref.read(metricsControllerProvider);
    final run = await showContextMenuAt<VoidCallback>(
      context: context,
      globalPosition: position,
      items: [
        AppMenuItem(
          value: () => connectSavedHost(context, ref, host),
          icon: Icons.terminal,
          label: 'Open terminal',
        ),
        AppMenuItem(
          value: () => controller.poll(host.id),
          icon: Icons.refresh,
          label: 'Refresh now',
        ),
        const PopupMenuDivider(),
        AppMenuItem(
          value: () => controller.toggleWatch(host.id),
          icon: Icons.close,
          label: 'Stop watching',
        ),
      ],
    );
    if (run != null && mounted) run();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(metricsControllerProvider);
    final all = ref.watch(scopedHostsProvider).valueOrNull ?? const <Host>[];
    final byId = {
      for (final host in all)
        if (HostProtocol.fromId(host.protocol) == HostProtocol.ssh)
          host.id: host,
    };
    final hosts = [for (final id in controller.watchlist) ?byId[id]];
    final selected = hosts
        .where((host) => host.id == controller.selectedHostId)
        .firstOrNull;
    final side = AppPage.padding(context);
    return AppPage(
      title: 'Metrics',
      sub: 'Live readings, refreshed every few seconds',
      actions: [
        FilledButton.icon(
          onPressed: () => showWatchDialog(context),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add server'),
        ),
      ],
      slivers: [
        if (hosts.isNotEmpty) _servers(hosts, controller, side),
        SliverPadding(
          padding: side.copyWith(top: hosts.isEmpty ? 0 : 24),
          sliver: SliverToBoxAdapter(
            child: selected == null
                ? _empty(hosts.isNotEmpty)
                : _dashboard(selected, controller.stateOf(selected.id)),
          ),
        ),
      ],
    );
  }

  Widget _empty(bool canChoose) => EmptyPage(
    icon: Icons.query_stats_outlined,
    title: canChoose ? 'Choose a server' : 'No servers yet',
    message: canChoose
        ? 'Click a server above to see its readings.'
        : 'Add one of your hosts to see how busy it is, what runs on it and '
              'who signed in.',
    action: canChoose
        ? null
        : FilledButton.icon(
            onPressed: () => showWatchDialog(context),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add server'),
          ),
  );

  Widget _servers(
    List<Host> hosts,
    MetricsController controller,
    EdgeInsets side,
  ) {
    Widget card(Host host) => _ServerCard(
      host: host,
      state: controller.stateOf(host.id),
      selected: host.id == controller.selectedHostId,
      onTap: () => controller.select(host.id),
      onMenu: (position) => _showMenu(host, position),
    );
    if (isPhone(context)) {
      return SliverToBoxAdapter(
        child: SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // Room for the ring around the chosen one.
            padding: side.copyWith(top: 1, bottom: 1),
            itemCount: hosts.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, index) =>
                SizedBox(width: 176, child: card(hosts[index])),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: side,
      sliver: SliverGrid.builder(
        gridDelegate: const CardGridDelegate(minWidth: 200, height: 94),
        itemCount: hosts.length,
        itemBuilder: (_, index) => card(hosts[index]),
      ),
    );
  }

  Widget _dashboard(Host host, HostMetricsState state) {
    final sample = state.last;
    final chips = FilterChips<_Tab>(
      options: [for (final tab in _Tab.values) (tab, tab.label)],
      value: _tab,
      onChanged: (tab) => setState(() => _tab = tab),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ServerHead(
          host: host,
          state: state,
          onMenu: (position) => _showMenu(host, position),
        ),
        const SizedBox(height: 16),
        if (isPhone(context))
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: chips,
          )
        else
          chips,
        const SizedBox(height: 16),
        switch (_tab) {
          _Tab.overview => MetricsOverview(hostId: host.id, sample: sample),
          _Tab.services => ServicesCard(
            key: ValueKey(host.id),
            hostId: host.id,
          ),
          _Tab.tasks => TasksCard(hostId: host.id),
          _Tab.ports => OpenPorts(key: ValueKey(host.id), sample: sample),
          _Tab.signIns => SignIns(sample: sample),
          _Tab.about => ServerFacts(sample: sample),
        },
      ],
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({
    required this.host,
    required this.state,
    required this.selected,
    required this.onTap,
    required this.onMenu,
  });

  final Host host;
  final HostMetricsState state;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  @override
  Widget build(BuildContext context) {
    final sample = state.last;
    final dot = switch (state.pollState) {
      HostPollState.ok => AppColors.successDot,
      HostPollState.error => AppColors.dangerDot,
      HostPollState.connecting => AppColors.warningDot,
      HostPollState.idle => AppColors.textFaint,
    };
    final card = HoverCard(
      selected: selected,
      radius: 17,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      onTap: onTap,
      onMenu: onMenu,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  host.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (sample == null)
            Padding(
              padding: const EdgeInsets.only(left: 17, top: 6),
              child: Text(switch (state.pollState) {
                HostPollState.error => 'Offline',
                HostPollState.connecting => 'Connecting…',
                _ => 'Waiting…',
              }, style: smallText),
            )
          else
            Opacity(
              opacity: state.pollState == HostPollState.error ? 0.5 : 1,
              child: Column(
                children: [
                  const SizedBox(height: 9),
                  _meter('CPU', sample.cpuPct),
                  const SizedBox(height: 5),
                  _meter(
                    'RAM',
                    (sample.memTotalMb ?? 0) > 0 ? sample.memPct : null,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final error = state.error;
    return error == null ? card : Tooltip(message: error, child: card);
  }

  Widget _meter(String label, double? value) {
    final style = smallText.copyWith(
      fontSize: 12,
      height: 1.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        SizedBox(width: 30, child: Text(label, style: style)),
        const SizedBox(width: 6),
        Expanded(child: LevelBar(value ?? 0)),
        const SizedBox(width: 6),
        SizedBox(
          width: 36,
          child: Text(
            value == null ? '--' : '${value.toStringAsFixed(0)}%',
            textAlign: TextAlign.right,
            style: style,
          ),
        ),
      ],
    );
  }
}

/// The name of the chosen server, how it is doing and what to do with it.
class _ServerHead extends ConsumerWidget {
  const _ServerHead({
    required this.host,
    required this.state,
    required this.onMenu,
  });

  final Host host;
  final HostMetricsState state;
  final ValueChanged<Offset> onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(metricsControllerProvider);
    final sample = state.last;
    final updated = state.lastUpdated;
    final uptime = sample?.uptimeSec;
    final facts = [
      hostLogin(host),
      if (sample?.sysInfo?.prettyName case final name?)
        if (name.isNotEmpty) name,
      if (uptime != null) 'running for ${formatUptime(uptime)}',
      if (updated != null) 'updated ${agoText(updated)}',
    ];
    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                host.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.36,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            switch (state.pollState) {
              HostPollState.ok => const Pill('Online', kind: PillKind.ok),
              HostPollState.connecting => const Pill(
                'Connecting',
                kind: PillKind.warn,
              ),
              HostPollState.error => const Pill('Offline', kind: PillKind.bad),
              HostPollState.idle => const Pill('Waiting'),
            },
          ],
        ),
        const SizedBox(height: 3),
        Text(facts.join(', '), style: cellText),
      ],
    );
    final actions = [
      OutlinedButton.icon(
        style: smallButtonStyle(),
        onPressed: () => connectSavedHost(context, ref, host),
        icon: const Icon(Icons.terminal, size: 15),
        label: const Text('Terminal'),
      ),
      const SizedBox(width: 8),
      RefreshButton(
        tooltip: 'Refresh now',
        busy: state.pollState == HostPollState.connecting,
        onRefresh: () => controller.poll(host.id),
      ),
      MoreButton(tooltip: 'More for ${host.name}', onOpen: onMenu),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isPhone(context)) ...[
          names,
          const SizedBox(height: 10),
          Row(children: actions),
        ] else
          Row(
            children: [
              Expanded(child: names),
              const SizedBox(width: 12),
              ...actions,
            ],
          ),
        if (state.error case final error?) ...[
          const SizedBox(height: 12),
          Notice(error, kind: PillKind.bad),
        ],
        if (controller.needsCredentials(host.id)) ...[
          const SizedBox(height: 12),
          Notice(
            'Sign-in needed. Enter the username and password of this server. '
            'They are kept only until the app closes.',
            icon: Icons.lock_outline,
            trailing: FilledButton(
              style: smallButtonStyle(),
              onPressed: () async {
                final result = await promptCredentials(context, ref, host);
                if (result == null) return;
                controller.provideCredentials(
                  host.id,
                  result.username,
                  result.password,
                );
              },
              child: const Text('Sign in'),
            ),
          ),
        ],
        if (sample != null) ..._health(sample),
      ],
    );
  }

  List<Widget> _health(MetricSample sample) {
    final issues = healthIssues(sample);
    if (issues.isEmpty) return const [];
    final bad = issues.first.$1 == Level.bad;
    return [
      const SizedBox(height: 12),
      Notice(
        [
          bad ? 'Needs attention' : 'Worth keeping an eye on',
          for (final (_, text) in issues) text,
        ].join('\n'),
        kind: bad ? PillKind.bad : PillKind.warn,
        icon: Icons.warning_amber_rounded,
      ),
    ];
  }
}
